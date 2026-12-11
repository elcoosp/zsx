//! M4 WP 4.10: visual-regression diffing, baselines and HTML report.

const std = @import("std");
const visual = @import("../lib/visual.zig");
const raster = @import("../lib/raster.zig");

test "visual: perceptual delta weights luminance channels" {
    const black = raster.Color{ .r = 0, .g = 0, .b = 0 };
    const white = raster.Color{ .r = 255, .g = 255, .b = 255 };
    try std.testing.expectApproxEqAbs(@as(f32, 255), visual.perceptualDelta(black, white), 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 0), visual.perceptualDelta(black, black), 0.001);
    // Green dominates luminance: same channel step reads larger than blue.
    const green_step = visual.perceptualDelta(black, .{ .r = 0, .g = 64, .b = 0 });
    const blue_step = visual.perceptualDelta(black, .{ .r = 0, .g = 0, .b = 64 });
    try std.testing.expect(green_step > blue_step);
}

test "visual: diff counts changed pixels and respects tolerance" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var actual = try raster.Canvas.init(a, 4, 1);
    defer actual.deinit(a);
    var expected = try raster.Canvas.init(a, 4, 1);
    defer expected.deinit(a);
    actual.clear(.{ .r = 10, .g = 10, .b = 10 });
    expected.clear(.{ .r = 10, .g = 10, .b = 10 });
    // One loud pixel (x=1), one whisper pixel (x=2, +2 per channel).
    actual.pixels[4] = 250;
    actual.pixels[8] = 12;

    const strict = try visual.diffCanvases(a, &actual, &expected, .{ .tolerance = 16, .perceptual = 12 }, null);
    try std.testing.expectEqual(@as(usize, 1), strict.changed_pixels);
    try std.testing.expect(!strict.passed);
    try std.testing.expectEqual(@as(u8, 240), strict.max_delta);

    const lenient = try visual.diffCanvases(a, &actual, &expected, .{ .tolerance = 255, .perceptual = 300, .max_changed_pct = 30 }, null);
    try std.testing.expectEqual(@as(usize, 0), lenient.changed_pixels);
    try std.testing.expect(lenient.passed);
}

test "visual: PNG decode round-trips the stored subset and rejects junk" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var canvas = try raster.Canvas.init(a, 3, 2);
    defer canvas.deinit(a);
    canvas.clear(.{ .r = 12, .g = 34, .b = 56 });
    canvas.pixels[0] = 99;
    const png = try canvas.toPng(a);
    defer a.free(png);

    var decoded = try visual.decodePng(a, png);
    defer decoded.deinit(a);
    try std.testing.expectEqual(@as(u32, 3), decoded.canvas.width);
    try std.testing.expectEqualSlices(u8, canvas.pixels, decoded.canvas.pixels);

    try std.testing.expectError(error.UnsupportedPng, visual.decodePng(a, "not a png at all"));
    try std.testing.expectError(error.UnsupportedPng, visual.decodePng(a, png[0 .. png.len - 5]));
}

test "visual: corpus renders deterministically" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (visual.corpus) |case| {
        var one = try visual.renderCase(a, case);
        defer one.deinit();
        var two = try visual.renderCase(a, case);
        defer two.deinit();
        try std.testing.expectEqualSlices(u8, one.png.?, two.png.?);
        try std.testing.expectEqualSlices(u8, one.canvas.pixels, two.canvas.pixels);
    }
}

test "visual: run passes against own baselines and fails against a tampered one" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const case = visual.corpus[0];

    var rendered = try visual.renderCase(a, case);
    defer rendered.deinit();
    const baselines = [_]?[]const u8{rendered.png.?};
    var report = try visual.run(a, &.{case}, &baselines, .{});
    defer report.deinit(a);
    try std.testing.expect(report.allPassed());
    const json = try report.toJson(a);
    defer a.free(json);
    try std.testing.expect(std.mem.indexOf(u8, json, case.name) != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"failed\":0") != null);

    // Tamper: decode, flip a swath of pixels, re-encode as the "baseline".
    var decoded = try visual.decodePng(a, rendered.png.?);
    defer decoded.deinit(a);
    @memset(decoded.canvas.pixels, 0);
    const tampered = try decoded.canvas.toPng(a);
    defer a.free(tampered);
    const bad = [_]?[]const u8{tampered};
    var report2 = try visual.run(a, &.{case}, &bad, .{});
    defer report2.deinit(a);
    try std.testing.expect(!report2.allPassed());
    try std.testing.expect(report2.results[0].diff.changed_pixels > 0);
    try std.testing.expect(report2.results[0].diff_png.len != 0);

    const html = try report2.toHtml(a);
    defer a.free(html);
    try std.testing.expect(std.mem.indexOf(u8, html, "data:image/png;base64,") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "diff (red = changed)") != null);

    // Missing baseline is a failure, not a pass.
    const none = [_]?[]const u8{null};
    var report3 = try visual.run(a, &.{case}, &none, .{});
    defer report3.deinit(a);
    try std.testing.expect(!report3.allPassed());
    try std.testing.expect(report3.results[0].missing_baseline);
}
