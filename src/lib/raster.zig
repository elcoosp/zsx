//! `zsx-raster` — deterministic CPU rasterizer (M4 WP 4.4, first slice).
//!
//! The canvas owns one RGBA8 buffer (`width * height * 4`), with 4×4
//! sub-pixel coverage for anti-aliased edges and integer source-over blending.
//! Every operation is clipped; drawing outside the canvas or the active clip
//! is always a no-op, never an error.
//!
//! Rendering is byte-deterministic: no clocks, randomness, threads, SIMD
//! fast-paths or platform text stacks. Text and images enter through caller
//! data (a glyph source / RGBA image), so the same draw list produces the same
//! pixels on every OS. `toPng` writes an uncompressed but valid PNG stream
//! (stored deflate blocks); compression changes bytes, not semantics, and is
//! deliberately deferred so the first slice is reproducible.
//!
//! Implemented: clear, rect/rrect fill, rrect stroke, soft shadow, image blit,
//! glyph text, clip intersection and reset. Deferred: general paths, gradients,
//! borders in four colors, transforms, sub-pixel text positioning, PNG
//! compression and a draw-list IR.

const std = @import("std");

pub const Color = struct {
    r: u8,
    g: u8,
    b: u8,
    a: u8 = 255,

    pub const transparent = Color{ .r = 0, .g = 0, .b = 0, .a = 0 };
    pub const white = Color{ .r = 255, .g = 255, .b = 255 };
    pub const black = Color{ .r = 0, .g = 0, .b = 0 };

    pub fn rgba(r: u8, g: u8, b: u8, a: u8) Color {
        return .{ .r = r, .g = g, .b = b, .a = a };
    }
};

pub const Rect = struct {
    x: f32 = 0,
    y: f32 = 0,
    width: f32 = 0,
    height: f32 = 0,

    pub fn right(self: Rect) f32 {
        return self.x + self.width;
    }

    pub fn bottom(self: Rect) f32 {
        return self.y + self.height;
    }

    pub fn isEmpty(self: Rect) bool {
        return self.width <= 0 or self.height <= 0;
    }

    pub fn intersect(self: Rect, other: Rect) Rect {
        const x0 = @max(self.x, other.x);
        const y0 = @max(self.y, other.y);
        const x1 = @min(self.right(), other.right());
        const y1 = @min(self.bottom(), other.bottom());
        return .{ .x = x0, .y = y0, .width = @max(0, x1 - x0), .height = @max(0, y1 - y0) };
    }
};

/// Row-major RGBA8 image. Borrowed; the caller keeps it alive while drawing.
pub const Image = struct {
    width: u32,
    height: u32,
    pixels: []const u8,

    pub fn init(width: u32, height: u32, pixels: []const u8) !Image {
        if (pixels.len < @as(usize, width) * height * 4) return error.InvalidImage;
        return .{ .width = width, .height = height, .pixels = pixels };
    }
};

/// Alpha-only glyph bitmap (0 = transparent, 255 = opaque).
pub const Glyph = struct {
    width: u32,
    height: u32,
    advance: f32,
    alpha: []const u8,
};

/// Pluggable text source: the headless backend injects a deterministic bitmap
/// font, while tests use fixed glyphs. Returning `null` skips the codepoint.
pub const GlyphSource = struct {
    ctx: ?*anyopaque = null,
    get: *const fn (ctx: ?*anyopaque, codepoint: u21, size: f32) ?Glyph,
};

