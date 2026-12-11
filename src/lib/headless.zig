//! Headless backend foundation (M4 WP 4.5, first slice).
//!
//! `Scene` is the retained tree the adapter builds while a view runs. It maps
//! one-to-one onto `zsx.layout.Node`s, so layout is the shared flexbox engine,
//! and each node also carries role/name/value/state for the accessibility tree
//! and the paint properties needed for a draw list.
//!
//! `render` runs layout, paints a `zsx.raster.Canvas`, emits a flat draw list
//! and an a11y tree, and optionally encodes a PNG. No window, GPU, font stack
//! or platform API is involved; text requires a caller `GlyphSource`, otherwise
//! text commands still appear in the draw list but nothing is painted.
//!
//! Implemented roles: root/group, text, button, text entry/area, checkbox,
//! toggle, progress, divider, slider, skeleton. Deferred: focus/keyboard/IME
//! events, scroll/clip nodes, images, overlay and animation.

const std = @import("std");
const layout = @import("layout.zig");
const raster = @import("raster.zig");
/// Canonical contract options (WP 4.9) via the shadcn module.
pub const ContractOptions = @import("shadcn").UiOptions;

pub const Role = enum {
    root,
    group,
    text,
    button,
    text_entry,
    text_area,
    checkbox,
    toggle,
    progress,
    divider,
    slider,
    skeleton,

    pub fn a11yName(self: Role) []const u8 {
        return switch (self) {
            .root => "window",
            .group => "group",
            .text => "text",
            .button => "button",
            .text_entry => "textbox",
            .text_area => "textbox",
            .checkbox => "checkbox",
            .toggle => "switch",
            .progress => "progressbar",
            .divider => "separator",
            .slider => "slider",
            .skeleton => "presentation",
        };
    }

    pub fn focusable(self: Role) bool {
        return switch (self) {
            .button, .text_entry, .text_area, .checkbox, .toggle, .slider => true,
            else => false,
        };
    }
};

pub const Node = struct {
    role: Role,
    style: layout.Style = .{},
    label: []const u8 = "",
    value: []const u8 = "",
    checked: bool = false,
    focused: bool = false,
    number: f32 = 0,
    variants: []const @import("shadcn").style.VariantLayer = &.{},
    id_extra: ?usize = null,
    color_fill: ?raster.Color = null,
    color_text: ?raster.Color = null,
    fill_token: ?@import("shadcn").style.ColorToken = null,
    text_token: ?@import("shadcn").style.ColorToken = null,
    font_size: f32 = 16,
    radius: f32 = 0,
    children: std.array_list.Managed(u32),

    fn deinitChildren(self: *Node) void {
        self.children.deinit();
    }
};

pub const Theme = @import("shadcn").style.Theme;
pub const lightTheme = @import("shadcn").style.lightTheme;
pub const darkTheme = @import("shadcn").style.darkTheme;

pub const Scene = struct {
    a: std.mem.Allocator,
    nodes: std.array_list.Managed(Node),
    stack: std.array_list.Managed(u32),
    failed: bool = false,
    /// Active theme for token resolution at render time (WP 5.6). Switch by
    /// assigning `scene.theme = darkTheme` and re-rendering — no rebuild of
    /// the view needed, and themes are plain data (no allocation).
    theme: Theme = lightTheme,

    pub fn init(a: std.mem.Allocator) !Scene {
        var scene = Scene{
            .a = a,
            .nodes = std.array_list.Managed(Node).init(a),
            .stack = std.array_list.Managed(u32).init(a),
        };
        errdefer scene.deinit();
        var root = Node{ .role = .root, .children = std.array_list.Managed(u32).init(a) };
        root.label = "root";
        root.style.width = .{ .percent = 100 };
        root.style.height = .{ .percent = 100 };
        try scene.nodes.append(root);
        try scene.stack.append(0);
        return scene;
    }

    pub fn deinit(self: *Scene) void {
        for (self.nodes.items) |*node| node.deinitChildren();
        self.nodes.deinit();
        self.stack.deinit();
        self.* = undefined;
    }

    pub fn begin(self: *Scene, role: Role, direction: layout.Direction, opts: ContractOptions) !Box {
        const idx = try self.add(role, opts);
        self.nodes.items[idx].style.direction = direction;
        try self.stack.append(idx);
        return .{ .scene = self, .index = idx };
    }

    pub fn leaf(self: *Scene, role: Role, label: []const u8, opts: ContractOptions) !u32 {
        const idx = try self.add(role, opts);
        const node = &self.nodes.items[idx];
        node.label = label;
        return idx;
    }

    fn add(self: *Scene, role: Role, opts: ContractOptions) !u32 {
        var node = Node{ .role = role, .children = std.array_list.Managed(u32).init(self.a) };
        errdefer node.deinitChildren();
        applyDefaults(&node);
        applyOpts(&node, opts);
        const idx: u32 = @intCast(self.nodes.items.len);
        try self.nodes.append(node);
        if (self.stack.items.len > 0) {
            const parent = self.stack.items[self.stack.items.len - 1];
            try self.nodes.items[parent].children.append(idx);
        }
        return idx;
    }

    pub fn close(self: *Scene) void {
        if (self.stack.items.len > 1) _ = self.stack.pop();
    }

    fn addFailed(self: *Scene) void {
        self.failed = true;
    }
};

