//! M10 WP 10.3/10.5: layout cache + measure memoization.

const std = @import("std");
const layout = @import("../lib/layout.zig");

fn countMeasure(ctx: ?*anyopaque, text: []const u8, max_width: f32) layout.SizeF {
    _ = max_width;
    const counter: *usize = @ptrCast(@alignCast(ctx.?));
    counter.* += 1;
    return .{ .width = @floatFromInt(text.len * 8), .height = 16 };
}

test "layout: MemoMeasure caches repeated strings" {
    var counter: usize = 0;
    var memo = layout.MemoMeasure.init(std.testing.allocator, countMeasure, @ptrCast(&counter));
    defer memo.deinit();
    const nodes = [_]layout.Node{
        .{ .style = .{ .direction = .column }, .children = &.{ 1, 2, 3 } },
        .{ .text = "same" },
        .{ .text = "same" },
        .{ .text = "other" },
    };
    var boxes: [4]layout.Box = undefined;
    try layout.layout(&nodes, &boxes, .{ .width = 200, .height = 200 }, memo.measureFnPtr(), memo.ctxPtr());
    // "same" measured once despite two leaves; "other" once more.
    try std.testing.expectEqual(@as(usize, 2), counter);
    try std.testing.expect(memo.hits >= 1);
}

test "layout: LayoutCache hits on identical trees, misses on change" {
    const a = std.testing.allocator;
    var cache = layout.LayoutCache.init(a);
    defer cache.deinit(a);
    const nodes = [_]layout.Node{
        .{ .style = .{ .direction = .row, .gap = 4 }, .children = &.{ 1, 2 } },
        .{ .text = "aa" },
        .{ .text = "bbb" },
    };
    const vp = layout.Viewport{ .width = 100, .height = 50 };
    var b1: [3]layout.Box = undefined;
    try layout.layout(&nodes, &b1, vp, null, null);
    const h = layout.LayoutCache.hashNodes(&nodes, vp);
    try cache.put(a, h, &b1);

    var b2: [3]layout.Box = undefined;
    try std.testing.expect(cache.get(h, &b2));
    try std.testing.expectEqual(b1[1].x, b2[1].x);

    var changed = nodes;
    changed[0].style.gap = 99;
    const h2 = layout.LayoutCache.hashNodes(&changed, vp);
    try std.testing.expect(h2 != h);
    try std.testing.expect(!cache.get(h2, &b2));
}