pub const Canvas = struct {
    width: u32,
    height: u32,
    /// RGBA8, row-major, non-premultiplied.
    pixels: []u8,
    clip: Rect,

    pub fn init(a: std.mem.Allocator, width: u32, height: u32) !Canvas {
        const len = @as(usize, width) * @as(usize, height) * 4;
        const pixels = try a.alloc(u8, len);
        return .{
            .width = width,
            .height = height,
            .pixels = pixels,
            .clip = .{ .width = @floatFromInt(width), .height = @floatFromInt(height) },
        };
    }

    pub fn deinit(self: *Canvas, a: std.mem.Allocator) void {
        a.free(self.pixels);
        self.pixels = &.{};
        self.width = 0;
        self.height = 0;
    }

    pub fn bounds(self: *const Canvas) Rect {
        return .{ .width = @floatFromInt(self.width), .height = @floatFromInt(self.height) };
    }

    pub fn resetClip(self: *Canvas) void {
        self.clip = self.bounds();
    }

    pub fn intersectClip(self: *Canvas, rect: Rect) void {
        self.clip = self.clip.intersect(rect);
    }

    pub fn clear(self: *Canvas, color: Color) void {
        var i: usize = 0;
        while (i + 3 < self.pixels.len) : (i += 4) {
            self.pixels[i] = color.r;
            self.pixels[i + 1] = color.g;
            self.pixels[i + 2] = color.b;
            self.pixels[i + 3] = color.a;
        }
    }

    pub fn getPixel(self: *const Canvas, x: u32, y: u32) Color {
        if (x >= self.width or y >= self.height) return Color.transparent;
        const i = (@as(usize, y) * self.width + x) * 4;
        return .{ .r = self.pixels[i], .g = self.pixels[i + 1], .b = self.pixels[i + 2], .a = self.pixels[i + 3] };
    }

    fn blendAlpha(self: *Canvas, x: i64, y: i64, color: Color, alpha_in: u8) void {
        if (alpha_in == 0) return;
        if (x < 0 or y < 0) return;
        const ux: u32 = @intCast(x);
        const uy: u32 = @intCast(y);
        if (ux >= self.width or uy >= self.height) return;
        const i = (@as(usize, uy) * self.width + ux) * 4;
        if (alpha_in == 255) {
            self.pixels[i] = color.r;
            self.pixels[i + 1] = color.g;
            self.pixels[i + 2] = color.b;
            self.pixels[i + 3] = 255;
            return;
        }
        const sa: u32 = alpha_in;
        const da: u32 = self.pixels[i + 3];
        const out_a = sa + (da * (255 - sa) + 127) / 255;
        if (out_a == 0) return;
        const mix = @as(u32, color.r) * sa + @as(u32, self.pixels[i]) * da * (255 - sa) / 255;
        const mix_g = @as(u32, color.g) * sa + @as(u32, self.pixels[i + 1]) * da * (255 - sa) / 255;
        const mix_b = @as(u32, color.b) * sa + @as(u32, self.pixels[i + 2]) * da * (255 - sa) / 255;
        self.pixels[i] = @intCast((mix + out_a / 2) / out_a);
        self.pixels[i + 1] = @intCast((mix_g + out_a / 2) / out_a);
        self.pixels[i + 2] = @intCast((mix_b + out_a / 2) / out_a);
        self.pixels[i + 3] = @intCast(out_a);
    }

    pub fn fillRect(self: *Canvas, rect: Rect, color: Color) void {
        self.fillRoundRect(rect, 0, color);
    }

    pub fn fillRoundRect(self: *Canvas, rect: Rect, radius_in: f32, color: Color) void {
        if (color.a == 0) return;
        const area = rect.intersect(self.clip).intersect(self.bounds());
        if (area.isEmpty()) return;
        const radius = clampRadius(rect, radius_in);
        const x0 = floorToI64(area.x);
        const y0 = floorToI64(area.y);
        const x1 = ceilToI64(area.right());
        const y1 = ceilToI64(area.bottom());
        // Core rect (inset by radius): pixels fully inside it (and the
        // clip) are covered by all 16 subsamples — skip sampling (audit).
        const core = Rect{ .x = rect.x + radius, .y = rect.y + radius, .width = @max(0, rect.width - radius * 2), .height = @max(0, rect.height - radius * 2) };
        var y = y0;
        while (y < y1) : (y += 1) {
            var x = x0;
            while (x < x1) : (x += 1) {
                const fx: f32 = @floatFromInt(x);
                const fy: f32 = @floatFromInt(y);
                const full = fx >= core.x and fy >= core.y and fx + 1 <= core.right() and fy + 1 <= core.bottom() and
                    fx >= self.clip.x and fy >= self.clip.y and fx + 1 <= self.clip.right() and fy + 1 <= self.clip.bottom();
                const hits: u32 = if (full) 16 else sampleRoundRect(rect, radius, x, y, self.clip);
                if (hits == 0) continue;
                const alpha = @as(u32, color.a) * hits / 16;
                self.blendAlpha(x, y, color, @intCast(alpha));
            }
        }
    }

    pub fn strokeRoundRect(self: *Canvas, rect: Rect, radius_in: f32, thickness: f32, color: Color) void {
        if (color.a == 0 or thickness <= 0) return;
        const area = rect.intersect(self.clip).intersect(self.bounds());
        if (area.isEmpty()) return;
        const radius = clampRadius(rect, radius_in);
        const inner = Rect{
            .x = rect.x + thickness,
            .y = rect.y + thickness,
            .width = @max(0, rect.width - thickness * 2),
            .height = @max(0, rect.height - thickness * 2),
        };
        const inner_radius = @max(0, radius - thickness);
        const x0 = floorToI64(area.x);
        const y0 = floorToI64(area.y);
        const x1 = ceilToI64(area.right());
        const y1 = ceilToI64(area.bottom());
        // Audit: iterate only the border band (outer minus inner pixel
        // ranges). The partition is exact when inner is non-empty; rows in
        // the inner vertical span only need the side bands. Pixel-identical
        // to the full-area scan: skipped pixels have all subsamples inside
        // `inner` (or outside `rect`) and contributed zero hits.
        if (inner.isEmpty()) {
            self.strokeBand(rect, radius, inner, inner_radius, color, x0, y0, x1, y1);
            return;
        }
        // Skip region = inner core (inset by inner_radius): only pixels
        // fully inside it have all subsamples inside the inner *rounded*
        // rect. Corner cutouts of the inner rrect are stroke and must be
        // visited — partitioning on the plain inner rect loses them.
        const skip = Rect{
            .x = inner.x + inner_radius,
            .y = inner.y + inner_radius,
            .width = @max(0, inner.width - inner_radius * 2),
            .height = @max(0, inner.height - inner_radius * 2),
        };
        const left_hi = @min(x1, ceilToI64(skip.x));
        const right_lo = @max(x0, floorToI64(skip.right()));
        const top_hi = @min(y1, ceilToI64(skip.y));
        const bot_lo = @max(y0, floorToI64(skip.bottom()));
        self.strokeBand(rect, radius, inner, inner_radius, color, x0, y0, x1, top_hi);
        self.strokeBand(rect, radius, inner, inner_radius, color, x0, bot_lo, x1, y1);
        self.strokeBand(rect, radius, inner, inner_radius, color, x0, top_hi, left_hi, bot_lo);
        self.strokeBand(rect, radius, inner, inner_radius, color, right_lo, top_hi, x1, bot_lo);
    }

    fn strokeBand(self: *Canvas, rect: Rect, radius: f32, inner: Rect, inner_radius: f32, color: Color, x0: i64, y0: i64, x1: i64, y1: i64) void {
        var y = y0;
        while (y < y1) : (y += 1) {
            var x = x0;
            while (x < x1) : (x += 1) {
                var hits: u32 = 0;
                var sy: u8 = 0;
                while (sy < 4) : (sy += 1) {
                    var sx: u8 = 0;
                    while (sx < 4) : (sx += 1) {
                        const px = @as(f32, @floatFromInt(x)) + (@as(f32, @floatFromInt(sx)) + 0.5) / 4;
                        const py = @as(f32, @floatFromInt(y)) + (@as(f32, @floatFromInt(sy)) + 0.5) / 4;
                        if (!pointInRect(self.clip, px, py)) continue;
                        if (!pointInRoundRect(rect, radius, px, py)) continue;
                        if (pointInRoundRect(inner, inner_radius, px, py)) continue;
                        hits += 1;
                    }
                }
                if (hits == 0) continue;
                const alpha = @as(u32, color.a) * hits / 16;
                self.blendAlpha(x, y, color, @intCast(alpha));
            }
        }
    }

    /// Soft rounded-rect shadow. `blur` is the falloff distance in pixels; a
    /// non-positive blur degenerates to a solid offset rrect.
    pub fn fillShadow(self: *Canvas, rect: Rect, radius_in: f32, offset_x: f32, offset_y: f32, blur: f32, color: Color) void {
        if (color.a == 0) return;
        const shadow_rect = Rect{
            .x = rect.x + offset_x,
            .y = rect.y + offset_y,
            .width = rect.width,
            .height = rect.height,
        };
        if (blur <= 0) {
            self.fillRoundRect(shadow_rect, radius_in, color);
            return;
        }
        const radius = clampRadius(shadow_rect, radius_in);
        const outer = Rect{
            .x = shadow_rect.x - blur,
            .y = shadow_rect.y - blur,
            .width = shadow_rect.width + blur * 2,
            .height = shadow_rect.height + blur * 2,
        };
        const area = outer.intersect(self.clip).intersect(self.bounds());
        if (area.isEmpty()) return;
        const x0 = floorToI64(area.x);
        const y0 = floorToI64(area.y);
        const x1 = ceilToI64(area.right());
        const y1 = ceilToI64(area.bottom());
        const inset = radius + blur;
        var y = y0;
        while (y < y1) : (y += 1) {
            var x = x0;
            while (x < x1) : (x += 1) {
                const fx: f32 = @floatFromInt(x);
                const fy: f32 = @floatFromInt(y);
                // Audit fast paths (pixel-identical): deep interior pixels
                // are fully saturated; pixels at Chebyshev distance >= blur
                // from the rect get zero falloff without SDF sampling.
                if (fx + 1 <= shadow_rect.x - blur or fx >= shadow_rect.right() + blur or fy + 1 <= shadow_rect.y - blur or fy >= shadow_rect.bottom() + blur) continue;
                if (fx >= shadow_rect.x + inset and fy >= shadow_rect.y + inset and fx + 1 <= shadow_rect.right() - inset and fy + 1 <= shadow_rect.bottom() - inset and
                    fx >= self.clip.x and fy >= self.clip.y and fx + 1 <= self.clip.right() and fy + 1 <= self.clip.bottom())
                {
                    self.blendAlpha(x, y, color, color.a);
                    continue;
                }
                var alpha_sum: u32 = 0;
                var sy: u8 = 0;
                while (sy < 4) : (sy += 1) {
                    var sx: u8 = 0;
                    while (sx < 4) : (sx += 1) {
                        const px = @as(f32, @floatFromInt(x)) + (@as(f32, @floatFromInt(sx)) + 0.5) / 4;
                        const py = @as(f32, @floatFromInt(y)) + (@as(f32, @floatFromInt(sy)) + 0.5) / 4;
                        if (!pointInRect(self.clip, px, py)) continue;
                        const d = roundRectSdf(shadow_rect, radius, px, py);
                        const t = 1 - clampF(d / blur, 0, 1);
                        const smooth = t * t * (3 - 2 * t);
                        alpha_sum += @intFromFloat(@as(f32, @floatFromInt(color.a)) * smooth);
                    }
                }
                if (alpha_sum == 0) continue;
                self.blendAlpha(x, y, color, @intCast(alpha_sum / 16));
            }
        }
    }

    /// Nearest-neighbour image blit into `dest`, preserving source alpha.
    pub fn drawImage(self: *Canvas, image: Image, dest: Rect) void {
        if (dest.isEmpty()) return;
        const area = dest.intersect(self.clip).intersect(self.bounds());
        if (area.isEmpty()) return;
        const x0 = floorToI64(area.x);
        const y0 = floorToI64(area.y);
        const x1 = ceilToI64(area.right());
        const y1 = ceilToI64(area.bottom());
        var y = y0;
        while (y < y1) : (y += 1) {
            var x = x0;
            while (x < x1) : (x += 1) {
                const hits = sampleRect(dest, x, y, self.clip);
                if (hits == 0) continue;
                const px = @as(f32, @floatFromInt(x)) + 0.5;
                const py = @as(f32, @floatFromInt(y)) + 0.5;
                const u = clampF((px - dest.x) / dest.width, 0, 0.999999);
                const v = clampF((py - dest.y) / dest.height, 0, 0.999999);
                const sx: u32 = @intFromFloat(u * @as(f32, @floatFromInt(image.width)));
                const sy: u32 = @intFromFloat(v * @as(f32, @floatFromInt(image.height)));
                const si = (@as(usize, sy) * image.width + sx) * 4;
                const src = Color{
                    .r = image.pixels[si],
                    .g = image.pixels[si + 1],
                    .b = image.pixels[si + 2],
                    .a = image.pixels[si + 3],
                };
                const alpha = @as(u32, src.a) * hits / 16;
                self.blendAlpha(x, y, src, @intCast(alpha));
            }
        }
    }

    /// Draw UTF-8 text top-left at `(x, y)`. The source controls glyph size and
    /// advance; missing glyphs are skipped.
    pub fn drawText(self: *Canvas, x: f32, y: f32, text: []const u8, color: Color, size: f32, source: GlyphSource) void {
        if (color.a == 0) return;
        var cursor = x;
        var i: usize = 0;
        while (i < text.len) {
            const len = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
            const valid_len = @min(@as(usize, len), text.len - i);
            const cp = std.unicode.utf8Decode(text[i .. i + valid_len]) catch @as(u21, text[i]);
            i += valid_len;
            const glyph = source.get(source.ctx, cp, size) orelse continue;
            self.drawGlyph(cursor, y, glyph, color);
            cursor += glyph.advance;
        }
    }

    fn drawGlyph(self: *Canvas, x_in: f32, y_in: f32, glyph: Glyph, color: Color) void {
        if (glyph.width == 0 or glyph.height == 0) return;
        const x0 = floorToI64(x_in);
        const y0 = floorToI64(y_in);
        var gy: u32 = 0;
        while (gy < glyph.height) : (gy += 1) {
            var gx: u32 = 0;
            while (gx < glyph.width) : (gx += 1) {
                const cov = glyph.alpha[@as(usize, gy) * glyph.width + gx];
                if (cov == 0) continue;
                const px = x0 + @as(i64, gx);
                const py = y0 + @as(i64, gy);
                if (!insidePoint(self.clip, @as(f32, @floatFromInt(px)) + 0.5, @as(f32, @floatFromInt(py)) + 0.5)) continue;
                const alpha = @as(u32, color.a) * cov / 255;
                self.blendAlpha(px, py, color, @intCast(alpha));
            }
        }
    }

    /// Encode as PNG (8-bit RGBA, filter 0, stored deflate blocks).
    pub fn toPng(self: *const Canvas, a: std.mem.Allocator) ![]u8 {
        var raw = std.array_list.Managed(u8).init(a);
        defer raw.deinit();
        try raw.ensureTotalCapacity(@as(usize, self.height) * (@as(usize, self.width) * 4 + 1));
        var y: u32 = 0;
        while (y < self.height) : (y += 1) {
            try raw.append(0);
            const start = @as(usize, y) * self.width * 4;
            try raw.appendSlice(self.pixels[start .. start + @as(usize, self.width) * 4]);
        }
        const zlib = try zlibStored(a, raw.items);
        defer a.free(zlib);

        var w = std.Io.Writer.Allocating.init(a);
        defer w.deinit();
        try w.writer.writeAll("\x89PNG\r\n\x1a\n");
        var ihdr: [13]u8 = undefined;
        std.mem.writeInt(u32, ihdr[0..4], self.width, .big);
        std.mem.writeInt(u32, ihdr[4..8], self.height, .big);
        ihdr[8] = 8;
        ihdr[9] = 6;
        ihdr[10] = 0;
        ihdr[11] = 0;
        ihdr[12] = 0;
        try writeChunk(&w.writer, "IHDR", &ihdr);
        try writeChunk(&w.writer, "IDAT", zlib);
        try writeChunk(&w.writer, "IEND", &.{});
        return try w.toOwnedSlice();
    }
};