pub const Box = struct {
    scene: *Scene,
    index: u32,

    pub fn end(self: Box) void {
        _ = self.index;
        self.scene.close();
    }
};

fn applyDefaults(node: *Node) void {
    node.color_text = raster.Color.black;
    switch (node.role) {
        .button => {
            node.color_fill = raster.Color{ .r = 37, .g = 99, .b = 235 };
            node.color_text = raster.Color.white;
            node.style.min_width = 80;
            node.style.min_height = 32;
            node.style.padding = .{ .left = 12, .right = 12, .top = 6, .bottom = 6 };
        },
        .text_entry, .text_area => {
            node.color_fill = raster.Color.white;
            node.style.min_width = 160;
            node.style.min_height = 32;
            node.style.padding = .{ .left = 8, .right = 8, .top = 6, .bottom = 6 };
        },
        .checkbox, .toggle => {
            node.style.min_height = 24;
            node.style.min_width = 24;
            node.style.padding = .{ .left = 28, .right = 4, .top = 2, .bottom = 2 };
        },
        .progress => {
            node.color_fill = raster.Color{ .r = 59, .g = 130, .b = 246 };
            node.style.min_width = 160;
            node.style.min_height = 8;
        },
        .divider => {
            node.color_fill = raster.Color{ .r = 220, .g = 220, .b = 220 };
            node.style.min_height = 1;
        },
        .slider => {
            node.color_fill = raster.Color{ .r = 59, .g = 130, .b = 246 };
            node.style.min_width = 160;
            node.style.min_height = 24;
        },
        .skeleton => {
            node.color_fill = raster.Color{ .r = 200, .g = 205, .b = 212 };
            node.style.min_width = 160;
            node.style.min_height = 16;
            node.radius = 4;
        },
        else => {},
    }
}

fn toLayoutSize(v: @import("shadcn").style.Size) layout.Size {
    return switch (v) {
        .auto => .auto,
        .px => |px| .{ .px = @max(0, px) },
        .percent => |pct| .{ .percent = pct },
    };
}

