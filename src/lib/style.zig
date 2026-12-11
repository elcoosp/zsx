//! Unified style resolver (M5 WP 5.3, RFC-0003) — the single implementation
//! used by the generator, the checker, and comptime component code.
//!
//! Before WP 5.3 this logic existed twice: here (comptime, for components)
//! and in `src/rt/style.zig` (runtime, for codegen) — finding F9. Now this is
//! the only resolver, values come from the generated tables in
//! `style_tables.zig` (WP 5.2), and `src/rt/style.zig` is a thin shim that
//! re-exports this module (via the `shadcn` named module) plus the
//! generator-side `styleFrom`.
//!
//! `parseClasses` is a plain function: it runs at generator time with runtime
//! strings and at comptime inside components (`comptime try parseClasses(..)`)
//! with no allocator/syscall involvement either way.

const std = @import("std");
const tables = @import("style_tables.zig");
const Self = @This();

pub const Color = struct {
    r: u8 = 0,
    g: u8 = 0,
    b: u8 = 0,
    a: u8 = 255,

    pub const white = Color{ .r = 255, .g = 255, .b = 255 };
    pub const black = Color{ .r = 0, .g = 0, .b = 0 };
};
pub const FontWeight = enum { regular, medium, semibold, bold };
pub const Align = enum { start, center, end, stretch };
pub const Justify = enum { start, center, end, space_between, space_around };
pub const Direction = enum { row, column };
pub const Overflow = enum { visible, hidden, auto, scroll };
pub const Position = enum { static, relative, absolute };
/// Length that is either absolute px or a percentage of the parent box.
pub const Size = union(enum) {
    auto,
    px: f32,
    percent: f32,

    /// Absolute px value when this size is a plain length, else null
    /// (percent/auto sizes have no px meaning for px-only consumers).
    pub fn pxValue(self: Size) ?f32 {
        return switch (self) {
            .px => |v| v,
            else => null,
        };
    }
};
pub const Shadow = struct { offset_y: f32 = 0, blur: f32 = 0, spread: f32 = 0, alpha: u8 = 0 };
pub const Expand = enum { none, horizontal, vertical, both };
pub const Spacing = struct { x: f32 = 0, y: f32 = 0, w: f32 = 0, h: f32 = 0 };

pub const VariantKind = enum {
    hover,
    focus,
    active,
    disabled,
    focus_within,
    group_hover,
    dark,
    sm,
    md,
    lg,
    xl,
    first,
    last,
    odd,
    even,

    pub fn classOf(self: VariantKind) enum { state, breakpoint, structural } {
        return switch (self) {
            .sm, .md, .lg, .xl => .breakpoint,
            .first, .last, .odd, .even => .structural,
            else => .state,
        };
    }

    pub fn fromName(name: []const u8) ?VariantKind {
        inline for (@typeInfo(VariantKind).@"enum".field_names) |field| {
            if (std.mem.eql(u8, field, name)) return @field(VariantKind, field);
        }
        // kebab-case spellings differ from enum names for two variants.
        if (std.mem.eql(u8, name, "focus-within")) return .focus_within;
        if (std.mem.eql(u8, name, "group-hover")) return .group_hover;
        return null;
    }
};

/// One variant layer's visual properties (WP 5.5 first slice: colours,
/// opacity, border, shadow, radius, font). Layout utilities under a variant
/// are rejected until layers grow full cores.
pub const VariantLayer = struct {
    kind: VariantKind,
    background: ?Color = null,
    foreground: ?Color = null,
    border_color: ?Color = null,
    border_width: ?f32 = null,
    opacity: ?f32 = null,
    shadow: ?Shadow = null,
    radius: ?f32 = null,
    font_size: ?f32 = null,
    font_weight: ?FontWeight = null,
    background_token: ?ColorToken = null,
    foreground_token: ?ColorToken = null,
    border_color_token: ?ColorToken = null,
    font_family: ?[]const u8 = null,
};

/// Colour token names usable as `bg-primary`, `text-muted`, `border-line`…
pub const ColorToken = enum {
    primary,
    surface,
    background,
    foreground,
    muted,
    accent,
    danger,
    success,
    warning,
    line,

    pub fn fromName(name: []const u8) ?ColorToken {
        inline for (@typeInfo(ColorToken).@"enum".field_names) |field| {
            if (std.mem.eql(u8, field, name)) return @field(ColorToken, field);
        }
        return null;
    }
};

/// A theme: token values for colours, radii, spacing and font stacks
/// (WP 5.6 first slice: built-in light/dark; `theme.zon` loading is a later
/// slice). Resolution is allocation-free: themes are plain data.
pub const Theme = struct {
    primary: Color,
    surface: Color,
    background: Color,
    foreground: Color,
    muted: Color,
    accent: Color,
    danger: Color,
    success: Color,
    warning: Color,
    line: Color,
    radius_card: f32 = 12,
    radius_panel: f32 = 16,
    spacing_card: f32 = 16,
    spacing_section: f32 = 24,
    font_display: []const u8 = "system-ui",
    font_body: []const u8 = "system-ui",

    pub fn color(self: Theme, token: ColorToken) Color {
        return switch (token) {
            .primary => self.primary,
            .surface => self.surface,
            .background => self.background,
            .foreground => self.foreground,
            .muted => self.muted,
            .accent => self.accent,
            .danger => self.danger,
            .success => self.success,
            .warning => self.warning,
            .line => self.line,
        };
    }

    pub fn radius(self: Theme, key: []const u8) ?f32 {
        if (std.mem.eql(u8, key, "card")) return self.radius_card;
        if (std.mem.eql(u8, key, "panel")) return self.radius_panel;
        return null;
    }

    pub fn spacing(self: Theme, key: []const u8) ?f32 {
        if (std.mem.eql(u8, key, "card")) return self.spacing_card;
        if (std.mem.eql(u8, key, "section")) return self.spacing_section;
        return null;
    }

    pub fn fontStack(self: Theme, key: []const u8) ?[]const u8 {
        if (std.mem.eql(u8, key, "display")) return self.font_display;
        if (std.mem.eql(u8, key, "body")) return self.font_body;
        return null;
    }
};

fn themed(c: tables.Color) Color {
    return .{ .r = c.r, .g = c.g, .b = c.b, .a = c.a };
}

/// Partial theme override file (`theme.zon`): every field optional,
/// missing fields inherit from the base theme. Colors are zon structs,
/// e.g. `.primary = .{ .r = 217, .g = 70, .b = 239 }`.
pub const ThemeFile = struct {
    primary: ?Color = null,
    surface: ?Color = null,
    background: ?Color = null,
    foreground: ?Color = null,
    muted: ?Color = null,
    accent: ?Color = null,
    danger: ?Color = null,
    success: ?Color = null,
    warning: ?Color = null,
    line: ?Color = null,
    radius_card: ?f32 = null,
    radius_panel: ?f32 = null,
    spacing_card: ?f32 = null,
    spacing_section: ?f32 = null,
    font_display: ?[]const u8 = null,
    font_body: ?[]const u8 = null,

    pub fn theme(self: ThemeFile, base: Theme) Theme {
        var t = base;
        if (self.primary) |v| t.primary = v;
        if (self.surface) |v| t.surface = v;
        if (self.background) |v| t.background = v;
        if (self.foreground) |v| t.foreground = v;
        if (self.muted) |v| t.muted = v;
        if (self.accent) |v| t.accent = v;
        if (self.danger) |v| t.danger = v;
        if (self.success) |v| t.success = v;
        if (self.warning) |v| t.warning = v;
        if (self.line) |v| t.line = v;
        if (self.radius_card) |v| t.radius_card = v;
        if (self.radius_panel) |v| t.radius_panel = v;
        if (self.spacing_card) |v| t.spacing_card = v;
        if (self.spacing_section) |v| t.spacing_section = v;
        if (self.font_display) |v| t.font_display = v;
        if (self.font_body) |v| t.font_body = v;
        return t;
    }
};

