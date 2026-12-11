//! M10 WP 10.4: virtualized list windowing.

const std = @import("std");
const virtual = @import("shadcn").virtual;

test "virtual: fixed-height window covers viewport with overscan" {
    const w = virtual.windowFixed(1000, 20, 500, 200, 3);
    // scroll 500 → first visible = 25; overscan 3 → start 22.
    try std.testing.expectEqual(@as(usize, 22), w.start);
    try std.testing.expect(w.end > w.start);
    try std.testing.expectEqual(@as(f32, 440), w.top_spacer);
    const total: f32 = 20000;
    try std.testing.expectApproxEqAbs(total, w.top_spacer + @as(f32, @floatFromInt(w.end - w.start)) * 20 + w.bottom_spacer, 0.001);
}

test "virtual: fixed window clamps at the end" {
    const w = virtual.windowFixed(10, 50, 100000, 100, 2);
    try std.testing.expectEqual(@as(usize, 10), w.end);
    try std.testing.expectEqual(@as(f32, 0), w.bottom_spacer);
    try std.testing.expectEqual(@as(usize, 0), virtual.windowFixed(0, 20, 0, 100, 3).end);
}

test "virtual: variable-height window" {
    const heights = [_]f32{ 10, 20, 30, 40, 50, 60 };
    const w = virtual.windowVariable(&heights, 35, 40, 1);
    // offsets: 0,10,30,60,100,150 → first visible at 35 is index 2 (30..60)
    try std.testing.expectEqual(@as(usize, 1), w.start);
    try std.testing.expect(w.end >= 3);
    try std.testing.expectEqual(@as(f32, 10), w.top_spacer);
    try std.testing.expectEqual(@as(f32, 60), w.bottom_spacer);
}
