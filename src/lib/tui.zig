//! TUI backend (M6 WP 6.2, first slice): ANSI cell renderer on top of the
//! headless scene/draw-list, so layout is shared with every other backend.
//!
//! `render` runs the normal headless layout at 8×16 px per cell, then maps
//! draw commands onto a cell grid: fills become cell backgrounds, text is
//! written cell-by-cell with Unicode width handling. Colour depth is
//! selectable (truecolor / ANSI 256 / ANSI 16) with deterministic
//! quantization. `Screen.toAnsi` emits the frame; `Screen.textSnapshot` is
//! the semantic-text a11y mode (and what snapshot tests pin). Input parsing
//! (`parseInput`) covers keys, arrows and SGR mouse reports; a full tty
//! event loop is the caller's (the renderer itself is pure).

const std = @import("std");
const headless = @import("headless.zig");
const raster = @import("raster.zig");

pub const Scene = headless.Scene;
pub const Adapter = headless.Adapter;

pub const cell_w_px: f32 = 8;
pub const cell_h_px: f32 = 16;

pub const ColorMode = enum { truecolor, ansi256, ansi16 };

pub const Cell = struct {
    cp: u21 = ' ',
    fg: raster.Color = .{ .r = 255, .g = 255, .b = 255 },
    bg: raster.Color = .{ .r = 0, .g = 0, .b = 0 },
    bold: bool = false,
};

pub const Screen = struct {
    cols: u32,
    rows: u32,
    cells: []Cell,
    background: raster.Color = .{ .r = 0, .g = 0, .b = 0 },

    pub fn deinit(self: *Screen, a: std.mem.Allocator) void {
        a.free(self.cells);
        self.* = undefined;
    }

    pub fn at(self: *Screen, x: u32, y: u32) Cell {
        return self.cells[y * self.cols + x];
    }

    /// Plain-text semantic snapshot: one line per row, trailing space trimmed.
    pub fn textSnapshot(self: *const Screen, a: std.mem.Allocator) ![]u8 {
        var out = std.array_list.Managed(u8).init(a);
        errdefer out.deinit();
        var y: u32 = 0;
        while (y < self.rows) : (y += 1) {
            var line: [8192]u8 = undefined;
            var n: usize = 0;
            var x: u32 = 0;
            while (x < self.cols) : (x += 1) {
                const cell = self.cells[y * self.cols + x];
                if (cell.cp == 0) continue; // wide-char continuation
                var enc: [4]u8 = undefined;
                const len = std.unicode.utf8Encode(cell.cp, &enc) catch 1;
                if (n + len > line.len) break;
                @memcpy(line[n..][0..len], enc[0..len]);
                n += len;
            }
            while (n > 0 and line[n - 1] == ' ') n -= 1;
            try out.appendSlice(line[0..n]);
            try out.append('\n');
        }
        return out.toOwnedSlice();
    }

    /// Serialize as ANSI escapes for the given colour depth. Deterministic:
    /// full repaint, row-major, SGR per style run.
    pub fn toAnsi(self: *const Screen, a: std.mem.Allocator, mode: ColorMode) ![]u8 {
        var out = std.array_list.Managed(u8).init(a);
        errdefer out.deinit();
        try out.appendSlice("\x1b[H\x1b[2J");
        var y: u32 = 0;
        while (y < self.rows) : (y += 1) {
            var cur_fg: ?raster.Color = null;
            var cur_bg: ?raster.Color = null;
            var x: u32 = 0;
            while (x < self.cols) : (x += 1) {
                const cell = self.cells[y * self.cols + x];
                if (cell.cp == 0) continue;
                if (cur_fg == null or !colorsEqual(cur_fg.?, cell.fg) or !colorsEqual(cur_bg.?, cell.bg)) {
                    var fb: [32]u8 = undefined;
                    var bb: [32]u8 = undefined;
                    try out.print("\x1b[{s}m\x1b[{s}m", .{ sgrColor(&fb, cell.fg, true, mode), sgrColor(&bb, cell.bg, false, mode) });
                    cur_fg = cell.fg;
                    cur_bg = cell.bg;
                }
                var enc: [4]u8 = undefined;
                try out.appendSlice(enc[0 .. std.unicode.utf8Encode(cell.cp, &enc) catch 1]);
            }
            if (y + 1 < self.rows) try out.appendSlice("\r\n");
        }
        try out.appendSlice("\x1b[0m");
        return out.toOwnedSlice();
    }
};

