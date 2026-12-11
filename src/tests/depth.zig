//! Security audit F1 regression: deeply nested markup must produce a
//! ZSX0028 diagnostic, never a stack-overflow crash.

const std = @import("std");
const checker = @import("../rt/checker.zig");
const cst = @import("../rt/cst.zig");
const diag = @import("../rt/diag.zig");

fn deepMarkup(a: std.mem.Allocator, depth: usize) ![]const u8 {
    var out = std.array_list.Managed(u8).init(a);
    try out.appendSlice("<column>\n");
    var i: usize = 1;
    while (i < depth) : (i += 1) try out.appendSlice("<column>\n");
    try out.appendSlice("<label>x</label>\n");
    i = 0;
    while (i < depth) : (i += 1) try out.appendSlice("</column>\n");
    return out.toOwnedSlice();
}

test "depth: 600-deep markup diagnoses nesting_too_deep without crashing" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const markup = try deepMarkup(a, 600);
    const idx = try diag.LineIndex.build(a, markup);
    var list = diag.List.init(a);
    _ = try cst.parse(a, markup, 0, "deep.zsx", idx, &list);
    var found = false;
    for (list.items.items) |d| {
        if (d.code == .nesting_too_deep) found = true;
    }
    try std.testing.expect(found);
}

test "depth: checker surfaces ZSX0028 on a deeply nested file" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const markup = try deepMarkup(a, 600);
    var src_buf = std.array_list.Managed(u8).init(a);
    try src_buf.appendSlice("pub fn view(ui: anytype, c: anytype, ctx: anytype) void {\n    zsx!{\n");
    try src_buf.appendSlice(markup);
    try src_buf.appendSlice("    }\n}\n");
    var list = diag.List.init(a);
    try checker.checkSource(a, src_buf.items, "deep.zsx", .{}, &list);
    var found = false;
    for (list.items.items) |d| {
        if (d.code == .nesting_too_deep) found = true;
    }
    try std.testing.expect(found);
}
