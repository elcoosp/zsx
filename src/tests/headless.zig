//! M4 WP 4.5 first slice: headless backend tree, layout, draw list and a11y.

const std = @import("std");
const headless = @import("../lib/headless.zig");
const raster = @import("../lib/raster.zig");
const Scene = headless.Scene;
const ui = headless.Adapter(Scene);

const glyph_alpha = [_]u8{ 255, 0, 0, 255 };
const FakeGlyphs = struct {
    fn get(_: ?*anyopaque, _: u21, _: f32) ?raster.Glyph {
        return .{ .width = 2, .height = 1, .advance = 2, .alpha = &glyph_alpha };
    }
};

test "headless: adapter builds a scene and a11y tree" {
    var scene = try Scene.init(std.testing.allocator);
    defer scene.deinit();
    const col = ui.column(&scene, .{
        .padding = .{ .x = 10, .y = 8 },
        .gap = 4,
        .color_fill = .{ .r = 240, .g = 240, .b = 240 },
    });
    defer col.end();
    ui.text(&scene, "Hello", .{ .color_text = .{ .r = 10, .g = 20, .b = 30 } });
    _ = ui.button(&scene, "OK", .{});

    var out = try headless.render(std.testing.allocator, &scene, .{ .width = 200, .height = 120 });
    defer out.deinit();

    try std.testing.expectEqual(@as(usize, 4), out.a11y.len);
    try std.testing.expectEqual(headless.Role.root, out.a11y[0].role);
    try std.testing.expectEqual(headless.Role.group, out.a11y[1].role);
    try std.testing.expectEqual(@as(usize, 2), out.a11y[1].children.len);
    try std.testing.expectEqualStrings("Hello", out.a11y[2].name);
    try std.testing.expectEqualStrings("OK", out.a11y[3].name);
    try std.testing.expect(out.a11y[3].focusable);
    try std.testing.expect(out.a11y[3].bounds.width >= 80);
    try std.testing.expect(out.a11y[3].bounds.height >= 32);
    try std.testing.expect(out.draw.len >= 4);
    try std.testing.expectEqual(raster.Color.white, out.canvas.getPixel(199, 119));

    var saw_text = false;
    var saw_button_fill = false;
    for (out.draw) |cmd| switch (cmd) {
        .text => |t| if (std.mem.eql(u8, t.text, "OK")) {
            saw_text = true;
        },
        .fill_rect => |f| if (f.color.r == 37 and f.color.b == 235) {
            saw_button_fill = true;
        },
        else => {},
    };
    try std.testing.expect(saw_text);
    try std.testing.expect(saw_button_fill);

    // Column padding offsets the first child from the root (group box itself may
    // be auto-sized, so assert on the child instead).
    try std.testing.expectEqual(@as(f32, 10), out.a11y[2].bounds.x);
    try std.testing.expectEqual(@as(f32, 8), out.a11y[2].bounds.y);
}

test "headless: nested column/row bounds follow layout" {
    var scene = try Scene.init(std.testing.allocator);
    defer scene.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 5, .y = 5 }, .gap = 3 });
    const row = ui.row(&scene, .{ .gap = 2 });
    ui.text(&scene, "A", .{});
    ui.text(&scene, "B", .{});
    row.end();
    col.end();

    var out = try headless.render(std.testing.allocator, &scene, .{ .width = 100, .height = 50 });
    defer out.deinit();
    try std.testing.expectEqual(headless.Role.group, out.a11y[2].role);
    const row_box = out.a11y[2].bounds;
    try std.testing.expectEqual(@as(f32, 5), row_box.x);
    try std.testing.expectEqual(@as(f32, 5), row_box.y);
    try std.testing.expect(out.a11y[3].bounds.x >= row_box.x);
    try std.testing.expect(out.a11y[3].bounds.y >= row_box.y);
    try std.testing.expect(out.a11y[4].bounds.x > out.a11y[3].bounds.x);
}