fn writeChunk(w: *std.Io.Writer, kind: *const [4]u8, data: []const u8) !void {
    var len_buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &len_buf, @intCast(data.len), .big);
    try w.writeAll(&len_buf);
    try w.writeAll(kind);
    try w.writeAll(data);
    var crc = std.hash.Crc32.init();
    crc.update(kind);
    crc.update(data);
    var crc_buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &crc_buf, crc.final(), .big);
    try w.writeAll(&crc_buf);
}

fn zlibStored(a: std.mem.Allocator, data: []const u8) ![]u8 {
    var out = std.array_list.Managed(u8).init(a);
    errdefer out.deinit();
    try out.appendSlice(&.{ 0x78, 0x01 });
    var offset: usize = 0;
    while (true) {
        const n = @min(@as(usize, 0xffff), data.len - offset);
        const final: u8 = @intFromBool(offset + n == data.len);
        try out.append(final);
        var len_buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &len_buf, @intCast(n), .little);
        try out.appendSlice(&len_buf);
        var nlen: u16 = @intCast(n);
        nlen = ~nlen;
        std.mem.writeInt(u16, &len_buf, nlen, .little);
        try out.appendSlice(&len_buf);
        try out.appendSlice(data[offset .. offset + n]);
        offset += n;
        if (offset == data.len) break;
    }
    var adler: [4]u8 = undefined;
    std.mem.writeInt(u32, &adler, std.hash.Adler32.hash(data), .big);
    try out.appendSlice(&adler);
    return out.toOwnedSlice();
}

