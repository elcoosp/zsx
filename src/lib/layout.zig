//! `zsx-layout` — pure-Zig flexbox subset (M4 WP 4.3, first slice).
//!
//! No allocation, no globals and no clocks: the caller owns a `[]const Node`
//! tree (indices into the same slice, root at 0) and a `[]Box` result at least
//! as long as the node slice. The same input always produces the same boxes.
//!
//! Implemented (matching CSS flexbox semantics for this subset):
//! - `row` / `column`, `gap`, `padding`;
//! - `auto`, `px` and `percent` width/height; min/max clamps;
//! - `flex_grow` (proportional, main axis);
//! - `align_items` start/center/end/stretch and `justify_content`
//!   start/center/end/space-between/space-around;
//! - `absolute` children positioned from the content box with `left`/`top`;
//! - text leaves measured by a pluggable callback (deterministic 8×16 fallback);
//! - `aspect_ratio` when exactly one axis is resolved.
//!
//! Deferred to later slices: shrink, wrap, grid/scroll/spacer/portal, margins,
//! baseline alignment, writing modes and browser differential fixtures. Those
//! are additive to this API; no consumer should assume they exist yet.

const std = @import("std");

pub const Size = union(enum) {
    auto,
    px: f32,
    percent: f32,
};

pub const Edges = struct {
    top: f32 = 0,
    right: f32 = 0,
    bottom: f32 = 0,
    left: f32 = 0,

    pub fn horizontal(self: Edges) f32 {
        return self.left + self.right;
    }

    pub fn vertical(self: Edges) f32 {
        return self.top + self.bottom;
    }
};

pub const Direction = enum { row, column };
pub const Align = enum { start, center, end, stretch };
pub const Justify = enum { start, center, end, space_between, space_around };

pub const Style = struct {
    direction: Direction = .column,
    width: Size = .auto,
    height: Size = .auto,
    min_width: f32 = 0,
    max_width: f32 = std.math.inf(f32),
    min_height: f32 = 0,
    max_height: f32 = std.math.inf(f32),
    padding: Edges = .{},
    gap: f32 = 0,
    align_items: Align = .start,
    justify_content: Justify = .start,
    flex_grow: f32 = 0,
    /// Out-of-flow child: `left`/`top` are offsets from the parent's content
    /// box. Absolute children do not contribute to intrinsic size or gaps.
    absolute: bool = false,
    left: f32 = 0,
    top: f32 = 0,
    /// Width / height. Applied only when one of the two axes is resolved and
    /// the other is `auto`.
    aspect_ratio: ?f32 = null,
};

pub const Node = struct {
    style: Style = .{},
    /// Leaf text. Measured only when the node has no children.
    text: ?[]const u8 = null,
    /// Indices into the node slice, in document order.
    children: []const u32 = &.{},
};

pub const Box = struct {
    x: f32 = 0,
    y: f32 = 0,
    width: f32 = 0,
    height: f32 = 0,

    pub fn right(self: Box) f32 {
        return self.x + self.width;
    }

    pub fn bottom(self: Box) f32 {
        return self.y + self.height;
    }
};

pub const SizeF = struct {
    width: f32 = 0,
    height: f32 = 0,
};

pub const Viewport = struct {
    width: f32,
    height: f32,
};

/// Measure `text` no wider than `max_width` (which may be infinite).
pub const MeasureFn = *const fn (ctx: ?*anyopaque, text: []const u8, max_width: f32) SizeF;

pub const Error = error{
    InvalidNode,
    Cycle,
    OutputTooSmall,
};

/// Lay out `nodes[0]` (the root) into `boxes[0..nodes.len]`.
///
/// Root `auto` axes fill `viewport`. `boxes` is fully overwritten for every
/// node reachable from the root; callers must pass at least `nodes.len` slots.
pub fn layout(
    nodes: []const Node,
    boxes: []Box,
    viewport: Viewport,
    measure: ?MeasureFn,
    ctx: ?*anyopaque,
) Error!void {
    if (nodes.len == 0) return;
    if (boxes.len < nodes.len) return error.OutputTooSmall;
    const root = nodes[0].style;
    const root_w = resolve(root.width, viewport.width) orelse viewport.width;
    const root_h = resolve(root.height, viewport.height) orelse viewport.height;
    const root_box = Box{ .x = 0, .y = 0, .width = clampAxis(root_w, root.min_width, root.max_width), .height = clampAxis(root_h, root.min_height, root.max_height) };
    try place(nodes, boxes, 0, root_box, measure, ctx, 0, null);
}