fn applyOpts(node: *Node, opts: ContractOptions) void {
    if (opts.id_extra) |id| node.id_extra = id;
    if (opts.padding) |pad| {
        node.style.padding = .{ .left = pad.x, .right = pad.x, .top = pad.y, .bottom = pad.y };
    }
    if (opts.gap) |gap| node.style.gap = @max(0, gap);
    if (opts.radius) |r| node.radius = @max(0, r);
    if (opts.font_size) |size| {
        node.font_size = size;
        node.style.min_height = @max(node.style.min_height, size);
    }
    if (opts.color_fill) |c| node.color_fill = .{ .r = c.r, .g = c.g, .b = c.b, .a = c.a };
    if (opts.color_text) |c| node.color_text = .{ .r = c.r, .g = c.g, .b = c.b, .a = c.a };
    if (opts.color_fill_token) |t| node.fill_token = t;
    if (opts.color_text_token) |t| node.text_token = t;
    if (opts.width) |w| node.style.width = toLayoutSize(w);
    if (opts.height) |h| node.style.height = toLayoutSize(h);
    if (opts.min_width) |v| {
        if (v.pxValue()) |px| node.style.min_width = @max(0, px);
    }
    if (opts.max_width) |v| {
        if (v.pxValue()) |px| node.style.max_width = @max(0, px);
    }
    if (opts.min_height) |v| {
        if (v.pxValue()) |px| node.style.min_height = @max(0, px);
    }
    if (opts.max_height) |v| {
        if (v.pxValue()) |px| node.style.max_height = @max(0, px);
    }
    if (opts.direction) |d| node.style.direction = switch (d) {
        .row => .row,
        .column => .column,
    };
    if (opts.align_items) |a| node.style.align_items = switch (a) {
        .start => .start,
        .center => .center,
        .end => .end,
        .stretch => .stretch,
    };
    if (opts.justify_content) |j| node.style.justify_content = switch (j) {
        .start => .start,
        .center => .center,
        .end => .end,
        .space_between => .space_between,
        .space_around => .space_around,
    };
    if (opts.flex_grow) |g| node.style.flex_grow = @max(0, g);
    if (opts.position) |pos| node.style.absolute = pos == .absolute;
    if (opts.left) |v| node.style.left = v;
    if (opts.top) |v| node.style.top = v;
    if (opts.aspect_ratio) |v| node.style.aspect_ratio = v;
    if (opts.variants.len != 0) node.variants = opts.variants;
}

pub const FillRect = struct {
    rect: raster.Rect,
    radius: f32 = 0,
    color: raster.Color,
};

pub const StrokeRect = struct {
    rect: raster.Rect,
    radius: f32 = 0,
    width: f32 = 1,
    color: raster.Color,
};

pub const TextCommand = struct {
    x: f32,
    y: f32,
    text: []const u8,
    size: f32,
    color: raster.Color,
};

pub const DrawCommand = union(enum) {
    fill_rect: FillRect,
    stroke_rect: StrokeRect,
    text: TextCommand,
};

pub const A11yNode = struct {
    role: Role,
    name: []const u8,
    value: []const u8,
    bounds: raster.Rect,
    focusable: bool,
    checked: ?bool = null,
    focused: bool = false,
    children: []const u32 = &.{},
};

pub const RenderOptions = struct {
    width: u32,
    height: u32,
    background: raster.Color = raster.Color.white,
    glyphs: ?raster.GlyphSource = null,
    png: bool = false,
};

pub const Render = struct {
    a: std.mem.Allocator,
    canvas: raster.Canvas,
    draw: []DrawCommand,
    a11y: []A11yNode,
    png: ?[]u8 = null,

    pub fn deinit(self: *Render) void {
        self.canvas.deinit(self.a);
        self.a.free(self.draw);
        for (self.a11y) |*node| self.a.free(node.children);
        self.a.free(self.a11y);
        if (self.png) |png| self.a.free(png);
        self.* = undefined;
    }
};

pub fn render(a: std.mem.Allocator, scene: *const Scene, opts: RenderOptions) !Render {
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const ta = arena.allocator();

    const layout_nodes = try ta.alloc(layout.Node, scene.nodes.items.len);
    for (scene.nodes.items, 0..) |node, i| {
        layout_nodes[i] = .{
            .style = node.style,
            .text = switch (node.role) {
                .text, .button, .text_entry, .text_area, .checkbox, .toggle => node.label,
                .progress, .slider, .divider, .skeleton, .root, .group => null,
            },
            .children = try ta.dupe(u32, node.children.items),
        };
    }
    const boxes = try ta.alloc(layout.Box, scene.nodes.items.len);
    // Memoized layout (audit): ancestors re-measuring whole subtrees made
    // deep scenes O(N*depth); scratch is a pow2 hash table over node ids.
    var memo_cap: usize = 16;
    while (memo_cap < layout_nodes.len * 2) memo_cap *= 2;
    if (ta.alloc(layout.MemoEntry, memo_cap)) |memo| {
        try layout.layoutMemo(layout_nodes, boxes, memo, .{ .width = @floatFromInt(opts.width), .height = @floatFromInt(opts.height) }, null, null);
    } else |_| {
        try layout.layout(layout_nodes, boxes, .{ .width = @floatFromInt(opts.width), .height = @floatFromInt(opts.height) }, null, null);
    }

    var commands = std.array_list.Managed(DrawCommand).init(a);
    errdefer commands.deinit();
    try emitTree(scene, boxes, 0, &commands);

    var canvas = try raster.Canvas.init(a, opts.width, opts.height);
    errdefer canvas.deinit(a);
    canvas.clear(opts.background);
    executeDrawList(&canvas, commands.items, opts.glyphs);

    const a11y = try buildA11y(a, scene, boxes);
    errdefer {
        for (a11y) |*node| a.free(node.children);
        a.free(a11y);
    }

    var result = Render{
        .a = a,
        .canvas = canvas,
        .draw = try commands.toOwnedSlice(),
        .a11y = a11y,
    };
    if (opts.png) result.png = try result.canvas.toPng(a);
    return result;
}

