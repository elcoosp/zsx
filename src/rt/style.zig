//! Generator-side style shim (WP 5.3).
//!
//! The unified resolver lives in `src/lib/style.zig` (module `shadcn`), so
//! generator, checker and comptime components all share one implementation
//! (killing F9). This file re-exports it for the rt module's relative imports
//! and adds the generator-only `styleFrom` (which needs the rt `ast` types).
//! Compilations that include this file must link the `shadcn` module.

const std = @import("std");
const ast = @import("ast.zig");
const s = @import("shadcn").style;

pub const Color = s.Color;
pub const FontWeight = s.FontWeight;
pub const Expand = s.Expand;
pub const Spacing = s.Spacing;
pub const Style = s.Style;
pub const Options = s.Options;
pub const DefaultResolver = s.DefaultResolver;
pub const Align = s.Align;
pub const Justify = s.Justify;
pub const Direction = s.Direction;
pub const Overflow = s.Overflow;
pub const Position = s.Position;
pub const Size = s.Size;
pub const Shadow = s.Shadow;
pub const ColorToken = s.ColorToken;
pub const Theme = s.Theme;
pub const VariantKind = s.VariantKind;
pub const VariantLayer = s.VariantLayer;

pub const parseClasses = s.parseClasses;
pub const parseClassesWithTheme = s.parseClassesWithTheme;
pub const Suggestion = s.Suggestion;
pub const suggestClass = s.suggestClass;
pub const lightTheme = s.lightTheme;
pub const darkTheme = s.darkTheme;
pub const parseNumeric = s.parseNumeric;
pub const isKnownClass = s.isKnownClass;
pub const class_names = s.class_names;

pub fn styleFrom(el: ast.Element) !Style {
    var out = Style{};
    for (el.attributes) |attr| {
        if (std.mem.eql(u8, attr.name, "class")) {
            switch (attr.value) {
                .string => |v| mergeStyle(&out, try s.parseClasses(v)),
                else => return error.ZsxParseError,
            }
        } else if (std.mem.eql(u8, attr.name, "padding")) {
            switch (attr.value) {
                .expression => |e| {
                    const v = try s.parseNumeric(e);
                    out.padding = .{ .x = v, .y = v, .w = v, .h = v };
                },
                else => return error.ZsxParseError,
            }
        } else if (std.mem.eql(u8, attr.name, "width")) {
            switch (attr.value) {
                .expression => |e| out.width = .{ .px = try s.parseNumeric(e) },
                else => return error.ZsxParseError,
            }
        } else if (std.mem.eql(u8, attr.name, "height")) {
            switch (attr.value) {
                .expression => |e| out.height = .{ .px = try s.parseNumeric(e) },
                else => return error.ZsxParseError,
            }
        } else if (std.mem.eql(u8, attr.name, "flex")) {
            switch (attr.value) {
                .boolean => out.expand = .horizontal,
                else => return error.ZsxParseError,
            }
        }
    }
    return out;
}

pub fn mergeStyle(dst: *Style, src: Style) void {
    s.mergeStyle(dst, src);
}

pub const Cls = s.Cls;
pub const ClsPart = s.ClsPart;
pub const cls = s.cls;

test "style shim: delegates to the unified resolver" {
    try std.testing.expect(isKnownClass("bg-blue-500"));
    const parsed = try parseClasses("bg-blue-500");
    try std.testing.expectEqual(@as(u8, 59), parsed.background.?.r);
}