/// Parse a `theme.zon` override over `base` (WP 5.6 depth). Unknown field
/// names are errors; malformed zon returns `error.ParseZon`. `a` must be
/// arena-backed: parsed strings (font stacks) borrow from it.
pub fn parseThemeZon(a: std.mem.Allocator, source: []const u8, base: Theme) !Theme {
    var diags: std.zon.parse.Diagnostics = undefined;
    const sentinel = try a.dupeSentinel(u8, source, 0);
    const file = std.zon.parse.fromSlice(ThemeFile, .{
        .gpa = a,
        .arena = a,
        .source = sentinel,
        .diagnostics = &diags,
    }) catch |e| return e;
    // Parsed strings borrow `a` (arena-style use expected by callers).
    return file.theme(base);
}

pub const lightTheme = Theme{
    .primary = themed(tables.palette.blue[5]),
    .surface = themed(tables.white),
    .background = themed(tables.palette.slate[1]),
    .foreground = themed(tables.palette.slate[9]),
    .muted = themed(tables.palette.gray[5]),
    .accent = themed(tables.palette.emerald[5]),
    .danger = themed(tables.palette.red[5]),
    .success = themed(tables.palette.green[5]),
    .warning = themed(tables.palette.yellow[5]),
    .line = themed(tables.palette.gray[3]),
};

pub const darkTheme = Theme{
    .primary = themed(tables.palette.blue[4]),
    .surface = themed(tables.palette.slate[9]),
    .background = themed(tables.palette.slate[10]),
    .foreground = themed(tables.white),
    .muted = themed(tables.palette.gray[4]),
    .accent = themed(tables.palette.emerald[4]),
    .danger = themed(tables.palette.red[4]),
    .success = themed(tables.palette.green[4]),
    .warning = themed(tables.palette.yellow[4]),
    .line = themed(tables.palette.slate[7]),
    .font_display = "system-ui",
    .font_body = "system-ui",
};

/// Named shipped themes (WP 8.12 gallery): sepia (warm light) and
/// high-contrast (pure black/white) alongside the default light/dark pair.
pub const sepiaTheme = Theme{
    .primary = themed(tables.palette.orange[6]),
    .surface = .{ .r = 250, .g = 242, .b = 226 },
    .background = .{ .r = 244, .g = 230, .b = 201 },
    .foreground = .{ .r = 59, .g = 44, .b = 27 },
    .muted = themed(tables.palette.stone[5]),
    .accent = themed(tables.palette.amber[6]),
    .danger = themed(tables.palette.red[6]),
    .success = themed(tables.palette.green[6]),
    .warning = themed(tables.palette.yellow[6]),
    .line = themed(tables.palette.stone[3]),
};

pub const contrastTheme = Theme{
    .primary = .{ .r = 0, .g = 0, .b = 255 },
    .surface = .{ .r = 255, .g = 255, .b = 255 },
    .background = .{ .r = 255, .g = 255, .b = 255 },
    .foreground = .{ .r = 0, .g = 0, .b = 0 },
    .muted = .{ .r = 40, .g = 40, .b = 40 },
    .accent = .{ .r = 0, .g = 110, .b = 0 },
    .danger = .{ .r = 200, .g = 0, .b = 0 },
    .success = .{ .r = 0, .g = 110, .b = 0 },
    .warning = .{ .r = 160, .g = 110, .b = 0 },
    .line = .{ .r = 0, .g = 0, .b = 0 },
};

pub const GalleryTheme = struct { name: []const u8, theme: Theme };
pub const theme_gallery = [_]GalleryTheme{
    .{ .name = "light", .theme = lightTheme },
    .{ .name = "dark", .theme = darkTheme },
    .{ .name = "sepia", .theme = sepiaTheme },
    .{ .name = "contrast", .theme = contrastTheme },
};

pub const Style = struct {
    background: ?Color = null,
    hover_background: ?Color = null,
    foreground: ?Color = null,
    padding: ?Spacing = null,
    margin: ?Spacing = null,
    radius: ?f32 = null,
    gap: ?f32 = null,
    width: ?Size = null,
    height: ?Size = null,
    min_width: ?Size = null,
    max_width: ?Size = null,
    min_height: ?Size = null,
    max_height: ?Size = null,
    font_size: ?f32 = null,
    font_weight: ?FontWeight = null,
    expand: ?Expand = null,
    align_items: ?Align = null,
    justify_content: ?Justify = null,
    flex_grow: ?f32 = null,
    direction: ?Direction = null,
    position: ?Position = null,
    top: ?f32 = null,
    right: ?f32 = null,
    bottom: ?f32 = null,
    left: ?f32 = null,
    z_index: ?i32 = null,
    opacity: ?f32 = null,
    border_width: ?f32 = null,
    border_color: ?Color = null,
    overflow: ?Overflow = null,
    overflow_x: ?Overflow = null,
    overflow_y: ?Overflow = null,
    shadow: ?Shadow = null,
    grid_cols: ?u32 = null,
    grid_rows: ?u32 = null,
    aspect_ratio: ?f32 = null,
    /// Variant layers in first-use order (WP 5.5). Fixed capacity: more
    /// than 8 distinct variants on one element is an error.
    layers: [8]?VariantLayer = @splat(null),
    /// `group` marker token: enables `group-hover:` on descendants (HTML).
    group: bool = false,
    /// Token indirection (WP 5.6): when set, backends resolve through the
    /// active theme instead of the baked-in colour above.
    background_token: ?ColorToken = null,
    foreground_token: ?ColorToken = null,
    border_color_token: ?ColorToken = null,
    font_family: ?[]const u8 = null,
};

/// Canonical backend-primitive options (WP 4.9, RFC-0003). Mirrored
/// field-for-field by `backend.Options` in the rt module (shape-audited).
pub const Options = struct {
    id_extra: ?usize = null,
    color_fill: ?Color = null,
    color_text: ?Color = null,
    padding: ?Spacing = null,
    margin: ?Spacing = null,
    radius: ?f32 = null,
    gap: ?f32 = null,
    expand: ?Expand = null,
    font_size: ?f32 = null,
    font_weight: ?u32 = null,
    width: ?Size = null,
    height: ?Size = null,
    min_width: ?Size = null,
    max_width: ?Size = null,
    min_height: ?Size = null,
    max_height: ?Size = null,
    placeholder: ?[]const u8 = null,
    align_items: ?Align = null,
    justify_content: ?Justify = null,
    flex_grow: ?f32 = null,
    direction: ?Direction = null,
    position: ?Position = null,
    top: ?f32 = null,
    right: ?f32 = null,
    bottom: ?f32 = null,
    left: ?f32 = null,
    z_index: ?i32 = null,
    opacity: ?f32 = null,
    border_width: ?f32 = null,
    border_color: ?Color = null,
    overflow: ?Overflow = null,
    overflow_x: ?Overflow = null,
    overflow_y: ?Overflow = null,
    shadow: ?Shadow = null,
    grid_cols: ?u32 = null,
    grid_rows: ?u32 = null,
    aspect_ratio: ?f32 = null,
    variants: []const VariantLayer = &.{},
    group: bool = false,
    color_fill_token: ?ColorToken = null,
    color_text_token: ?ColorToken = null,
    border_color_token: ?ColorToken = null,
    font_family: ?[]const u8 = null,
};