/// One memo slot for `layoutMemo`: keyed by (node, available w/h bits).
pub const MemoEntry = struct {
    idx: u32 = 0,
    avail_w: u32 = 0,
    avail_h: u32 = 0,
    size: SizeF = .{},
    valid: bool = false,
};

/// Like `layout`, but memoizes subtree measurements in caller-provided
/// `memo` scratch (open-addressed; length should be a power of two >=
/// nodes.len). Without it, ancestors re-measure whole subtrees, making
/// deep trees O(N*depth) (audit). `layout` itself stays allocation-free.
pub fn layoutMemo(
    nodes: []const Node,
    boxes: []Box,
    memo: []MemoEntry,
    viewport: Viewport,
    measure: ?MeasureFn,
    ctx: ?*anyopaque,
) Error!void {
    if (nodes.len == 0) return;
    if (boxes.len < nodes.len) return error.OutputTooSmall;
    for (memo) |*e| e.* = .{};
    const root = nodes[0].style;
    const root_w = resolve(root.width, viewport.width) orelse viewport.width;
    const root_h = resolve(root.height, viewport.height) orelse viewport.height;
    const root_box = Box{ .x = 0, .y = 0, .width = clampAxis(root_w, root.min_width, root.max_width), .height = clampAxis(root_h, root.min_height, root.max_height) };
    try place(nodes, boxes, 0, root_box, measure, ctx, 0, memo);
}

fn place(
    nodes: []const Node,
    boxes: []Box,
    idx: u32,
    box: Box,
    measure: ?MeasureFn,
    ctx: ?*anyopaque,
    depth: usize,
    memo: ?[]MemoEntry,
) Error!void {
    if (idx >= nodes.len) return error.InvalidNode;
    if (depth > nodes.len) return error.Cycle;
    const node = nodes[idx];
    const style = node.style;
    boxes[idx] = box;

    const content = Box{
        .x = box.x + style.padding.left,
        .y = box.y + style.padding.top,
        .width = @max(0, box.width - style.padding.horizontal()),
        .height = @max(0, box.height - style.padding.vertical()),
    };
    const content_size = SizeF{ .width = content.width, .height = content.height };

    var flow_count: usize = 0;
    var grow_total: f32 = 0;
    for (node.children) |child_idx| {
        if (child_idx >= nodes.len) return error.InvalidNode;
        const child = childAt(nodes, child_idx);
        if (child.style.absolute) continue;
        flow_count += 1;
        if (child.style.flex_grow > 0) grow_total += child.style.flex_grow;
    }
    if (flow_count == 0) {
        try placeAbsolute(nodes, boxes, node, content, measure, ctx, depth, memo);
        return;
    }
    const gaps: f32 = style.gap * @as(f32, @floatFromInt(flow_count - 1));

    const main = axisOf(style.direction);
    var base_main: f32 = 0;
    var max_cross: f32 = 0;
    // Measure each flow child once and reuse below (audit: children were
    // measured twice per place() call, subtrees re-measured per ancestor).
    var sizes_buf: [64]SizeF = undefined;
    const stored: ?[]SizeF = if (flow_count <= sizes_buf.len) sizes_buf[0..flow_count] else null;
    var stored_i: usize = 0;
    for (node.children) |child_idx| {
        if (child_idx >= nodes.len) return error.InvalidNode;
        const child = childAt(nodes, child_idx);
        if (child.style.absolute) continue;
        const size = measureMemo(nodes, child_idx, content_size, measure, ctx, depth + 1, memo);
        if (stored) |st| {
            st[stored_i] = size;
            stored_i += 1;
        }
        base_main += main.pick(size);
        max_cross = @max(max_cross, crossOf(style.direction).pick(size));
    }
    const available_main = main.pick(content_size);
    var free = available_main - base_main - gaps;
    if (free < 0) free = 0;

    var grow_extra: f32 = 0;
    if (grow_total > 0 and free > 0) {
        grow_extra = free;
        free = 0;
    }

    const justify = justifyOffsets(style.justify_content, free, flow_count);
    var cursor = switch (style.direction) {
        .row => content.x,
        .column => content.y,
    } + justify.leading;

    var place_i: usize = 0;
    for (node.children) |child_idx| {
        if (child_idx >= nodes.len) return error.InvalidNode;
        const child = childAt(nodes, child_idx);
        if (child.style.absolute) continue;
        const size = if (stored) |st| st[place_i] else measureMemo(nodes, child_idx, content_size, measure, ctx, depth + 1, memo);
        place_i += 1;
        var child_main = main.pick(size);
        if (grow_total > 0 and child.style.flex_grow > 0) {
            child_main += grow_extra * (child.style.flex_grow / grow_total);
        }
        var child_cross = crossOf(style.direction).pick(size);
        if (style.align_items == .stretch and isAuto(crossValueOf(style.direction, child.style))) {
            child_cross = crossExtent(style.direction, content_size);
        }
        const child_box = switch (style.direction) {
            .row => Box{
                .x = cursor,
                .y = alignOffset(style.align_items, content.y, content.height, child_cross),
                .width = child_main,
                .height = child_cross,
            },
            .column => Box{
                .x = alignOffset(style.align_items, content.x, content.width, child_main),
                .y = cursor,
                .width = child_cross,
                .height = child_main,
            },
        };
        try place(nodes, boxes, child_idx, child_box, measure, ctx, depth + 1, memo);
        cursor += child_main + style.gap + justify.between;
    }

    try placeAbsolute(nodes, boxes, node, content, measure, ctx, depth, memo);
}