fn colorsEqual(a: raster.Color, b: raster.Color) bool {
    return a.r == b.r and a.g == b.g and a.b == b.b and a.a == b.a;
}

fn sgrColor(buf: []u8, c: raster.Color, fg: bool, mode: ColorMode) []const u8 {
    const base: u32 = if (fg) 38 else 48;
    return switch (mode) {
        .truecolor => std.fmt.bufPrint(buf, "{d};2;{d};{d};{d}", .{ base, c.r, c.g, c.b }) catch "",
        .ansi256 => std.fmt.bufPrint(buf, "{d};5;{d}", .{ base, quantize256(c) }) catch "",
        .ansi16 => std.fmt.bufPrint(buf, "{d}", .{ansi16Code(c, fg)}) catch "",
    };
}

/// Nearest xterm-256 palette index (16 base handled by the cube/grey ramp
/// choice too; index returned is the cube/grey index actually emitted).
pub fn quantize256(c: raster.Color) u8 {
    const levels = [_]u16{ 0, 95, 135, 175, 215, 255 };
    const nearest = struct {
        fn f(v: u8) u8 {
            var best: u8 = 0;
            var best_d: u32 = 100000;
            for (levels, 0..) |lv, i| {
                const diff: i32 = @as(i32, v) - @as(i32, @intCast(lv));
                const d: u32 = @intCast(@abs(diff));
                if (d < best_d) {
                    best_d = d;
                    best = @intCast(i);
                }
            }
            return best;
        }
    }.f;
    const cube = 16 + 36 * nearest(c.r) + 6 * nearest(c.g) + nearest(c.b);
    // Grey ramp alternative by average.
    const avg = (@as(u32, c.r) + c.g + c.b) / 3;
    const grey_idx: u32 = @min(23, avg * 24 / 256);
    const grey_val: u16 = 8 + 10 * @as(u16, @intCast(grey_idx));
    const cheby = struct {
        fn f(x: u8, y: u16) u32 {
            const d = @abs(@as(i32, x) - @as(i32, y));
            return @intCast(d);
        }
    }.f;
    const cube_err = cheby(c.r, levels[nearest(c.r)]) + cheby(c.g, levels[nearest(c.g)]) + cheby(c.b, levels[nearest(c.b)]);
    const grey_err = cheby(c.r, grey_val) + cheby(c.g, grey_val) + cheby(c.b, grey_val);
    if (grey_err < cube_err) return @intCast(232 + grey_idx);
    return @intCast(cube);
}

const ansi16_palette = [_]raster.Color{
    .{ .r = 0, .g = 0, .b = 0 },       .{ .r = 128, .g = 0, .b = 0 },
    .{ .r = 0, .g = 128, .b = 0 },     .{ .r = 128, .g = 128, .b = 0 },
    .{ .r = 0, .g = 0, .b = 128 },     .{ .r = 128, .g = 0, .b = 128 },
    .{ .r = 0, .g = 128, .b = 128 },   .{ .r = 192, .g = 192, .b = 192 },
    .{ .r = 128, .g = 128, .b = 128 }, .{ .r = 255, .g = 0, .b = 0 },
    .{ .r = 0, .g = 255, .b = 0 },     .{ .r = 255, .g = 255, .b = 0 },
    .{ .r = 0, .g = 0, .b = 255 },     .{ .r = 255, .g = 0, .b = 255 },
    .{ .r = 0, .g = 255, .b = 255 },   .{ .r = 255, .g = 255, .b = 255 },
};

pub fn ansi16Code(c: raster.Color, fg: bool) u32 {
    var best: usize = 0;
    var best_d: u32 = 1 << 30;
    for (ansi16_palette, 0..) |p, i| {
        const d = sqDist(c, p);
        if (d < best_d) {
            best_d = d;
            best = i;
        }
    }
    if (fg) {
        return if (best < 8) 30 + @as(u32, @intCast(best)) else 90 + @as(u32, @intCast(best - 8));
    }
    return if (best < 8) 40 + @as(u32, @intCast(best)) else 100 + @as(u32, @intCast(best - 8));
}

fn sqDist(a: raster.Color, b: raster.Color) u32 {
    const d = struct {
        fn f(x: u8, y: u8) u32 {
            const diff: i32 = @as(i32, x) - @as(i32, y);
            const u: u32 = @intCast(@abs(diff));
            return u * u;
        }
    }.f;
    return d(a.r, b.r) + d(a.g, b.g) + d(a.b, b.b);
}

