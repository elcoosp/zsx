//! M5 WP 5.2: generated style tables — golden parity for the shipped subset.

const std = @import("std");
const tables = @import("shadcn").style_tables;
const style = @import("shadcn").style;

fn shade(hue_colors: []const tables.Color, step: u16) tables.Color {
    for (tables.shade_steps, 0..) |s, i| if (s == step) return hue_colors[i];
    unreachable;
}

test "style tables: shipped palette subset keeps exact RGB values" {
    const T = struct {
        fn check(hue: []const tables.Color, step: u16, r: u8, g: u8, b: u8) !void {
            const c = shade(hue, step);
            try std.testing.expectEqual(r, c.r);
            try std.testing.expectEqual(g, c.g);
            try std.testing.expectEqual(b, c.b);
        }
    };
    // Values the hand-written resolvers shipped before WP 5.2 (goldens pin these).
    try T.check(&tables.palette.blue, 500, 59, 130, 246);
    try T.check(&tables.palette.blue, 600, 37, 99, 235);
    try T.check(&tables.palette.gray, 100, 243, 244, 246);
    try T.check(&tables.palette.gray, 300, 209, 213, 219);
    try T.check(&tables.palette.gray, 500, 107, 114, 128);
    try T.check(&tables.palette.gray, 700, 55, 65, 81);
    try T.check(&tables.palette.gray, 900, 17, 24, 39);
    try T.check(&tables.palette.red, 500, 239, 68, 68);
    try T.check(&tables.palette.green, 500, 34, 197, 94);
    try T.check(&tables.palette.yellow, 500, 234, 179, 8);
    try T.check(&tables.palette.slate, 100, 241, 245, 249);
    try T.check(&tables.palette.slate, 500, 100, 116, 139);
    try T.check(&tables.palette.slate, 900, 15, 23, 42);

    // And the resolver still resolves the same tokens today (pre-5.3 parity).
    const s = comptime try style.parseClasses("bg-blue-500 text-gray-700");
    try std.testing.expectEqual(@as(u8, 59), s.background.?.r);
    try std.testing.expectEqual(@as(u8, 246), s.background.?.b);
    try std.testing.expectEqual(@as(u8, 55), s.foreground.?.r);
}

test "style tables: all 22 hues x 11 shades present and monotonic-ish" {
    const P = tables.palette;
    const hues = [_][]const tables.Color{
        &P.slate,  &P.gray,   &P.zinc,   &P.neutral, &P.stone, &P.red,  &P.orange, &P.amber,
        &P.yellow, &P.lime,   &P.green,  &P.emerald, &P.teal,  &P.cyan, &P.sky,    &P.blue,
        &P.indigo, &P.violet, &P.purple, &P.fuchsia, &P.pink,  &P.rose,
    };
    try std.testing.expectEqual(@as(usize, 22), hues.len);
    for (hues) |h| {
        try std.testing.expectEqual(@as(usize, 11), h.len);
        // Luminance strictly decreases from shade 50 to 950 (overrides excepted
        // for the single blue-600 step, so compare 50 vs 500 vs 950).
        const lum = struct {
            fn f(c: tables.Color) f32 {
                return 0.299 * @as(f32, c.r) + 0.587 * @as(f32, c.g) + 0.114 * @as(f32, c.b);
            }
        }.f;
        try std.testing.expect(lum(h[0]) > lum(h[5]));
        try std.testing.expect(lum(h[5]) > lum(h[10]));
    }
    try std.testing.expectEqual(@as(usize, 11), tables.shade_steps.len);
}

test "style tables: spacing/radii/font scales match the shipped subset" {
    const spacing_px = struct {
        fn f(key: []const u8) ?f32 {
            for (tables.spacing_steps) |s| if (std.mem.eql(u8, s.key, key)) return s.px;
            return null;
        }
    }.f;
    // Shipped today: p-1=4 .. p-8=32, gap-4=16, px-6=24.
    try std.testing.expectEqual(@as(?f32, 4), spacing_px("1"));
    try std.testing.expectEqual(@as(?f32, 32), spacing_px("8"));
    try std.testing.expectEqual(@as(?f32, 16), spacing_px("4"));
    try std.testing.expectEqual(@as(?f32, 24), spacing_px("6"));
    try std.testing.expectEqual(@as(?f32, 384), spacing_px("96"));

    for (tables.radii) |r| {
        if (std.mem.eql(u8, r.key, "md")) try std.testing.expectEqual(@as(f32, 6), r.px);
        if (std.mem.eql(u8, r.key, "lg")) try std.testing.expectEqual(@as(f32, 8), r.px);
        if (std.mem.eql(u8, r.key, "full")) try std.testing.expectEqual(@as(f32, 9999), r.px);
    }
    for (tables.font_sizes) |f| {
        if (std.mem.eql(u8, f.key, "lg")) try std.testing.expectEqual(@as(f32, 18), f.px);
        if (std.mem.eql(u8, f.key, "3xl")) try std.testing.expectEqual(@as(f32, 30), f.px);
    }
    try std.testing.expectEqual(@as(usize, 4), tables.breakpoints.len);
    try std.testing.expectEqual(@as(u32, 640), tables.breakpoints[0].min_width);
}

test "themes: gallery resolves and differs per theme (WP 8.12)" {
    try std.testing.expectEqual(@as(usize, 4), style.theme_gallery.len);
    const light = try style.parseClassesWithTheme("bg-primary text-foreground", style.lightTheme);
    const dark = try style.parseClassesWithTheme("bg-primary text-foreground", style.darkTheme);
    const sepia = try style.parseClassesWithTheme("bg-primary text-foreground", style.sepiaTheme);
    try std.testing.expect(!std.meta.eql(light.background.?, dark.background.?));
    try std.testing.expect(!std.meta.eql(light.background.?, sepia.background.?));
    try std.testing.expectEqual(@as(?style.ColorToken, .primary), sepia.background_token);
}