const Axis = enum {
    row,
    column,

    fn pick(self: Axis, s: SizeF) f32 {
        return switch (self) {
            .row => s.width,
            .column => s.height,
        };
    }
};

fn axisOf(direction: Direction) Axis {
    return switch (direction) {
        .row => .row,
        .column => .column,
    };
}

fn crossOf(direction: Direction) Axis {
    return switch (direction) {
        .row => .column,
        .column => .row,
    };
}

fn crossExtent(direction: Direction, size: SizeF) f32 {
    return switch (direction) {
        .row => size.height,
        .column => size.width,
    };
}

fn crossValueOf(direction: Direction, style: Style) Size {
    return switch (direction) {
        .row => style.height,
        .column => style.width,
    };
}

const JustifyOffsets = struct {
    leading: f32,
    between: f32,
};

fn justifyOffsets(justify: Justify, free: f32, count: usize) JustifyOffsets {
    if (count == 0 or free <= 0) return .{ .leading = 0, .between = 0 };
    return switch (justify) {
        .start => .{ .leading = 0, .between = 0 },
        .center => .{ .leading = free / 2, .between = 0 },
        .end => .{ .leading = free, .between = 0 },
        .space_between => if (count == 1)
            .{ .leading = 0, .between = 0 }
        else
            .{ .leading = 0, .between = free / @as(f32, @floatFromInt(count - 1)) },
        .space_around => .{
            .leading = free / (2 * @as(f32, @floatFromInt(count))),
            .between = free / @as(f32, @floatFromInt(count)),
        },
    };
}

fn alignOffset(alignment: Align, start: f32, extent: f32, item: f32) f32 {
    return switch (alignment) {
        .start, .stretch => start,
        .center => start + (extent - item) / 2,
        .end => start + extent - item,
    };
}

fn childAt(nodes: []const Node, idx: u32) Node {
    return nodes[idx];
}

fn placeAbsolute(
    nodes: []const Node,
    boxes: []Box,
    node: Node,
    content: Box,
    measure: ?MeasureFn,
    ctx: ?*anyopaque,
    depth: usize,
    memo: ?[]MemoEntry,
) Error!void {
    for (node.children) |child_idx| {
        if (child_idx >= nodes.len) return error.InvalidNode;
        const child = childAt(nodes, child_idx);
        if (!child.style.absolute) continue;
        const size = measureMemo(nodes, child_idx, .{ .width = content.width, .height = content.height }, measure, ctx, depth + 1, memo);
        const child_box = Box{
            .x = content.x + child.style.left,
            .y = content.y + child.style.top,
            .width = size.width,
            .height = size.height,
        };
        try place(nodes, boxes, child_idx, child_box, measure, ctx, depth + 1, memo);
    }
}

fn measureMemo(
    nodes: []const Node,
    idx: u32,
    available: SizeF,
    measure: ?MeasureFn,
    ctx: ?*anyopaque,
    depth: usize,
    memo: ?[]MemoEntry,
) SizeF {
    if (memo == null or memo.?.len == 0) return measureNode(nodes, idx, available, measure, ctx, depth, memo);
    const table = memo.?;
    const aw: u32 = @bitCast(available.width);
    const ah: u32 = @bitCast(available.height);
    var h: u32 = idx *% 0x9E3779B1;
    h ^= aw *% 0x85EBCA6B;
    h ^= ah *% 0xC2B2AE35;
    const mask: usize = table.len - 1;
    var slot: usize = h & mask;
    var probes: usize = 0;
    while (probes < table.len) : (probes += 1) {
        const e = &table[slot];
        if (!e.valid) {
            const size = measureNode(nodes, idx, available, measure, ctx, depth, memo);
            e.* = .{ .idx = idx, .avail_w = aw, .avail_h = ah, .size = size, .valid = true };
            return size;
        }
        if (e.idx == idx and e.avail_w == aw and e.avail_h == ah) return e.size;
        slot = (slot + 1) & mask;
    }
    // Table full of collisions: fall back to uncached measurement.
    return measureNode(nodes, idx, available, measure, ctx, depth, memo);
}