/// Display width of a codepoint: 0 combining, 2 wide (CJK et al.), else 1.
pub fn charWidth(cp: u32) u32 {
    if (cp == 0) return 0;
    if ((cp >= 0x0300 and cp <= 0x036F) or (cp >= 0x1AB0 and cp <= 0x1AFF) or (cp >= 0x20D0 and cp <= 0x20FF) or (cp >= 0xFE20 and cp <= 0xFE2F)) return 0;
    if ((cp >= 0x1100 and cp <= 0x115F) or (cp >= 0x2E80 and cp <= 0x9FFF) or (cp >= 0xA000 and cp <= 0xA4CF) or
        (cp >= 0xAC00 and cp <= 0xD7A3) or (cp >= 0xF900 and cp <= 0xFAFF) or (cp >= 0xFE30 and cp <= 0xFE6F) or
        (cp >= 0xFF00 and cp <= 0xFF60) or (cp >= 0x1F300 and cp <= 0x1FAFF) or (cp >= 0x20000 and cp <= 0x3FFFD)) return 2;
    return 1;
}

pub const RenderOptions = struct {
    cols: u32,
    rows: u32,
    background: raster.Color = .{ .r = 0, .g = 0, .b = 0 },
};

/// Render a scene to a cell screen using headless layout + draw list.
pub fn render(a: std.mem.Allocator, scene: *const headless.Scene, opts: RenderOptions) !Screen {
    var r = try headless.render(a, scene, .{
        .width = opts.cols * @as(u32, @intFromFloat(cell_w_px)),
        .height = opts.rows * @as(u32, @intFromFloat(cell_h_px)),
        .background = opts.background,
    });
    defer r.deinit();
    const cells = try a.alloc(Cell, @as(usize, opts.cols) * opts.rows);
    for (cells) |*cell| cell.* = .{ .fg = .{ .r = 255, .g = 255, .b = 255 }, .bg = opts.background };

    for (r.draw) |cmd| switch (cmd) {
        .fill_rect => |f| {
            const x0 = pxToCell(f.rect.x, cell_w_px, opts.cols);
            const y0 = pxToCell(f.rect.y, cell_h_px, opts.rows);
            const x1 = pxToCell(f.rect.x + f.rect.width, cell_w_px, opts.cols);
            const y1 = pxToCell(f.rect.y + f.rect.height, cell_h_px, opts.rows);
            var y = y0;
            while (y < y1) : (y += 1) {
                var x = x0;
                while (x < x1) : (x += 1) cells[y * opts.cols + x].bg = f.color;
            }
        },
        .stroke_rect => |st| {
            const x0 = pxToCell(st.rect.x, cell_w_px, opts.cols);
            const y0 = pxToCell(st.rect.y, cell_h_px, opts.rows);
            const x1 = pxToCell(st.rect.x + st.rect.width, cell_w_px, opts.cols);
            const y1 = pxToCell(st.rect.y + st.rect.height, cell_h_px, opts.rows);
            var x = x0;
            while (x < x1) : (x += 1) {
                if (y0 < opts.rows) cells[y0 * opts.cols + x].bg = st.color;
                if (y1 > 0 and y1 - 1 < opts.rows) cells[(y1 - 1) * opts.cols + x].bg = st.color;
            }
            var y = y0;
            while (y < y1) : (y += 1) {
                if (x0 < opts.cols) cells[y * opts.cols + x0].bg = st.color;
                if (x1 > 0 and x1 - 1 < opts.cols) cells[y * opts.cols + (x1 - 1)].bg = st.color;
            }
        },
        .text => |t| {
            var cx = pxToCell(t.x, cell_w_px, opts.cols);
            const cy = pxToCell(t.y, cell_h_px, opts.rows);
            if (cy >= opts.rows) continue;
            var it = std.unicode.Utf8Iterator{ .bytes = t.text, .i = 0 };
            while (it.nextCodepoint()) |cp| {
                const w = charWidth(cp);
                if (w == 0) continue;
                if (cx >= opts.cols) break;
                const cell = &cells[cy * opts.cols + cx];
                cell.cp = cp;
                cell.fg = t.color;
                if (w == 2 and cx + 1 < opts.cols) {
                    const cont = &cells[cy * opts.cols + cx + 1];
                    cont.cp = 0;
                    cont.fg = t.color;
                    cont.bg = cell.bg;
                }
                cx += w;
            }
        },
    };
    return .{ .cols = opts.cols, .rows = opts.rows, .cells = cells, .background = opts.background };
}

