//! `zig build gen-style-tables` — regenerate `src/lib/style_tables.zig`.
//!
//! Deterministic: same input tables in this file, same bytes out. Run it
//! twice and `git diff` must be empty. Palette shades are derived from each
//! hue's 500 base by fixed mix-toward-white/black factors; hues/shades that
//! already shipped in the hand-written resolvers carry explicit overrides so
//! golden output does not move (WP 5.2 acceptance: golden parity).

const std = @import("std");

const Color = struct { r: u8, g: u8, b: u8 };
const Hue = struct { name: []const u8, base500: Color };

const hues = [_]Hue{
    .{ .name = "slate", .base500 = .{ .r = 100, .g = 116, .b = 139 } },
    .{ .name = "gray", .base500 = .{ .r = 107, .g = 114, .b = 128 } },
    .{ .name = "zinc", .base500 = .{ .r = 113, .g = 113, .b = 122 } },
    .{ .name = "neutral", .base500 = .{ .r = 115, .g = 115, .b = 115 } },
    .{ .name = "stone", .base500 = .{ .r = 120, .g = 113, .b = 108 } },
    .{ .name = "red", .base500 = .{ .r = 239, .g = 68, .b = 68 } },
    .{ .name = "orange", .base500 = .{ .r = 249, .g = 115, .b = 22 } },
    .{ .name = "amber", .base500 = .{ .r = 245, .g = 158, .b = 11 } },
    .{ .name = "yellow", .base500 = .{ .r = 234, .g = 179, .b = 8 } },
    .{ .name = "lime", .base500 = .{ .r = 132, .g = 204, .b = 22 } },
    .{ .name = "green", .base500 = .{ .r = 34, .g = 197, .b = 94 } },
    .{ .name = "emerald", .base500 = .{ .r = 16, .g = 185, .b = 129 } },
    .{ .name = "teal", .base500 = .{ .r = 20, .g = 184, .b = 166 } },
    .{ .name = "cyan", .base500 = .{ .r = 6, .g = 182, .b = 212 } },
    .{ .name = "sky", .base500 = .{ .r = 14, .g = 165, .b = 233 } },
    .{ .name = "blue", .base500 = .{ .r = 59, .g = 130, .b = 246 } },
    .{ .name = "indigo", .base500 = .{ .r = 99, .g = 102, .b = 241 } },
    .{ .name = "violet", .base500 = .{ .r = 139, .g = 92, .b = 246 } },
    .{ .name = "purple", .base500 = .{ .r = 168, .g = 85, .b = 247 } },
    .{ .name = "fuchsia", .base500 = .{ .r = 217, .g = 70, .b = 239 } },
    .{ .name = "pink", .base500 = .{ .r = 236, .g = 72, .b = 153 } },
    .{ .name = "rose", .base500 = .{ .r = 244, .g = 63, .b = 94 } },
};

const shades = [_]u16{ 50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950 };

const Override = struct { hue: []const u8, shade: u16, color: Color };
const overrides = [_]Override{
    // Values shipped by the hand-written resolvers before WP 5.2; goldens pin them.
    .{ .hue = "gray", .shade = 100, .color = .{ .r = 243, .g = 244, .b = 246 } },
    .{ .hue = "gray", .shade = 300, .color = .{ .r = 209, .g = 213, .b = 219 } },
    .{ .hue = "gray", .shade = 700, .color = .{ .r = 55, .g = 65, .b = 81 } },
    .{ .hue = "gray", .shade = 900, .color = .{ .r = 17, .g = 24, .b = 39 } },
    .{ .hue = "slate", .shade = 100, .color = .{ .r = 241, .g = 245, .b = 249 } },
    .{ .hue = "slate", .shade = 900, .color = .{ .r = 15, .g = 23, .b = 42 } },
    .{ .hue = "blue", .shade = 600, .color = .{ .r = 37, .g = 99, .b = 235 } },
};

fn shadeColor(base: Color, shade: u16) Color {
    if (shade == 500) return base;
    const mix = struct {
        fn channel(v: u8, shade_: u16) u8 {
            const x: f32 = @floatFromInt(v);
            const out: f32 = if (shade_ < 500) blk: {
                const t: f32 = @floatFromInt(500 - shade_);
                break :blk x + (255.0 - x) * (t / 500.0) * 0.92;
            } else blk: {
                const t: f32 = @floatFromInt(shade_ - 500);
                break :blk x * (1.0 - (t / 500.0) * 0.85);
            };
            return @intFromFloat(@round(@max(0, @min(255, out))));
        }
    };
    return .{ .r = mix.channel(base.r, shade), .g = mix.channel(base.g, shade), .b = mix.channel(base.b, shade) };
}