/// Merge `src` over `dst` field-wise (later wins), including variant layers.
/// The one merge implementation shared by the generator and `Cls.resolve`.
pub fn mergeStyle(dst: *Style, src: Style) void {
    if (src.background) |v| dst.background = v;
    if (src.hover_background) |v| dst.hover_background = v;
    if (src.foreground) |v| dst.foreground = v;
    if (src.padding) |v| dst.padding = v;
    if (src.margin) |v| dst.margin = v;
    if (src.radius) |v| dst.radius = v;
    if (src.gap) |v| dst.gap = v;
    if (src.width) |v| dst.width = v;
    if (src.height) |v| dst.height = v;
    if (src.min_width) |v| dst.min_width = v;
    if (src.max_width) |v| dst.max_width = v;
    if (src.min_height) |v| dst.min_height = v;
    if (src.max_height) |v| dst.max_height = v;
    if (src.font_size) |v| dst.font_size = v;
    if (src.font_weight) |v| dst.font_weight = v;
    if (src.expand) |v| dst.expand = v;
    if (src.align_items) |v| dst.align_items = v;
    if (src.justify_content) |v| dst.justify_content = v;
    if (src.flex_grow) |v| dst.flex_grow = v;
    if (src.direction) |v| dst.direction = v;
    if (src.position) |v| dst.position = v;
    if (src.top) |v| dst.top = v;
    if (src.right) |v| dst.right = v;
    if (src.bottom) |v| dst.bottom = v;
    if (src.left) |v| dst.left = v;
    if (src.z_index) |v| dst.z_index = v;
    if (src.opacity) |v| dst.opacity = v;
    if (src.border_width) |v| dst.border_width = v;
    if (src.border_color) |v| dst.border_color = v;
    if (src.overflow) |v| dst.overflow = v;
    if (src.overflow_x) |v| dst.overflow_x = v;
    if (src.overflow_y) |v| dst.overflow_y = v;
    if (src.shadow) |v| dst.shadow = v;
    if (src.grid_cols) |v| dst.grid_cols = v;
    if (src.grid_rows) |v| dst.grid_rows = v;
    if (src.aspect_ratio) |v| dst.aspect_ratio = v;
    if (src.background_token) |v| dst.background_token = v;
    if (src.foreground_token) |v| dst.foreground_token = v;
    if (src.border_color_token) |v| dst.border_color_token = v;
    if (src.font_family) |v| dst.font_family = v;
    if (src.group) dst.group = true;
    for (src.layers) |layer| {
        if (layer) |l| {
            var merged = false;
            for (&dst.layers) |*slot| {
                if (slot.*) |existing| {
                    if (existing.kind == l.kind) {
                        var m = existing;
                        if (l.background) |v| m.background = v;
                        if (l.foreground) |v| m.foreground = v;
                        if (l.border_color) |v| m.border_color = v;
                        if (l.border_width) |v| m.border_width = v;
                        if (l.opacity) |v| m.opacity = v;
                        if (l.shadow) |v| m.shadow = v;
                        if (l.radius) |v| m.radius = v;
                        if (l.font_size) |v| m.font_size = v;
                        if (l.font_weight) |v| m.font_weight = v;
                        if (l.background_token) |v| m.background_token = v;
                        if (l.foreground_token) |v| m.foreground_token = v;
                        if (l.border_color_token) |v| m.border_color_token = v;
                        if (l.font_family) |v| m.font_family = v;
                        slot.* = m;
                        merged = true;
                    }
                }
            }
            if (!merged) {
                for (&dst.layers) |*slot| {
                    if (slot.* == null) {
                        slot.* = l;
                        break;
                    }
                }
            }
        }
    }
}

/// One part of a dynamic class composition (WP 5.7). In generated views the
/// generator parses `zsx.cls(...)` syntax itself and emits equivalent
/// conditional assignments; this type is for hand-written adapter-level code.
pub const ClsPart = union(enum) {
    always: []const u8,
    when: struct { cond: bool, cls: []const u8 },
    either: struct { cond: bool, a: []const u8, b: []const u8 },
};

pub const Cls = struct {
    parts: []const ClsPart,

    pub fn resolve(self: Cls, theme: Theme) !Style {
        var out = Style{};
        for (self.parts) |part| {
            switch (part) {
                .always => |c| mergeStyle(&out, try parseClassesWithTheme(c, theme)),
                .when => |w| {
                    if (w.cond) mergeStyle(&out, try parseClassesWithTheme(w.cls, theme));
                },
                .either => |e| mergeStyle(&out, try parseClassesWithTheme(if (e.cond) e.a else e.b, theme)),
            }
        }
        return out;
    }
};

/// Build a dynamic class composition. Candidate strings are validated when
/// resolved (and, in generated views, at generation time).
pub fn cls(parts: []const ClsPart) Cls {
    return .{ .parts = parts };
}

/// Field-wise merge of two option sets: every non-null field of `src`
/// overwrites `dst` (empty variant slices and false flags do not). Used by
/// generated `zsx.cls` preludes (WP 5.7); generic over the concrete
/// `Options` type each adapter publishes.
pub fn mergeOptions(dst: anytype, src: @TypeOf(dst)) @TypeOf(dst) {
    const T = @TypeOf(dst);
    var out = dst;
    inline for (@typeInfo(T).@"struct".field_names, @typeInfo(T).@"struct".field_types) |field_name, field_type| {
        const fv = @field(src, field_name);
        if (comptime @typeInfo(field_type) == .optional) {
            if (fv) |v| @field(out, field_name) = v;
        } else if (comptime field_type == bool) {
            if (fv) @field(out, field_name) = true;
        } else if (comptime @typeInfo(field_type) == .pointer) {
            if (fv.len != 0) @field(out, field_name) = fv;
        }
    }
    // Token/rgb pairs are mutually exclusive: whichever the source sets
    // wins and clears the other side, so a later candidate colour cannot be
    // shadowed by an earlier token (or vice versa).
    if (comptime @hasField(T, "color_fill_token")) {
        if (src.color_fill != null) out.color_fill_token = null;
        if (src.color_fill_token != null) out.color_fill = null;
    }
    if (comptime @hasField(T, "color_text_token")) {
        if (src.color_text != null) out.color_text_token = null;
        if (src.color_text_token != null) out.color_text = null;
    }
    if (comptime @hasField(T, "border_color_token")) {
        if (src.border_color != null) out.border_color_token = null;
        if (src.border_color_token != null) out.border_color = null;
    }
    return out;
}

pub fn parseClasses(class: []const u8) !Style {
    return parseClassesWithTheme(class, lightTheme);
}

/// Resolve classes against an explicit theme (WP 5.6). `dark:` variant
/// layers always resolve against `darkTheme` regardless of `theme`.
pub fn parseClassesWithTheme(class: []const u8, theme: Theme) !Style {
    var s = Style{};
    var i: usize = 0;
    while (i < class.len) {
        while (i < class.len and class[i] == ' ') i += 1;
        if (i >= class.len) break;
        const start = i;
        while (i < class.len and class[i] != ' ') i += 1;
        try applyTokenFull(&s, class[start..i], theme);
    }
    return s;
}