fn clampRadius(rect: Rect, radius: f32) f32 {
    return @max(0, @min(radius, @min(rect.width, rect.height) / 2));
}

fn sampleRoundRect(rect: Rect, radius: f32, x: i64, y: i64, clip: Rect) u32 {
    var hits: u32 = 0;
    var sy: u8 = 0;
    while (sy < 4) : (sy += 1) {
        var sx: u8 = 0;
        while (sx < 4) : (sx += 1) {
            const px = @as(f32, @floatFromInt(x)) + (@as(f32, @floatFromInt(sx)) + 0.5) / 4;
            const py = @as(f32, @floatFromInt(y)) + (@as(f32, @floatFromInt(sy)) + 0.5) / 4;
            if (!pointInRect(clip, px, py)) continue;
            if (!pointInRoundRect(rect, radius, px, py)) continue;
            hits += 1;
        }
    }
    return hits;
}

fn sampleRect(rect: Rect, x: i64, y: i64, clip: Rect) u32 {
    var hits: u32 = 0;
    var sy: u8 = 0;
    while (sy < 4) : (sy += 1) {
        var sx: u8 = 0;
        while (sx < 4) : (sx += 1) {
            const px = @as(f32, @floatFromInt(x)) + (@as(f32, @floatFromInt(sx)) + 0.5) / 4;
            const py = @as(f32, @floatFromInt(y)) + (@as(f32, @floatFromInt(sy)) + 0.5) / 4;
            if (!pointInRect(clip, px, py)) continue;
            if (!pointInRect(rect, px, py)) continue;
            hits += 1;
        }
    }
    return hits;
}