fn colorFor(hue: Hue, shade: u16) Color {
    for (overrides) |o| {
        if (std.mem.eql(u8, o.hue, hue.name) and o.shade == shade) return o.color;
    }
    return shadeColor(hue.base500, shade);
}

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);
    var out_path: []const u8 = "src/lib/style_tables.zig";
    var coverage_path: []const u8 = "docs/style-coverage.md";
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--out")) {
            i += 1;
            out_path = args[i];
        } else if (std.mem.eql(u8, args[i], "--coverage-out")) {
            i += 1;
            coverage_path = args[i];
        } else {
            std.debug.print("gen-style-tables: unknown arg '{s}'\n", .{args[i]});
            return error.BadArgs;
        }
    }

    var out = std.array_list.Managed(u8).init(a);
    try out.appendSlice(
        \\//! Generated style tables (WP 5.2, RFC-0003). DO NOT EDIT BY HAND.
        \\//! Regenerate with `zig build gen-style-tables`; output is deterministic.
        \\
        \\pub const Color = struct { r: u8 = 0, g: u8 = 0, b: u8 = 0, a: u8 = 255 };
        \\
        \\pub const white = Color{ .r = 255, .g = 255, .b = 255 };
        \\pub const black = Color{ .r = 0, .g = 0, .b = 0 };
        \\pub const transparent = Color{ .r = 0, .g = 0, .b = 0, .a = 0 };
        \\
        \\pub const shade_steps = [_]u16{ 50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950 };
        \\
    );
    try out.appendSlice("pub const palette = struct {\n");
    for (hues) |hue| {
        try out.print("    pub const {s} = [_]Color{{", .{hue.name});
        for (shades, 0..) |shade, idx| {
            if (idx != 0) try out.appendSlice(", ");
            const c = colorFor(hue, shade);
            try out.print(".{{ .r = {d}, .g = {d}, .b = {d} }}", .{ c.r, c.g, c.b });
        }
        try out.appendSlice(" };\n");
    }
    try out.appendSlice("};\n\n");
    try out.appendSlice(
        \\pub const spacing_steps = [_]struct { key: []const u8, px: f32 }{
        \\
    );
    const spacing = [_]struct { key: []const u8, px: f32 }{
        .{ .key = "0", .px = 0 },    .{ .key = "0.5", .px = 2 },  .{ .key = "1", .px = 4 },
        .{ .key = "1.5", .px = 6 },  .{ .key = "2", .px = 8 },    .{ .key = "2.5", .px = 10 },
        .{ .key = "3", .px = 12 },   .{ .key = "3.5", .px = 14 }, .{ .key = "4", .px = 16 },
        .{ .key = "5", .px = 20 },   .{ .key = "6", .px = 24 },   .{ .key = "7", .px = 28 },
        .{ .key = "8", .px = 32 },   .{ .key = "9", .px = 36 },   .{ .key = "10", .px = 40 },
        .{ .key = "11", .px = 44 },  .{ .key = "12", .px = 48 },  .{ .key = "14", .px = 56 },
        .{ .key = "16", .px = 64 },  .{ .key = "20", .px = 80 },  .{ .key = "24", .px = 96 },
        .{ .key = "28", .px = 112 }, .{ .key = "32", .px = 128 }, .{ .key = "36", .px = 144 },
        .{ .key = "40", .px = 160 }, .{ .key = "44", .px = 176 }, .{ .key = "48", .px = 192 },
        .{ .key = "52", .px = 208 }, .{ .key = "56", .px = 224 }, .{ .key = "60", .px = 240 },
        .{ .key = "64", .px = 256 }, .{ .key = "72", .px = 288 }, .{ .key = "80", .px = 320 },
        .{ .key = "88", .px = 352 }, .{ .key = "96", .px = 384 },
    };
    for (spacing) |s| try out.print("    .{{ .key = \"{s}\", .px = {d} }},\n", .{ s.key, s.px });
    try out.appendSlice(
        \\};
        \\
        \\pub const radii = [_]struct { key: []const u8, px: f32 }{
        \\    .{ .key = "none", .px = 0 },
        \\    .{ .key = "sm", .px = 2 },
        \\    .{ .key = "md", .px = 6 },
        \\    .{ .key = "lg", .px = 8 },
        \\    .{ .key = "xl", .px = 12 },
        \\    .{ .key = "2xl", .px = 16 },
        \\    .{ .key = "full", .px = 9999 },
        \\};
        \\
        \\pub const font_sizes = [_]struct { key: []const u8, px: f32 }{
        \\    .{ .key = "xs", .px = 12 },
        \\    .{ .key = "sm", .px = 14 },
        \\    .{ .key = "base", .px = 16 },
        \\    .{ .key = "lg", .px = 18 },
        \\    .{ .key = "xl", .px = 20 },
        \\    .{ .key = "2xl", .px = 24 },
        \\    .{ .key = "3xl", .px = 30 },
        \\    .{ .key = "4xl", .px = 36 },
        \\    .{ .key = "5xl", .px = 44 },
        \\};
        \\
        \\pub const font_weights = [_]struct { key: []const u8, weight: u16 }{
        \\    .{ .key = "normal", .weight = 400 },
        \\    .{ .key = "medium", .weight = 500 },
        \\    .{ .key = "semibold", .weight = 600 },
        \\    .{ .key = "bold", .weight = 700 },
        \\};
        \\
        \\pub const Shadow = struct { offset_y: f32 = 0, blur: f32 = 0, spread: f32 = 0, alpha: u8 = 0 };
        \\pub const shadows = [_]struct { key: []const u8, shadow: Shadow }{
        \\    .{ .key = "none", .shadow = .{} },
        \\    .{ .key = "sm", .shadow = .{ .offset_y = 1, .blur = 2, .spread = 0, .alpha = 26 } },
        \\    .{ .key = "md", .shadow = .{ .offset_y = 4, .blur = 6, .spread = -1, .alpha = 26 } },
        \\    .{ .key = "lg", .shadow = .{ .offset_y = 10, .blur = 15, .spread = -3, .alpha = 26 } },
        \\};
        \\
        \\pub const breakpoints = [_]struct { key: []const u8, min_width: u32 }{
        \\    .{ .key = "sm", .min_width = 640 },
        \\    .{ .key = "md", .min_width = 768 },
        \\    .{ .key = "lg", .min_width = 1024 },
        \\    .{ .key = "xl", .min_width = 1280 },
        \\};
    );
    const text = try out.toOwnedSlice();
    const f = try std.Io.Dir.cwd().createFile(io, out_path, .{ .truncate = true });
    defer f.close(io);
    try f.writeStreamingAll(io, text);

    const cov = try std.Io.Dir.cwd().createFile(io, coverage_path, .{ .truncate = true });
    defer cov.close(io);
    try cov.writeStreamingAll(io, coverage_doc);
}