test "headless: control state reaches a11y and draw list" {
    var scene = try Scene.init(std.testing.allocator);
    defer scene.deinit();
    var checked = true;
    var slider: f32 = 0.25;
    const col = ui.column(&scene, .{ .gap = 4 });
    _ = ui.checkbox(&scene, "Remember", &checked, .{});
    ui.progress(&scene, 0.5, .{});
    _ = ui.slider(&scene, &slider, .{});
    ui.divider(&scene, .{});
    ui.skeleton(&scene, .{ .width = .{ .px = 40 }, .height = .{ .px = 8 } });
    col.end();

    var out = try headless.render(std.testing.allocator, &scene, .{ .width = 240, .height = 200 });
    defer out.deinit();
    try std.testing.expectEqual(@as(?bool, true), out.a11y[2].checked);
    try std.testing.expect(out.a11y[2].focusable);
    try std.testing.expectEqualStrings("Remember", out.a11y[2].name);
    try std.testing.expectEqual(headless.Role.progress, out.a11y[3].role);
    try std.testing.expectEqual(headless.Role.slider, out.a11y[4].role);
    try std.testing.expect(out.a11y[6].bounds.width >= 40);
    try std.testing.expect(out.draw.len >= 8);
}

test "headless: PNG is optional and deterministic" {
    var scene = try Scene.init(std.testing.allocator);
    defer scene.deinit();
    const col = ui.column(&scene, .{});
    ui.text(&scene, "Hi", .{});
    col.end();
    var a = try headless.render(std.testing.allocator, &scene, .{ .width = 20, .height = 12, .png = true });
    defer a.deinit();
    var b = try headless.render(std.testing.allocator, &scene, .{ .width = 20, .height = 12, .png = true });
    defer b.deinit();
    try std.testing.expect(a.png != null);
    try std.testing.expectEqualSlices(u8, a.png.?, b.png.?);
    try std.testing.expectEqualSlices(u8, "\x89PNG\r\n\x1a\n", a.png.?[0..8]);

    var plain = try headless.render(std.testing.allocator, &scene, .{ .width = 20, .height = 12 });
    defer plain.deinit();
    try std.testing.expect(plain.png == null);
}

test "headless: text commands stay in the draw list without glyphs" {
    var scene = try Scene.init(std.testing.allocator);
    defer scene.deinit();
    ui.text(&scene, "Hi", .{});
    var with_glyphs = try headless.render(std.testing.allocator, &scene, .{
        .width = 40,
        .height = 20,
        .glyphs = .{ .get = FakeGlyphs.get },
    });
    defer with_glyphs.deinit();
    var without = try headless.render(std.testing.allocator, &scene, .{ .width = 40, .height = 20 });
    defer without.deinit();
    try std.testing.expectEqual(without.draw.len, with_glyphs.draw.len);
    // The fallback text measure gives the word a non-zero box.
    try std.testing.expect(with_glyphs.a11y[1].bounds.width > 0);
    // Painted pixels differ only when a glyph source is supplied.
    var changed = false;
    var y: u32 = 0;
    while (y < 20) : (y += 1) {
        var x: u32 = 0;
        while (x < 40) : (x += 1) {
            if (!std.meta.eql(with_glyphs.canvas.getPixel(x, y), without.canvas.getPixel(x, y))) changed = true;
        }
    }
    try std.testing.expect(changed);
}

test "headless: executeDrawList is reusable on a fresh canvas" {
    const cmds = [_]headless.DrawCommand{
        .{ .fill_rect = .{ .rect = .{ .width = 4, .height = 4 }, .color = raster.Color{ .r = 1, .g = 2, .b = 3 } } },
    };
    var canvas = try raster.Canvas.init(std.testing.allocator, 4, 4);
    defer canvas.deinit(std.testing.allocator);
    headless.executeDrawList(&canvas, &cmds, null);
    try std.testing.expectEqual(raster.Color{ .r = 1, .g = 2, .b = 3 }, canvas.getPixel(1, 1));
}

test "headless: role metadata is stable" {
    try std.testing.expect(std.mem.eql(u8, "button", headless.Role.button.a11yName()));
    try std.testing.expect(headless.Role.checkbox.focusable());
    try std.testing.expect(!headless.Role.text.focusable());
}

