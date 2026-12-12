//! M4 WP 4.4 first slice: deterministic CPU rasterizer.

const std = @import("std");
const raster = @import("../lib/raster.zig");
const Canvas = raster.Canvas;
const Color = raster.Color;
const Rect = raster.Rect;

const red = Color{ .r = 255, .g = 0, .b = 0, .a = 255 };
const blue = Color{ .r = 0, .g = 0, .b = 255, .a = 255 };

test "raster: clear and getPixel" {
    var c = try Canvas.init(std.testing.allocator, 3, 2);
    defer c.deinit(std.testing.allocator);
    c.clear(red);
    try std.testing.expectEqual(red, c.getPixel(0, 0));
    try std.testing.expectEqual(red, c.getPixel(2, 1));
    try std.testing.expectEqual(Color.transparent, c.getPixel(3, 0));
    try std.testing.expectEqual(red, c.getPixel(0, 0));
}

test "raster: fillRect keeps integer bounds exact" {
    var c = try Canvas.init(std.testing.allocator, 10, 10);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.transparent);
    c.fillRect(.{ .x = 2, .y = 3, .width = 4, .height = 2 }, red);
    try std.testing.expectEqual(red, c.getPixel(2, 3));
    try std.testing.expectEqual(red, c.getPixel(5, 4));
    try std.testing.expectEqual(Color.transparent, c.getPixel(1, 3));
    try std.testing.expectEqual(Color.transparent, c.getPixel(6, 3));
    try std.testing.expectEqual(Color.transparent, c.getPixel(2, 5));
}

test "raster: fractional edges get 4x4 coverage" {
    var c = try Canvas.init(std.testing.allocator, 4, 2);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.transparent);
    c.fillRect(.{ .x = 0.5, .y = 0, .width = 2, .height = 1 }, red);
    const edge = c.getPixel(0, 0);
    try std.testing.expect(edge.a > 100 and edge.a < 160);
    try std.testing.expectEqual(@as(u8, 255), c.getPixel(1, 0).a);
    try std.testing.expectEqual(@as(u8, 127), c.getPixel(2, 0).a);
    try std.testing.expectEqual(@as(u8, 0), c.getPixel(3, 0).a);
}

test "raster: alpha blends over transparent and opaque pixels" {
    var c = try Canvas.init(std.testing.allocator, 2, 1);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.transparent);
    c.fillRect(.{ .width = 1, .height = 1 }, Color{ .r = 10, .g = 20, .b = 30, .a = 128 });
    const over_clear = c.getPixel(0, 0);
    try std.testing.expectEqual(@as(u8, 10), over_clear.r);
    try std.testing.expectEqual(@as(u8, 128), over_clear.a);

    c.clear(blue);
    c.fillRect(.{ .width = 1, .height = 1 }, Color{ .r = 255, .g = 0, .b = 0, .a = 128 });
    const over_blue = c.getPixel(0, 0);
    try std.testing.expect(over_blue.r > 110 and over_blue.r < 145);
    try std.testing.expect(over_blue.b > 110 and over_blue.b < 145);
    try std.testing.expectEqual(@as(u8, 255), over_blue.a);
}

test "raster: clip prevents writes outside its rect" {
    var c = try Canvas.init(std.testing.allocator, 8, 8);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.transparent);
    c.intersectClip(.{ .x = 2, .y = 2, .width = 4, .height = 4 });
    c.fillRect(.{ .width = 8, .height = 8 }, red);
    try std.testing.expectEqual(Color.transparent, c.getPixel(1, 1));
    try std.testing.expectEqual(red, c.getPixel(2, 2));
    try std.testing.expectEqual(red, c.getPixel(5, 5));
    try std.testing.expectEqual(Color.transparent, c.getPixel(6, 6));
    c.resetClip();
    c.fillRect(.{ .x = 6, .y = 6, .width = 1, .height = 1 }, blue);
    try std.testing.expectEqual(blue, c.getPixel(6, 6));
}

test "raster: empty clip makes later draws no-ops" {
    var c = try Canvas.init(std.testing.allocator, 4, 4);
    defer c.deinit(std.testing.allocator);
    c.clear(blue);
    c.intersectClip(.{ .x = 10, .y = 10, .width = 1, .height = 1 });
    c.fillRect(.{ .width = 4, .height = 4 }, red);
    try std.testing.expectEqual(blue, c.getPixel(0, 0));
}

