//! M6 WP 6.3: raylib draw mapping against a recording fake of the wrapper.

const std = @import("std");
const rayadapter = @import("../adapters/raylib.zig");
const headless = @import("../lib/headless.zig");

const FakeRaylib = struct {
    pub const Color = struct { r: u8 = 0, g: u8 = 0, b: u8 = 0, a: u8 = 255 };
    pub const Rectangle = struct { x: f32 = 0, y: f32 = 0, width: f32 = 0, height: f32 = 0 };

    var rects: usize = 0;
    var rounded: usize = 0;
    var texts: usize = 0;

    pub fn reset() void {
        rects = 0;
        rounded = 0;
        texts = 0;
    }

    pub fn drawRectangle(x: i32, y: i32, w: i32, h: i32, c: Color) void {
        _ = .{ x, y, w, h, c };
        rects += 1;
    }
    pub fn drawRectangleRounded(rec: Rectangle, roundness: f32, segments: i32, c: Color) void {
        _ = .{ rec, roundness, segments, c };
        rounded += 1;
    }
    pub fn drawRectangleLines(x: i32, y: i32, w: i32, h: i32, c: Color) void {
        _ = .{ x, y, w, h, c };
    }
    pub fn drawText(text: [:0]const u8, x: i32, y: i32, size: i32, c: Color) void {
        _ = .{ text, x, y, size, c };
        texts += 1;
    }
};

test "raylib: drawScene maps fills and text to wrapper calls" {
    const ui = headless.Adapter(headless.Scene);
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 8, .y = 8 }, .gap = 4 });
    ui.text(&scene, "Hello", .{});
    _ = ui.button(&scene, "Go", .{ .color_fill = .{ .r = 59, .g = 130, .b = 246 }, .radius = 6 });
    _ = ui.button(&scene, "Plain", .{ .color_fill = .{ .r = 34, .g = 197, .b = 94 } });
    col.end();

    FakeRaylib.reset();
    try rayadapter.drawScene(FakeRaylib, std.testing.allocator, &scene, 160, 120);
    try std.testing.expect(FakeRaylib.rects > 0);
    try std.testing.expect(FakeRaylib.rounded > 0);
    try std.testing.expect(FakeRaylib.texts > 0);
}

test "raylib: adapter satisfies the backend contract" {
    const backend = @import("../rt/backend.zig");
    backend.verifyBackend(rayadapter.Adapter(rayadapter.Scene));
}
