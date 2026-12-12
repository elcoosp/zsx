const std = @import("std");
const preprocess = @import("rt/preprocess.zig");
const sourcemap = @import("rt/sourcemap.zig");
const checker = @import("rt/checker.zig");
const backend = @import("rt/backend.zig");
const diag = checker.diag;
const render = checker.render;

const Job = struct {
    input: []const u8 = "",
    output: []const u8 = "",
    src_name: []const u8 = "",
    file_index: usize = 0,
    strategy: []const u8 = "immediate",
    map_path: ?[]const u8 = null,
    caps_arg: ?[]const u8 = null,
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);

    // Batched mode (audit): one process handles every view's job group
    // (`--input/--output/--map/--src-name/--file-index/--strategy` repeated
    // per file) instead of one process spawn per view.
    var jobs = std.array_list.Managed(Job).init(a);
    var cur = Job{};
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--input")) {
            if (cur.input.len != 0) {
                try jobs.append(cur);
                cur = .{};
            }
            i += 1;
            if (i >= args.len) {
                std.debug.print("zsx-gen: missing value for {s}\n", .{args[i - 1]});
                return error.BadArgs;
            }
            cur.input = args[i];
        } else if (std.mem.eql(u8, args[i], "--output")) {
            i += 1;
            if (i >= args.len) {
                std.debug.print("zsx-gen: missing value for {s}\n", .{args[i - 1]});
                return error.BadArgs;
            }
            cur.output = args[i];
        } else if (std.mem.eql(u8, args[i], "--src-name")) {
            i += 1;
            if (i >= args.len) {
                std.debug.print("zsx-gen: missing value for {s}\n", .{args[i - 1]});
                return error.BadArgs;
            }
            cur.src_name = args[i];
        } else if (std.mem.eql(u8, args[i], "--strategy")) {
            i += 1;
            if (i >= args.len) {
                std.debug.print("zsx-gen: missing value for {s}\n", .{args[i - 1]});
                return error.BadArgs;
            }
            cur.strategy = args[i];
        } else if (std.mem.eql(u8, args[i], "--map")) {
            i += 1;
            if (i >= args.len) {
                std.debug.print("zsx-gen: missing value for {s}\n", .{args[i - 1]});
                return error.BadArgs;
            }
            cur.map_path = args[i];
        } else if (std.mem.eql(u8, args[i], "--caps")) {
            i += 1;
            if (i >= args.len) {
                std.debug.print("zsx-gen: missing value for {s}\n", .{args[i - 1]});
                return error.BadArgs;
            }
            cur.caps_arg = args[i];
        } else if (std.mem.eql(u8, args[i], "--file-index")) {
            i += 1;
            if (i >= args.len) {
                std.debug.print("zsx-gen: missing value for {s}\n", .{args[i - 1]});
                return error.BadArgs;
            }
            cur.file_index = std.fmt.parseInt(usize, args[i], 10) catch {
                std.debug.print("zsx-gen: bad --file-index '{s}'\n", .{args[i]});
                return error.BadArgs;
            };
        } else {
            std.debug.print("zsx-gen: unknown arg '{s}'\n", .{args[i]});
            return error.BadArgs;
        }
    }
    if (cur.input.len != 0) try jobs.append(cur);
    if (jobs.items.len == 0 or std.mem.eql(u8, jobs.items[0].input, "--help")) {
        std.debug.print("usage: zsx-gen (--input <path> --output <path> --src-name <name> [--strategy immediate] [--map <path>] [--file-index <n>] [--caps a,b])+\n", .{});
        return error.MissingArgs;
    }
    for (jobs.items) |job| {
        if (job.output.len == 0 or job.src_name.len == 0) {
            std.debug.print("usage: zsx-gen (--input <path> --output <path> --src-name <name> [--strategy immediate] [--map <path>] [--file-index <n>] [--caps a,b])+\n", .{});
            return error.MissingArgs;
        }
        try processJob(a, io, job);
    }
}

