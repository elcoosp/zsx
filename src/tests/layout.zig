//! M4 WP 4.3 first slice: pure flexbox layout.

const std = @import("std");
const layout_mod = @import("../lib/layout.zig");
const layout = layout_mod.layout;
const Node = layout_mod.Node;
const Box = layout_mod.Box;
const Style = layout_mod.Style;

fn approx(expected: f32, actual: f32) !void {
    try std.testing.expectApproxEqAbs(expected, actual, 0.01);
}

fn check(box: Box, x: f32, y: f32, w: f32, h: f32) !void {
    try approx(x, box.x);
    try approx(y, box.y);
    try approx(w, box.width);
    try approx(h, box.height);
}

fn run(nodes: []const Node, boxes: []Box, width: f32, height: f32) !void {
    try layout(nodes, boxes, .{ .width = width, .height = height }, null, null);
}

test "layout: column stacks with gap" {
    const nodes = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 100 }, .gap = 10 } },
        .{ .style = .{ .width = .{ .px = 40 }, .height = .{ .px = 20 } } },
        .{ .style = .{ .width = .{ .px = 60 }, .height = .{ .px = 30 } } },
    };
    var boxes: [3]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[0], 0, 0, 100, 100);
    try check(boxes[1], 0, 0, 40, 20);
    try check(boxes[2], 0, 30, 60, 30);
}

test "layout: row stacks with gap" {
    const nodes = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 100 }, .gap = 10 } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
        .{ .style = .{ .width = .{ .px = 30 }, .height = .{ .px = 10 } } },
    };
    var boxes: [3]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 20, 10);
    try check(boxes[2], 30, 0, 30, 10);
}

test "layout: padding offsets the content box" {
    const nodes = [_]Node{
        .{ .children = &.{1}, .style = .{
            .width = .{ .px = 100 },
            .height = .{ .px = 100 },
            .padding = .{ .left = 10, .top = 5, .right = 10, .bottom = 5 },
        } },
        .{ .style = .{ .width = .{ .px = 50 }, .height = .{ .px = 20 } } },
    };
    var boxes: [2]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 10, 5, 50, 20);
}

test "layout: flex_grow consumes free main-axis space" {
    const nodes = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 50 } } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
        .{ .style = .{ .flex_grow = 1, .height = .{ .px = 10 } } },
    };
    var boxes: [3]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 20, 10);
    try check(boxes[2], 20, 0, 80, 10);
}

test "layout: flex_grow is proportional and leaves justify no space" {
    const nodes = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 50 }, .justify_content = .space_between } },
        .{ .style = .{ .width = .{ .px = 10 }, .height = .{ .px = 10 }, .flex_grow = 1 } },
        .{ .style = .{ .width = .{ .px = 10 }, .height = .{ .px = 10 }, .flex_grow = 3 } },
    };
    var boxes: [3]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 30, 10);
    try check(boxes[2], 30, 0, 70, 10);
}

test "layout: justify center and end" {
    const center = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 20 }, .justify_content = .center } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
    };
    var boxes: [3]Box = undefined;
    try run(&center, &boxes, 500, 500);
    try check(boxes[1], 30, 0, 20, 10);
    try check(boxes[2], 50, 0, 20, 10);

    const end = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 20 }, .justify_content = .end } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
    };
    try run(&end, &boxes, 500, 500);
    try check(boxes[1], 60, 0, 20, 10);
    try check(boxes[2], 80, 0, 20, 10);
}

test "layout: space_between and space_around" {
    const between = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 20 }, .justify_content = .space_between } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
    };
    var boxes: [3]Box = undefined;
    try run(&between, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 20, 10);
    try check(boxes[2], 80, 0, 20, 10);

    const around = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 20 }, .justify_content = .space_around } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
    };
    try run(&around, &boxes, 500, 500);
    try check(boxes[1], 15, 0, 20, 10);
    try check(boxes[2], 65, 0, 20, 10);
}