pub fn executeDrawList(canvas: *raster.Canvas, commands: []const DrawCommand, glyphs: ?raster.GlyphSource) void {
    for (commands) |cmd| switch (cmd) {
        .fill_rect => |r| canvas.fillRoundRect(r.rect, r.radius, r.color),
        .stroke_rect => |r| canvas.strokeRoundRect(r.rect, r.radius, r.width, r.color),
        .text => |t| if (glyphs) |g| canvas.drawText(t.x, t.y, t.text, t.color, t.size, g),
    };
}

fn emitTree(scene: *const Scene, boxes: []const layout.Box, idx: u32, out: *std.array_list.Managed(DrawCommand)) !void {
    const node = scene.nodes.items[idx];
    const box = boxes[idx];
    const rect = raster.Rect{ .x = box.x, .y = box.y, .width = box.width, .height = box.height };
    const theme_color = struct {
        fn f(c: @import("shadcn").style.Color) raster.Color {
            return .{ .r = c.r, .g = c.g, .b = c.b, .a = c.a };
        }
    }.f;
    const fill_c: ?raster.Color = if (node.fill_token) |t| theme_color(scene.theme.color(t)) else node.color_fill;
    const text_c: ?raster.Color = if (node.text_token) |t| theme_color(scene.theme.color(t)) else node.color_text;
    switch (node.role) {
        .root, .group => if (fill_c) |c| try out.append(.{ .fill_rect = .{ .rect = rect, .radius = node.radius, .color = c } }),
        .text => try appendText(out, rect, node.label, node, text_c),
        .button => {
            try out.append(.{ .fill_rect = .{ .rect = rect, .radius = node.radius, .color = fill_c orelse raster.Color.black } });
            try out.append(.{ .stroke_rect = .{ .rect = rect, .radius = node.radius, .width = 1, .color = raster.Color{ .r = 20, .g = 60, .b = 160 } } });
            const color = text_c orelse raster.Color.white;
            try out.append(.{ .text = .{ .x = rect.x + node.style.padding.left, .y = rect.y + @max(0, (rect.height - node.font_size) / 2), .text = node.label, .size = node.font_size, .color = color } });
        },
        .text_entry, .text_area => {
            try out.append(.{ .fill_rect = .{ .rect = rect, .radius = node.radius, .color = fill_c orelse raster.Color.white } });
            try out.append(.{ .stroke_rect = .{ .rect = rect, .radius = node.radius, .width = 1, .color = raster.Color{ .r = 156, .g = 163, .b = 175 } } });
            const label = if (node.value.len != 0) node.value else node.label;
            try out.append(.{ .text = .{ .x = rect.x + node.style.padding.left, .y = rect.y + @max(0, (rect.height - node.font_size) / 2), .text = label, .size = node.font_size, .color = text_c orelse raster.Color.black } });
        },
        .checkbox, .toggle => {
            const side = @min(@min(rect.width, rect.height), 20);
            const marker = raster.Rect{ .x = rect.x, .y = rect.y + (rect.height - side) / 2, .width = side, .height = side };
            const fill = fill_c orelse raster.Color{ .r = 59, .g = 130, .b = 246 };
            try out.append(.{ .fill_rect = .{ .rect = marker, .radius = if (node.role == .toggle) side / 2 else 3, .color = if (node.checked) fill else raster.Color.white } });
            try out.append(.{ .stroke_rect = .{ .rect = marker, .radius = 3, .width = 1, .color = raster.Color{ .r = 120, .g = 128, .b = 140 } } });
            try out.append(.{ .text = .{ .x = rect.x + side + 8, .y = rect.y + @max(0, (rect.height - node.font_size) / 2), .text = node.label, .size = node.font_size, .color = text_c orelse raster.Color.black } });
        },
        .progress => {
            try out.append(.{ .fill_rect = .{ .rect = rect, .radius = rect.height / 2, .color = raster.Color{ .r = 226, .g = 232, .b = 240 } } });
            const pct = std.math.clamp(node.number, 0, 1);
            try out.append(.{ .fill_rect = .{ .rect = .{ .x = rect.x, .y = rect.y, .width = rect.width * pct, .height = rect.height }, .radius = rect.height / 2, .color = fill_c orelse raster.Color{ .r = 59, .g = 130, .b = 246 } } });
        },
        .divider => try out.append(.{ .fill_rect = .{ .rect = .{ .x = rect.x, .y = rect.y, .width = rect.width, .height = @max(1, rect.height) }, .color = fill_c orelse raster.Color{ .r = 220, .g = 220, .b = 220 } } }),
        .slider => {
            const track_h = @min(@as(f32, 4), rect.height);
            const track = raster.Rect{ .x = rect.x, .y = rect.y + (rect.height - track_h) / 2, .width = rect.width, .height = track_h };
            try out.append(.{ .fill_rect = .{ .rect = track, .radius = track_h / 2, .color = raster.Color{ .r = 210, .g = 216, .b = 224 } } });
            const pct = std.math.clamp(node.number, 0, 1);
            try out.append(.{ .fill_rect = .{ .rect = .{ .x = track.x, .y = track.y, .width = track.width * pct, .height = track.height }, .radius = track_h / 2, .color = fill_c orelse raster.Color{ .r = 59, .g = 130, .b = 246 } } });
            const knob = @min(rect.height, 18);
            try out.append(.{ .fill_rect = .{ .rect = .{ .x = rect.x + (rect.width - knob) * pct, .y = rect.y + (rect.height - knob) / 2, .width = knob, .height = knob }, .radius = knob / 2, .color = raster.Color.white } });
            try out.append(.{ .stroke_rect = .{ .rect = .{ .x = rect.x + (rect.width - knob) * pct, .y = rect.y + (rect.height - knob) / 2, .width = knob, .height = knob }, .radius = knob / 2, .width = 1, .color = raster.Color{ .r = 120, .g = 128, .b = 140 } } });
        },
        .skeleton => try out.append(.{ .fill_rect = .{ .rect = rect, .radius = node.radius, .color = fill_c orelse raster.Color{ .r = 200, .g = 205, .b = 212 } } }),
    }
    for (node.children.items) |child| try emitTree(scene, boxes, child, out);
}