test "raster: rounded rect clears corners and fills centre" {
    var c = try Canvas.init(std.testing.allocator, 10, 10);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.transparent);
    c.fillRoundRect(.{ .width = 10, .height = 10 }, 4, red);
    try std.testing.expectEqual(@as(u8, 0), c.getPixel(0, 0).a);
    try std.testing.expectEqual(red, c.getPixel(5, 5));
    try std.testing.expectEqual(@as(u8, 255), c.getPixel(4, 4).a);
}

test "raster: rrect stroke leaves the interior empty" {
    var c = try Canvas.init(std.testing.allocator, 12, 12);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.transparent);
    c.strokeRoundRect(.{ .x = 1, .y = 1, .width = 10, .height = 10 }, 3, 2, red);
    try std.testing.expectEqual(red, c.getPixel(6, 1));
    try std.testing.expectEqual(red, c.getPixel(1, 6));
    try std.testing.expectEqual(@as(u8, 0), c.getPixel(6, 6).a);
    try std.testing.expectEqual(@as(u8, 0), c.getPixel(0, 0).a);
}

test "raster: shadow darkens near the box and fades with distance" {
    var c = try Canvas.init(std.testing.allocator, 40, 40);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.white);
    c.fillShadow(.{ .x = 10, .y = 10, .width = 10, .height = 10 }, 2, 0, 0, 6, Color{ .r = 0, .g = 0, .b = 0, .a = 180 });
    const near = c.getPixel(20, 15);
    const far = c.getPixel(36, 15);
    try std.testing.expect(near.r < 180);
    try std.testing.expect(far.r > near.r);
    try std.testing.expectEqual(@as(u8, 255), c.getPixel(39, 39).r);
}

test "raster: nearest-neighbour image blit honours alpha" {
    const img_data = [_]u8{
        255, 0, 0,   255, 0,   255, 0, 0,
        0,   0, 255, 255, 255, 0,   0, 128,
    };
    const img = try raster.Image.init(2, 2, &img_data);
    var c = try Canvas.init(std.testing.allocator, 4, 4);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.transparent);
    c.drawImage(img, .{ .width = 4, .height = 4 });
    try std.testing.expectEqual(red, c.getPixel(0, 0));
    try std.testing.expectEqual(Color.transparent, c.getPixel(3, 0));
    try std.testing.expectEqual(blue, c.getPixel(0, 3));
    try std.testing.expectEqual(@as(u8, 128), c.getPixel(3, 3).a);
}

const glyph_alpha = [_]u8{ 255, 128, 64, 0 };

const FakeGlyphs = struct {
    fn get(_: ?*anyopaque, cp: u21, _: f32) ?raster.Glyph {
        if (cp != 'A') return null;
        return .{ .width = 2, .height = 2, .advance = 3, .alpha = &glyph_alpha };
    }
    fn source() raster.GlyphSource {
        return .{ .get = get };
    }
};

test "raster: glyph text uses the supplied alpha bitmap and advance" {
    var c = try Canvas.init(std.testing.allocator, 8, 4);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.transparent);
    c.drawText(1, 1, "xAA", red, 12, FakeGlyphs.source());
    try std.testing.expectEqual(red, c.getPixel(1, 1));
    try std.testing.expectEqual(@as(u8, 128), c.getPixel(2, 1).a);
    try std.testing.expectEqual(@as(u8, 64), c.getPixel(1, 2).a);
    try std.testing.expectEqual(red, c.getPixel(4, 1));
}

test "raster: degenerate rects and strokes are harmless" {
    var c = try Canvas.init(std.testing.allocator, 4, 4);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.transparent);
    c.fillRect(.{ .x = 1, .y = 1, .width = 0, .height = 4 }, red);
    c.fillRect(.{ .x = -10, .y = -10, .width = 2, .height = 2 }, red);
    c.strokeRoundRect(.{ .width = 0, .height = 0 }, 5, 10, red);
    try std.testing.expectEqual(Color.transparent, c.getPixel(1, 1));
}