fn pxToCell(v: f32, cell_px: f32, max: u32) u32 {
    if (v <= 0) return 0;
    const c = @as(u32, @intFromFloat(v / cell_px));
    return @min(c, max);
}

pub const Event = union(enum) {
    char: u32,
    key: Key,
    mouse: MouseEvent,
    resize: struct { cols: u32, rows: u32 },
    paste: []const u8,
    none,
};

pub const Key = enum { escape, enter, tab, backtab, backspace, delete, home, end, page_up, page_down, up, down, left, right, f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12 };

pub const MouseButton = enum { left, middle, right, release, wheel_up, wheel_down, move };

pub const MouseEvent = struct {
    x: u32,
    y: u32,
    button: MouseButton,
    modifiers: u3 = 0,
};

/// Parse one input chunk (keys / escape sequences / SGR mouse / bracketed
/// paste) into an event. Unknown sequences yield `.none` with bytes consumed.
pub fn parseInput(bytes: []const u8) struct { event: Event, consumed: usize } {
    if (bytes.len == 0) return .{ .event = .none, .consumed = 0 };
    if (bytes[0] == 0x1b) {
        if (bytes.len == 1) return .{ .event = .{ .key = .escape }, .consumed = 1 };
        // SGR mouse: ESC [ < b ; x ; y M/m
        if (bytes.len >= 3 and bytes[1] == '[' and bytes[2] == '<') {
            var i: usize = 3;
            var vals = [_]u32{ 0, 0, 0 };
            var vi: usize = 0;
            while (i < bytes.len and bytes[i] != 'M' and bytes[i] != 'm') : (i += 1) {
                if (bytes[i] == ';') {
                    vi += 1;
                } else if (bytes[i] >= '0' and bytes[i] <= '9') {
                    if (vi < 3) vals[vi] = vals[vi] * 10 + (bytes[i] - '0');
                }
            }
            if (i < bytes.len) {
                const press = bytes[i] == 'M';
                const b = vals[0];
                const btn: MouseButton = if (!press) .release else if (b & 64 != 0) (if (b & 1 != 0) .wheel_down else .wheel_up) else if (b & 32 != 0) .move else switch (b & 3) {
                    0 => .left,
                    1 => .middle,
                    2 => .right,
                    else => .move,
                };
                return .{ .event = .{ .mouse = .{ .x = if (vals[1] > 0) vals[1] - 1 else 0, .y = if (vals[2] > 0) vals[2] - 1 else 0, .button = btn, .modifiers = @intCast((b >> 2) & 7) } }, .consumed = i + 1 };
            }
            return .{ .event = .none, .consumed = bytes.len };
        }
        // CSI letter keys.
        if (bytes.len >= 3 and bytes[1] == '[') {
            const key: ?Key = switch (bytes[2]) {
                'A' => .up,
                'B' => .down,
                'C' => .right,
                'D' => .left,
                'H' => .home,
                'F' => .end,
                'Z' => .backtab,
                else => null,
            };
            if (key) |k| return .{ .event = .{ .key = k }, .consumed = 3 };
            if (bytes[2] >= '1' and bytes[2] <= '6' and bytes.len >= 4 and bytes[3] == '~') {
                const k: ?Key = switch (bytes[2]) {
                    '1', '7' => .home,
                    '2' => null, // insert: unmapped
                    '3' => .delete,
                    '4', '8' => .end,
                    '5' => .page_up,
                    '6' => .page_down,
                    else => null,
                };
                if (k) |kk| return .{ .event = .{ .key = kk }, .consumed = 4 };
            }
            return .{ .event = .none, .consumed = @min(3, bytes.len) };
        }
        return .{ .event = .{ .key = .escape }, .consumed = 1 };
    }
    return switch (bytes[0]) {
        '\r', '\n' => .{ .event = .{ .key = .enter }, .consumed = 1 },
        '\t' => .{ .event = .{ .key = .tab }, .consumed = 1 },
        0x7f, 0x08 => .{ .event = .{ .key = .backspace }, .consumed = 1 },
        else => blk: {
            const decoded = std.unicode.utf8Decode(bytes) catch null;
            if (decoded) |cp| break :blk .{ .event = .{ .char = cp }, .consumed = std.unicode.utf8ByteSequenceLength(bytes[0]) catch 1 };
            break :blk .{ .event = .none, .consumed = 1 };
        },
    };
}