fn appendText(out: *std.array_list.Managed(DrawCommand), rect: raster.Rect, text: []const u8, node: Node, text_c: ?raster.Color) !void {
    if (text.len == 0) return;
    try out.append(.{ .text = .{
        .x = rect.x + node.style.padding.left,
        .y = rect.y + node.style.padding.top,
        .text = text,
        .size = node.font_size,
        .color = text_c orelse raster.Color.black,
    } });
}

fn buildA11y(a: std.mem.Allocator, scene: *const Scene, boxes: []const layout.Box) ![]A11yNode {
    const out = try a.alloc(A11yNode, scene.nodes.items.len);
    errdefer a.free(out);
    var built: usize = 0;
    errdefer for (out[0..built]) |*node| a.free(node.children);
    for (scene.nodes.items, 0..) |node, i| {
        const box = boxes[i];
        const children = try a.dupe(u32, node.children.items);
        out[i] = .{
            .role = node.role,
            .name = node.label,
            .value = node.value,
            .bounds = .{ .x = box.x, .y = box.y, .width = box.width, .height = box.height },
            .focusable = node.role.focusable(),
            .focused = node.focused,
            .checked = switch (node.role) {
                .checkbox, .toggle => node.checked,
                else => null,
            },
            .children = children,
        };
        built += 1;
    }
    return out;
}