const coverage_doc =
    \\# Style coverage matrix (RFC-0003, WP 5.4)
    \\
    \\Generated by `tools/gen_style_tables.zig` (`zig build gen-style-tables`); do not edit by hand.
    \\Every utility below resolves at build time into the canonical `Style`/`Options`;
    \\support marks where the field is actually consumed per backend.
    \\
    \\| Family | Utilities | HTML | DVUI | Nanoui | Headless |
    \\|---|---|---|---|---|---|
    \\| Colour | `bg-`, `text-`, `border-` (full palette + arbitrary hex) | yes | yes | yes | yes |
    \\| Typography | `text-<size>`, `font-<weight>` | yes | yes (font) | yes | size only |
    \\| Padding | `p- px- py- pt- pr- pb- pl-` (full spacing scale + arbitrary) | via `padding` | yes | yes | yes |
    \\| Margin | `m- mx- my- mt- mr- mb- ml-` | yes (CSS) | yes | no (no Div margin) | no (layout has no margins yet) |
    \\| Size | `w- h- min-w- max-w- min-h- max-h-` incl. `full/auto/fractions` | yes | skeleton only | skeleton only | yes (layout Size) |
    \\| Gap | `gap-` | yes (flex gap) | yes | yes | yes |
    \\| Flex | `flex-row/col`, `flex-1/grow`, `items-`, `justify-` | yes (CSS) | partial | partial | yes (layout) |
    \\| Grid | `grid-cols-`, `grid-rows-`, `grid` | no-op marker | no | no | stored only (no grid layout yet) |
    \\| Border | `border`, `border-<0/2/4/8>`, `rounded-*` | yes | radius yes, width no | radius yes | radius yes, width stored |
    \\| Shadow | `shadow-*` | yes (box-shadow) | no | no | stored only |
    \\| Opacity | `opacity-` | yes | no | no | stored only |
    \\| Overflow | `overflow-*`, `overflow-x/y-*` | yes | no | no | stored only |
    \\| Position | `absolute/relative/static`, `inset- top/left/... z-` | yes | no | no | absolute + left/top |
    \\| Aspect | `aspect-square/video/<a>/<b>` | no | no | no | yes (layout) |
    \\
    \\Unsupported-on-backend utilities are still resolved and carried in
    \\`Options`; backends that cannot honour a field ignore it today.
    \\Capability-lint flagging for grid/scroll-class families lands with their
    \\backend primitives (RFC-0002 optional capabilities).
    \\
;
