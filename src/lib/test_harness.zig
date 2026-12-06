//! Testing-Library-style harness for the headless backend (M4 WP 4.7).
//!
//! A `Harness` owns a `headless.Scene`, lazily renders it, and offers role/name
//! queries plus user-like actions (`click`, `typeText`, `press`) and a11y/pixel
//! snapshots. It is a library, so tests run with `zig build test` and need no
//! window, GPU or real clock:
//!
//!     var h = try zsx.testing.Harness.init(alloc, 320, 200);
//!     defer h.deinit();
//!     const ui = zsx.headless.Adapter(zsx.headless.Scene);
//!     const box = ui.column(h.scene(), .{});
//!     ui.text(h.scene(), "Hello", .{});
//!     box.end();
//!     const hello = try h.getByText("Hello");
//!     try h.expectText(hello, "Hello");
//!     try h.expectA11y(
//!         \\group "" value="" checked=- focused=false children=1
//!         \\  text "Hello" value="" checked=- focused=false children=0
//!     );
//!
//! Failures use ordinary Zig errors (`NotFound`, `MultipleFound`,
//! `TextMismatch`, `PixelMismatch`, ...), so the test runner prints the failing
//! line. The harness never mutates globals.

const std = @import("std");
const headless = @import("headless.zig");
const layout = @import("layout.zig");
const raster = @import("raster.zig");

pub const Scene = headless.Scene;
pub const Element = struct { index: u32 };

pub const Error = error{
    NotFound,
    MultipleFound,
    NotEditable,
    TextMismatch,
    A11yMismatch,
    PixelMismatch,
    SizeMismatch,
};

pub const Query = struct {
    name: ?[]const u8 = null,
};

pub const SnapshotKind = enum { a11y, pixels };

pub const Clock = struct {
    now_ms: i64 = 0,

    pub fn advance(self: *Clock, ms: u64) void {
        self.now_ms += @intCast(ms);
    }
};