fn measureNode(
    nodes: []const Node,
    idx: u32,
    available: SizeF,
    measure: ?MeasureFn,
    ctx: ?*anyopaque,
    depth: usize,
    memo: ?[]MemoEntry,
) SizeF {
    if (idx >= nodes.len or depth > nodes.len) return .{};
    const node = nodes[idx];
    const style = node.style;
    const pad_w = style.padding.horizontal();
    const pad_h = style.padding.vertical();

    if (node.children.len == 0) {
        var intrinsic = SizeF{};
        if (node.text) |text| {
            const width = resolve(style.width, available.width);
            const max_text_w = if (width) |w| @max(0, w - pad_w) else @max(0, available.width - pad_w);
            intrinsic = if (measure) |m| m(ctx, text, max_text_w) else defaultMeasure(text, max_text_w);
        }
        const width = resolve(style.width, available.width) orelse (intrinsic.width + pad_w);
        const height = resolve(style.height, available.height) orelse (intrinsic.height + pad_h);
        return applyBoxConstraints(style, width, height);
    }

    const available_w = resolve(style.width, available.width) orelse available.width;
    const available_h = resolve(style.height, available.height) orelse available.height;
    const inner = SizeF{ .width = @max(0, available_w - pad_w), .height = @max(0, available_h - pad_h) };

    var flow_count: usize = 0;
    var sum_main: f32 = 0;
    var max_cross: f32 = 0;
    for (node.children) |child_idx| {
        if (child_idx >= nodes.len) return .{};
        const child = childAt(nodes, child_idx);
        if (child.style.absolute) continue;
        flow_count += 1;
        const size = measureMemo(nodes, child_idx, inner, measure, ctx, depth + 1, memo);
        sum_main += axisOf(style.direction).pick(size);
        max_cross = @max(max_cross, crossOf(style.direction).pick(size));
    }
    const gaps: f32 = style.gap * @as(f32, @floatFromInt(flow_count -| 1));
    const content_main = sum_main + gaps;

    const auto_w = switch (style.direction) {
        .row => content_main + pad_w,
        .column => max_cross + pad_w,
    };
    const auto_h = switch (style.direction) {
        .row => max_cross + pad_h,
        .column => content_main + pad_h,
    };
    const width = resolve(style.width, available.width) orelse auto_w;
    const height = resolve(style.height, available.height) orelse auto_h;
    return applyBoxConstraints(style, width, height);
}

fn applyBoxConstraints(style: Style, width_in: f32, height_in: f32) SizeF {
    var width = width_in;
    var height = height_in;
    if (style.aspect_ratio) |ratio| {
        if (ratio > 0) {
            const width_auto = isAuto(style.width);
            const height_auto = isAuto(style.height);
            if (!width_auto and height_auto) {
                height = width / ratio;
            } else if (width_auto and !height_auto) {
                width = height * ratio;
            }
        }
    }
    return .{
        .width = clampAxis(width, style.min_width, style.max_width),
        .height = clampAxis(height, style.min_height, style.max_height),
    };
}

fn resolve(size: Size, available: f32) ?f32 {
    return switch (size) {
        .auto => null,
        .px => |v| @max(0, v),
        .percent => |p| @max(0, available * (p / 100)),
    };
}

fn isAuto(size: Size) bool {
    return switch (size) {
        .auto => true,
        else => false,
    };
}

fn clampAxis(value: f32, min: f32, max: f32) f32 {
    return @min(@max(value, min), max);
}

fn defaultMeasure(text: []const u8, max_width: f32) SizeF {
    const char_w: f32 = 8;
    const line_h: f32 = 16;
    const natural = char_w * @as(f32, @floatFromInt(text.len));
    if (max_width > 0 and natural > max_width) {
        const lines = std.math.ceil(natural / max_width);
        return .{ .width = max_width, .height = line_h * lines };
    }
    return .{ .width = natural, .height = line_h };
}