/// Contract adapter: call from a view with `ui` bound to `Adapter(Scene)`.
pub fn Adapter(comptime Ctx: type) type {
    return struct {
        pub const UiOptions = @import("shadcn").UiOptions;
        pub const mergeOptions = @import("shadcn").mergeOptions;
        pub const caps = .{
            .layout_stack = true,
            .layout_row = true,
            .content_text = true,
            .content_divider = true,
            .input_button = true,
            .input_text_entry = true,
            .input_textarea = true,
            .input_checkbox = true,
            .input_slider = true,
            .input_toggle = true,
            .feedback_progress = true,
            .feedback_skeleton = true,
        };

        pub fn column(c: *Ctx, opts: UiOptions) Box {
            return .{ .scene = c, .index = begin(c, .group, .column, opts) };
        }

        pub fn row(c: *Ctx, opts: UiOptions) Box {
            return .{ .scene = c, .index = begin(c, .group, .row, opts) };
        }

        pub fn text(c: *Ctx, str: []const u8, opts: UiOptions) void {
            _ = c.leaf(.text, str, opts) catch c.addFailed();
        }

        pub fn button(c: *Ctx, title: []const u8, opts: UiOptions) bool {
            _ = c.leaf(.button, title, opts) catch c.addFailed();
            return false;
        }

        pub fn textEntry(c: *Ctx, buffer: []u8, opts: UiOptions) void {
            addInput(c, .text_entry, buffer, opts);
        }

        pub fn textArea(c: *Ctx, buffer: []u8, opts: UiOptions) void {
            addInput(c, .text_area, buffer, opts);
        }

        pub fn checkbox(c: *Ctx, title: []const u8, value: *bool, opts: UiOptions) bool {
            const idx = c.leaf(.checkbox, title, opts) catch {
                c.addFailed();
                return false;
            };
            c.nodes.items[idx].checked = value.*;
            return false;
        }

        pub fn progress(c: *Ctx, value: f32, opts: UiOptions) void {
            const idx = c.leaf(.progress, "", opts) catch {
                c.addFailed();
                return;
            };
            c.nodes.items[idx].number = std.math.clamp(value, 0, 1);
        }

        pub fn divider(c: *Ctx, opts: UiOptions) void {
            _ = c.leaf(.divider, "", opts) catch c.addFailed();
        }

        pub fn slider(c: *Ctx, value: *f32, opts: UiOptions) bool {
            const idx = c.leaf(.slider, "", opts) catch {
                c.addFailed();
                return false;
            };
            c.nodes.items[idx].number = std.math.clamp(value.*, 0, 1);
            return false;
        }

        pub fn toggle(c: *Ctx, label: []const u8, value: *bool, opts: UiOptions) bool {
            const idx = c.leaf(.toggle, label, opts) catch {
                c.addFailed();
                return false;
            };
            c.nodes.items[idx].checked = value.*;
            return false;
        }

        pub fn skeleton(c: *Ctx, opts: UiOptions) void {
            _ = c.leaf(.skeleton, "", opts) catch c.addFailed();
        }

        fn begin(c: *Ctx, role: Role, direction: layout.Direction, opts: UiOptions) u32 {
            const box = c.begin(role, direction, opts) catch {
                c.addFailed();
                return 0;
            };
            return box.index;
        }

        fn addInput(c: *Ctx, role: Role, buffer: []u8, opts: UiOptions) void {
            const n = std.mem.indexOfScalar(u8, buffer, 0) orelse buffer.len;
            const value = buffer[0..n];
            const placeholder = opts.placeholder orelse "";
            const idx = c.leaf(role, if (placeholder.len != 0) placeholder else value, opts) catch {
                c.addFailed();
                return;
            };
            c.nodes.items[idx].value = value;
        }
    };
}