fn pointInRect(rect: Rect, x: f32, y: f32) bool {
    return x >= rect.x and x < rect.right() and y >= rect.y and y < rect.bottom();
}

fn pointInRoundRect(rect: Rect, radius: f32, x: f32, y: f32) bool {
    if (!pointInRect(rect, x, y)) return false;
    if (radius <= 0) return true;
    const cx = if (x < rect.x + radius)
        rect.x + radius
    else if (x > rect.right() - radius)
        rect.right() - radius
    else
        x;
    const cy = if (y < rect.y + radius)
        rect.y + radius
    else if (y > rect.bottom() - radius)
        rect.bottom() - radius
    else
        y;
    if (cx == x and cy == y) return true;
    const dx = x - cx;
    const dy = y - cy;
    return dx * dx + dy * dy <= radius * radius;
}

fn roundRectSdf(rect: Rect, radius: f32, x: f32, y: f32) f32 {
    const half_w = rect.width / 2;
    const half_h = rect.height / 2;
    const cx = rect.x + half_w;
    const cy = rect.y + half_h;
    const qx = @abs(x - cx) - (half_w - radius);
    const qy = @abs(y - cy) - (half_h - radius);
    const outside = @sqrt(@max(qx, 0) * @max(qx, 0) + @max(qy, 0) * @max(qy, 0));
    return outside + @min(@max(qx, qy), 0) - radius;
}

fn insidePoint(rect: Rect, x: f32, y: f32) bool {
    return pointInRect(rect, x, y);
}

fn clampF(v: f32, lo: f32, hi: f32) f32 {
    return @min(@max(v, lo), hi);
}

fn floorToI64(v: f32) i64 {
    return @intFromFloat(@floor(v));
}

fn ceilToI64(v: f32) i64 {
    return @intFromFloat(@ceil(v));
}
