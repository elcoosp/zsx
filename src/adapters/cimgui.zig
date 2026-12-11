//! cimgui adapter (M6 WP 6.4): headless-scene builder + draw-list → ImGui
//! draw calls (see ADR-0013). The builder half shares layout with every
//! other backend; `drawScene` paints through the cimgui surface
//! (`igGetWindowDrawList`, `ImDrawList_AddRectFilled`, `ImDrawList_AddText_Vec2`)
//! feature-detected so partial bindings still compile.

const std = @import("std");
const headless = @import("../lib/headless.zig");
const raster = @import("../lib/raster.zig");

pub const Scene = headless.Scene;
pub const Adapter = headless.Adapter;

fn packColor(c: raster.Color) u32 {
    return (@as(u32, c.a) << 24) | (@as(u32, c.b) << 16) | (@as(u32, c.g) << 8) | @as(u32, c.r);
}

pub fn drawScene(comptime Im: type, a: std.mem.Allocator, scene: *const Scene, width: u32, height: u32) !void {
    var rendered = try headless.render(a, scene, .{ .width = width, .height = height });
    defer rendered.deinit();
    if (comptime !@hasDecl(Im, "igGetWindowDrawList")) return;
    const dl = Im.igGetWindowDrawList();
    if (dl == null) return;
    const V = Im.ImVec2_c;
    for (rendered.draw) |cmd| switch (cmd) {
        .fill_rect => |f| {
            if (comptime @hasDecl(Im, "ImDrawList_AddRectFilled")) {
                Im.ImDrawList_AddRectFilled(dl, .{ .x = f.rect.x, .y = f.rect.y }, .{ .x = f.rect.x + f.rect.width, .y = f.rect.y + f.rect.height }, packColor(f.color), f.radius, 0);
            }
        },
        .stroke_rect => |st| {
            if (comptime @hasDecl(Im, "ImDrawList_AddRect")) {
                Im.ImDrawList_AddRect(dl, .{ .x = st.rect.x, .y = st.rect.y }, .{ .x = st.rect.x + st.rect.width, .y = st.rect.y + st.rect.height }, packColor(st.color), st.radius, st.width, 0);
            }
        },
        .text => |t| {
            if (comptime @hasDecl(Im, "ImDrawList_AddText_Vec2")) {
                Im.ImDrawList_AddText_Vec2(dl, .{ .x = t.x, .y = t.y }, packColor(t.color), t.text.ptr, t.text.ptr + t.text.len);
            }
        },
    };
    _ = V;
}
