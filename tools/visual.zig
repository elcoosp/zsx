//! `zig build visual` — render the visual corpus and diff against committed
//! baselines in `spec/visual/`. Always writes an HTML report (baseline /
//! actual / diff for failures) to `zig-out/visual/report.html` so CI can
//! attach it on failure. `-Dupdate-visual` rewrites baselines — review the
//! PNG diff in the PR before committing.

const std = @import("std");
const visual = @import("zsx_visual").visual;

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);

    var root: []const u8 = ".";
    var update = false;
    var out_dir: []const u8 = "zig-out/visual";
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--root")) {
            i += 1;
            root = args[i];
        } else if (std.mem.eql(u8, args[i], "--update")) {
            update = true;
        } else if (std.mem.eql(u8, args[i], "--out")) {
            i += 1;
            out_dir = args[i];
        } else {
            std.debug.print("visual: unknown arg '{s}'\n", .{args[i]});
            return error.BadArgs;
        }
    }

    const dir = std.Io.Dir.cwd();
    const baseline_dir = try std.fs.path.join(a, &.{ root, "spec", "visual" });
    const opts = visual.DiffOptions{};

    // Render actuals once; update mode persists them as the new baselines.
    var actuals = std.array_list.Managed([]const u8).init(a);
    var baselines = std.array_list.Managed(?[]const u8).init(a);
    for (visual.corpus) |case| {
        var rendered = try visual.renderCase(a, case);
        defer rendered.deinit();
        const png = try a.dupe(u8, rendered.png.?);
        try actuals.append(png);
        if (update) {
            try dir.createDirPath(io, baseline_dir);
            const path = try std.fs.path.join(a, &.{ baseline_dir, try std.fmt.allocPrint(a, "{s}.png", .{case.name}) });
            const f = try dir.createFile(io, path, .{ .truncate = true });
            defer f.close(io);
            try f.writeStreamingAll(io, png);
            try baselines.append(png);
        } else {
            const path = try std.fs.path.join(a, &.{ baseline_dir, try std.fmt.allocPrint(a, "{s}.png", .{case.name}) });
            const committed = dir.readFileAlloc(io, path, a, .limited(4 * 1024 * 1024)) catch null;
            try baselines.append(committed);
        }
    }

    var report = try visual.run(a, &visual.corpus, baselines.items, opts);
    defer report.deinit(a);

    // Always write the HTML report artifact (CI attaches it on failure).
    try dir.createDirPath(io, out_dir);
    const html = try report.toHtml(a);
    const report_path = try std.fs.path.join(a, &.{ out_dir, "report.html" });
    const rf = try dir.createFile(io, report_path, .{ .truncate = true });
    defer rf.close(io);
    try rf.writeStreamingAll(io, html);

    std.debug.print("visual: {d}/{d} passed; report: {s}\n", .{ report.passed, report.total, report_path });
    if (update) {
        std.debug.print("visual: baselines updated in {s} — review the PNG diff before committing\n", .{baseline_dir});
    }
    if (!report.allPassed()) {
        for (report.results) |r| {
            if (r.passed) continue;
            std.debug.print("visual: FAIL {s}: changed={d}/{d} ({d:.2}%) max_delta={d}{s}{s}\n", .{
                r.name,                                                                                      r.diff.changed_pixels,                           r.diff.total_pixels, r.diff.changed_pct, r.diff.max_delta,
                if (r.missing_baseline) " (missing baseline; run zig build visual -Dupdate-visual)" else "", if (r.size_mismatch) " (size mismatch)" else "",
            });
        }
        return error.VisualFailed;
    }
}
