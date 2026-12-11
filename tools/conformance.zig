//! `zig build conformance` — run the backend conformance corpus and compare
//! `spec/conformance/report.json`. `-Dupdate-conformance` rewrites the report.

const std = @import("std");
const conformance = @import("zsx_conformance").conformance;

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);

    var root: []const u8 = ".";
    var update = false;
    var to_stdout = false;
    var support_matrix = false;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--root")) {
            i += 1;
            root = args[i];
        } else if (std.mem.eql(u8, args[i], "--update")) {
            update = true;
        } else if (std.mem.eql(u8, args[i], "--stdout")) {
            to_stdout = true;
        } else if (std.mem.eql(u8, args[i], "--support-matrix")) {
            support_matrix = true;
        } else {
            std.debug.print("conformance: unknown arg '{s}'\n", .{args[i]});
            return error.BadArgs;
        }
    }

    const cases = try conformance.corpus(a);
    const report = try conformance.runAll(a, cases);
    const json_raw = try report.toJson(a);
    const json = try std.fmt.allocPrint(a, "{s}\n", .{json_raw});

    if (support_matrix) {
        const md = try conformance.supportMatrix(a, report);
        const path = try std.fs.path.join(a, &.{ root, "docs", "support-matrix.md" });
        const f = try std.Io.Dir.cwd().createFile(io, path, .{ .truncate = true });
        defer f.close(io);
        try f.writeStreamingAll(io, md);
        std.debug.print("conformance: support matrix written to {s}\n", .{path});
    }

    if (to_stdout) {
        std.debug.print("{s}", .{json});
        return;
    }

    const dir = std.fs.path.join(a, &.{ root, "spec", "conformance" }) catch return error.BadArgs;
    const path = try std.fs.path.join(a, &.{ dir, "report.json" });

    if (update) {
        std.Io.Dir.cwd().createDirPath(io, dir) catch {};
        const out = try std.Io.Dir.cwd().createFile(io, path, .{ .truncate = true });
        defer out.close(io);
        try out.writeStreamingAll(io, json);
    } else {
        const committed = std.Io.Dir.cwd().readFileAlloc(io, path, a, .limited(8 * 1024 * 1024)) catch |err| {
            std.debug.print("conformance: cannot read {s}: {s}\n", .{ path, @errorName(err) });
            return error.ReadFailed;
        };
        if (!std.mem.eql(u8, committed, json)) {
            std.debug.print("conformance: {s} is stale; run `zig build conformance -Dupdate-conformance`\n", .{path});
            return error.ReportStale;
        }
    }

    if (!report.allPassed()) {
        for (report.backends) |backend| {
            for (backend.failures) |failure| {
                std.debug.print("conformance: {s} failed {s}: {s}\n", .{ backend.backend, failure.case, failure.err });
            }
        }
        return error.ConformanceFailed;
    }
}