/// Every built-in utility class, for editor completion and docs. Keep in sync
/// with `applyToken`; the test below fails if a token here is not resolvable.
pub const class_names = [_][]const u8{
    "bg-blue-500",    "bg-blue-600",     "bg-gray-100",     "bg-red-500",     "bg-green-500",
    "bg-yellow-500",  "bg-slate-100",    "bg-slate-500",    "bg-slate-900",   "bg-transparent",
    "text-white",     "text-black",      "text-gray-100",   "text-gray-300",  "text-gray-500",
    "text-gray-700",  "text-gray-900",   "text-red-500",    "text-green-500", "text-slate-500",
    "text-slate-900", "text-xs",         "text-sm",         "text-lg",        "text-xl",
    "text-2xl",       "text-3xl",        "font-bold",       "font-semibold",  "font-normal",
    "p-1",            "p-2",             "p-3",             "p-4",            "p-6",
    "p-8",            "px-2",            "px-3",            "px-4",           "px-6",
    "py-1",           "py-2",            "py-3",            "py-6",           "gap-1",
    "gap-2",          "gap-4",           "rounded-md",      "rounded-lg",     "rounded-full",
    // WP 5.4 surface (representative entries; full palette/scale resolve via tables)
    "bg-blue-300",    "bg-emerald-600",  "text-5xl",        "text-base",      "font-medium",
    "p-5",            "pt-2",            "pr-3",            "pb-4",           "pl-1",
    "m-4",            "mx-2",            "my-1",            "mt-3",           "mr-2",
    "mb-3",           "ml-2",            "w-full",          "w-1/2",          "w-auto",
    "h-16",           "min-w-48",        "max-w-96",        "min-h-24",       "max-h-full",
    "flex-row",       "flex-col",        "flex-1",          "grow",           "items-center",
    "items-stretch",  "justify-between", "justify-around",  "grid-cols-3",    "grid-rows-2",
    "rounded-sm",     "rounded-xl",      "rounded-2xl",     "border",         "border-2",
    "border-red-500", "shadow-sm",       "shadow-md",       "shadow-lg",      "opacity-50",
    "opacity-75",     "overflow-hidden", "overflow-x-auto", "absolute",       "relative",
    "inset-2",        "top-4",           "left-[13px]",     "z-10",           "aspect-video",
    "aspect-square",  "p-[13px]",        "bg-[#3b82f6]",
};

/// True when `token` resolves in the built-in class table. Single source of
/// truth for tooling: the checker asks the resolver that codegen actually
/// uses, so a warning here means a build error there, always.
pub fn isKnownClass(token: []const u8) bool {
    var s = Style{};
    applyTokenFull(&s, token, lightTheme) catch return false;
    return true;
}

pub const Suggestion = struct {
    text: []const u8,
    /// True when the suggestion rewrites the token into variant form
    /// (`hover-blue-500` → `hover:bg-blue-500`, `hovr:bg-blue-500` → `hover:bg-blue-500`).
    variant_hint: bool = false,
};

const variant_names = [_][]const u8{
    "hover", "focus", "active", "disabled", "focus-within", "group-hover",
    "dark",  "sm",    "md",     "lg",       "xl",           "first",
    "last",  "odd",   "even",
};

fn editDistance(a: []const u8, b: []const u8) usize {
    if (a.len > 63 or b.len > 63) return 1000;
    var prev: [64]usize = undefined;
    var curr: [64]usize = undefined;
    for (0..b.len + 1) |j| prev[j] = j;
    for (a, 1..) |ca, i| {
        curr[0] = i;
        for (b, 1..) |cb, j| {
            const cost: usize = if (ca == cb) 0 else 1;
            curr[j] = @min(@min(prev[j] + 1, curr[j - 1] + 1), prev[j - 1] + cost);
        }
        @memcpy(prev[0 .. b.len + 1], curr[0 .. b.len + 1]);
    }
    return prev[b.len];
}

/// Nearest known class within edit distance 2 (3 for long tokens), plus
/// variant-form hints (WP 5.10). Returns null when nothing is close enough —
/// a far-fetched suggestion is worse than none.
pub fn suggestClass(a: std.mem.Allocator, token: []const u8) !?Suggestion {
    if (token.len == 0 or token.len > 63) return null;
    const max_dist: usize = if (token.len >= 10) 3 else 2;

    // Variant forms first: `hovr:bg-blue-500`, `hover-blue-500`, `hover-blue500`…
    if (std.mem.indexOfScalar(u8, token, ':')) |colon| {
        const vname = token[0..colon];
        const util = token[colon + 1 ..];
        const util_known = isKnownClass(util);
        var best_variant: ?[]const u8 = null;
        var best_d: usize = 1000;
        for (variant_names) |v| {
            const d = editDistance(vname, v);
            if (d < best_d) {
                best_d = d;
                best_variant = v;
            }
        }
        if (best_variant) |bv| {
            if (best_d <= 2 and util_known) {
                return .{ .text = try std.fmt.allocPrint(a, "{s}:{s}", .{ bv, util }), .variant_hint = true };
            }
            if (best_d == 0) {
                if (try suggestClass(a, util)) |inner| {
                    if (inner.variant_hint) return inner;
                    return .{ .text = try std.fmt.allocPrint(a, "{s}:{s}", .{ bv, inner.text }), .variant_hint = true };
                }
            }
        }
        return null;
    }
    for (variant_names) |v| {
        if (std.mem.startsWith(u8, token, v) and token.len > v.len and token[v.len] == '-') {
            const rest = token[v.len + 1 ..];
            if (isKnownClass(rest)) {
                return .{ .text = try std.fmt.allocPrint(a, "{s}:{s}", .{ v, rest }), .variant_hint = true };
            }
            const prefixed = try std.fmt.allocPrint(a, "bg-{s}", .{rest});
            defer a.free(prefixed);
            if (isKnownClass(prefixed)) {
                return .{ .text = try std.fmt.allocPrint(a, "{s}:{s}", .{ v, prefixed }), .variant_hint = true };
            }
        }
    }

    var best: ?[]const u8 = null;
    var best_d: usize = max_dist + 1;
    const consider = struct {
        fn f(a_: std.mem.Allocator, token_: []const u8, cand: []const u8, best_: *?[]const u8, best_d_: *usize) !void {
            // Length-diff lower bound: candidates that cannot beat the
            // current best skip the O(L^2) distance entirely (audit:
            // suggestClass was ~300x a class parse, dominated by this).
            const len_diff = if (cand.len > token_.len) cand.len - token_.len else token_.len - cand.len;
            if (len_diff >= best_d_.*) return;
            const d = editDistance(token_, cand);
            if (d < best_d_.*) {
                best_d_.* = d;
                best_.* = try a_.dupe(u8, cand);
            }
        }
    }.f;
    for (class_names) |cand| try consider(a, token, cand, &best, &best_d);
    // Full palette candidates: bg-<hue>-<shade>, text-<hue>-<shade>.
    // Stack-buffer formatted (no per-candidate allocation).
    inline for (@typeInfo(tables.palette).@"struct".field_names) |hue| {
        for (tables.shade_steps) |shade| {
            for ([_][]const u8{ "bg-", "text-" }) |prefix| {
                var buf: [48]u8 = undefined;
                const cand = std.fmt.bufPrint(&buf, "{s}{s}-{d}", .{ prefix, hue, shade }) catch continue;
                try consider(a, token, cand, &best, &best_d);
            }
        }
    }
    // Spacing-scale families.
    for (tables.spacing_steps) |step| {
        for ([_][]const u8{ "p-", "px-", "py-", "pt-", "pr-", "pb-", "pl-", "m-", "mx-", "my-", "mt-", "mr-", "mb-", "ml-", "gap-", "w-", "h-", "min-w-", "max-w-", "min-h-", "max-h-" }) |prefix| {
            var buf: [48]u8 = undefined;
            const cand = std.fmt.bufPrint(&buf, "{s}{s}", .{ prefix, step.key }) catch continue;
            try consider(a, token, cand, &best, &best_d);
        }
    }
    if (best) |b| return .{ .text = b };
    return null;
}

fn toColor(c: tables.Color) Color {
    return .{ .r = c.r, .g = c.g, .b = c.b, .a = c.a };
}

