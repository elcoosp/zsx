//! M4 WP 4.7 first slice: Testing-Library-style headless harness.

const std = @import("std");
const testing = @import("../lib/test_harness.zig");
const headless = @import("../lib/headless.zig");
const raster = @import("../lib/raster.zig");

const ui = headless.Adapter(headless.Scene);

test "testing: query by role and name" {
    var h = try testing.Harness.init(std.testing.allocator, 320, 200);
    defer h.deinit();
    const col = ui.column(h.scenePtr(), .{ .gap = 4 });
    ui.text(h.scenePtr(), "Hello", .{});
    _ = ui.button(h.scenePtr(), "Save", .{});
    _ = ui.button(h.scenePtr(), "Cancel", .{});
    col.end();

    const save = try h.getByRole(.button, .{ .name = "Save" });
    try h.expectText(save, "Save");
    try std.testing.expectError(testing.Error.NotFound, h.getByRole(.button, .{ .name = "Nope" }));
    try std.testing.expect((try h.queryByRole(.button, .{ .name = "Nope" })) == null);

    const buttons = try h.getAllByRole(.button, .{});
    defer h.a.free(buttons);
    try std.testing.expectEqual(@as(usize, 2), buttons.len);
}

test "testing: click, toggle, type and press" {
    var h = try testing.Harness.init(std.testing.allocator, 360, 240);
    defer h.deinit();
    const col = ui.column(h.scenePtr(), .{ .gap = 4 });
    _ = ui.button(h.scenePtr(), "Save", .{});
    var checked = false;
    _ = ui.checkbox(h.scenePtr(), "Remember", &checked, .{});
    var name_buf: [32]u8 = undefined;
    @memset(&name_buf, 0);
    ui.textEntry(h.scenePtr(), &name_buf, .{ .placeholder = "Name" });
    var slider: f32 = 0;
    _ = ui.slider(h.scenePtr(), &slider, .{});
    col.end();

    const save = try h.getByRole(.button, .{ .name = "Save" });
    try h.click(save);
    var a11y = (try h.renderer()).a11y;
    try std.testing.expect(a11y[save.index].focused);

    const remember = try h.getByRole(.checkbox, .{ .name = "Remember" });
    try std.testing.expectEqual(@as(?bool, false), a11y[remember.index].checked);
    try h.click(remember);
    a11y = (try h.renderer()).a11y;
    try std.testing.expectEqual(@as(?bool, true), a11y[remember.index].checked);

    const entry = try h.getByRole(.text_entry, .{ .name = "Name" });
    try h.typeText(entry, "Ada");
    try h.expectText(entry, "Ada");
    try std.testing.expectError(testing.Error.NotFound, h.getByText("Grace"));
    const typed = try h.getByText("Ada");
    try std.testing.expectEqual(entry.index, typed.index);

    try h.press(entry, "Backspace");
    try h.expectText(entry, "Ad");
    try h.press(entry, "Tab");
    a11y = (try h.renderer()).a11y;
    try std.testing.expect(!a11y[entry.index].focused);

    const slider_el = try h.getByRole(.slider, .{});
    try h.press(slider_el, "ArrowRight");
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), h.scenePtr().nodes.items[slider_el.index].number, 0.0001);
}

test "testing: a11y snapshot is stable" {
    var h = try testing.Harness.init(std.testing.allocator, 320, 200);
    defer h.deinit();
    const col = ui.column(h.scenePtr(), .{});
    ui.text(h.scenePtr(), "Hello", .{});
    col.end();

    const snap = try h.snapshotA11y();
    defer h.a.free(snap);
    try std.testing.expect(std.mem.indexOf(u8, snap, "root \"root\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, snap, "text \"Hello\"") != null);

    const again = try h.snapshot(.a11y);
    defer h.a.free(again);
    try std.testing.expectEqualStrings(snap, again);
}

