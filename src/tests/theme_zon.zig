//! theme.zon loading tests (WP 5.6 depth): partial overrides inherit
//! from the base theme and drive token resolution.

const std = @import("std");
const style = @import("shadcn").style;

test "theme.zon: parseThemeZon overrides base theme fields" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const t = try style.parseThemeZon(a, ".{ .primary = .{ .r = 217, .g = 70, .b = 239 }, .radius_card = 20 }", style.lightTheme);
    try std.testing.expectEqual(@as(u8, 217), t.primary.r);
    try std.testing.expectEqual(@as(u8, 70), t.primary.g);
    try std.testing.expectEqual(@as(f32, 20), t.radius_card);
    // Untouched fields inherit from the base theme.
    try std.testing.expectEqual(style.lightTheme.surface, t.surface);
    try std.testing.expectEqual(style.lightTheme.radius_panel, t.radius_panel);
    // The override drives token resolution.
    const st = try style.parseClassesWithTheme("bg-primary rounded-card", t);
    try std.testing.expectEqual(@as(u8, 217), st.background.?.r);
    try std.testing.expectEqual(@as(f32, 20), st.radius);
    // Malformed zon and unknown fields are errors, not silent ignores.
    try std.testing.expectError(error.ParseZon, style.parseThemeZon(a, ".{ .primary = ", style.lightTheme));
    try std.testing.expectError(error.ParseZon, style.parseThemeZon(a, ".{ .unknown_field = 1 }", style.lightTheme));
}