fn paletteColor(hue: []const u8, shade: u16) ?tables.Color {
    const idx: usize = for (tables.shade_steps, 0..) |s, i| {
        if (s == shade) break i;
    } else return null;
    const P = tables.palette;
    if (std.mem.eql(u8, hue, "slate")) return P.slate[idx];
    if (std.mem.eql(u8, hue, "gray")) return P.gray[idx];
    if (std.mem.eql(u8, hue, "zinc")) return P.zinc[idx];
    if (std.mem.eql(u8, hue, "neutral")) return P.neutral[idx];
    if (std.mem.eql(u8, hue, "stone")) return P.stone[idx];
    if (std.mem.eql(u8, hue, "red")) return P.red[idx];
    if (std.mem.eql(u8, hue, "orange")) return P.orange[idx];
    if (std.mem.eql(u8, hue, "amber")) return P.amber[idx];
    if (std.mem.eql(u8, hue, "yellow")) return P.yellow[idx];
    if (std.mem.eql(u8, hue, "lime")) return P.lime[idx];
    if (std.mem.eql(u8, hue, "green")) return P.green[idx];
    if (std.mem.eql(u8, hue, "emerald")) return P.emerald[idx];
    if (std.mem.eql(u8, hue, "teal")) return P.teal[idx];
    if (std.mem.eql(u8, hue, "cyan")) return P.cyan[idx];
    if (std.mem.eql(u8, hue, "sky")) return P.sky[idx];
    if (std.mem.eql(u8, hue, "blue")) return P.blue[idx];
    if (std.mem.eql(u8, hue, "indigo")) return P.indigo[idx];
    if (std.mem.eql(u8, hue, "violet")) return P.violet[idx];
    if (std.mem.eql(u8, hue, "purple")) return P.purple[idx];
    if (std.mem.eql(u8, hue, "fuchsia")) return P.fuchsia[idx];
    if (std.mem.eql(u8, hue, "pink")) return P.pink[idx];
    if (std.mem.eql(u8, hue, "rose")) return P.rose[idx];
    return null;
}

/// Split `<hue>-<shade>` (last dash) into parts.
fn splitHueShade(rest: []const u8) ?struct { hue: []const u8, shade: u16 } {
    const dash = std.mem.lastIndexOfScalar(u8, rest, '-') orelse return null;
    const shade = std.fmt.parseInt(u16, rest[dash + 1 ..], 10) catch return null;
    return .{ .hue = rest[0..dash], .shade = shade };
}

fn spacingPx(key: []const u8) ?f32 {
    for (tables.spacing_steps) |s| if (std.mem.eql(u8, s.key, key)) return s.px;
    return null;
}

fn eqlAny(v: []const u8, set: []const []const u8) bool {
    for (set) |s| if (std.mem.eql(u8, v, s)) return true;
    return false;
}

/// Arbitrary value inside `[...]`: `<number>px`, `<number>rem`, `<number>%`,
/// or `#rrggbb` / `#rrggbbaa`. Returns null for anything else.
const Arbitrary = union(enum) { px: f32, percent: f32, color: Color };
fn parseArbitrary(key: []const u8) ?Arbitrary {
    if (key.len < 3 or key[0] != '[' or key[key.len - 1] != ']') return null;
    const inner = key[1 .. key.len - 1];
    if (inner.len == 0) return null;
    if (inner[0] == '#') {
        const hex = inner[1..];
        if (hex.len != 6 and hex.len != 8) return null;
        const byte = struct {
            fn f(h: []const u8) ?u8 {
                return std.fmt.parseInt(u8, h, 16) catch null;
            }
        }.f;
        return .{ .color = .{
            .r = byte(hex[0..2]) orelse return null,
            .g = byte(hex[2..4]) orelse return null,
            .b = byte(hex[4..6]) orelse return null,
            .a = if (hex.len == 8) (byte(hex[6..8]) orelse return null) else 255,
        } };
    }
    if (std.mem.endsWith(u8, inner, "rem")) {
        const n = std.fmt.parseFloat(f32, inner[0 .. inner.len - 3]) catch return null;
        return .{ .px = n * 16.0 };
    }
    if (std.mem.endsWith(u8, inner, "px")) {
        const n = std.fmt.parseFloat(f32, inner[0 .. inner.len - 2]) catch return null;
        return .{ .px = n };
    }
    if (std.mem.endsWith(u8, inner, "%")) {
        const n = std.fmt.parseFloat(f32, inner[0 .. inner.len - 1]) catch return null;
        return .{ .percent = n };
    }
    return null;
}

fn spacingValue(key: []const u8, theme: Theme) ?f32 {
    if (parseArbitrary(key)) |a| return switch (a) {
        .px => |v| v,
        else => null,
    };
    if (theme.spacing(key)) |v| return v;
    return spacingPx(key);
}

fn sizeValue(key: []const u8, theme: Theme) ?Size {
    const E = std.mem.eql;
    if (E(u8, key, "auto")) return .auto;
    if (E(u8, key, "full")) return .{ .percent = 100 };
    if (E(u8, key, "1/2")) return .{ .percent = 50 };
    if (E(u8, key, "1/3")) return .{ .percent = 33.333 };
    if (E(u8, key, "2/3")) return .{ .percent = 66.667 };
    if (E(u8, key, "1/4")) return .{ .percent = 25 };
    if (E(u8, key, "3/4")) return .{ .percent = 75 };
    if (parseArbitrary(key)) |a| return switch (a) {
        .px => |v| .{ .px = v },
        .percent => |v| .{ .percent = v },
        .color => null,
    };
    if (theme.spacing(key)) |px| return .{ .px = px };
    if (spacingPx(key)) |px| return .{ .px = px };
    return null;
}

const ColorValue = struct { color: Color, token: ?ColorToken = null };

fn colorValue(rest: []const u8, theme: Theme) ?ColorValue {
    const E = std.mem.eql;
    if (ColorToken.fromName(rest)) |tok| return .{ .color = theme.color(tok), .token = tok };
    if (E(u8, rest, "white")) return .{ .color = .{ .r = 255, .g = 255, .b = 255 } };
    if (E(u8, rest, "black")) return .{ .color = .{ .r = 0, .g = 0, .b = 0 } };
    if (E(u8, rest, "transparent")) return .{ .color = .{ .r = 0, .g = 0, .b = 0, .a = 0 } };
    if (parseArbitrary(rest)) |a| return switch (a) {
        .color => |c| .{ .color = c },
        else => null,
    };
    if (splitHueShade(rest)) |hs| {
        if (paletteColor(hs.hue, hs.shade)) |c| return .{ .color = toColor(c) };
    }
    return null;
}

fn setEdges(cur: ?Spacing, x: ?f32, y: ?f32, left: ?f32, right: ?f32, top: ?f32, bottom: ?f32) Spacing {
    const c = cur orelse Spacing{};
    return .{
        .x = x orelse c.x,
        .y = y orelse c.y,
        .w = right orelse left orelse x orelse c.w,
        .h = bottom orelse top orelse y orelse c.h,
    };
}

