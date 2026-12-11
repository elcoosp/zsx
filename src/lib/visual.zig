//! Visual-regression pipeline (M4 WP 4.10, first slice).
//!
//! Deterministic scenes are built on the headless backend, rendered to RGBA +
//! PNG, and compared pixel-by-pixel against committed baselines in
//! `spec/visual/`. A pixel counts as changed when its perceptual delta
//! (luminance-weighted RGB distance) exceeds `DiffOptions.perceptual` or any
//! channel exceeds `tolerance`; a case passes when the changed fraction stays
//! within `max_changed_pct`. Failures produce a diff image (changed pixels in
//! red over a dimmed original) and an HTML report (`Report.toHtml`) embedding
//! baseline/actual/diff PNGs — the artifact CI attaches on failure.
//!
//! Baselines are PNGs written by `raster.Canvas.toPng` (stored deflate,
//! filter 0), so `decodePng` only needs to reverse that exact subset and
//! rejects anything else loudly instead of comparing garbage.
//!
//!     zig build visual                       # check against baselines
//!     zig build visual -Dupdate-visual       # rewrite baselines (review!)

const std = @import("std");
const headless = @import("headless.zig");
const raster = @import("raster.zig");

pub const ui = headless.Adapter(headless.Scene);

pub const BuildFn = *const fn (*headless.Scene) void;

pub const Case = struct {
    name: []const u8,
    width: u32 = 160,
    height: u32 = 120,
    build: BuildFn,
};

pub const DiffOptions = struct {
    /// Per-channel hard tolerance.
    tolerance: u8 = 16,
    /// Perceptual (luminance-weighted) delta threshold, 0..255 scale.
    perceptual: f32 = 12,
    /// Allowed changed-pixel percentage (0 = pixel-exact).
    max_changed_pct: f32 = 0,
};

pub const DiffStats = struct {
    changed_pixels: usize = 0,
    total_pixels: usize = 0,
    changed_pct: f32 = 0,
    max_delta: u8 = 0,
    mean_abs_delta: f32 = 0,
    perceptual_max: f32 = 0,
    passed: bool = true,
};

/// Luminance-weighted RGB distance between two pixels, 0..255 scale.
pub fn perceptualDelta(a: raster.Color, b: raster.Color) f32 {
    const dr: f32 = @floatFromInt(@as(i32, a.r) - @as(i32, b.r));
    const dg: f32 = @floatFromInt(@as(i32, a.g) - @as(i32, b.g));
    const db: f32 = @floatFromInt(@as(i32, a.b) - @as(i32, b.b));
    const da: f32 = @floatFromInt(@as(i32, a.a) - @as(i32, b.a));
    const rgb = @sqrt(0.299 * dr * dr + 0.587 * dg * dg + 0.114 * db * db);
    return @max(rgb, @abs(da));
}

pub fn isChanged(a: raster.Color, b: raster.Color, opts: DiffOptions) bool {
    const md = maxChannelDelta(a, b);
    return md > opts.tolerance or perceptualDelta(a, b) > opts.perceptual;
}

fn maxChannelDelta(a: raster.Color, b: raster.Color) u8 {
    const d = struct {
        fn f(x: u8, y: u8) u8 {
            return if (x > y) x - y else y - x;
        }
    }.f;
    return @max(@max(d(a.r, b.r), d(a.g, b.g)), @max(d(a.b, b.b), d(a.a, b.a)));
}