pub const Harness = struct {
    a: std.mem.Allocator,
    scene: Scene,
    width: u32,
    height: u32,
    clock: Clock = .{},
    cache: ?headless.Render = null,
    owned_values: std.array_list.Managed([]u8),

    pub fn init(a: std.mem.Allocator, width: u32, height: u32) !Harness {
        return .{
            .a = a,
            .scene = try Scene.init(a),
            .width = width,
            .height = height,
            .owned_values = std.array_list.Managed([]u8).init(a),
        };
    }

    pub fn deinit(self: *Harness) void {
        self.invalidate();
        self.scene.deinit();
        for (self.owned_values.items) |value| self.a.free(value);
        self.owned_values.deinit();
        self.* = undefined;
    }

    pub fn scenePtr(self: *Harness) *Scene {
        return &self.scene;
    }

    pub fn advance(self: *Harness, ms: u64) void {
        self.clock.advance(ms);
    }

    pub fn invalidate(self: *Harness) void {
        if (self.cache) |*render| render.deinit();
        self.cache = null;
    }

    pub fn renderer(self: *Harness) !*headless.Render {
        if (self.cache == null) {
            self.cache = try headless.render(self.a, &self.scene, .{
                .width = self.width,
                .height = self.height,
            });
        }
        return &self.cache.?;
    }

    pub fn getByRole(self: *Harness, role: headless.Role, query: Query) !Element {
        var found: ?Element = null;
        const a11y = (try self.renderer()).a11y;
        for (a11y, 0..) |node, i| {
            if (node.role != role) continue;
            if (!nameMatches(node, query.name)) continue;
            if (found != null) return Error.MultipleFound;
            found = .{ .index = @intCast(i) };
        }
        return found orelse Error.NotFound;
    }

    pub fn queryByRole(self: *Harness, role: headless.Role, query: Query) !?Element {
        return self.getByRole(role, query) catch |err| switch (err) {
            Error.NotFound => null,
            else => err,
        };
    }

    pub fn getAllByRole(self: *Harness, role: headless.Role, query: Query) ![]Element {
        var out = std.array_list.Managed(Element).init(self.a);
        errdefer out.deinit();
        const a11y = (try self.renderer()).a11y;
        for (a11y, 0..) |node, i| {
            if (node.role != role) continue;
            if (!nameMatches(node, query.name)) continue;
            try out.append(.{ .index = @intCast(i) });
        }
        return out.toOwnedSlice();
    }

    pub fn getByText(self: *Harness, text: []const u8) !Element {
        var found: ?Element = null;
        const a11y = (try self.renderer()).a11y;
        for (a11y, 0..) |node, i| {
            if (!std.mem.eql(u8, node.name, text) and !std.mem.eql(u8, node.value, text)) continue;
            if (found != null) return Error.MultipleFound;
            found = .{ .index = @intCast(i) };
        }
        return found orelse Error.NotFound;
    }

    pub fn expectText(self: *Harness, element: Element, expected: []const u8) !void {
        const a11y = (try self.renderer()).a11y;
        if (element.index >= a11y.len) return Error.NotFound;
        const node = a11y[element.index];
        if (!std.mem.eql(u8, node.name, expected) and !std.mem.eql(u8, node.value, expected)) return Error.TextMismatch;
    }

    pub fn click(self: *Harness, element: Element) !void {
        if (element.index >= self.scene.nodes.items.len) return Error.NotFound;
        self.focusOnly(element.index);
        const node = &self.scene.nodes.items[element.index];
        switch (node.role) {
            .button => {},
            .checkbox, .toggle => node.checked = !node.checked,
            else => {},
        }
        self.invalidate();
    }

    pub fn typeText(self: *Harness, element: Element, text: []const u8) !void {
        if (element.index >= self.scene.nodes.items.len) return Error.NotFound;
        const node = &self.scene.nodes.items[element.index];
        if (node.role != .text_entry and node.role != .text_area) return Error.NotEditable;
        self.focusOnly(element.index);
        const value = try self.a.dupe(u8, text);
        try self.owned_values.append(value);
        node.value = value;
        node.label = value;
        self.invalidate();
    }

    pub fn press(self: *Harness, element: Element, key: []const u8) !void {
        if (element.index >= self.scene.nodes.items.len) return Error.NotFound;
        if (std.mem.eql(u8, key, "Tab")) {
            self.focusNext(element.index);
            self.invalidate();
            return;
        }
        self.focusOnly(element.index);
        const node = &self.scene.nodes.items[element.index];
        if (std.mem.eql(u8, key, "Enter") or std.mem.eql(u8, key, " ") or std.mem.eql(u8, key, "Space")) {
            switch (node.role) {
                .button => {},
                .checkbox, .toggle => node.checked = !node.checked,
                else => {},
            }
        } else if (std.mem.eql(u8, key, "ArrowLeft") or std.mem.eql(u8, key, "ArrowDown")) {
            if (node.role == .slider) node.number = @max(0, node.number - 0.1);
        } else if (std.mem.eql(u8, key, "ArrowRight") or std.mem.eql(u8, key, "ArrowUp")) {
            if (node.role == .slider) node.number = @min(1, node.number + 0.1);
        } else if (std.mem.eql(u8, key, "Backspace")) {
            if ((node.role == .text_entry or node.role == .text_area) and node.value.len > 0) {
                node.value = node.value[0 .. node.value.len - 1];
                node.label = node.value;
            }
        } else if (std.mem.eql(u8, key, "Escape")) {
            node.focused = false;
        }
        self.invalidate();
    }

    pub fn snapshot(self: *Harness, kind: SnapshotKind) ![]u8 {
        return switch (kind) {
            .a11y => self.snapshotA11y(),
            .pixels => self.snapshotPixels(),
        };
    }

    pub fn snapshotA11y(self: *Harness) ![]u8 {
        var out = std.array_list.Managed(u8).init(self.a);
        errdefer out.deinit();
        const a11y = (try self.renderer()).a11y;
        try appendA11y(&out, a11y, 0, 0);
        return out.toOwnedSlice();
    }

    pub fn expectA11y(self: *Harness, expected: []const u8) !void {
        const actual = try self.snapshotA11y();
        defer self.a.free(actual);
        if (!std.mem.eql(u8, actual, expected)) return Error.A11yMismatch;
    }

    /// Raw RGBA8 snapshot, row-major; caller owns the bytes.
    pub fn snapshotPixels(self: *Harness) ![]u8 {
        return self.a.dupe(u8, (try self.renderer()).canvas.pixels);
    }

    pub fn expectPixels(self: *Harness, reference: *const raster.Canvas, tolerance: u8) !void {
        const canvas = &(try self.renderer()).canvas;
        if (canvas.width != reference.width or canvas.height != reference.height) return Error.SizeMismatch;
        for (canvas.pixels, reference.pixels) |actual, expected| {
            const diff = if (actual > expected) actual - expected else expected - actual;
            if (diff > tolerance) return Error.PixelMismatch;
        }
    }

    /// Deterministic PNG; caller frees the bytes.
    pub fn png(self: *Harness) ![]u8 {
        var render = try headless.render(self.a, &self.scene, .{
            .width = self.width,
            .height = self.height,
            .png = true,
        });
        defer render.deinit();
        return self.a.dupe(u8, render.png.?);
    }

    pub fn box(self: *Harness, element: Element) !layout.Box {
        const render = try self.renderer();
        if (element.index >= render.a11y.len) return Error.NotFound;
        const b = render.a11y[element.index].bounds;
        return .{ .x = b.x, .y = b.y, .width = b.width, .height = b.height };
    }

    fn focusOnly(self: *Harness, index: u32) void {
        for (self.scene.nodes.items) |*node| node.focused = false;
        if (index < self.scene.nodes.items.len) self.scene.nodes.items[index].focused = true;
    }

    fn focusNext(self: *Harness, index: u32) void {
        const nodes = self.scene.nodes.items;
        if (nodes.len == 0) return;
        for (nodes) |*node| node.focused = false;
        var offset: usize = 1;
        while (offset < nodes.len) : (offset += 1) {
            const at = (@as(usize, index) + offset) % nodes.len;
            if (nodes[at].role.focusable()) {
                nodes[at].focused = true;
                return;
            }
        }
    }
};

fn nameMatches(node: headless.A11yNode, name: ?[]const u8) bool {
    if (name) |expected| return std.mem.eql(u8, node.name, expected);
    return true;
}

fn appendA11y(out: *std.array_list.Managed(u8), nodes: []const headless.A11yNode, index: usize, depth: usize) !void {
    if (index >= nodes.len) return;
    const node = nodes[index];
    var i: usize = 0;
    while (i < depth) : (i += 1) try out.appendSlice("  ");
    const checked = if (node.checked) |value| (if (value) "true" else "false") else "-";
    try out.print("{s} \"{s}\" value=\"{s}\" checked={s} focused={s} children={d}\n", .{
        @tagName(node.role),
        node.name,
        node.value,
        checked,
        if (node.focused) "true" else "false",
        node.children.len,
    });
    for (node.children) |child| try appendA11y(out, nodes, child, depth + 1);
}