/// Split `variant:utility` tokens (WP 5.5 first slice: at most one variant
/// per token; stacking like `hover:dark:` is reserved by RFC-0003 and lands
/// with full-core layers). Variant utilities apply to a scratch style and
/// their visual fields merge into the element's layer for that variant.
fn applyTokenFull(s: *Style, token: []const u8, theme: Theme) !void {
    const colon = std.mem.indexOfScalar(u8, token, ':') orelse {
        try applyToken(s, token, theme);
        return;
    };
    if (std.mem.indexOfScalar(u8, token[colon + 1 ..], ':') != null) return error.ZsxUnknownClass; // stacking: later slice
    const kind = VariantKind.fromName(token[0..colon]) orelse return error.ZsxUnknownClass;
    var tmp = Style{};
    try applyToken(&tmp, token[colon + 1 ..], if (kind == .dark) darkTheme else theme);
    // Visual subset only in this slice.
    if (tmp.padding != null or tmp.margin != null or tmp.gap != null or
        tmp.width != null or tmp.height != null or tmp.min_width != null or tmp.max_width != null or
        tmp.min_height != null or tmp.max_height != null or tmp.expand != null or
        tmp.align_items != null or tmp.justify_content != null or tmp.flex_grow != null or
        tmp.direction != null or tmp.position != null or tmp.top != null or tmp.right != null or
        tmp.bottom != null or tmp.left != null or tmp.z_index != null or
        tmp.overflow != null or tmp.overflow_x != null or tmp.overflow_y != null or
        tmp.grid_cols != null or tmp.grid_rows != null or tmp.aspect_ratio != null or tmp.group)
    {
        return error.ZsxUnknownClass;
    }
    var slot: ?usize = null;
    for (s.layers, 0..) |layer, i| {
        if (layer) |l| {
            if (l.kind == kind) slot = i;
        }
    }
    if (slot == null) {
        for (s.layers, 0..) |layer, i| {
            if (layer == null) {
                slot = i;
                break;
            }
        }
    }
    const idx = slot orelse return error.ZsxUnknownClass;
    var layer = s.layers[idx] orelse VariantLayer{ .kind = kind };
    if (tmp.background) |v| layer.background = v;
    if (tmp.hover_background) |v| {
        if (layer.background == null) layer.background = v;
    }
    if (tmp.foreground) |v| layer.foreground = v;
    if (tmp.border_color) |v| layer.border_color = v;
    if (tmp.border_width) |v| layer.border_width = v;
    if (tmp.opacity) |v| layer.opacity = v;
    if (tmp.shadow) |v| layer.shadow = v;
    if (tmp.radius) |v| layer.radius = v;
    if (tmp.font_size) |v| layer.font_size = v;
    if (tmp.font_weight) |v| layer.font_weight = v;
    if (tmp.background_token) |v| layer.background_token = v;
    if (tmp.foreground_token) |v| layer.foreground_token = v;
    if (tmp.border_color_token) |v| layer.border_color_token = v;
    if (tmp.font_family) |v| layer.font_family = v;
    s.layers[idx] = layer;
}

fn applyToken(s: *Style, token: []const u8, theme: Theme) !void {
    const E = std.mem.eql;
    if (token.len == 0) return;
    if (E(u8, token, "group")) {
        s.group = true;
        return;
    }

    // --- Colours -----------------------------------------------------------
    if (std.mem.startsWith(u8, token, "bg-")) {
        const rest = token[3..];
        if (E(u8, rest, "blue-600")) {
            // Legacy pre-RFC-0003 quirk: bg-blue-600 meant hover background.
            // WP 5.5 replaces this with hover:bg-blue-600 via `zsx migrate`.
            s.hover_background = toColor(paletteColor("blue", 600).?);
            return;
        }
        if (colorValue(rest, theme)) |cv| {
            s.background = cv.color;
            s.background_token = cv.token;
            return;
        }
        return error.ZsxUnknownClass;
    }
    if (std.mem.startsWith(u8, token, "border-") and !std.mem.startsWith(u8, token, "border-x") and !std.mem.startsWith(u8, token, "border-y")) {
        const rest = token[7..];
        // Widths: border, border-0/2/4/8 (bare `border` handled below).
        if (E(u8, rest, "0") or E(u8, rest, "2") or E(u8, rest, "4") or E(u8, rest, "8")) {
            s.border_width = try parseNumeric(rest);
            return;
        }
        if (colorValue(rest, theme)) |cv| {
            s.border_color = cv.color;
            s.border_color_token = cv.token;
            return;
        }
        return error.ZsxUnknownClass;
    }
    if (E(u8, token, "border")) {
        s.border_width = 1;
        return;
    }
    if (std.mem.startsWith(u8, token, "text-")) {
        const rest = token[5..];
        for (tables.font_sizes) |fs| {
            if (std.mem.eql(u8, rest, fs.key)) {
                s.font_size = fs.px;
                return;
            }
        }
        if (colorValue(rest, theme)) |cv| {
            s.foreground = cv.color;
            s.foreground_token = cv.token;
            return;
        }
        return error.ZsxUnknownClass;
    }

    // --- Sizing ------------------------------------------------------------
    if (std.mem.startsWith(u8, token, "min-w-")) {
        s.min_width = sizeValue(token[6..], theme) orelse return error.ZsxUnknownClass;
        return;
    }
    if (std.mem.startsWith(u8, token, "max-w-")) {
        s.max_width = sizeValue(token[6..], theme) orelse return error.ZsxUnknownClass;
        return;
    }
    if (std.mem.startsWith(u8, token, "min-h-")) {
        s.min_height = sizeValue(token[6..], theme) orelse return error.ZsxUnknownClass;
        return;
    }
    if (std.mem.startsWith(u8, token, "max-h-")) {
        s.max_height = sizeValue(token[6..], theme) orelse return error.ZsxUnknownClass;
        return;
    }
    if (std.mem.startsWith(u8, token, "w-")) {
        s.width = sizeValue(token[2..], theme) orelse return error.ZsxUnknownClass;
        return;
    }
    if (std.mem.startsWith(u8, token, "h-")) {
        s.height = sizeValue(token[2..], theme) orelse return error.ZsxUnknownClass;
        return;
    }
    if (std.mem.startsWith(u8, token, "aspect-")) {
        const rest = token[7..];
        if (E(u8, rest, "square")) {
            s.aspect_ratio = 1;
        } else if (E(u8, rest, "video")) {
            s.aspect_ratio = 16.0 / 9.0;
        } else {
            const slash = std.mem.indexOfScalar(u8, rest, '/') orelse return error.ZsxUnknownClass;
            const a = std.fmt.parseFloat(f32, rest[0..slash]) catch return error.ZsxUnknownClass;
            const b = std.fmt.parseFloat(f32, rest[slash + 1 ..]) catch return error.ZsxUnknownClass;
            if (b == 0) return error.ZsxUnknownClass;
            s.aspect_ratio = a / b;
        }
        return;
    }

    // --- Spacing: padding & margin -----------------------------------------
    if (try spacingToken(s, token, true, theme)) return;
    if (try spacingToken(s, token, false, theme)) return;

    if (std.mem.startsWith(u8, token, "gap-")) {
        s.gap = spacingValue(token[4..], theme) orelse return error.ZsxUnknownClass;
        return;
    }

    // --- Typography ----------------------------------------------------------
    if (std.mem.startsWith(u8, token, "font-")) {
        const rest = token[5..];
        if (E(u8, rest, "bold")) {
            s.font_weight = .bold;
        } else if (E(u8, rest, "semibold")) {
            s.font_weight = .semibold;
        } else if (E(u8, rest, "medium")) {
            s.font_weight = .medium;
        } else if (E(u8, rest, "normal")) {
            s.font_weight = .regular;
        } else if (theme.fontStack(rest)) |stack| {
            s.font_family = stack;
        } else return error.ZsxUnknownClass;
        return;
    }

    // --- Flex ----------------------------------------------------------------
    if (E(u8, token, "flex-row")) {
        s.direction = .row;
        return;
    }
    if (E(u8, token, "flex-col")) {
        s.direction = .column;
        return;
    }
    if (E(u8, token, "flex-1") or E(u8, token, "grow")) {
        s.flex_grow = 1;
        return;
    }
    if (std.mem.startsWith(u8, token, "items-")) {
        const rest = token[6..];
        if (E(u8, rest, "start")) {
            s.align_items = .start;
        } else if (E(u8, rest, "center")) {
            s.align_items = .center;
        } else if (E(u8, rest, "end")) {
            s.align_items = .end;
        } else if (E(u8, rest, "stretch")) {
            s.align_items = .stretch;
        } else return error.ZsxUnknownClass;
        return;
    }
    if (std.mem.startsWith(u8, token, "justify-")) {
        const rest = token[8..];
        if (E(u8, rest, "start")) {
            s.justify_content = .start;
        } else if (E(u8, rest, "center")) {
            s.justify_content = .center;
        } else if (E(u8, rest, "end")) {
            s.justify_content = .end;
        } else if (E(u8, rest, "between")) {
            s.justify_content = .space_between;
        } else if (E(u8, rest, "around")) {
            s.justify_content = .space_around;
        } else return error.ZsxUnknownClass;
        return;
    }

    // --- Grid ------------------------------------------------------------------
    if (std.mem.startsWith(u8, token, "grid-cols-")) {
        const n = std.fmt.parseInt(u32, token[10..], 10) catch return error.ZsxUnknownClass;
        if (n == 0 or n > 12) return error.ZsxUnknownClass;
        s.grid_cols = n;
        return;
    }
    if (std.mem.startsWith(u8, token, "grid-rows-")) {
        const n = std.fmt.parseInt(u32, token[10..], 10) catch return error.ZsxUnknownClass;
        if (n == 0 or n > 12) return error.ZsxUnknownClass;
        s.grid_rows = n;
        return;
    }
    if (E(u8, token, "grid")) return; // display marker; cols/rows carry the data

    // --- Radius / shadow / opacity / overflow ----------------------------------
    if (E(u8, token, "rounded")) {
        s.radius = 4;
        return;
    }
    if (std.mem.startsWith(u8, token, "rounded-")) {
        const key = token[8..];
        if (theme.radius(key)) |r| {
            s.radius = r;
            return;
        }
        for (tables.radii) |r| {
            if (std.mem.eql(u8, key, r.key)) {
                s.radius = r.px;
                return;
            }
        }
        return error.ZsxUnknownClass;
    }
    if (std.mem.startsWith(u8, token, "shadow")) {
        const key = if (token.len == 6) "none" else token[7..];
        for (tables.shadows) |sh| {
            if (std.mem.eql(u8, key, sh.key)) {
                s.shadow = .{ .offset_y = sh.shadow.offset_y, .blur = sh.shadow.blur, .spread = sh.shadow.spread, .alpha = sh.shadow.alpha };
                return;
            }
        }
        return error.ZsxUnknownClass;
    }
    if (std.mem.startsWith(u8, token, "opacity-")) {
        const n = std.fmt.parseFloat(f32, token[8..]) catch return error.ZsxUnknownClass;
        if (n < 0 or n > 100) return error.ZsxUnknownClass;
        s.opacity = n / 100.0;
        return;
    }
    if (std.mem.startsWith(u8, token, "overflow-x-") or std.mem.startsWith(u8, token, "overflow-y-") or std.mem.startsWith(u8, token, "overflow-")) {
        const axis: u8 = if (std.mem.startsWith(u8, token, "overflow-x-")) 'x' else if (std.mem.startsWith(u8, token, "overflow-y-")) 'y' else 0;
        const rest = token[if (axis == 0) 9 else 11..];
        const val: Overflow = if (E(u8, rest, "visible")) .visible else if (E(u8, rest, "hidden")) .hidden else if (E(u8, rest, "auto")) .auto else if (E(u8, rest, "scroll")) .scroll else return error.ZsxUnknownClass;
        if (axis == 'x') s.overflow_x = val else if (axis == 'y') s.overflow_y = val else s.overflow = val;
        return;
    }

    // --- Position ----------------------------------------------------------------
    if (E(u8, token, "static")) {
        s.position = .static;
        return;
    }
    if (E(u8, token, "relative")) {
        s.position = .relative;
        return;
    }
    if (E(u8, token, "absolute")) {
        s.position = .absolute;
        return;
    }
    if (std.mem.startsWith(u8, token, "inset-")) {
        const v = spacingValue(token[6..], theme) orelse return error.ZsxUnknownClass;
        s.top = v;
        s.right = v;
        s.bottom = v;
        s.left = v;
        return;
    }
    inline for (.{ .{ "top-", "top" }, .{ "right-", "right" }, .{ "bottom-", "bottom" }, .{ "left-", "left" } }) |pair| {
        if (std.mem.startsWith(u8, token, pair[0])) {
            const v = spacingValue(token[pair[0].len..], theme) orelse return error.ZsxUnknownClass;
            @field(s, pair[1]) = v;
            return;
        }
    }
    if (std.mem.startsWith(u8, token, "z-")) {
        const rest = token[2..];
        if (parseArbitrary(rest)) |a| {
            if (a == .percent) return error.ZsxUnknownClass;
            if (a == .px) {
                s.z_index = @intFromFloat(a.px);
                return;
            }
            return error.ZsxUnknownClass;
        }
        s.z_index = std.fmt.parseInt(i32, rest, 10) catch return error.ZsxUnknownClass;
        return;
    }

    // --- Display -------------------------------------------------------------------
    if (E(u8, token, "hidden") or E(u8, token, "block") or E(u8, token, "flex")) {
        // Display utilities are layout hints the element tag already decides
        // (column/row/text); accepted as no-ops for compatibility.
        return;
    }

    return error.ZsxUnknownClass;
}

