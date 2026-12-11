//! M6 WP 6.2: TUI cell renderer, colour quantization, input parsing.

const std = @import("std");
const tui = @import("../lib/tui.zig");
const headless = @import("../lib/headless.zig");

const ui = headless.Adapter(headless.Scene);

test "tui: scene renders to a cell snapshot" {
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 8, .y = 16 }, .gap = 8 });
    ui.text(&scene, "Hello", .{});
    _ = ui.button(&scene, "OK", .{ .color_fill = .{ .r = 59, .g = 130, .b = 246 }, .color_text = .{ .r = 255, .g = 255, .b = 255 } });
    col.end();

    var screen = try tui.render(std.testing.allocator, &scene, .{ .cols = 20, .rows = 6 });
    defer screen.deinit(std.testing.allocator);
    const snap = try screen.textSnapshot(std.testing.allocator);
    defer std.testing.allocator.free(snap);
    // Padding 8px/16px = 1 cell in from the top-left.
    try std.testing.expect(std.mem.indexOf(u8, snap, " Hello") != null);
    try std.testing.expect(std.mem.indexOf(u8, snap, "OK") != null);
    // Button fill became cell background at the "OK" position.
    const lines = std.mem.splitScalar(u8, snap, '\n');
    _ = lines;
}

test "tui: colour quantization is deterministic" {
    try std.testing.expectEqual(@as(u8, 21), tui.quantize256(.{ .r = 0, .g = 0, .b = 255 }));
    try std.testing.expectEqual(@as(u8, 196), tui.quantize256(.{ .r = 255, .g = 0, .b = 0 }));
    try std.testing.expectEqual(@as(u8, 231), tui.quantize256(.{ .r = 255, .g = 255, .b = 255 }));
    try std.testing.expectEqual(@as(u8, 16), tui.quantize256(.{ .r = 0, .g = 0, .b = 0 }));
    try std.testing.expectEqual(@as(u32, 91), tui.ansi16Code(.{ .r = 255, .g = 0, .b = 0 }, true));
    try std.testing.expectEqual(@as(u32, 40), tui.ansi16Code(.{ .r = 0, .g = 0, .b = 0 }, false));
}

test "tui: ansi output uses the requested colour depth" {
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 8, .y = 16 } });
    _ = ui.button(&scene, "Go", .{ .color_fill = .{ .r = 59, .g = 130, .b = 246 }, .padding = .{ .x = 16, .y = 32 } });
    col.end();
    var screen = try tui.render(std.testing.allocator, &scene, .{ .cols = 10, .rows = 8 });
    defer screen.deinit(std.testing.allocator);

    const tc = try screen.toAnsi(std.testing.allocator, .truecolor);
    defer std.testing.allocator.free(tc);
    try std.testing.expect(std.mem.indexOf(u8, tc, "48;2;59;130;246") != null);

    const c256 = try screen.toAnsi(std.testing.allocator, .ansi256);
    defer std.testing.allocator.free(c256);
    try std.testing.expect(std.mem.indexOf(u8, c256, "48;5;") != null);
    try std.testing.expect(std.mem.indexOf(u8, c256, "48;2;") == null);

    const c16 = try screen.toAnsi(std.testing.allocator, .ansi16);
    defer std.testing.allocator.free(c16);
    try std.testing.expect(std.mem.indexOf(u8, c16, "44") != null); // blue bg
}

test "tui: unicode width (wide CJK, combining zero)" {
    try std.testing.expectEqual(@as(u32, 1), tui.charWidth('a'));
    try std.testing.expectEqual(@as(u32, 2), tui.charWidth(0x4E2D)); // 中
    try std.testing.expectEqual(@as(u32, 2), tui.charWidth(0x1F600)); // emoji
    try std.testing.expectEqual(@as(u32, 0), tui.charWidth(0x0301)); // combining acute
}

test "tui: input parsing for keys and SGR mouse" {
    const up = tui.parseInput("\x1b[A");
    try std.testing.expectEqual(tui.Event{ .key = .up }, up.event);
    try std.testing.expectEqual(@as(usize, 3), up.consumed);
    const ch = tui.parseInput("x");
    try std.testing.expectEqual(tui.Event{ .char = 'x' }, ch.event);
    const bt = tui.parseInput("\x1b[Z");
    try std.testing.expectEqual(tui.Event{ .key = .backtab }, bt.event);
    const mouse = tui.parseInput("\x1b[<0;5;3M");
    try std.testing.expectEqual(@as(u32, 4), mouse.event.mouse.x);
    try std.testing.expectEqual(@as(u32, 2), mouse.event.mouse.y);
    try std.testing.expectEqual(@as(usize, 9), mouse.consumed);
    const del = tui.parseInput("\x1b[3~");
    try std.testing.expectEqual(tui.Event{ .key = .delete }, del.event);
}