fn processJob(a: std.mem.Allocator, io: std.Io, job: Job) !void {
    const src_name = blk: {
        if (std.mem.indexOfScalar(u8, job.src_name, '\\') != null) {
            const normed = try a.dupe(u8, job.src_name);
            for (normed) |*c| {
                if (c.* == '\\') c.* = '/';
            }
            break :blk normed;
        }
        break :blk job.src_name;
    };

    // WP 2.10/7.4: strategy threads build -> generator -> codegen.
    // immediate lowering exists in 0.4; reject the rest loudly instead of
    // silently producing the wrong output.
    if (!std.mem.eql(u8, job.strategy, "immediate") and !std.mem.eql(u8, job.strategy, "retained")) {
        std.debug.print("zsx-gen: strategy '{s}' is not implemented yet (only 'immediate' and 'retained')\n", .{job.strategy});
        return error.UnsupportedStrategy;
    }

    const dir = std.Io.Dir.cwd();
    const src_bytes = try dir.readFileAlloc(io, job.input, a, .limited(10 * 1024 * 1024));

    // F7: unknown props on built-in components are build errors, not silent
    // no-ops. The checker shares the registry with `zsx check`, so the build
    // and the CLI cannot disagree.
    var list = diag.List.init(a);
    checker.checkSource(a, src_bytes, src_name, .{ .check_zig_syntax = true }, &list) catch |e| {
        std.debug.print("zsx: failed to check {s}: {any}\n", .{ src_name, e });
        return e;
    };
    if (list.hasErrors()) {
        var r = try render.Renderer.init(a, src_bytes);
        for (list.items.items) |d| {
            if (d.severity != .err) continue;
            std.debug.print("{s}\n", .{try r.render(d, .{})});
        }
        return error.ZsxCheckFailed;
    }

    const result = preprocess.preprocessWithMapOpts(a, src_bytes, src_name, job.file_index, std.mem.eql(u8, job.strategy, "retained")) catch |e| {
        if (e == error.ZsxUnknownClass) {
            // The bare comptime error hides the token; the checker already
            // localized it (ZSX0009) with a suggestion — surface that.
            var r = render.Renderer.init(a, src_bytes) catch {
                std.debug.print("zsx: failed to process {s}: {any}\n", .{ src_name, e });
                return e;
            };
            var shown = false;
            for (list.items.items) |d| {
                if (d.code == .unknown_class) {
                    std.debug.print("{s}\n", .{r.render(d, .{}) catch continue});
                    shown = true;
                    break;
                }
            }
            if (!shown) std.debug.print("zsx: failed to process {s}: {any}\n", .{ src_name, e });
            return e;
        }
        std.debug.print("zsx: failed to process {s}: {any}\n", .{ src_name, e });
        return e;
    };

    if (job.caps_arg) |raw_caps| {
        const caps = parseCaps(raw_caps) catch return error.BadArgs;
        if (sourcemap.firstMissingCapability(result.map, caps)) |missing| {
            const line = sourcemap.lineAt(src_bytes, missing.source_off);
            const col = sourcemap.colAt(src_bytes, missing.source_off);
            std.debug.print("{s}:{d}:{d}: error: backend lacks capability '{s}' required by <{s}>; add fallback=\"<tag>\" or choose another backend\n", .{
                src_name, line, col, missing.cap, missing.tag,
            });
            return error.ZsxCapabilityFailed;
        }
    }

    var out = std.array_list.Managed(u8).init(a);
    try out.appendSlice(result.code);
    if (out.items.len != 0 and out.items[out.items.len - 1] != '\n') try out.append('\n');
    try out.appendSlice(try std.fmt.allocPrint(a, "\n// generated by zsx from {s}\n// do not edit by hand\n", .{src_name}));

    const out_file = try dir.createFile(io, job.output, .{ .truncate = true });
    defer out_file.close(io);
    try out_file.writeStreamingAll(io, out.items);

    if (job.map_path) |mp| {
        // I1 keeps the generated body on source lines; only the trailing
        // generator header extends the file past the mapped statements.
        var map = result.map;
        map.generated_lines += 3;
        const map_json = try map.toJson(a);
        const map_file = try dir.createFile(io, mp, .{ .truncate = true });
        defer map_file.close(io);
        try map_file.writeStreamingAll(io, map_json);
    }
}


fn parseCaps(raw: []const u8) !backend.Capabilities {
    var caps: backend.Capabilities = .{};
    var it = std.mem.splitScalar(u8, raw, ',');
    while (it.next()) |name| {
        if (name.len == 0) continue;
        if (std.meta.stringToEnum(backend.Capability, name) == null) {
            std.debug.print("zsx-gen: unknown capability '{s}' (see src/rt/backend.zig)\n", .{name});
            return error.BadArgs;
        }
        caps.set(name);
    }
    return caps;
}

test "gen: capability list parses and rejects unknown names" {
    const caps = try parseCaps("input_button,content_text");
    try std.testing.expect(caps.has(.input_button));
    try std.testing.expect(caps.has(.content_text));
    try std.testing.expect(!caps.has(.input_select));
    try std.testing.expectError(error.BadArgs, parseCaps("not-a-cap"));
}
