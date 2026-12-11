//! TUI showcase (WP 6.2): renders a small scene to an ANSI frame on stdout.
//! Run with `zig build example-tui`. No tty loop in this slice — it prints
//! one deterministic frame (truecolor) plus the semantic text snapshot.

const std = @import("std");
const tui = @import("lib/tui.zig");
const headless = @import("lib/headless.zig");

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const ui = headless.Adapter(headless.Scene);
    var scene = try headless.Scene.init(a);
    defer scene.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 16, .y = 16 }, .gap = 8, .color_fill = .{ .r = 15, .g = 23, .b = 42 } });
    ui.text(&scene, "ZSX TUI", .{ .color_text = .{ .r = 255, .g = 255, .b = 255 } });
    _ = ui.button(&scene, "Save", .{ .color_fill = .{ .r = 59, .g = 130, .b = 246 }, .color_text = .{ .r = 255, .g = 255, .b = 255 } });
    col.end();

    var screen = try tui.render(a, &scene, .{ .cols = 32, .rows = 8 });
    defer screen.deinit(a);
    const ansi = try screen.toAnsi(a, .truecolor);
    try std.Io.File.stdout().writeStreamingAll(init.io, ansi);
    try std.Io.File.stdout().writeStreamingAll(init.io, "\n--- semantic text ---\n");
    try std.Io.File.stdout().writeStreamingAll(init.io, try screen.textSnapshot(a));
}