/// Compare two same-sized canvases; also paints the diff image when
/// `diff_out` is given (changed = red, unchanged = dimmed luminance).
pub fn diffCanvases(a: std.mem.Allocator, actual: *const raster.Canvas, expected: *const raster.Canvas, opts: DiffOptions, diff_out: ?*raster.Canvas) !DiffStats {
    _ = a;
    std.debug.assert(actual.width == expected.width and actual.height == expected.height);
    var stats = DiffStats{ .total_pixels = @as(usize, actual.width) * actual.height };
    var delta_sum: f64 = 0;
    var y: u32 = 0;
    while (y < actual.height) : (y += 1) {
        var x: u32 = 0;
        while (x < actual.width) : (x += 1) {
            const pa = actual.getPixel(x, y);
            const pb = expected.getPixel(x, y);
            const md = maxChannelDelta(pa, pb);
            const pd = perceptualDelta(pa, pb);
            stats.max_delta = @max(stats.max_delta, md);
            stats.perceptual_max = @max(stats.perceptual_max, pd);
            delta_sum += md;
            const changed = md > opts.tolerance or pd > opts.perceptual;
            if (changed) stats.changed_pixels += 1;
            if (diff_out) |d| {
                const px = x + y * d.width;
                if (changed) {
                    d.pixels[px * 4 + 0] = 255;
                    d.pixels[px * 4 + 1] = 32;
                    d.pixels[px * 4 + 2] = 32;
                    d.pixels[px * 4 + 3] = 255;
                } else {
                    const lum: u8 = @intFromFloat(0.299 * @as(f32, pa.r) + 0.587 * @as(f32, pa.g) + 0.114 * @as(f32, pa.b));
                    const dim: u8 = @intFromFloat(@as(f32, lum) * 0.35);
                    d.pixels[px * 4 + 0] = dim;
                    d.pixels[px * 4 + 1] = dim;
                    d.pixels[px * 4 + 2] = dim;
                    d.pixels[px * 4 + 3] = 255;
                }
            }
        }
    }
    if (stats.total_pixels > 0) {
        stats.changed_pct = @as(f32, @floatFromInt(stats.changed_pixels)) * 100.0 / @as(f32, @floatFromInt(stats.total_pixels));
        stats.mean_abs_delta = @floatCast(delta_sum / @as(f64, @floatFromInt(stats.total_pixels)));
    }
    stats.passed = stats.changed_pct <= opts.max_changed_pct;
    return stats;
}

pub const DecodedPng = struct {
    canvas: raster.Canvas,

    pub fn deinit(self: *DecodedPng, a: std.mem.Allocator) void {
        self.canvas.deinit(a);
    }
};

/// Decode a PNG in the exact subset `raster.Canvas.toPng` emits (8-bit RGBA,
/// filter 0, stored deflate blocks). Anything else is `error.UnsupportedPng`.
pub fn decodePng(a: std.mem.Allocator, png: []const u8) !DecodedPng {
    if (png.len < 8 or !std.mem.eql(u8, png[0..8], "\x89PNG\r\n\x1a\n")) return error.UnsupportedPng;
    var width: u32 = 0;
    var height: u32 = 0;
    var idat = std.array_list.Managed(u8).init(a);
    defer idat.deinit();
    var pos: usize = 8;
    var saw_iend = false;
    while (pos + 12 <= png.len) {
        const len = std.mem.readInt(u32, png[pos..][0..4], .big);
        const kind = png[pos + 4 .. pos + 8];
        if (pos + 12 + len > png.len) return error.UnsupportedPng;
        const data = png[pos + 8 .. pos + 8 + len];
        if (std.mem.eql(u8, kind, "IHDR")) {
            if (len != 13) return error.UnsupportedPng;
            width = std.mem.readInt(u32, data[0..4], .big);
            height = std.mem.readInt(u32, data[4..8], .big);
            if (data[8] != 8 or data[9] != 6 or data[10] != 0 or data[11] != 0 or data[12] != 0) return error.UnsupportedPng;
            if (width == 0 or height == 0 or width > 8192 or height > 8192) return error.UnsupportedPng;
        } else if (std.mem.eql(u8, kind, "IDAT")) {
            try idat.appendSlice(data);
        } else if (std.mem.eql(u8, kind, "IEND")) {
            saw_iend = true;
            break;
        }
        pos += 12 + len;
    }
    if (!saw_iend or width == 0) return error.UnsupportedPng;

    const raw = try inflateStored(a, idat.items);
    defer a.free(raw);
    const row_bytes = @as(usize, width) * 4;
    if (raw.len != (@as(usize, height) * (row_bytes + 1))) return error.UnsupportedPng;
    var canvas = try raster.Canvas.init(a, width, height);
    errdefer canvas.deinit(a);
    var y: u32 = 0;
    while (y < height) : (y += 1) {
        const row = @as(usize, y) * (row_bytes + 1);
        if (raw[row] != 0) return error.UnsupportedPng; // only filter 0 emitted
        @memcpy(canvas.pixels[@as(usize, y) * row_bytes ..][0..row_bytes], raw[row + 1 ..][0..row_bytes]);
    }
    return .{ .canvas = canvas };
}