test "raster: rejects undersized image buffers" {
    const short = [_]u8{ 0, 0, 0, 0 };
    try std.testing.expectError(error.InvalidImage, raster.Image.init(2, 2, &short));
}

test "raster: PNG has valid signature, IHDR and IEND" {
    var c = try Canvas.init(std.testing.allocator, 3, 2);
    defer c.deinit(std.testing.allocator);
    c.clear(red);
    c.fillRect(.{ .x = 1, .y = 0, .width = 1, .height = 1 }, blue);
    const png = try c.toPng(std.testing.allocator);
    defer std.testing.allocator.free(png);
    try std.testing.expectEqualSlices(u8, "\x89PNG\r\n\x1a\n", png[0..8]);
    try std.testing.expectEqual(@as(u32, 3), std.mem.readInt(u32, png[16..20], .big));
    try std.testing.expectEqual(@as(u32, 2), std.mem.readInt(u32, png[20..24], .big));
    try std.testing.expectEqual(@as(u8, 8), png[24]);
    try std.testing.expectEqual(@as(u8, 6), png[25]);
    try std.testing.expectEqualSlices(u8, "IEND", png[png.len - 8 .. png.len - 4]);
}

test "raster: PNG chunk CRCs verify" {
    var c = try Canvas.init(std.testing.allocator, 2, 2);
    defer c.deinit(std.testing.allocator);
    c.clear(blue);
    const png = try c.toPng(std.testing.allocator);
    defer std.testing.allocator.free(png);
    var pos: usize = 8;
    var saw_idat = false;
    while (pos + 12 <= png.len) {
        const len = std.mem.readInt(u32, png[pos..][0..4], .big);
        const kind = png[pos + 4 .. pos + 8];
        const data = png[pos + 8 .. pos + 8 + len];
        const crc_stored = std.mem.readInt(u32, png[pos + 8 + len ..][0..4], .big);
        var crc = std.hash.Crc32.init();
        crc.update(kind);
        crc.update(data);
        try std.testing.expectEqual(crc.final(), crc_stored);
        if (std.mem.eql(u8, kind, "IDAT")) saw_idat = true;
        pos += 12 + len;
    }
    try std.testing.expect(saw_idat);
    try std.testing.expectEqual(png.len, pos);
}

test "raster: identical draw lists produce identical PNG bytes" {
    var c = try Canvas.init(std.testing.allocator, 6, 4);
    defer c.deinit(std.testing.allocator);
    c.clear(Color.white);
    c.fillRoundRect(.{ .x = 1, .y = 1, .width = 4, .height = 2 }, 1, Color{ .r = 10, .g = 20, .b = 30, .a = 200 });
    c.fillShadow(.{ .x = 0, .y = 0, .width = 3, .height = 3 }, 1, 2, 1, 3, Color{ .r = 0, .g = 0, .b = 0, .a = 90 });
    const a = try c.toPng(std.testing.allocator);
    defer std.testing.allocator.free(a);
    const b = try c.toPng(std.testing.allocator);
    defer std.testing.allocator.free(b);
    try std.testing.expectEqualSlices(u8, a, b);
    try std.testing.expect(a.len > 60);
}

test "raster: PNG compression is deterministic and actually compresses (audit)" {
    const a = std.testing.allocator;
    var c = try Canvas.init(a, 64, 48);
    defer c.deinit(a);
    var y: u32 = 0;
    while (y < 48) : (y += 1) {
        var x: u32 = 0;
        while (x < 64) : (x += 1) {
            const i = (@as(usize, y) * 64 + x) * 4;
            c.pixels[i] = @intCast(x * 4);
            c.pixels[i + 1] = @intCast(y * 5);
            c.pixels[i + 2] = 128;
            c.pixels[i + 3] = 255;
        }
    }
    const png1 = try c.toPng(a);
    defer a.free(png1);
    const png2 = try c.toPng(a);
    defer a.free(png2);
    try std.testing.expectEqualSlices(u8, png1, png2);
    // Stored-block encoding of this frame is 12,398 bytes; deflate must
    // beat it comfortably (gradient rows are highly redundant).
    try std.testing.expect(png1.len < 6000);
}
