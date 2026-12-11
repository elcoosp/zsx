//! Retained-mode binding runtime (M7 WP 7.4, first slice).
//!
//! A `View` owns a headless `Scene` plus a binding table. Each binding
//! targets one scene node and one signal; when the signal notifies, only
//! that node's text is rewritten — no tree re-render, no VDOM diff. This is
//! the runtime half of RFC-0004's retained semantics; codegen lowering
//! (template clone + binding table emission) follows in later slices.

const std = @import("std");
const headless = @import("headless.zig");
const signals = @import("signals.zig");

pub const Signal = signals.Signal;

/// Backend adapter for retained views (WP 7.4): primitives delegate to the
/// headless scene builder; `bindText` registers a signal binding on the
/// view. Generated retained-strategy code calls `ui.bindText(...)` guarded
/// by `@hasDecl`, so immediate adapters compile the same views unchanged.
pub fn Adapter(comptime V: type) type {
    const H = headless.Adapter(headless.Scene);
    return struct {
        pub const UiOptions = H.UiOptions;
        pub const mergeOptions = H.mergeOptions;
        pub const caps = H.caps;

        pub fn column(c: *V, opts: UiOptions) headless.Box {
            return H.column(c.scene, opts);
        }
        pub fn row(c: *V, opts: UiOptions) headless.Box {
            return H.row(c.scene, opts);
        }
        pub fn text(c: *V, str: []const u8, opts: UiOptions) void {
            H.text(c.scene, str, opts);
        }
        pub fn button(c: *V, title: []const u8, opts: UiOptions) bool {
            return H.button(c.scene, title, opts);
        }
        pub fn textEntry(c: *V, buffer: []u8, opts: UiOptions) void {
            H.textEntry(c.scene, buffer, opts);
        }
        pub fn textArea(c: *V, buffer: []u8, opts: UiOptions) void {
            H.textArea(c.scene, buffer, opts);
        }
        pub fn checkbox(c: *V, title: []const u8, value: *bool, opts: UiOptions) bool {
            return H.checkbox(c.scene, title, value, opts);
        }
        pub fn progress(c: *V, value: f32, opts: UiOptions) void {
            H.progress(c.scene, value, opts);
        }
        pub fn divider(c: *V, opts: UiOptions) void {
            H.divider(c.scene, opts);
        }
        pub fn slider(c: *V, value: *f32, opts: UiOptions) bool {
            return H.slider(c.scene, value, opts);
        }
        pub fn toggle(c: *V, label: []const u8, value: *bool, opts: UiOptions) bool {
            return H.toggle(c.scene, label, value, opts);
        }
        pub fn skeleton(c: *V, opts: UiOptions) void {
            H.skeleton(c.scene, opts);
        }
        pub fn bindText(c: *V, node: u32, signal: *Signal([]const u8)) void {
            c.bindText(node, signal) catch {};
        }
        pub fn bindTextById(c: *V, id: usize, signal: *Signal([]const u8)) void {
            c.bindTextById(id, signal) catch {};
        }
    };
}

const Box = struct {
    view: *View,
    node: u32,
    signal: *Signal([]const u8),
    updates: usize = 0,
};

pub const Binding = struct {
    node: u32,
    updates: usize = 0,

    fn onNotify(ctx_ptr: *anyopaque) void {
        const self: *Box = @ptrCast(@alignCast(ctx_ptr));
        self.updates += 1;
        self.view.scene.nodes.items[self.node].label = self.signal.get();
    }
};

pub const View = struct {
    a: std.mem.Allocator,
    scene: *headless.Scene,
    boxes: std.array_list.Managed(*Box),

    pub fn init(a: std.mem.Allocator, scene: *headless.Scene) View {
        return .{ .a = a, .scene = scene, .boxes = std.array_list.Managed(*Box).init(a) };
    }

    pub fn deinit(self: *View) void {
        for (self.boxes.items) |box| self.a.destroy(box);
        self.boxes.deinit();
    }

    pub fn bindings(self: *View) []const Binding {
        // Bindings are exposed read-only via boxes; materialize a view of
        // counts through `bindingAt` instead in tests.
        _ = self;
        return &.{};
    }

    pub fn bindingAt(self: *View, i: usize) Binding {
        const box = self.boxes.items[i];
        return .{ .node = box.node, .updates = box.updates };
    }

    pub fn bindingCount(self: *View) usize {
        return self.boxes.items.len;
    }

    /// Bind by stable node id (`id_extra`) instead of scene index — the
    /// form retained codegen emits, which stays correct across components
    /// and slot factories (WP 7.4 depth).
    pub fn bindTextById(self: *View, id: usize, signal: *Signal([]const u8)) !void {
        for (self.scene.nodes.items, 0..) |node, i| {
            if (node.id_extra) |nid| {
                if (nid == id) {
                    try self.bindText(@intCast(i), signal);
                    return;
                }
            }
        }
    }

    /// Hydration check (WP 7.6): the scene's ordered `id_extra` set must
    /// match the `data-id` anchors in SSR HTML exactly.
    pub fn hydrateCheck(self: *View, a: std.mem.Allocator, html: []const u8) !bool {
        const html_ids = try @import("../adapters/html.zig").extractIds(a, html);
        defer a.free(html_ids);
        var scene_ids = std.array_list.Managed(usize).init(a);
        defer scene_ids.deinit();
        for (self.scene.nodes.items) |node| {
            if (node.id_extra) |id| try scene_ids.append(id);
        }
        if (scene_ids.items.len != html_ids.len) return false;
        for (scene_ids.items, html_ids) |x, y| {
            if (x != y) return false;
        }
        return true;
    }

    /// Bind a text node to a `Signal([]const u8)`: initial value applied
    /// immediately, updates on every notification.
    pub fn bindText(self: *View, node: u32, signal: *Signal([]const u8)) !void {
        const box = try self.a.create(Box);
        errdefer self.a.destroy(box);
        box.* = .{ .view = self, .node = node, .signal = signal };
        try self.boxes.append(box);
        self.scene.nodes.items[node].label = signal.get();
        try signal.base.subscribe(.{ .notify = BoxNotify.thunk, .ctx = box });
    }
};

const BoxNotify = struct {
    fn thunk(ctx_ptr: *anyopaque) void {
        const self: *Box = @ptrCast(@alignCast(ctx_ptr));
        self.updates += 1;
        self.view.scene.nodes.items[self.node].label = self.signal.get();
    }
};

comptime {
    _ = BoxNotify.thunk;
}