fn inflateStored(a: std.mem.Allocator, zlib: []const u8) ![]u8 {
    if (zlib.len < 2 or zlib[0] != 0x78) return error.UnsupportedPng;
    var out = std.array_list.Managed(u8).init(a);
    errdefer out.deinit();
    var pos: usize = 2;
    while (true) {
        if (pos >= zlib.len) return error.UnsupportedPng;
        const header = zlib[pos];
        pos += 1;
        const is_final = header & 1;
        if ((header >> 1) & 3 != 0) return error.UnsupportedPng; // stored only
        if (pos + 4 > zlib.len) return error.UnsupportedPng;
        const len = std.mem.readInt(u16, zlib[pos..][0..2], .little);
        const nlen = std.mem.readInt(u16, zlib[pos + 2 ..][0..2], .little);
        pos += 4;
        if (len != ~nlen) return error.UnsupportedPng;
        if (pos + len > zlib.len) return error.UnsupportedPng;
        try out.appendSlice(zlib[pos .. pos + len]);
        pos += len;
        if (is_final != 0) break;
    }
    return out.toOwnedSlice();
}

pub fn sha256Hex(a: std.mem.Allocator, bytes: []const u8) ![]u8 {
    var hash: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &hash, .{});
    return std.fmt.allocPrint(a, "{x}", .{hash});
}

pub fn renderCase(a: std.mem.Allocator, case: Case) !headless.Render {
    var scene = try headless.Scene.init(a);
    defer scene.deinit();
    case.build(&scene);
    return headless.render(a, &scene, .{ .width = case.width, .height = case.height, .png = true });
}

pub const CaseResult = struct {
    name: []const u8,
    passed: bool,
    missing_baseline: bool = false,
    size_mismatch: bool = false,
    diff: DiffStats = .{},
    baseline_sha256: []const u8 = "",
    actual_png: []u8 = &.{},
    baseline_png: []u8 = &.{},
    diff_png: []u8 = &.{},

    pub fn deinit(self: *CaseResult, a: std.mem.Allocator) void {
        a.free(self.baseline_sha256);
        a.free(self.actual_png);
        a.free(self.baseline_png);
        a.free(self.diff_png);
    }
};