/// Handle padding (`p*`, is_padding=true) and margin (`m*`, false) tokens.
/// Returns true when the token was a spacing token (valid or not — invalid
/// spacing-shaped tokens are errors, reported by the caller via `!void`).
fn spacingToken(s: *Style, token: []const u8, is_padding: bool, theme: Theme) !bool {
    const base: u8 = if (is_padding) 'p' else 'm';
    if (token.len < 2 or token[0] != base) return false;
    // Determine the axis selector after the base letter.
    var axis: u8 = 0; // 0=all, x, y, t, r, b, l
    var key_off: usize = 2;
    if (token.len > 2 and token[1] != '-') {
        axis = token[1];
        if (axis != 'x' and axis != 'y' and axis != 't' and axis != 'r' and axis != 'b' and axis != 'l') return false;
        key_off = 3;
    }
    if (token.len <= key_off or token[key_off - 1] != '-') return false;
    const key = token[key_off..];
    const v = spacingValue(key, theme) orelse return error.ZsxUnknownClass;
    const cur = if (is_padding) s.padding else s.margin;
    const upd = setEdges(cur, if (axis == 0 or axis == 'x') v else null, if (axis == 0 or axis == 'y') v else null, if (axis == 'l') v else null, if (axis == 'r') v else null, if (axis == 't') v else null, if (axis == 'b') v else null);
    if (is_padding) s.padding = upd else s.margin = upd;
    return true;
}

pub fn parseNumeric(s: []const u8) !f32 {
    if (s.len == 0) return error.ZsxParseError;
    var r: f32 = 0;
    for (s) |ch| {
        if (ch < '0' or ch > '9') return error.ZsxParseError;
        r = r * 10.0 + @as(f32, @floatFromInt(ch - '0'));
    }
    return r;
}

/// Resolver facade for component code: both entry points are
/// comptime-evaluable, so components resolve classes at compile time.
pub const DefaultResolver = struct {
    pub fn parseClasses(class: []const u8) !Style {
        return Self.parseClasses(class);
    }
    pub fn parseNumeric(s: []const u8) !f32 {
        return Self.parseNumeric(s);
    }
};

test "style: every advertised class resolves" {
    for (class_names) |name| {
        try std.testing.expect(isKnownClass(name));
    }
}

test "style: bg-blue-500 maps from generated palette" {
    const s = comptime try parseClasses("bg-blue-500");
    try std.testing.expectEqual(@as(u8, 59), s.background.?.r);
    try std.testing.expectEqual(@as(u8, 246), s.background.?.b);
}

