//! Real DVUI windowed todo (WP 6.1): same view + store as the stub demo,
//! rendered through the dvui adapter in a real window.
//! Build/run: `zig build run-dvui -Ddvui=true` (fetches the dvui dependency).

const std = @import("std");
const dvui = @import("dvui");
const store_mod = @import("store.zig");
const todo = @import("todo");
const adapter = @import("dvui_adapter");

const Ctx = struct {
    store: store_mod.Store = .{},
    new_text: [128]u8 = @splat(0),
    last_error: [64]u8 = @splat(0),
    last_error_len: u8 = 0,
    io: ?std.Io = null,

    fn setError(self: *@This(), msg: []const u8) void {
        self.last_error_len = @intCast(@min(msg.len, 64));
        @memcpy(self.last_error[0..self.last_error_len], msg[0..self.last_error_len]);
    }

    pub fn add(self: *@This()) void {
        self.last_error_len = 0;
        const n = std.mem.indexOfScalar(u8, &self.new_text, 0) orelse self.new_text.len;
        self.store.add(self.new_text[0..n]) catch |e| {
            const msg: []const u8 = switch (e) {
                error.EmptyText => "empty text",
                error.TooLong => "text too long (max 128)",
                error.Full => "list full (max 64)",
            };
            self.setError(msg);
            return;
        };
        @memset(&self.new_text, 0);
    }

    pub fn clearDone(self: *@This()) void {
        _ = self.store.clearDone();
    }

    pub fn save(self: *@This()) void {
        const io = self.io orelse {
            self.setError("no io");
            return;
        };
        self.store.saveJson("todos.json", io) catch |e| {
            const msg = std.fmt.bufPrint(&self.last_error, "save: {s}", .{@errorName(e)}) catch "save failed";
            self.last_error_len = @intCast(@min(msg.len, 64));
        };
    }

    pub fn errorText(self: *@This()) []const u8 {
        return self.last_error[0..self.last_error_len];
    }

    pub fn itemText(self: *@This(), item: store_mod.Item) []const u8 {
        _ = self;
        return item.slice();
    }

    pub fn itemColor(self: *@This(), item: store_mod.Item) []const u8 {
        _ = self;
        return if (item.done) "green" else "blue";
    }
};

var g_ctx: Ctx = .{};
var g_threaded: ?std.Io.Threaded = null;
var g_loaded = false;
const A = adapter.Adapter(dvui);

pub const dvui_app: dvui.App = .{
    .config = .{ .options = .{
        .size = .{ .w = 520, .h = 640 },
        .min_size = .{ .w = 320, .h = 400 },
        .org = "com.example.zsx",
        .app = "zsx-todo",
        .title = "ZSX Todo (dvui)",
        .window_init_options = .{ .color_scheme = .light },
    } },
    .frameFn = frame,
};

pub const main = dvui.App.main;
pub const panic = dvui.App.panic;
pub const std_options: std.Options = .{ .logFn = dvui.App.logFn };

fn frame() !dvui.App.Result {
    if (g_threaded == null) {
        g_threaded = std.Io.Threaded.init(std.heap.c_allocator, .{});
        g_ctx.io = g_threaded.?.io();
        g_ctx.store.loadJson(std.heap.page_allocator, "todos.json", g_ctx.io.?) catch {};
        g_loaded = true;
    }
    _ = g_loaded;
    const win = dvui.currentWindow();
    var bg = dvui.box(@src(), .{}, .{ .expand = .both, .background = true, .style = .window });
    defer bg.deinit();
    var scroll = dvui.scrollArea(@src(), .{}, .{ .expand = .both, .background = true });
    defer scroll.deinit();
    todo.view(A, win, &g_ctx);
    return .ok;
}
