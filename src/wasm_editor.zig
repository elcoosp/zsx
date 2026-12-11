//! In-browser `.zsx` editor backend (WP 9.6 depth): the real front-end
//! (scanner + checker + formatter from `src/rt/`) compiled to freestanding
//! wasm32. The host page (`docs/editor.html`) sends source bytes and reads
//! back diagnostics (`path:line:col: severity[ZSXnnnn]: message` lines) or
//! formatted source from a static buffer. No DOM, no syscalls.

const std = @import("std");
const checker = @import("rt/checker.zig");

var buf: [262144]u8 = undefined;
/// Dedicated host input buffer: the arena/page allocator grows linear
/// memory, so hosts must not write source at an arbitrary offset.
var scratch: [65536]u8 = undefined;
var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);

fn resetArena() std.mem.Allocator {
    _ = arena.reset(.retain_capacity);
    return arena.allocator();
}

fn copyOut(text: []const u8) usize {
    const n = @min(text.len, buf.len);
    @memcpy(buf[0..n], text[0..n]);
    return n;
}

export fn zsx_buf_ptr() [*]u8 {
    return &buf;
}

export fn zsx_buf_cap() usize {
    return buf.len;
}

export fn zsx_scratch_ptr() [*]u8 {
    return &scratch;
}

export fn zsx_scratch_cap() usize {
    return scratch.len;
}

/// Check `source`; diagnostics written to the static buffer, returns length.
/// Clean source yields exactly "ok\n".
export fn zsx_check(src_ptr: [*]const u8, src_len: usize) usize {
    // Audit F10: never form a slice from unvalidated host length/pointer.
    if (@intFromPtr(src_ptr) != @intFromPtr(&scratch[0]) or src_len > scratch.len) {
        return copyOut("error: source must be in the scratch buffer (see zsx_scratch_ptr)\n");
    }
    const a = resetArena();
    const source = src_ptr[0..src_len];
    var list = checker.diag.List.init(a);
    checker.checkSource(a, source, "editor.zsx", .{ .check_zig_syntax = true }, &list) catch {
        return copyOut("error: internal check failure\n");
    };
    if (list.items.items.len == 0) return copyOut("ok\n");
    var out = std.array_list.Managed(u8).init(a);
    for (list.items.items) |d| {
        out.appendSlice(d.renderHeader(a) catch continue) catch continue;
        out.append('\n') catch continue;
    }
    return copyOut(out.items);
}

/// Format `source` with the native formatter; returns length written.
export fn zsx_format(src_ptr: [*]const u8, src_len: usize) usize {
    if (@intFromPtr(src_ptr) != @intFromPtr(&scratch[0]) or src_len > scratch.len) {
        return copyOut("error: source must be in the scratch buffer (see zsx_scratch_ptr)\n");
    }
    const a = resetArena();
    const formatted = checker.fmt.formatSource(a, src_ptr[0..src_len], .{}) catch {
        return copyOut(src_ptr[0..src_len]);
    };
    return copyOut(formatted);
}

export fn _start() void {
    _ = zsx_buf_ptr();
    _ = zsx_buf_cap();
    _ = zsx_scratch_ptr();
    _ = zsx_scratch_cap();
}
