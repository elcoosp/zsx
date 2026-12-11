//! Wasm retained-render slice (WP 7.5, first slice).
//!
//! A freestanding wasm32 module exporting `zsx_render_into` /
//! `zsx_render_len`: builds a small retained scene (signals + headless
//! scene + retained bindings), renders it through the headless draw list
//! into a caller-provided buffer as text ops, and reports the byte length.
//! No DOM, no libc syscalls — the JS host (see `docs/playground.html`
//! pattern in WP 9.6) copies the buffer out. DOM ops proper land with the
//! retained lowering follow-ups; this proves the toolchain path and size.

const std = @import("std");
const headless = @import("lib/headless.zig");
const retained = @import("lib/retained.zig");
const signals = @import("lib/signals.zig");

var signal = signals.Signal([]const u8).init(std.heap.page_allocator, "Hello from wasm");
var scene_buf: [8192]u8 = undefined;

export fn zsx_set_text(ptr: [*]const u8, len: usize) void {
    // Audit F10: clamp host-supplied length so a buggy/hostile host cannot
    // make the module read unbounded memory on the next render.
    const n = @min(len, 65536);
    signal.set(ptr[0..n]);
}

export fn zsx_render_into(out_ptr: [*]u8, out_cap: usize) usize {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const ui = headless.Adapter(headless.Scene);
    var scene = headless.Scene.init(a) catch return 0;
    defer scene.deinit();
    var view = retained.View.init(a, &scene);
    defer view.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 8, .y = 8 } });
    ui.text(&scene, signal.get(), .{});
    const idx: u32 = @intCast(scene.nodes.items.len - 1);
    view.bindText(idx, &signal) catch {};
    col.end();
    var r = headless.render(a, &scene, .{ .width = 320, .height = 120 }) catch return 0;
    defer r.deinit();
    var n: usize = 0;
    for (r.draw) |cmd| {
        const line = switch (cmd) {
            .fill_rect => "fill",
            .stroke_rect => "stroke",
            .text => |t| t.text,
        };
        if (n + line.len + 1 > out_cap) break;
        @memcpy(out_ptr[n..][0..line.len], line);
        n += line.len;
        out_ptr[n] = '\n';
        n += 1;
    }
    _ = scene_buf;
    return n;
}

export fn zsx_memory_len() usize {
    return scene_buf.len;
}

/// Address of the static render buffer (JS host reads rendered text here).
export fn zsx_buf_ptr() [*]u8 {
    return &scene_buf;
}

/// Render into the static buffer; returns byte length written.
export fn zsx_render() usize {
    return zsx_render_into(&scene_buf, scene_buf.len);
}

export fn _start() void {
    _ = zsx_buf_ptr();
    _ = zsx_memory_len();
    _ = zsx_render();
}