pub const Report = struct {
    schema: u32 = 1,
    tolerance: u8,
    perceptual: f32,
    total: usize,
    passed: usize,
    failed: usize,
    results: []CaseResult,

    pub fn deinit(self: *Report, a: std.mem.Allocator) void {
        for (self.results) |*r| r.deinit(a);
        a.free(self.results);
    }

    pub fn allPassed(self: Report) bool {
        return self.failed == 0;
    }

    pub fn toJson(self: Report, a: std.mem.Allocator) ![]const u8 {
        var out = std.array_list.Managed(u8).init(a);
        errdefer out.deinit();
        try out.print("{{\"schema\":{d},\"tolerance\":{d},\"perceptual\":{d:.2},\"total\":{d},\"passed\":{d},\"failed\":{d},\"cases\":[", .{ self.schema, self.tolerance, self.perceptual, self.total, self.passed, self.failed });
        for (self.results, 0..) |r, i| {
            if (i != 0) try out.append(',');
            try out.appendSlice("{\"name\":");
            try appendJsonString(&out, r.name);
            try out.print(",\"passed\":{s},\"missing_baseline\":{s},\"size_mismatch\":{s},\"changed_pixels\":{d},\"total_pixels\":{d},\"changed_pct\":{d:.4},\"max_delta\":{d},\"mean_abs_delta\":{d:.4},\"perceptual_max\":{d:.2},\"baseline_sha256\":", .{
                if (r.passed) "true" else "false",
                if (r.missing_baseline) "true" else "false",
                if (r.size_mismatch) "true" else "false",
                r.diff.changed_pixels,
                r.diff.total_pixels,
                r.diff.changed_pct,
                r.diff.max_delta,
                r.diff.mean_abs_delta,
                r.diff.perceptual_max,
            });
            try appendJsonString(&out, r.baseline_sha256);
            try out.append('}');
        }
        try out.appendSlice("]}");
        return out.toOwnedSlice();
    }

    /// Deterministic self-contained HTML report; failing cases embed
    /// baseline / actual / diff PNGs as data URIs.
    pub fn toHtml(self: Report, a: std.mem.Allocator) ![]const u8 {
        var out = std.array_list.Managed(u8).init(a);
        errdefer out.deinit();
        try out.appendSlice("<!DOCTYPE html>\n<html lang=\"en\"><head><meta charset=\"utf-8\"><title>ZSX visual regression</title>\n");
        try out.appendSlice("<style>body{font-family:system-ui,sans-serif;margin:2rem;background:#0f172a;color:#e2e8f0}table{border-collapse:collapse}td,th{border:1px solid #334155;padding:.35rem .6rem;text-align:left}.pass{color:#4ade80}.fail{color:#f87171}img{border:1px solid #475569;image-rendering:pixelated}.row{display:flex;gap:1rem;flex-wrap:wrap}.fig{text-align:center;font-size:.8rem}</style></head><body>\n");
        try out.print("<h1>ZSX visual regression — {d}/{d} passed</h1>\n", .{ self.passed, self.total });
        try out.print("<p>tolerance={d} perceptual={d:.2}</p>\n<table><tr><th>case</th><th>status</th><th>changed</th><th>max Δ</th><th>mean |Δ|</th><th>baseline sha256</th></tr>\n", .{ self.tolerance, self.perceptual });
        for (self.results) |r| {
            try out.appendSlice("<tr><td>");
            try appendHtml(&out, r.name);
            try out.print("</td><td class=\"{s}\">{s}</td><td>{d}/{d} ({d:.4}%)</td><td>{d}</td><td>{d:.4}</td><td><code>{s}</code></td></tr>\n", .{
                if (r.passed) "pass" else "fail",
                if (r.passed) "pass" else if (r.missing_baseline) "missing baseline" else if (r.size_mismatch) "size mismatch" else "FAIL",
                r.diff.changed_pixels,
                r.diff.total_pixels,
                r.diff.changed_pct,
                r.diff.max_delta,
                r.diff.mean_abs_delta,
                r.baseline_sha256,
            });
        }
        try out.appendSlice("</table>\n");
        for (self.results) |r| {
            if (r.passed or r.diff_png.len == 0) continue;
            try out.appendSlice("<h2>");
            try appendHtml(&out, r.name);
            try out.appendSlice("</h2><div class=\"row\">");
            try appendFigure(&out, a, "baseline", r.baseline_png);
            try appendFigure(&out, a, "actual", r.actual_png);
            try appendFigure(&out, a, "diff (red = changed)", r.diff_png);
            try out.appendSlice("</div>\n");
        }
        try out.appendSlice("</body></html>\n");
        return out.toOwnedSlice();
    }
};

fn base64Alloc(a: std.mem.Allocator, data: []const u8) ![]u8 {
    const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const out = try a.alloc(u8, ((data.len + 2) / 3) * 4);
    var i: usize = 0;
    var o: usize = 0;
    while (i < data.len) : (i += 3) {
        const rem = @min(3, data.len - i);
        var n: u32 = @as(u32, data[i]) << 16;
        if (rem > 1) n |= @as(u32, data[i + 1]) << 8;
        if (rem > 2) n |= data[i + 2];
        out[o] = alphabet[@intCast(n >> 18 & 63)];
        out[o + 1] = alphabet[@intCast(n >> 12 & 63)];
        out[o + 2] = if (rem > 1) alphabet[@intCast(n >> 6 & 63)] else '=';
        out[o + 3] = if (rem > 2) alphabet[@intCast(n & 63)] else '=';
        o += 4;
    }
    return out;
}

