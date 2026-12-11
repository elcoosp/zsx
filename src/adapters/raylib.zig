//! raylib adapter (M6 WP 6.3, first slice; see ADR-0013).
//!
//! The builder half is the headless `Scene` (shared layout); `drawScene`
//! maps the headless draw list onto a raylib-like module (the `raylib_zig`
//! wrapper surface: `drawRectangle`, `drawRectangleRounded`,
//! `drawRectangleLines`, `drawText`). Calls are feature-detected so missing
//! symbols degrade instead of breaking compilation.

const std = @import("std");
const headless = @import("../lib/headless.zig");
const raster = @import("../lib/raster.zig");

pub const Scene = headless.Scene;
pub const Adapter = headless.Adapter;

fn toRayColor(comptime Ray: type, c: raster.Color) Ray.Color {
    if (comptime @hasField(Ray.Color, "r")) {
        return .{ .r = c.r, .g = c.g, .b = c.b, .a = c.a };
    }
    return undefined;
}

/// Paint a rendered scene through raylib's immediate draw calls. Text uses
/// raylib's default font (`drawText`); richer shaping is deferred.
pub fn drawScene(comptime Ray: type, a: std.mem.Allocator, scene: *const Scene, width: u32, height: u32) !void {
    var rendered = try headless.render(a, scene, .{ .width = width, .height = height });
    defer rendered.deinit();
    for (rendered.draw) |cmd| switch (cmd) {
        .fill_rect => |f| {
            const col = toRayColor(Ray, f.color);
            const x: i32 = @intFromFloat(f.rect.x);
            const y: i32 = @intFromFloat(f.rect.y);
            const w: i32 = @intFromFloat(f.rect.width);
            const h: i32 = @intFromFloat(f.rect.height);
            if (comptime @hasDecl(Ray, "drawRectangleRounded")) {
                if (f.radius > 0) {
                    Ray.drawRectangleRounded(.{ .x = @floatFromInt(x), .y = @floatFromInt(y), .width = @floatFromInt(w), .height = @floatFromInt(h) }, f.radius / @max(1, @min(f.rect.width, f.rect.height)), @intFromFloat(@max(1, f.radius)), col);
                } else if (comptime @hasDecl(Ray, "drawRectangle")) {
                    Ray.drawRectangle(x, y, w, h, col);
                }
            } else if (comptime @hasDecl(Ray, "drawRectangle")) {
                Ray.drawRectangle(x, y, w, h, col);
            }
        },
        .stroke_rect => |st| {
            if (comptime @hasDecl(Ray, "drawRectangleLines")) {
                Ray.drawRectangleLines(@intFromFloat(st.rect.x), @intFromFloat(st.rect.y), @intFromFloat(st.rect.width), @intFromFloat(st.rect.height), toRayColor(Ray, st.color));
            }
        },
        .text => |t| {
            if (comptime @hasDecl(Ray, "drawText")) {
                const z = try a.dupeSentinel(u8, t.text, 0);
                defer a.free(z);
                Ray.drawText(z, @intFromFloat(t.x), @intFromFloat(t.y), @intFromFloat(@max(1, t.size)), toRayColor(Ray, t.color));
            }
        },
    };
}
