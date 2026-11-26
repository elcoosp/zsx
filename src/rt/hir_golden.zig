//! Regenerate `spec/hir/*.txt` from `spec/hir/*.zsx` (WP 2.1 HIR dumps).
const std = @import("std");
const hir = @import("./hir.zig");

const cases = [_][]const u8{ "basic", "control", "switch", "slots" };

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const cwd = std.Io.Dir.cwd();
    for (cases) |name| {
        const src_path = try std.fmt.allocPrint(a, "spec/hir/{s}.zsx", .{name});
        const src = try cwd.readFileAlloc(init.io, src_path, a, .limited(1 << 20));
        const view = try hir.buildMarkup(a, src, src_path, 0);
        try hir.checkInvariants(a, view);
        const text = try hir.dump(a, view);
        const out_path = try std.fmt.allocPrint(a, "spec/hir/{s}.txt", .{name});
        const f = try cwd.createFile(init.io, out_path, .{ .truncate = true });
        defer f.close(init.io);
        try f.writeStreamingAll(init.io, text);
    }
}