fn appendFigure(out: *std.array_list.Managed(u8), a: std.mem.Allocator, caption: []const u8, png: []const u8) !void {
    if (png.len == 0) return;
    const b64 = try base64Alloc(a, png);
    defer a.free(b64);
    try out.print("<figure class=\"fig\"><img alt=\"{s}\" src=\"data:image/png;base64,{s}\"><figcaption>{s}</figcaption></figure>", .{ caption, b64, caption });
}

fn appendJsonString(out: *std.array_list.Managed(u8), s: []const u8) !void {
    try out.append('"');
    for (s) |c| switch (c) {
        '"' => try out.appendSlice("\\\""),
        '\\' => try out.appendSlice("\\\\"),
        else => if (c < 0x20) try out.print("\\u{x:0>4}", .{c}) else try out.append(c),
    };
    try out.append('"');
}

fn appendHtml(out: *std.array_list.Managed(u8), s: []const u8) !void {
    for (s) |c| switch (c) {
        '<' => try out.appendSlice("&lt;"),
        '>' => try out.appendSlice("&gt;"),
        '&' => try out.appendSlice("&amp;"),
        '"' => try out.appendSlice("&quot;"),
        else => try out.append(c),
    };
}

/// Render every case and diff against parallel baselines (`null` = missing).
pub fn run(a: std.mem.Allocator, cases: []const Case, baselines: []const ?[]const u8, opts: DiffOptions) !Report {
    std.debug.assert(cases.len == baselines.len);
    const results = try a.alloc(CaseResult, cases.len);
    errdefer a.free(results);
    var passed: usize = 0;
    for (cases, baselines, 0..) |case, baseline, i| {
        var result = CaseResult{ .name = case.name, .passed = false };
        errdefer result.deinit(a);
        var rendered = try renderCase(a, case);
        defer rendered.deinit();
        result.actual_png = try a.dupe(u8, rendered.png.?);
        if (baseline) |png| {
            result.baseline_png = try a.dupe(u8, png);
            result.baseline_sha256 = try sha256Hex(a, png);
            var decoded = decodePng(a, png) catch {
                result.diff.passed = false;
                results[i] = result;
                continue;
            };
            defer decoded.deinit(a);
            if (decoded.canvas.width != rendered.canvas.width or decoded.canvas.height != rendered.canvas.height) {
                result.size_mismatch = true;
                results[i] = result;
                continue;
            }
            var diff_canvas = try raster.Canvas.init(a, rendered.canvas.width, rendered.canvas.height);
            defer diff_canvas.deinit(a);
            result.diff = try diffCanvases(a, &rendered.canvas, &decoded.canvas, opts, &diff_canvas);
            result.passed = result.diff.passed;
            if (!result.passed) result.diff_png = try diff_canvas.toPng(a);
        } else {
            result.missing_baseline = true;
            result.diff.passed = false;
        }
        if (result.passed) passed += 1;
        results[i] = result;
    }
    return .{
        .tolerance = opts.tolerance,
        .perceptual = opts.perceptual,
        .total = cases.len,
        .passed = passed,
        .failed = cases.len - passed,
        .results = results,
    };
}

// ── corpus ──────────────────────────────────────────────────────────────────

fn primaryButton(scene: *headless.Scene) void {
    const col = ui.column(scene, .{ .padding = .{ .x = 12, .y = 12 }, .gap = 8, .color_fill = .{ .r = 241, .g = 245, .b = 249 } });
    _ = ui.button(scene, "Save", .{ .color_fill = .{ .r = 59, .g = 130, .b = 246 }, .color_text = .{ .r = 255, .g = 255, .b = 255 }, .radius = 6 });
    _ = ui.button(scene, "Delete", .{ .color_fill = .{ .r = 239, .g = 68, .b = 68 }, .radius = 6 });
    col.end();
}

