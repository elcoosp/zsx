//! Virtualized list windowing (M10 WP 10.4, first slice).
//!
//! Pure arithmetic helpers a `VirtualList` component (M8) and backends use
//! to materialize only the visible slice of a long list: given item heights
//! (fixed or variable), a scroll offset and a viewport, compute the
//! `[start, end)` index range to render plus the spacer sizes above/below.

const std = @import("std");

pub const Window = struct {
    start: usize = 0,
    end: usize = 0,
    top_spacer: f32 = 0,
    bottom_spacer: f32 = 0,
};

/// Fixed-height windowing. `count` items of `item_height` each.
pub fn windowFixed(count: usize, item_height: f32, scroll: f32, viewport: f32, overscan: usize) Window {
    if (count == 0 or item_height <= 0) return .{};
    const total = @as(f32, @floatFromInt(count)) * item_height;
    const clamped_scroll = @max(0, @min(scroll, @max(0, total - viewport)));
    const first = @as(usize, @intFromFloat(clamped_scroll / item_height));
    const start = first -| overscan;
    const last_visible = @as(usize, @intFromFloat(@ceil((clamped_scroll + viewport) / item_height)));
    const end = @min(count, last_visible + overscan);
    return .{
        .start = start,
        .end = @max(start, end),
        .top_spacer = @as(f32, @floatFromInt(start)) * item_height,
        .bottom_spacer = total - @as(f32, @floatFromInt(@max(start, end))) * item_height,
    };
}

/// Variable-height windowing over measured `heights[0..count]`.
/// Prefix sums are computed on the fly (callers with stable heights should
/// cache them; this first slice favours simplicity and exactness).
pub fn windowVariable(heights: []const f32, scroll: f32, viewport: f32, overscan: usize) Window {
    if (heights.len == 0) return .{};
    var total: f32 = 0;
    for (heights) |h| total += h;
    const clamped_scroll = @max(0, @min(scroll, @max(0, total - viewport)));
    var start: usize = 0;
    var acc: f32 = 0;
    while (start < heights.len and acc + heights[start] <= clamped_scroll) : (start += 1) {
        acc += heights[start];
    }
    const top = start -| overscan;
    var top_spacer: f32 = 0;
    for (heights[0..top]) |h| top_spacer += h;
    var end = start;
    var acc2 = acc;
    while (end < heights.len and acc2 < clamped_scroll + viewport) : (end += 1) {
        acc2 += heights[end];
    }
    end = @min(heights.len, end + overscan);
    var bottom_spacer: f32 = 0;
    for (heights[end..]) |h| bottom_spacer += h;
    return .{ .start = top, .end = end, .top_spacer = top_spacer, .bottom_spacer = bottom_spacer };
}

/// Clamp a scroll offset for a content/viewport pair.
pub fn clampScroll(scroll: f32, content: f32, viewport: f32) f32 {
    return @max(0, @min(scroll, @max(0, content - viewport)));
}
