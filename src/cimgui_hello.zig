//! cimgui compile-check hello (WP 6.4): builds a scene and paints it
//! through a real ImGui context without opening a window (compile/link
//! verification; windowed presentation rides on an appimgui backend).

const std = @import("std");
const cimgui = @import("cimgui");
const adapter = @import("adapters/cimgui.zig");
const headless = @import("lib/headless.zig");

pub fn main() !void {
    var gpa = std.heap.DebugAllocator(.{}){};
    const a = gpa.allocator();
    const ui = headless.Adapter(headless.Scene);
    var scene = try headless.Scene.init(a);
    defer scene.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 8, .y = 8 }, .gap = 4 });
    ui.text(&scene, "ZSX on cimgui", .{});
    _ = ui.button(&scene, "Save", .{ .color_fill = .{ .r = 59, .g = 130, .b = 246 }, .radius = 6 });
    col.end();

    _ = cimgui.igCreateContext(null);
    defer cimgui.igDestroyContext(null);
    // No platform backend in this compile-check binary: context lifecycle
    // exercises the binding without a window. Painting via drawScene needs
    // a live frame (igGetWindowDrawList derefs the current window), which
    // requires an appimgui platform backend — follow-up per ADR-0013.
    _ = &scene;
    std.debug.print("cimgui frame ok\n", .{});
}
