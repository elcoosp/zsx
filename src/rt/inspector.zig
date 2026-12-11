//! Inspector protocol (M9 WP 9.3, first slice).
//!
//! Line-delimited JSON-ish commands over a socket (or stdio in tests):
//! `{"cmd":"tree"}` → HIR dump, `{"cmd":"a11y"}` → a11y tree,
//! `{"cmd":"profile"}` → static counts. The socket loop is in the CLI;
//! this module is the pure command handler so it is fully unit-testable.

const std = @import("std");
const hir = @import("hir.zig");
const a11y = @import("a11y.zig");

pub const Response = struct {
    ok: bool,
    body: []const u8,
};

pub fn handle(a: std.mem.Allocator, markup: []const u8, source_name: []const u8, line: []const u8) !Response {
    const cmd = extractCmd(line) orelse return .{ .ok = false, .body = "missing cmd" };
    const view = hir.buildMarkup(a, markup, source_name, 0) catch return .{ .ok = false, .body = "parse failed" };
    if (std.mem.eql(u8, cmd, "tree")) {
        return .{ .ok = true, .body = try hir.dump(a, view) };
    }
    if (std.mem.eql(u8, cmd, "a11y")) {
        const tree = try a11y.build(a, view);
        return .{ .ok = true, .body = try tree.dump(a) };
    }
    if (std.mem.eql(u8, cmd, "profile")) {
        var counts = [_]usize{ 0, 0 };
        countHir(view.root, &counts);
        return .{ .ok = true, .body = try std.fmt.allocPrint(a, "nodes={d} static={d} ratio={d:.2}", .{ counts[0], counts[1], if (counts[0] == 0) @as(f32, 1) else @as(f32, @floatFromInt(counts[1])) / @as(f32, @floatFromInt(counts[0])) }) };
    }
    return .{ .ok = false, .body = "unknown cmd (tree|a11y|profile)" };
}

fn extractCmd(line: []const u8) ?[]const u8 {
    const key = "\"cmd\"";
    const at = std.mem.indexOf(u8, line, key) orelse return null;
    const colon = std.mem.indexOfScalarPos(u8, line, at + key.len, ':') orelse return null;
    var i = colon + 1;
    while (i < line.len and (line[i] == ' ' or line[i] == '\t')) i += 1;
    if (i >= line.len or line[i] != '"') return null;
    i += 1;
    const end = std.mem.indexOfScalarPos(u8, line, i, '"') orelse return null;
    return line[i..end];
}

fn countHir(node: hir.Node, counts: *[2]usize) void {
    counts[0] += 1;
    if (node.static) counts[1] += 1;
    switch (node.kind) {
        .intrinsic => |in| for (in.children) |c| countHir(c, counts),
        .call => |call| for (call.slots) |slot| for (slot.body) |c| countHir(c, counts),
        .fragment => |f| for (f.children) |c| countHir(c, counts),
        .if_ => |f| {
            for (f.branches) |br| for (br.body) |c| countHir(c, counts);
            for (f.else_body) |c| countHir(c, counts);
        },
        .for_ => |f| {
            for (f.body) |c| countHir(c, counts);
            for (f.empty) |c| countHir(c, counts);
        },
        .switch_ => |sw| {
            for (sw.cases) |c| for (c.body) |child| countHir(child, counts);
            for (sw.default) |c| countHir(c, counts);
        },
        .text, .expr => {},
    }
}

test "inspector: tree/a11y/profile commands answer from one markup" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const markup = "<column><label>Hi</label><button>Go</button></column>";
    const tree = try handle(a, markup, "t.zsx", "{\"cmd\":\"tree\"}");
    try std.testing.expect(tree.ok);
    try std.testing.expect(std.mem.indexOf(u8, tree.body, "intrinsic column") != null);
    const ax = try handle(a, markup, "t.zsx", "{\"cmd\":\"a11y\"}");
    try std.testing.expect(std.mem.indexOf(u8, ax.body, "button") != null);
    const prof = try handle(a, markup, "t.zsx", "{\"cmd\":\"profile\"}");
    try std.testing.expect(std.mem.startsWith(u8, prof.body, "nodes="));
    const bad = try handle(a, markup, "t.zsx", "{\"cmd\":\"nope\"}");
    try std.testing.expect(!bad.ok);
}
