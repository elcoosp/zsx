//! Overlay positioning engine (M8 WP 8.1 depth): flip/shift placement of a
//! floating panel relative to an anchor rect inside a viewport.

const std = @import("std");
const raster = @import("raster.zig");

pub const Placement = enum { below, above, right, left };

pub const Options = struct {
    placement: Placement = .below,
    offset: f32 = 4,
    /// Keep the panel inside the viewport by shifting along the main axis.
    shift: bool = true,
};

/// Compute the overlay rect: place by `placement`, flip to the opposite
/// side when the preferred side overflows, then shift within the viewport.
pub fn place(anchor: raster.Rect, size: raster.Rect, viewport: raster.Rect, opts: Options) raster.Rect {
    var p = opts.placement;
    var rect = raster.Rect{
        .x = anchor.x,
        .y = anchor.y + anchor.height + opts.offset,
        .width = size.width,
        .height = size.height,
    };
    switch (p) {
        .below => rect.x = anchor.x,
        .above => rect.y = anchor.y - opts.offset - size.height,
        .right => {
            rect.x = anchor.x + anchor.width + opts.offset;
            rect.y = anchor.y;
        },
        .left => {
            rect.x = anchor.x - opts.offset - size.width;
            rect.y = anchor.y;
        },
    }
    // Flip when overflowing the viewport on the placement side.
    const overflow_end = switch (p) {
        .below => rect.y + rect.height > viewport.y + viewport.height,
        .above => rect.y < viewport.y,
        .right => rect.x + rect.width > viewport.x + viewport.width,
        .left => rect.x < viewport.x,
    };
    if (overflow_end) {
        p = switch (p) {
            .below => .above,
            .above => .below,
            .right => .left,
            .left => .right,
        };
        rect = placeOnce(anchor, size, p, opts.offset);
    }
    if (opts.shift) {
        rect.x = clampAxis(rect.x, rect.width, viewport.x, viewport.width);
        rect.y = clampAxis(rect.y, rect.height, viewport.y, viewport.height);
    }
    return rect;
}

fn placeOnce(anchor: raster.Rect, size: raster.Rect, p: Placement, offset: f32) raster.Rect {
    return switch (p) {
        .below => .{ .x = anchor.x, .y = anchor.y + anchor.height + offset, .width = size.width, .height = size.height },
        .above => .{ .x = anchor.x, .y = anchor.y - offset - size.height, .width = size.width, .height = size.height },
        .right => .{ .x = anchor.x + anchor.width + offset, .y = anchor.y, .width = size.width, .height = size.height },
        .left => .{ .x = anchor.x - offset - size.width, .y = anchor.y, .width = size.width, .height = size.height },
    };
}

fn clampAxis(pos: f32, len: f32, vp_pos: f32, vp_len: f32) f32 {
    if (len >= vp_len) return vp_pos;
    return @max(vp_pos, @min(pos, vp_pos + vp_len - len));
}