fn darkPanel(scene: *headless.Scene) void {
    const col = ui.column(scene, .{ .padding = .{ .x = 10, .y = 10 }, .gap = 6, .color_fill = .{ .r = 15, .g = 23, .b = 42 }, .radius = 8 });
    ui.text(scene, "Settings", .{ .color_text = .{ .r = 255, .g = 255, .b = 255 } });
    _ = ui.button(scene, "Apply", .{ .color_fill = .{ .r = 34, .g = 197, .b = 94 }, .radius = 4 });
    col.end();
}

fn controls(scene: *headless.Scene) void {
    var checked = true;
    var off = false;
    var slider: f32 = 0.25;
    const col = ui.column(scene, .{ .padding = .{ .x = 10, .y = 10 }, .gap = 6 });
    _ = ui.checkbox(scene, "Remember me", &checked, .{});
    _ = ui.toggle(scene, "Notifications", &off, .{});
    _ = ui.slider(scene, &slider, .{});
    col.end();
}

fn progressBars(scene: *headless.Scene) void {
    const col = ui.column(scene, .{ .padding = .{ .x = 12, .y = 12 }, .gap = 10 });
    ui.progress(scene, 0.0, .{});
    ui.progress(scene, 0.5, .{});
    ui.progress(scene, 1.0, .{});
    col.end();
}

fn nestedRows(scene: *headless.Scene) void {
    const outer = ui.row(scene, .{ .padding = .{ .x = 8, .y = 8 }, .gap = 8 });
    const left = ui.column(scene, .{ .gap = 4, .color_fill = .{ .r = 219, .g = 234, .b = 254 } });
    _ = ui.button(scene, "A", .{ .color_fill = .{ .r = 37, .g = 99, .b = 235 } });
    _ = ui.button(scene, "B", .{ .color_fill = .{ .r = 96, .g = 165, .b = 250 } });
    left.end();
    const right = ui.column(scene, .{ .gap = 4, .color_fill = .{ .r = 220, .g = 252, .b = 231 } });
    _ = ui.button(scene, "C", .{ .color_fill = .{ .r = 22, .g = 163, .b = 74 } });
    _ = ui.button(scene, "D", .{ .color_fill = .{ .r = 74, .g = 222, .b = 128 } });
    right.end();
    outer.end();
}

fn skeletonStack(scene: *headless.Scene) void {
    const col = ui.column(scene, .{ .padding = .{ .x = 12, .y = 12 }, .gap = 8 });
    ui.skeleton(scene, .{ .width = .{ .px = 120 }, .height = .{ .px = 14 }, .radius = 4 });
    ui.skeleton(scene, .{ .width = .{ .px = 90 }, .height = .{ .px = 14 }, .radius = 4 });
    ui.skeleton(scene, .{ .width = .{ .px = 105 }, .height = .{ .px = 14 }, .radius = 4 });
    col.end();
}

fn inputs(scene: *headless.Scene) void {
    var name_buf: [48]u8 = undefined;
    @memset(&name_buf, 0);
    var bio_buf: [96]u8 = undefined;
    @memset(&bio_buf, 0);
    const col = ui.column(scene, .{ .padding = .{ .x = 12, .y = 12 }, .gap = 8 });
    ui.textEntry(scene, &name_buf, .{ .placeholder = "Your name" });
    ui.textArea(scene, &bio_buf, .{ .placeholder = "Bio" });
    col.end();
}

fn dividerStack(scene: *headless.Scene) void {
    const col = ui.column(scene, .{ .padding = .{ .x = 12, .y = 12 }, .gap = 6 });
    ui.text(scene, "One", .{});
    ui.divider(scene, .{});
    ui.text(scene, "Two", .{});
    ui.divider(scene, .{});
    ui.text(scene, "Three", .{});
    col.end();
}

pub const corpus = [_]Case{
    .{ .name = "primary-button", .build = primaryButton },
    .{ .name = "dark-panel", .build = darkPanel },
    .{ .name = "controls", .build = controls },
    .{ .name = "progress-bars", .build = progressBars },
    .{ .name = "nested-rows", .build = nestedRows },
    .{ .name = "skeleton-stack", .build = skeletonStack },
    .{ .name = "inputs", .build = inputs },
    .{ .name = "divider-stack", .build = dividerStack },
};
