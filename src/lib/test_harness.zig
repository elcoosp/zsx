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
    AllocationsOccurred,
};

/// Counting allocator (WP 6.7): wrap a parent allocator, pass
/// `counting.allocator()` to `Harness.init`, then use
/// `Harness.expectNoAllocs` to prove a frame path allocates nothing.
pub const CountingAllocator = struct {
    parent: std.mem.Allocator,
    allocs: usize = 0,
    bytes: usize = 0,

    pub fn allocator(self: *CountingAllocator) std.mem.Allocator {
        return .{ .ptr = self, .vtable = &.{
            .alloc = allocFn,
            .resize = resizeFn,
            .remap = remapFn,
            .free = freeFn,
        } };
    }

    fn allocFn(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, ret_addr: usize) ?[*]u8 {
        const self: *CountingAllocator = @ptrCast(@alignCast(ctx));
        self.allocs += 1;
        self.bytes += len;
        return self.parent.rawAlloc(len, alignment, ret_addr);
    }

    fn resizeFn(ctx: *anyopaque, mem: []u8, alignment: std.mem.Alignment, new_len: usize, ret_addr: usize) bool {
        const self: *CountingAllocator = @ptrCast(@alignCast(ctx));
        return self.parent.rawResize(mem, alignment, new_len, ret_addr);
    }

    fn remapFn(ctx: *anyopaque, mem: []u8, alignment: std.mem.Alignment, new_len: usize, ret_addr: usize) ?[*]u8 {
        const self: *CountingAllocator = @ptrCast(@alignCast(ctx));
        self.allocs += 1;
        return self.parent.rawRemap(mem, alignment, new_len, ret_addr);
    }

    fn freeFn(ctx: *anyopaque, mem: []u8, alignment: std.mem.Alignment, ret_addr: usize) void {
        const self: *CountingAllocator = @ptrCast(@alignCast(ctx));
        self.parent.rawFree(mem, alignment, ret_addr);
    }
};

pub const Query = struct {
    name: ?[]const u8 = null,
};

/// One recorded user action (WP 9.5): a role/name query plus the operation,
/// replayable against a fresh harness with the same scene.
pub const RecordedAction = union(enum) {
    click: RoleQuery,
    type_text: struct { query: RoleQuery, text: []const u8 },
    press: struct { query: RoleQuery, key: []const u8 },

    pub const RoleQuery = struct {
        role: headless.Role,
        name: ?[]const u8 = null,
    };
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
    recording: bool = false,
    recorded: std.array_list.Managed(RecordedAction),
    owned_values: std.array_list.Managed([]u8),

    pub fn init(a: std.mem.Allocator, width: u32, height: u32) !Harness {
        return .{
            .a = a,
            .scene = try Scene.init(a),
            .width = width,
            .height = height,
            .owned_values = std.array_list.Managed([]u8).init(a),
            .recorded = std.array_list.Managed(RecordedAction).init(a),
        };
    }

    pub fn deinit(self: *Harness) void {
        self.invalidate();
        self.scene.deinit();
        for (self.owned_values.items) |value| self.a.free(value);
        self.owned_values.deinit();
        for (self.recorded.items) |action| {
            const freeQuery = struct {
                fn f(a: std.mem.Allocator, q: RecordedAction.RoleQuery) void {
                    if (q.name) |n| a.free(n);
                }
            }.f;
            switch (action) {
                .click => |q| freeQuery(self.a, q),
                .type_text => |t| {
                    freeQuery(self.a, t.query);
                    self.a.free(t.text);
                },
                .press => |pr| {
                    freeQuery(self.a, pr.query);
                    self.a.free(pr.key);
                },
            }
        }
        self.recorded.deinit();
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

    pub const Profile = struct {
        render_ns: u64 = 0,
        allocs_since_last: usize = 0,
        nodes: usize = 0,
    };

    /// Time one (re)render of the current scene (WP 9.4 first slice:
    /// per-frame CPU + node counts; overhead is one timer read per call).
    pub fn profile(self: *Harness) !Profile {
        self.invalidate();
        const start = std.time.nanoTimestamp();
        const r = try self.renderer();
        const elapsed: u64 = @intCast(std.time.nanoTimestamp() - start);
        return .{ .render_ns = elapsed, .allocs_since_last = 0, .nodes = r.a11y.len };
    }

    /// One-line profiler overlay text (WP 9.4): render time + node count.
    pub fn profileOverlay(self: *Harness) ![]u8 {
        const p = try self.profile();
        return std.fmt.allocPrint(self.a, "render {d}ns · {d} nodes · {d} allocs (last frame)", .{ p.render_ns, p.nodes, p.allocs_since_last });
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

    pub fn startRecording(self: *Harness) void {
        self.recording = true;
    }

    /// Free a recorded action list obtained from `stopRecording`.
    pub fn freeRecorded(a: std.mem.Allocator, actions: []RecordedAction) void {
        for (actions) |action| switch (action) {
            .click => |q| {
                if (q.name) |n| a.free(n);
            },
            .type_text => |t| {
                if (t.query.name) |n| a.free(n);
                a.free(t.text);
            },
            .press => |pr| {
                if (pr.query.name) |n| a.free(n);
                a.free(pr.key);
            },
        };
        a.free(actions);
    }

    pub fn stopRecording(self: *Harness) ![]RecordedAction {
        self.recording = false;
        return self.recorded.toOwnedSlice();
    }

    fn recordQuery(self: *Harness, element: Element) !RecordedAction.RoleQuery {
        const render = try self.renderer();
        if (element.index >= render.a11y.len) return Error.NotFound;
        const node = render.a11y[element.index];
        return .{
            .role = node.role,
            .name = if (node.name.len != 0) try self.a.dupe(u8, node.name) else null,
        };
    }

    /// Replay recorded actions against this harness by role/name query.
    pub fn replay(self: *Harness, actions: []const RecordedAction) !void {
        for (actions) |action| switch (action) {
            .click => |q| {
                const el = try self.getByRole(q.role, .{ .name = q.name });
                try self.click(el);
            },
            .type_text => |t| {
                const el = try self.getByRole(t.query.role, .{ .name = t.query.name });
                try self.typeText(el, t.text);
            },
            .press => |pr| {
                const el = try self.getByRole(pr.query.role, .{ .name = pr.query.name });
                try self.press(el, pr.key);
            },
        };
    }

    pub fn click(self: *Harness, element: Element) !void {
        if (self.recording) try self.recorded.append(.{ .click = try self.recordQuery(element) });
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
        if (self.recording) try self.recorded.append(.{ .type_text = .{ .query = try self.recordQuery(element), .text = try self.a.dupe(u8, text) } });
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
        if (self.recording) try self.recorded.append(.{ .press = .{ .query = try self.recordQuery(element), .key = try self.a.dupe(u8, key) } });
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

    /// Run `frame` and fail if it allocated through the harness allocator
    /// (WP 6.7). The harness must have been created with a
    /// `CountingAllocator` from the same parent for counts to be meaningful;
    /// pass that counting allocator here.
    pub fn expectNoAllocs(self: *Harness, counting: *CountingAllocator, frame: *const fn (*Harness) anyerror!void) !void {
        const before = counting.allocs;
        try frame(self);
        if (counting.allocs != before) return Error.AllocationsOccurred;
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