/// Focus manager (M8 WP 8.1, first slice): document-order focus traversal
/// with wrapping, roving activation for radio-like groups, and container
/// traps (Tab cycles inside a dialog/container subtree).
pub const FocusManager = struct {
    /// Scene-node indices in document order that are focusable.
    order: []u32,
    /// Position in `order` of the active element (index into order).
    active: usize = 0,
    /// Dismissable-layer stack (WP 8.1): container node indices.
    layers: std.array_list.Managed(u32),
    /// Active-index saved before each layer push (restored on pop).
    saved: std.array_list.Managed(usize),

    pub fn init(a: std.mem.Allocator, scene: *const Scene) !FocusManager {
        var order = std.array_list.Managed(u32).init(a);
        for (scene.nodes.items, 0..) |node, i| {
            if (node.role.focusable()) try order.append(@intCast(i));
        }
        return .{
            .order = try order.toOwnedSlice(),
            .layers = std.array_list.Managed(u32).init(a),
            .saved = std.array_list.Managed(usize).init(a),
        };
    }

    pub fn deinit(self: *FocusManager, a: std.mem.Allocator) void {
        a.free(self.order);
        self.layers.deinit();
        self.saved.deinit();
    }

    /// Typeahead: focus the next focusable whose label starts with `prefix`
    /// (case-insensitive), searching from the current position and wrapping.
    pub fn typeahead(self: *FocusManager, scene: *const Scene, prefix: []const u8) ?u32 {
        if (self.order.len == 0 or prefix.len == 0) return null;
        var steps: usize = 1;
        while (steps <= self.order.len) : (steps += 1) {
            const idx = (self.active + steps) % self.order.len;
            const node = scene.nodes.items[self.order[idx]];
            if (node.label.len >= prefix.len and std.ascii.eqlIgnoreCase(node.label[0..prefix.len], prefix)) {
                self.active = idx;
                return self.current();
            }
        }
        return null;
    }

    /// Push a dismissable layer rooted at `container` (dialog/popover):
    /// saves focus and moves into the container's first focusable.
    pub fn pushLayer(self: *FocusManager, scene: *const Scene, container: u32) !?u32 {
        try self.saved.append(self.active);
        try self.layers.append(container);
        return self.nextIn(scene, container);
    }

    /// Pop the top layer, restoring the focus saved when it was pushed.
    pub fn popLayer(self: *FocusManager) ?u32 {
        _ = self.layers.pop() orelse return null;
        if (self.saved.pop()) |saved_active| {
            if (saved_active < self.order.len) self.active = saved_active;
        }
        return self.current();
    }

    pub fn current(self: *const FocusManager) ?u32 {
        if (self.order.len == 0) return null;
        return self.order[self.active];
    }

    pub fn next(self: *FocusManager) ?u32 {
        if (self.order.len == 0) return null;
        self.active = (self.active + 1) % self.order.len;
        return self.current();
    }

    pub fn prev(self: *FocusManager) ?u32 {
        if (self.order.len == 0) return null;
        self.active = (self.active + self.order.len - 1) % self.order.len;
        return self.current();
    }

    /// Roving activation: focus the element at `order_index` (radio groups,
    /// listboxes). Returns the scene node index.
    pub fn activate(self: *FocusManager, order_index: usize) ?u32 {
        if (order_index >= self.order.len) return null;
        self.active = order_index;
        return self.current();
    }

    /// Next focusable strictly inside `container` (a scene node), wrapping
    /// within the container — the dialog focus trap. Falls back to the
    /// container's first focusable descendant.
    pub fn nextIn(self: *FocusManager, scene: *const Scene, container: u32) ?u32 {
        if (self.order.len == 0) return null;
        const inside = struct {
            fn f(sc: *const Scene, root: u32, node: u32) bool {
                if (root == node) return true;
                for (sc.nodes.items[root].children.items) |child| {
                    if (f(sc, child, node)) return true;
                }
                return false;
            }
        }.f;
        var steps: usize = 0;
        while (steps < self.order.len) : (steps += 1) {
            _ = self.next();
            if (inside(scene, container, self.current().?)) return self.current();
        }
        return null;
    }

    /// Sync `focused` flags across the scene to match the active element.
    pub fn apply(self: *FocusManager, scene: *Scene) void {
        const cur = self.current();
        for (scene.nodes.items) |*node| {
            node.focused = false;
        }
        if (cur) |idx| {
            if (idx < scene.nodes.items.len) scene.nodes.items[idx].focused = true;
        }
    }
};
