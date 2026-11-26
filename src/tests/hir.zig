//! WP 2.1: HIR builder dumps and invariants (`spec/hir/*.txt`).

const std = @import("std");
const cst = @import("../rt/cst.zig");
const diag = @import("../rt/diag.zig");
const hir = @import("../rt/hir.zig");

const cases = [_][]const u8{ "basic", "control", "switch", "slots" };

fn read(a: std.mem.Allocator, path: []const u8) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, a, .limited(1 << 20));
}

test "HIR dump matches spec/hir goldens" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (cases) |name| {
        const src_path = try std.fmt.allocPrint(a, "spec/hir/{s}.zsx", .{name});
        const src = try read(a, src_path);
        const expected = try read(a, try std.fmt.allocPrint(a, "spec/hir/{s}.txt", .{name}));
        const idx = try diag.LineIndex.build(a, src);
        var list = diag.List.init(a);
        const root = try cst.parse(a, src, 0, src_path, idx, &list);
        try std.testing.expectEqual(@as(usize, 0), list.count());
        const el = try cst.lowerBlock(a, root);
        const view = try hir.build(a, el, src_path, 0, src);
        try hir.checkInvariants(a, view);
        try std.testing.expectEqualStrings(expected, try hir.dump(a, view));
    }
}

test "HIR classifies static text and collects ctx dependencies" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src = "<column><label>Hello</label>{if ctx.user.active}<label>{ctx.user.name}</label>{/if}</column>";
    const idx = try diag.LineIndex.build(a, src);
    var list = diag.List.init(a);
    const root = try cst.parse(a, src, 0, "hir.zsx", idx, &list);
    const view = try hir.build(a, try cst.lowerBlock(a, root), "hir.zsx", 0, src);
    try hir.checkInvariants(a, view);
    const in = view.root.kind.intrinsic;
    try std.testing.expectEqualStrings("column", in.tag);
    try std.testing.expect(!view.root.static);
    try std.testing.expectEqual(@as(usize, 2), view.root.deps.len);
    try std.testing.expectEqualStrings("ctx.user.active", view.root.deps[0]);
    try std.testing.expectEqualStrings("ctx.user.name", view.root.deps[1]);
    const label = in.children[0].kind.intrinsic;
    try std.testing.expect(label.children[0].static);
}