test "layout: align_items center, end and stretch" {
    const center = [_]Node{
        .{ .children = &.{1}, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 50 }, .align_items = .center } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
    };
    var boxes: [2]Box = undefined;
    try run(&center, &boxes, 500, 500);
    try check(boxes[1], 0, 20, 20, 10);

    const end = [_]Node{
        .{ .children = &.{1}, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 50 }, .align_items = .end } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
    };
    try run(&end, &boxes, 500, 500);
    try check(boxes[1], 0, 40, 20, 10);

    const stretch = [_]Node{
        .{ .children = &.{1}, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 50 }, .align_items = .stretch } },
        .{ .style = .{ .width = .{ .px = 20 } } },
    };
    try run(&stretch, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 20, 50);
}

test "layout: percent sizes resolve against the content box" {
    const nodes = [_]Node{
        .{ .children = &.{1}, .style = .{ .direction = .row, .width = .{ .px = 200 }, .height = .{ .px = 100 } } },
        .{ .style = .{ .width = .{ .percent = 50 }, .height = .{ .px = 25 } } },
    };
    var boxes: [2]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 100, 25);
}

test "layout: min and max clamp each axis" {
    const nodes = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .direction = .row, .width = .{ .px = 300 }, .height = .{ .px = 100 } } },
        .{ .style = .{ .width = .{ .px = 10 }, .height = .{ .px = 10 }, .min_width = 30 } },
        .{ .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 10 }, .max_width = 50 } },
    };
    var boxes: [3]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 30, 10);
    try check(boxes[2], 30, 0, 50, 10);
}

test "layout: nested containers and auto height" {
    const nodes = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 100 } } },
        .{ .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 50 } } },
        .{ .style = .{ .width = .{ .px = 100 }, .gap = 5 } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 10 } } },
        .{ .style = .{ .width = .{ .px = 30 }, .height = .{ .px = 15 } } },
    };
    // Rewire node 2's children to 3 and 4.
    var wired = nodes;
    wired[2].children = &.{ 3, 4 };
    var boxes: [5]Box = undefined;
    try run(&wired, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 100, 50);
    try check(boxes[2], 0, 50, 100, 30);
    try check(boxes[3], 0, 50, 20, 10);
    try check(boxes[4], 0, 65, 30, 15);
}

test "layout: text uses the deterministic fallback measure" {
    const nodes = [_]Node{
        .{ .children = &.{1}, .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 100 } } },
        .{ .text = "abc" },
    };
    var boxes: [2]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 24, 16);
}

test "layout: text wraps to the available width" {
    const nodes = [_]Node{
        .{ .children = &.{1}, .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 100 } } },
        .{ .text = "abcdefghijklmnopqrst" },
    };
    var boxes: [2]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 100, 32);
}

const MeasureCtx = struct {
    fn measure(_: ?*anyopaque, text: []const u8, _: f32) layout_mod.SizeF {
        return .{ .width = 10 * @as(f32, @floatFromInt(text.len)), .height = 20 };
    }
};

test "layout: custom measure callback wins" {
    const nodes = [_]Node{
        .{ .children = &.{1}, .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 100 } } },
        .{ .text = "xx" },
    };
    var boxes: [2]Box = undefined;
    try layout(&nodes, &boxes, .{ .width = 500, .height = 500 }, MeasureCtx.measure, null);
    try check(boxes[1], 0, 0, 20, 20);
}

test "layout: absolute children leave flow and offset from content" {
    const nodes = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 100 }, .padding = .{ .left = 10, .top = 10 } } },
        .{ .style = .{ .width = .{ .px = 20 }, .height = .{ .px = 20 } } },
        .{ .style = .{ .absolute = true, .left = 5, .top = 7, .width = .{ .px = 30 }, .height = .{ .px = 30 } } },
    };
    var boxes: [3]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 10, 10, 20, 20);
    try check(boxes[2], 15, 17, 30, 30);
}