test "style: px/py merge into padding sub-properties" {
    const s = comptime try parseClasses("px-4 py-2");
    try std.testing.expectEqual(@as(f32, 16), s.padding.?.x);
    try std.testing.expectEqual(@as(f32, 8), s.padding.?.y);
}

test "style: unknown class errors" {
    try std.testing.expectError(error.ZsxUnknownClass, parseClasses("bg-nonexistent-class"));
    try std.testing.expectError(error.ZsxUnknownClass, parseClasses("bg-blue-999"));
    try std.testing.expectError(error.ZsxUnknownClass, parseClasses("p-99"));
}

test "style: legacy bg-blue-600 hover background preserved" {
    const s = try parseClasses("bg-blue-600");
    try std.testing.expectEqual(@as(u8, 37), s.hover_background.?.r);
    try std.testing.expect(s.background == null);
}

test "style: parseNumeric parses digits" {
    try std.testing.expectEqual(@as(f32, 16), comptime parseNumeric("16"));
    try std.testing.expectEqual(@as(f32, 0), comptime parseNumeric("0"));
    try std.testing.expectError(error.ZsxParseError, parseNumeric("1x"));
}

test "style: WP 5.4 families resolve (margin/size/flex/grid/border/shadow/position)" {
    const s = try parseClasses("m-4 mx-2 mt-1 w-full max-w-96 h-16 min-h-24 flex-row items-center justify-between flex-1 grid-cols-3 border-2 border-red-500 shadow-md opacity-50 overflow-hidden absolute top-4 left-[13px] z-10 aspect-video rounded-xl bg-blue-300 text-5xl font-medium p-[13px] bg-[#3b82f6]");
    try std.testing.expectEqual(@as(f32, 8), s.margin.?.x);
    try std.testing.expectEqual(@as(f32, 4), s.margin.?.y);
    try std.testing.expectEqual(Size{ .percent = 100 }, s.width.?);
    try std.testing.expectEqual(@as(f32, 384), s.max_width.?.px);
    try std.testing.expectEqual(@as(f32, 64), s.height.?.px);
    try std.testing.expectEqual(@as(f32, 96), s.min_height.?.px);
    try std.testing.expectEqual(Direction.row, s.direction.?);
    try std.testing.expectEqual(Align.center, s.align_items.?);
    try std.testing.expectEqual(Justify.space_between, s.justify_content.?);
    try std.testing.expectEqual(@as(f32, 1), s.flex_grow.?);
    try std.testing.expectEqual(@as(u32, 3), s.grid_cols.?);
    try std.testing.expectEqual(@as(f32, 2), s.border_width.?);
    try std.testing.expectEqual(@as(u8, 239), s.border_color.?.r);
    try std.testing.expectEqual(@as(u8, 26), s.shadow.?.alpha);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), s.opacity.?, 0.001);
    try std.testing.expectEqual(Overflow.hidden, s.overflow.?);
    try std.testing.expectEqual(Position.absolute, s.position.?);
    try std.testing.expectEqual(@as(f32, 16), s.top.?);
    try std.testing.expectEqual(@as(f32, 13), s.left.?);
    try std.testing.expectEqual(@as(i32, 10), s.z_index.?);
    try std.testing.expectApproxEqAbs(@as(f32, 16.0 / 9.0), s.aspect_ratio.?, 0.001);
    try std.testing.expectEqual(@as(f32, 12), s.radius.?);
    // bg-[#3b82f6] is last, so it wins over bg-blue-300 (same RGB here anyway).
    try std.testing.expectEqual(@as(u8, 59), s.background.?.r);
    try std.testing.expectEqual(@as(u8, 246), s.background.?.b);
    try std.testing.expectEqual(@as(f32, 36), s.font_size.?);
    try std.testing.expectEqual(FontWeight.medium, s.font_weight.?);
    try std.testing.expectEqual(@as(f32, 13), s.padding.?.x);
}

test "style: variant layers (WP 5.5)" {
    const s = try parseClasses("bg-blue-500 hover:bg-blue-600 hover:opacity-75 dark:bg-slate-900 group");
    try std.testing.expect(s.group);
    try std.testing.expectEqual(@as(u8, 59), s.background.?.r);
    var hover: ?VariantLayer = null;
    var dark: ?VariantLayer = null;
    for (s.layers) |l| {
        if (l) |layer| {
            if (layer.kind == .hover) hover = layer;
            if (layer.kind == .dark) dark = layer;
        }
    }
    try std.testing.expectEqual(@as(u8, 37), hover.?.background.?.r);
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), hover.?.opacity.?, 0.001);
    try std.testing.expectEqual(@as(u8, 15), dark.?.background.?.r);

    // Stacking and non-visual utilities under variants are slice-1 errors.
    try std.testing.expectError(error.ZsxUnknownClass, parseClasses("hover:dark:bg-blue-500"));
    try std.testing.expectError(error.ZsxUnknownClass, parseClasses("hover:p-4"));
    try std.testing.expectError(error.ZsxUnknownClass, parseClasses("bogus:bg-blue-500"));
    try std.testing.expectError(error.ZsxUnknownClass, parseClasses("hover:hover:bg-blue-500"));
}

test "style: theme tokens resolve light and dark (WP 5.6)" {
    const light = try parseClasses("bg-primary text-foreground rounded-card p-card font-display");
    try std.testing.expectEqual(lightTheme.color(.primary), light.background.?);
    try std.testing.expectEqual(@as(?ColorToken, .primary), light.background_token);
    try std.testing.expectEqual(@as(f32, 12), light.radius.?);
    try std.testing.expectEqual(@as(f32, 16), light.padding.?.x);
    try std.testing.expectEqualStrings("system-ui", light.font_family.?);

    const dark = try parseClassesWithTheme("bg-primary", darkTheme);
    try std.testing.expectEqual(darkTheme.color(.primary), dark.background.?);
    try std.testing.expect(!std.meta.eql(light.background.?, dark.background.?));

    // dark: layers resolve against the dark theme even in a light parse.
    const layered = try parseClasses("bg-primary dark:bg-primary");
    var dark_layer: ?VariantLayer = null;
    for (layered.layers) |l| if (l) |layer| {
        if (layer.kind == .dark) dark_layer = layer;
    };
    try std.testing.expectEqual(darkTheme.color(.primary), dark_layer.?.background.?);
    try std.testing.expectEqual(@as(?ColorToken, .primary), dark_layer.?.background_token);
}

test "style: suggestClass finds near misses and variant forms (WP 5.10)" {
    try std.testing.expectEqualStrings("bg-blue-500", (try suggestClass(std.testing.allocator, "bg-blu-500")).?.text);
    try std.testing.expectEqualStrings("bg-blue-500", (try suggestClass(std.testing.allocator, "bg-blue-5000")).?.text);
    try std.testing.expectEqualStrings("p-4", (try suggestClass(std.testing.allocator, "p-44")).?.text);
    const v1 = (try suggestClass(std.testing.allocator, "hover-blue-500")).?;
    try std.testing.expect(v1.variant_hint);
    try std.testing.expectEqualStrings("hover:bg-blue-500", v1.text);
    const v2 = (try suggestClass(std.testing.allocator, "hovr:bg-blue-500")).?;
    try std.testing.expect(v2.variant_hint);
    try std.testing.expectEqualStrings("hover:bg-blue-500", v2.text);
    try std.testing.expect((try suggestClass(std.testing.allocator, "zzzzzzzzqqqq")) == null);
}

test "style: DefaultResolver delegates to module-level fns" {
    const R = DefaultResolver();
    try std.testing.expectEqual(@as(f32, 16), comptime R.parseNumeric("16"));
    const s = comptime try R.parseClasses("bg-blue-500");
    try std.testing.expectEqual(@as(u8, 59), s.background.?.r);
}

