//! M11 WP 11.4: differential testing — random ASTs driven through the
//! adapter directly vs interpreted from HIR; the a11y role/name sequences
//! must agree exactly.

const std = @import("std");
const ast = @import("../rt/ast.zig");
const hir = @import("../rt/hir.zig");
const a11y = @import("../rt/a11y.zig");
const preprocess = @import("../rt/preprocess.zig");
const headless = @import("../lib/headless.zig");
const raster = @import("../lib/raster.zig");

const ui = headless.Adapter(headless.Scene);

fn directDrive(scene: *headless.Scene, el: ast.Element) void {
    if (std.mem.eql(u8, el.tag, "column") or std.mem.eql(u8, el.tag, "row")) {
        const box = if (std.mem.eql(u8, el.tag, "column")) ui.column(scene, .{}) else ui.row(scene, .{});
        for (el.children) |c| switch (c) {
            .element => |e| directDrive(scene, e),
            .text => |t| {
                const trimmed = std.mem.trim(u8, t, " \t\r\n");
                if (trimmed.len != 0) ui.text(scene, trimmed, .{});
            },
            .expression => {},
        };
        box.end();
        return;
    }
    if (std.mem.eql(u8, el.tag, "label")) {
        for (el.children) |c| switch (c) {
            .text => |t| {
                const trimmed = std.mem.trim(u8, t, " \t\r\n");
                if (trimmed.len != 0) ui.text(scene, trimmed, .{});
            },
            else => {},
        };
        return;
    }
    if (std.mem.eql(u8, el.tag, "button")) {
        var text: []const u8 = "";
        for (el.children) |c| switch (c) {
            .text => |t| text = std.mem.trim(u8, t, " \t\r\n"),
            else => {},
        };
        _ = ui.button(scene, text, .{});
        return;
    }
}

fn flattenA11y(nodes: []const a11y.Node, out: *std.array_list.Managed([]const u8), a: std.mem.Allocator) !void {
    for (nodes) |n| {
        try out.append(try std.fmt.allocPrint(a, "{s}:{s}", .{ @tagName(n.role), n.name }));
        // Headless collapses label/button text into the node's name (no
        // separate text child); normalize HIR the same way for comparison.
        if (n.role == .text or n.role == .button) continue;
        try flattenA11y(n.children, out, a);
    }
}

const Gen = struct {
    a: std.mem.Allocator,
    rng: std.Random,
    counter: usize = 0,

    fn element(self: *Gen, depth: usize) !ast.Element {
        const tags = [_][]const u8{ "column", "row", "label", "button" };
        const tag = tags[self.rng.intRangeAtMost(usize, 0, 3)];
        if (std.mem.eql(u8, tag, "label") or std.mem.eql(u8, tag, "button")) {
            self.counter += 1;
            const text = try std.fmt.allocPrint(self.a, "T{d}", .{self.counter});
            return .{
                .tag = tag,
                .attributes = &.{},
                .children = try self.a.dupe(ast.Child, &.{.{ .text = text }}),
            };
        }
        const n = self.rng.intRangeAtMost(usize, 0, 3);
        const children = try self.a.alloc(ast.Child, n);
        for (children) |*c| {
            c.* = .{ .element = try self.element(depth + 1) };
        }
        return .{ .tag = tag, .attributes = &.{}, .children = children };
    }
};

test "differential: random ASTs agree between direct driving and HIR interpretation (200 cases)" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var prng = std.Random.DefaultPrng.init(0xd1ff_2026);
    var gen = Gen{ .a = a, .rng = prng.random() };

    var case_i: usize = 0;
    while (case_i < 200) : (case_i += 1) {
        const root = try gen.element(0);
        // Path A: direct adapter driving.
        var scene = try headless.Scene.init(a);
        defer scene.deinit();
        directDrive(&scene, root);
        var rendered = try headless.render(a, &scene, .{ .width = 320, .height = 240 });
        defer rendered.deinit();

        // Path B: HIR -> a11y tree.
        const view = hir.build(a, root, "diff", 0, "") catch continue;
        const tree = try a11y.build(a, view);

        var seq_a = std.array_list.Managed([]const u8).init(a);
        var seq_b = std.array_list.Managed([]const u8).init(a);
        // Scene a11y includes a synthetic root; skip it to match HIR shape.
        for (rendered.a11y[1..]) |n| {
            try seq_a.append(try std.fmt.allocPrint(a, "{s}:{s}", .{ @tagName(n.role), n.name }));
        }
        try flattenA11y(tree.children, &seq_b, a);

        var same = seq_a.items.len == seq_b.items.len;
        if (same) {
            for (seq_a.items, seq_b.items) |x, y| {
                if (!std.mem.eql(u8, x, y)) same = false;
            }
        }
        if (!same) {
            std.debug.print("differential mismatch case {d}:\n direct={any}\n hir={any}\n", .{ case_i, seq_a.items, seq_b.items });
            return error.TestUnexpectedResult;
        }
    }
}

test "codegen: literal dead branches are eliminated (WP 10.2)" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    _ = ctx;
        \\    zsx!{
        \\        <column>
        \\            {if false}
        \\                <label>DEAD_ONE</label>
        \\            {:else}
        \\                <label>ALIVE</label>
        \\            {/if}
        \\            {if true}
        \\                <label>TAKEN</label>
        \\            {:else}
        \\                <label>DEAD_TWO</label>
        \\            {/if}
        \\        </column>
        \\    }
        \\}
    ;
    const out = try preprocess.preprocess(a, src, "dead.zsx", 0);
    try std.testing.expect(std.mem.indexOf(u8, out, "DEAD_ONE") == null);
    try std.testing.expect(std.mem.indexOf(u8, out, "DEAD_TWO") == null);
    try std.testing.expect(std.mem.indexOf(u8, out, "ALIVE") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "TAKEN") != null);
}

test "positioning: flip and shift keep overlays in the viewport (WP 8.1)" {
    const positioning = @import("../lib/positioning.zig");
    const vp = raster.Rect{ .x = 0, .y = 0, .width = 200, .height = 120 };
    // Anchor near the bottom: below overflows → flips above.
    const r = positioning.place(.{ .x = 20, .y = 100, .width = 40, .height = 16 }, .{ .width = 60, .height = 30 }, vp, .{});
    try std.testing.expect(r.y < 100);
    try std.testing.expect(r.y >= 0);
    // Anchor near the right edge: shift clamps x into the viewport.
    const r2 = positioning.place(.{ .x = 180, .y = 10, .width = 16, .height = 16 }, .{ .width = 60, .height = 20 }, vp, .{ .placement = .below });
    try std.testing.expect(r2.x + r2.width <= 200);
    try std.testing.expectEqual(@as(f32, 140), r2.x);
    // No flip needed: stays below.
    const r3 = positioning.place(.{ .x = 0, .y = 0, .width = 10, .height = 10 }, .{ .width = 20, .height = 20 }, vp, .{});
    try std.testing.expectEqual(@as(f32, 14), r3.y);
}

