//! M8 WP 8.9/8.11: animation determinism + i18n catalogs.

const std = @import("std");
const anim = @import("../lib/animation.zig");
const i18n = @import("../lib/i18n.zig");

test "animation: tween is deterministic under explicit steps" {
    var tw = anim.Tween{ .from = 0, .to = 100, .duration_ms = 200, .easing = .linear };
    try std.testing.expectApproxEqAbs(@as(f32, 50), tw.step(100), 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 100), tw.step(100), 0.001);
    try std.testing.expect(tw.done());
}

test "animation: spring settles and reduced motion snaps" {
    var sp = anim.Spring{ .target = 10 };
    var i: usize = 0;
    while (i < 400) : (i += 1) _ = sp.step(16);
    try std.testing.expect(sp.settled(0.01));

    var animator = anim.Animator{ .policy = .reduced };
    var sp2 = anim.Spring{ .target = 42 };
    try std.testing.expectEqual(@as(f32, 42), animator.springStep(&sp2, 16));
}

test "i18n: fallback chain and interpolation" {
    var en = std.StringHashMapUnmanaged([]const u8).empty;
    defer en.deinit(std.testing.allocator);
    try en.put(std.testing.allocator, "hello", "Hello, {name}!");
    try en.put(std.testing.allocator, "only_en", "Only English");
    var fr = std.StringHashMapUnmanaged([]const u8).empty;
    defer fr.deinit(std.testing.allocator);
    try fr.put(std.testing.allocator, "hello", "Bonjour, {name} !");
    const cats = [_]i18n.Catalog{
        .{ .locale = "fr", .messages = &fr },
        .{ .locale = "en", .messages = &en },
    };
    const tr = i18n.I18n{ .catalogs = &cats };
    var buf: [128]u8 = undefined;
    const out = try tr.format("fr-CA", "hello", &.{.{ .name = "name", .value = "Ada" }}, &buf);
    try std.testing.expectEqualStrings("Bonjour, Ada !", out);
    // fr lacks only_en → falls back to default en.
    var buf2: [128]u8 = undefined;
    const out2 = try tr.format("fr", "only_en", &.{}, &buf2);
    try std.testing.expectEqualStrings("Only English", out2);
    try std.testing.expectEqualStrings("one", i18n.plural(1, "one", "other"));
    try std.testing.expectEqualStrings("other", i18n.plural(5, "one", "other"));
}

test "fuzz seeds: committed corpus checks clean-ish without crashing (WP 11.3)" {
    const checker = @import("../rt/checker.zig");
    const diag = @import("../rt/diag.zig");
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "spec/fuzz/seed1.zsx", "spec/fuzz/seed2.zsx", "spec/fuzz/seed3.zsx" }) |path| {
        const src = std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, a, .limited(1 << 20)) catch return error.SkipFileNotFound;
        var list = diag.List.init(a);
        defer list.deinit();
        try checker.checkSource(a, src, path, .{}, &list);
    }
}