test "layout: aspect ratio fills the auto axis" {
    const width_from_height = [_]Node{
        .{ .children = &.{1}, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 100 } } },
        .{ .style = .{ .height = .{ .px = 40 }, .aspect_ratio = 2 } },
    };
    var boxes: [2]Box = undefined;
    try run(&width_from_height, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 80, 40);

    const height_from_width = [_]Node{
        .{ .children = &.{1}, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 100 } } },
        .{ .style = .{ .width = .{ .px = 40 }, .aspect_ratio = 2 } },
    };
    try run(&height_from_width, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 40, 20);
}

test "layout: root auto axes fill the viewport" {
    const nodes = [_]Node{.{}};
    var boxes: [1]Box = undefined;
    try run(&nodes, &boxes, 300, 200);
    try check(boxes[0], 0, 0, 300, 200);
}

test "layout: empty and negative sizes are safe" {
    const nodes = [_]Node{
        .{ .children = &.{1}, .style = .{ .width = .{ .px = 50 }, .height = .{ .px = 50 } } },
        .{ .style = .{ .width = .{ .px = -10 }, .height = .{ .px = -5 } } },
    };
    var boxes: [2]Box = undefined;
    try run(&nodes, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 0, 0);
}

test "layout: column flex_grow and deep tree" {
    const nodes = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 100 } } },
        .{ .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 10 } } },
        .{ .style = .{ .width = .{ .px = 100 }, .flex_grow = 1 } },
        .{ .style = .{ .width = .{ .px = 100 }, .height = .{ .px = 20 } } },
    };
    var wired = nodes;
    wired[2].children = &.{3};
    var boxes: [4]Box = undefined;
    try run(&wired, &boxes, 500, 500);
    try check(boxes[1], 0, 0, 100, 10);
    try check(boxes[2], 0, 10, 100, 90);
    try check(boxes[3], 0, 10, 100, 20);
}

test "layout: rejects a too-small output slice" {
    const nodes = [_]Node{.{}};
    var boxes: [0]Box = .{};
    try std.testing.expectError(error.OutputTooSmall, layout(&nodes, &boxes, .{ .width = 10, .height = 10 }, null, null));
}

test "layout: rejects an out-of-range child index" {
    const nodes = [_]Node{
        .{ .children = &.{9} },
    };
    var boxes: [1]Box = undefined;
    try std.testing.expectError(error.InvalidNode, layout(&nodes, &boxes, .{ .width = 10, .height = 10 }, null, null));
}

test "layout: rejects a cycle" {
    const nodes = [_]Node{
        .{ .children = &.{0} },
    };
    var boxes: [1]Box = undefined;
    try std.testing.expectError(error.Cycle, layout(&nodes, &boxes, .{ .width = 10, .height = 10 }, null, null));
}

test "layout: same input produces identical boxes" {
    const nodes = [_]Node{
        .{ .children = &.{ 1, 2 }, .style = .{ .direction = .row, .width = .{ .px = 100 }, .height = .{ .px = 50 }, .gap = 3, .justify_content = .space_around, .align_items = .center } },
        .{ .text = "hi" },
        .{ .style = .{ .width = .{ .percent = 25 }, .height = .{ .px = 10 } } },
    };
    var a: [3]Box = undefined;
    var b: [3]Box = undefined;
    try run(&nodes, &a, 500, 500);
    try run(&nodes, &b, 500, 500);
    try std.testing.expectEqualSlices(Box, &a, &b);
}

test "layout: Style defaults are zero-cost" {
    const s: Style = .{};
    try std.testing.expectEqual(layout_mod.Direction.column, s.direction);
    try std.testing.expectEqual(@as(f32, 0), s.padding.horizontal());
    try std.testing.expectEqual(std.math.inf(f32), s.max_width);
}