test "headless: theme switch re-renders token colours without rebuilding (WP 5.6)" {
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const ui2 = headless.Adapter(headless.Scene);
    const col = ui2.column(&scene, .{ .padding = .{ .x = 8, .y = 8 } });
    _ = ui2.button(&scene, "Go", .{ .color_fill_token = .primary });
    col.end();

    var light = try headless.render(std.testing.allocator, &scene, .{ .width = 200, .height = 100 });
    defer light.deinit();
    // Button is a11y index 2 (root, group, button); sample its centre-left.
    const b = light.a11y[2].bounds;
    const cx: u32 = @intFromFloat(b.x + 4);
    const cy: u32 = @intFromFloat(b.y + b.height / 2);
    const light_px = light.canvas.getPixel(cx, cy);
    try std.testing.expectEqual(@as(u8, 59), light_px.r);
    try std.testing.expectEqual(@as(u8, 246), light_px.b);

    scene.theme = headless.darkTheme;
    var dark = try headless.render(std.testing.allocator, &scene, .{ .width = 200, .height = 100 });
    defer dark.deinit();
    const dark_px = dark.canvas.getPixel(cx, cy);
    try std.testing.expectEqual(@as(u8, 95), dark_px.r);
    try std.testing.expectEqual(@as(u8, 248), dark_px.b);
}

test "headless: focus manager traverses, wraps, roves and traps (WP 8.1)" {
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const ui2 = headless.Adapter(headless.Scene);
    const col = ui2.column(&scene, .{});
    _ = ui2.button(&scene, "One", .{});
    var checked = false;
    _ = ui2.checkbox(&scene, "Two", &checked, .{});
    const inner = ui2.column(&scene, .{});
    _ = ui2.button(&scene, "Three", .{});
    inner.end();
    col.end();

    var fm = try headless.FocusManager.init(std.testing.allocator, &scene);
    defer fm.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(usize, 3), fm.order.len);
    const first = fm.current().?;
    try std.testing.expectEqual(fm.order[2], fm.prev().?); // wraps to last
    try std.testing.expectEqual(first, fm.order[0]);
    _ = fm.activate(0);
    try std.testing.expectEqual(fm.order[0], fm.current().?);
    _ = fm.next();
    try std.testing.expectEqual(fm.order[1], fm.current().?);
    // Trap inside the inner column subtree (scene node for it is index 4):
    // nextIn from "Two" should land on "Three" and stay there when cycling.
    const trapped = fm.nextIn(&scene, 4).?;
    try std.testing.expectEqual(fm.order[2], trapped);
    const again = fm.nextIn(&scene, 4).?;
    try std.testing.expectEqual(trapped, again);
    fm.apply(&scene);
    try std.testing.expect(scene.nodes.items[trapped].focused);
}

test "headless: focus typeahead and layer push/pop (WP 8.1 depth)" {
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const ui2 = headless.Adapter(headless.Scene);
    const col = ui2.column(&scene, .{});
    _ = ui2.button(&scene, "Apple", .{});
    _ = ui2.button(&scene, "Banana", .{});
    const layer = ui2.column(&scene, .{});
    _ = ui2.button(&scene, "Cherry", .{});
    layer.end();
    col.end();

    var fm = try headless.FocusManager.init(std.testing.allocator, &scene);
    defer fm.deinit(std.testing.allocator);
    // Typeahead jumps Apple → Banana → Cherry by prefix, wrapping.
    try std.testing.expectEqualStrings("Banana", scene.nodes.items[fm.typeahead(&scene, "b").?].label);
    try std.testing.expectEqualStrings("Cherry", scene.nodes.items[fm.typeahead(&scene, "CH").?].label);
    try std.testing.expectEqualStrings("Apple", scene.nodes.items[fm.typeahead(&scene, "a").?].label);
    // Layer push traps into the container (scene node 4), pop restores.
    const before = fm.current().?;
    _ = try fm.pushLayer(&scene, 4);
    try std.testing.expectEqualStrings("Cherry", scene.nodes.items[fm.current().?].label);
    _ = fm.popLayer();
    try std.testing.expectEqual(before, fm.current().?);
}

test "headless: soak — 200 render cycles leak-free and bounded (WP 11.10)" {
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const ui2 = headless.Adapter(headless.Scene);
    const col = ui2.column(&scene, .{ .gap = 2 });
    ui2.text(&scene, "soak", .{});
    col.end();
    var i: usize = 0;
    while (i < 200) : (i += 1) {
        var r = try headless.render(std.testing.allocator, &scene, .{ .width = 160, .height = 120 });
        defer r.deinit();
    }
}
