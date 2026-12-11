//! `zig build bench-dashboard` — static HTML dashboard from
//! `bench/baseline.json` (WP 10.1 first slice: single-commit snapshot;
//! history/trend joins when CI publishes successive baselines).

const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const dir = std.Io.Dir.cwd();
    const src = try dir.readFileAlloc(io, "bench/baseline.json", a, .limited(8 * 1024 * 1024));
    var parsed = try std.json.parseFromSlice(std.json.Value, a, src, .{});
    defer parsed.deinit();
    const root = parsed.value.object;
    const cases = root.get("cases").?.object;

    var names = std.array_list.Managed([]const u8).init(a);
    var it = cases.iterator();
    while (it.next()) |kv| try names.append(kv.key_ptr.*);
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lt(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.lessThan(u8, x, y);
        }
    }.lt);

    var out = std.array_list.Managed(u8).init(a);
    try out.appendSlice("<!DOCTYPE html>\n<html lang=\"en\"><head><meta charset=\"utf-8\"><title>ZSX bench dashboard</title><style>body{font-family:system-ui,sans-serif;margin:2rem}table{border-collapse:collapse}td,th{border:1px solid #999;padding:.3rem .6rem}</style></head><body>\n");
    try out.appendSlice("<h1>ZSX benchmark baseline</h1>\n<table><tr><th>case</th><th>ns</th><th>MB/s</th><th>input bytes</th><th>output bytes</th></tr>\n");
    for (names.items) |name| {
        const c = cases.get(name).?.object;
        const ns = c.get("ns");
        const mbs = c.get("mb_per_s");
        const ib = c.get("input_bytes");
        const ob = c.get("output_bytes");
        try out.print("<tr><td>{s}</td><td>{d}</td><td>{d:.2}</td><td>{d}</td><td>{d}</td></tr>\n", .{
            name,
            if (ns) |v| @as(i64, @intCast(v.integer)) else 0,
            if (mbs) |v| v.float else 0,
            if (ib) |v| @as(i64, @intCast(v.integer)) else 0,
            if (ob) |v| @as(i64, @intCast(v.integer)) else 0,
        });
    }
    try out.appendSlice("</table>\n");
    // Trend vs the newest history entry other than the current baseline (WP 10.1).
    var hist_dir = dir.openDir(io, "bench/history", .{ .iterate = true }) catch null;
    if (hist_dir) |*hd| {
        var names2 = std.array_list.Managed([]const u8).init(a);
        var hit = hd.iterate();
        while (try hit.next(io)) |entry| {
            if (entry.kind == .file and std.mem.endsWith(u8, entry.name, ".json")) try names2.append(try a.dupe(u8, entry.name));
        }
        std.mem.sort([]const u8, names2.items, {}, struct {
            fn lt(_: void, x: []const u8, y: []const u8) bool {
                return std.mem.lessThan(u8, x, y);
            }
        }.lt);
        if (names2.items.len > 0) {
            const prev_name = names2.items[names2.items.len - 1];
            const prev_src = hd.readFileAlloc(io, prev_name, a, .limited(8 * 1024 * 1024)) catch null;
            if (prev_src) |ps| {
                var prev_parsed = std.json.parseFromSlice(std.json.Value, a, ps, .{}) catch null;
                if (prev_parsed) |*pp| {
                    const prev_cases = pp.value.object.get("cases").?.object;
                    try out.appendSlice("<h2>Trend vs previous baseline</h2>\n");
                    try out.print("<p>Previous: <code>bench/history/{s}</code></p>\n<table><tr><th>case</th><th>now ns</th><th>prev ns</th><th>delta</th></tr>\n", .{prev_name});
                    for (names.items) |name| {
                        const cur_ns = cases.get(name).?.object.get("ns").?.integer;
                        const prev_ns = if (prev_cases.get(name)) |pc| pc.object.get("ns").?.integer else continue;
                        const delta_pct = if (prev_ns == 0) @as(f64, 0) else @as(f64, @floatFromInt(cur_ns - prev_ns)) * 100.0 / @as(f64, @floatFromInt(prev_ns));
                        try out.print("<tr><td>{s}</td><td>{d}</td><td>{d}</td><td>{s}{d:.1}%</td></tr>\n", .{ name, cur_ns, prev_ns, if (delta_pct >= 0) "+" else "", delta_pct });
                    }
                    try out.appendSlice("</table>\n");
                }
            }
        }
    }
    try out.appendSlice("<p>Source: <code>bench/baseline.json</code> (schema 1, wall_ns). Regenerate with <code>zig build bench</code>, then <code>zig build bench-dashboard</code>.</p>\n</body></html>\n");

    const f = try dir.createFile(io, "bench/dashboard.html", .{ .truncate = true });
    defer f.close(io);
    try f.writeStreamingAll(io, out.items);
    std.debug.print("bench-dashboard: wrote bench/dashboard.html ({d} cases)\n", .{names.items.len});
}