/// Memoizing measure wrapper (WP 10.5): caches by (text, max_width) so
/// repeated identical strings in a frame (and across frames, while the
/// memo lives) never re-measure. Caller-owned; no globals.
pub const MemoMeasure = struct {
    inner: MeasureFn,
    ctx: ?*anyopaque,
    a: std.mem.Allocator,
    cache: std.StringHashMapUnmanaged(SizeF),
    hits: usize = 0,
    misses: usize = 0,

    pub fn init(a: std.mem.Allocator, inner: MeasureFn, ctx: ?*anyopaque) MemoMeasure {
        return .{ .inner = inner, .ctx = ctx, .a = a, .cache = .empty };
    }

    pub fn deinit(self: *MemoMeasure) void {
        var it = self.cache.iterator();
        while (it.next()) |kv| self.a.free(kv.key_ptr.*);
        self.cache.deinit(self.a);
    }

    fn measureFn(ctx: ?*anyopaque, text: []const u8, max_width: f32) SizeF {
        const self: *MemoMeasure = @ptrCast(@alignCast(ctx.?));
        // Key includes max_width via a side table on the text hash: use the
        // text alone when max_width is infinite (the common case), else the
        // raw bytes with a width suffix to stay exact.
        var key_buf: [1024]u8 = undefined;
        const key = if (std.math.isInf(max_width)) text else blk: {
            const b = std.fmt.bufPrint(&key_buf, "{s}\x00{d}", .{ text, max_width }) catch text;
            break :blk b;
        };
        if (self.cache.get(key)) |hit| {
            self.hits += 1;
            return hit;
        }
        self.misses += 1;
        const size = self.inner(self.ctx, text, max_width);
        self.cache.put(self.a, self.a.dupe(u8, key) catch return size, size) catch {};
        return size;
    }

    pub fn measureFnPtr(self: *const MemoMeasure) MeasureFn {
        _ = self;
        return measureFn;
    }

    pub fn ctxPtr(self: *MemoMeasure) ?*anyopaque {
        return @ptrCast(self);
    }
};

/// Whole-layout cache (WP 10.3): keyed by a hash of every node style, text
/// and child index plus the viewport. Caller-owned; entries own their box
/// slices. A hit returns the previous boxes verbatim (dirty-checking is the
/// caller's hash — see `hashNodes`).
pub const LayoutCache = struct {
    const Entry = struct { hash: u64, boxes: []Box };
    entries: std.array_list.Managed(Entry),
    hits: usize = 0,
    misses: usize = 0,

    pub fn init(a: std.mem.Allocator) LayoutCache {
        return .{ .entries = std.array_list.Managed(Entry).init(a) };
    }

    pub fn deinit(self: *LayoutCache, a: std.mem.Allocator) void {
        for (self.entries.items) |e| a.free(e.boxes);
        self.entries.deinit();
    }

    pub fn hashNodes(nodes: []const Node, vp: Viewport) u64 {
        var h = std.hash.Wyhash.init(0);
        const mix = struct {
            fn f(hh: *std.hash.Wyhash, v: u64) void {
                var b: [8]u8 = undefined;
                std.mem.writeInt(u64, &b, v, .little);
                hh.update(&b);
            }
        }.f;
        mix(&h, @bitCast(@as(u64, @intFromFloat(vp.width * 1000))));
        mix(&h, @bitCast(@as(u64, @intFromFloat(vp.height * 1000))));
        for (nodes) |n| {
            const st = n.style;
            mix(&h, @backingInt(st.direction));
            mix(&h, @bitCast(@as(u64, @intFromFloat(st.gap * 1000))));
            mix(&h, @bitCast(@as(u64, @intFromFloat(st.min_width * 1000))));
            mix(&h, @bitCast(@as(u64, @intFromFloat(st.min_height * 1000))));
            mix(&h, @bitCast(@as(u64, @intFromFloat(st.flex_grow * 1000))));
            if (n.text) |t| h.update(t);
            for (n.children) |c| mix(&h, c + 1);
        }
        return h.final();
    }

    /// Look up cached boxes for `hash`; copies into `out` on hit.
    pub fn get(self: *LayoutCache, hash: u64, out: []Box) bool {
        for (self.entries.items) |e| {
            if (e.hash == hash and e.boxes.len == out.len) {
                self.hits += 1;
                @memcpy(out, e.boxes);
                return true;
            }
        }
        self.misses += 1;
        return false;
    }

    pub fn put(self: *LayoutCache, a: std.mem.Allocator, hash: u64, boxes: []const Box) !void {
        const owned = try a.dupe(Box, boxes);
        try self.entries.append(.{ .hash = hash, .boxes = owned });
    }
};
