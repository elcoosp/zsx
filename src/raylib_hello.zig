//! raylib showcase (WP 6.3): builds a small scene through the raylib
//! adapter and paints it with raylib's immediate draw calls each frame.
//! Build: `zig build build-app-raylib -Dreal=true`.

const std = @import("std");
const raylib = @import("raylib");
const rayadapter = @import("adapters/raylib.zig");
const headless = @import("lib/headless.zig");

pub fn main() !void {
    var gpa_impl = std.heap.DebugAllocator(.{}){};
    const a = gpa_impl.allocator();
    const ui = headless.Adapter(headless.Scene);
    var scene = try headless.Scene.init(a);
    defer scene.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 16, .y = 16 }, .gap = 8 });
    ui.text(&scene, "ZSX on raylib", .{});
    _ = ui.button(&scene, "Save", .{ .color_fill = .{ .r = 59, .g = 130, .b = 246 }, .color_text = .{ .r = 255, .g = 255, .b = 255 }, .radius = 6 });
    col.end();

    raylib.initWindow(640, 420, "ZSX raylib");
    defer raylib.closeWindow();
    raylib.setTargetFPS(60);
    while (!raylib.windowShouldClose()) {
        raylib.beginDrawing();
        defer raylib.endDrawing();
        raylib.clearBackground(.{ .r = 241, .g = 245, .b = 249, .a = 255 });
        try rayadapter.drawScene(raylib, a, &scene, 640, 420);
    }
}
