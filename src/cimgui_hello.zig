//! cimgui live-frame check (WP 6.4): creates a real ImGui context, runs
//! full frames (NewFrame -> Begin -> drawScene -> End -> Render) against
//! the vendored cimgui sources, and verifies the resulting draw data has
//! vertices. No OS window: presenting frames needs a platform backend
//! (appimgui/impl_glfw or impl_sdl3 from the same package) — follow-up.

const std = @import("std");
const cimgui = @import("cimgui");
const adapter = @import("adapters/cimgui.zig");
const headless = @import("lib/headless.zig");

extern fn zsx_imgui_build_fonts() void;

pub fn main() !void {
    var gpa = std.heap.DebugAllocator(.{}){};
    const a = gpa.allocator();
    const ui = headless.Adapter(headless.Scene);
    var scene = try headless.Scene.init(a);
    defer scene.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 8, .y = 8 }, .gap = 4 });
    ui.text(&scene, "ZSX on cimgui", .{});
    _ = ui.button(&scene, "Save", .{ .color_fill = .{ .r = 59, .g = 130, .b = 246 }, .radius = 6 });
    col.end();

    _ = cimgui.igCreateContext(null);
    defer cimgui.igDestroyContext(null);
    const io = cimgui.igGetIO_Nil();
    io[0].DisplaySize = .{ .x = 800, .y = 600 };
    io[0].DeltaTime = 1.0 / 60.0;
    zsx_imgui_build_fonts();

    var total_vtx: c_int = 0;
    for (0..3) |_| {
        cimgui.igNewFrame();
        _ = cimgui.igBegin("ZSX", null, 0);
        try adapter.drawScene(cimgui, a, &scene, 320, 200);
        cimgui.igEnd();
        cimgui.igRender();
        const dd = cimgui.igGetDrawData();
        if (dd != null) total_vtx = dd[0].TotalVtxCount;
    }
    if (total_vtx <= 0) return error.NoDrawVertices;
    std.debug.print("cimgui live frames ok (draw vertices: {d})\n", .{total_vtx});
}