test "testing: expected a11y and pixel snapshots" {
    var h = try testing.Harness.init(std.testing.allocator, 40, 20);
    defer h.deinit();
    const col = ui.column(h.scenePtr(), .{});
    ui.text(h.scenePtr(), "Hi", .{});
    col.end();

    try h.expectA11y(
        \\root "root" value="" checked=- focused=false children=1
        \\  group "" value="" checked=- focused=false children=1
        \\    text "Hi" value="" checked=- focused=false children=0
        \\
    );

    var reference = try raster.Canvas.init(std.testing.allocator, 40, 20);
    defer reference.deinit(std.testing.allocator);
    const rendered = try h.renderer();
    @memcpy(reference.pixels, rendered.canvas.pixels);
    try h.expectPixels(&reference, 0);
    reference.pixels[0] ^= 0xff;
    try std.testing.expectError(testing.Error.PixelMismatch, h.expectPixels(&reference, 0));

    const a = try h.png();
    defer h.a.free(a);
    const b = try h.png();
    defer h.a.free(b);
    try std.testing.expectEqualSlices(u8, a, b);
    try std.testing.expectEqualSlices(u8, "\x89PNG\r\n\x1a\n", a[0..8]);
}

test "testing: fake clock advances deterministically" {
    var h = try testing.Harness.init(std.testing.allocator, 20, 20);
    defer h.deinit();
    try std.testing.expectEqual(@as(i64, 0), h.clock.now_ms);
    h.advance(16);
    h.advance(50);
    try std.testing.expectEqual(@as(i64, 66), h.clock.now_ms);
}

test "testing: layout box accessor follows a11y bounds" {
    var h = try testing.Harness.init(std.testing.allocator, 200, 100);
    defer h.deinit();
    const col = ui.column(h.scenePtr(), .{ .padding = .{ .x = 8, .y = 6 } });
    ui.text(h.scenePtr(), "Boxed", .{});
    col.end();
    const text = try h.getByText("Boxed");
    const box = try h.box(text);
    try std.testing.expectEqual(@as(f32, 8), box.x);
    try std.testing.expectEqual(@as(f32, 6), box.y);
    try std.testing.expect(box.width > 0);
}

test "testing: expectNoAllocs proves warm frames allocate nothing (WP 6.7)" {
    var counting = testing.CountingAllocator{ .parent = std.testing.allocator };
    var h = try testing.Harness.init(counting.allocator(), 120, 80);
    defer h.deinit();
    const col = ui.column(h.scenePtr(), .{});
    ui.text(h.scenePtr(), "Warm", .{});
    col.end();

    const Frame = struct {
        fn warm(hh: *testing.Harness) anyerror!void {
            _ = try hh.renderer();
        }
        fn cold(hh: *testing.Harness) anyerror!void {
            ui.text(hh.scenePtr(), "More", .{});
            hh.invalidate();
            _ = try hh.renderer();
        }
    };
    try Frame.warm(&h); // populate the render cache first
    try h.expectNoAllocs(&counting, Frame.warm);
    try std.testing.expectError(testing.Error.AllocationsOccurred, h.expectNoAllocs(&counting, Frame.cold));
}

test "testing: record and replay user actions (WP 9.5)" {
    const show = struct {
        fn build(h: *testing.Harness) !void {
            const col = ui.column(h.scenePtr(), .{ .gap = 4 });
            var checked = false;
            _ = ui.checkbox(h.scenePtr(), "Remember", &checked, .{});
            var buf: [32]u8 = undefined;
            @memset(&buf, 0);
            ui.textEntry(h.scenePtr(), &buf, .{ .placeholder = "Name" });
            col.end();
        }
    };

    var h1 = try testing.Harness.init(std.testing.allocator, 320, 200);
    defer h1.deinit();
    try show.build(&h1);
    h1.startRecording();
    const remember = try h1.getByRole(.checkbox, .{ .name = "Remember" });
    try h1.click(remember);
    const entry = try h1.getByRole(.text_entry, .{ .name = "Name" });
    try h1.typeText(entry, "Ada");
    const actions = try h1.stopRecording();
    defer testing.Harness.freeRecorded(std.testing.allocator, actions);
    try std.testing.expectEqual(@as(usize, 2), actions.len);
    const snap1 = try h1.snapshotA11y();
    defer h1.a.free(snap1);

    var h2 = try testing.Harness.init(std.testing.allocator, 320, 200);
    defer h2.deinit();
    try show.build(&h2);
    try h2.replay(actions);
    const snap2 = try h2.snapshotA11y();
    defer h2.a.free(snap2);
    try std.testing.expectEqualStrings(snap1, snap2);
}
