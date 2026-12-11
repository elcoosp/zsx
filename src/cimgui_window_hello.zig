//! cimgui windowed hello (WP 6.4 depth): a real SDL3 window + OpenGL
//! context presenting live ImGui frames painted from a ZSX headless
//! scene (imgui_impl_sdl3 + imgui_impl_opengl3 from the vendored
//! cimgui sources). Runs a bounded number of frames (default 3, or
//! `--frames N`), then exits — CI-safe, no event loop left running.

const std = @import("std");
const sdl = @import("sdl3");
const cimgui = @import("cimgui");
const adapter = @import("adapters/cimgui.zig");
const headless = @import("lib/headless.zig");

extern fn ImGui_ImplSDL3_InitForOpenGL(window: ?*sdl.SDL_Window, gl_context: ?*anyopaque) bool;
extern fn ImGui_ImplSDL3_ProcessEvent(event: [*c]sdl.SDL_Event) void;
extern fn ImGui_ImplSDL3_NewFrame() void;
extern fn ImGui_ImplSDL3_Shutdown() void;
extern fn ImGui_ImplOpenGL3_Init(glsl_version: [*c]const u8) bool;
extern fn ImGui_ImplOpenGL3_NewFrame() void;
extern fn ImGui_ImplOpenGL3_RenderDrawData(draw_data: [*c]cimgui.ImDrawData) void;
extern fn ImGui_ImplOpenGL3_Shutdown() void;

pub fn main(init: std.process.Init) !void {
    var frames: usize = 3;
    const args = init.minimal.args.toSlice(init.arena.allocator()) catch &.{};
    var i: usize = 0;
    while (i + 1 < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--frames")) frames = std.fmt.parseInt(usize, args[i + 1], 10) catch 3;
    }

    var gpa_impl = std.heap.DebugAllocator(.{}){};
    const a = gpa_impl.allocator();
    const ui = headless.Adapter(headless.Scene);
    var scene = try headless.Scene.init(a);
    defer scene.deinit();
    const col = ui.column(&scene, .{ .padding = .{ .x = 16, .y = 16 }, .gap = 8 });
    ui.text(&scene, "ZSX on cimgui (windowed)", .{});
    _ = ui.button(&scene, "Save", .{ .color_fill = .{ .r = 59, .g = 130, .b = 246 }, .radius = 6 });
    col.end();

    if (!sdl.SDL_Init(sdl.SDL_INIT_VIDEO)) return error.SdlInit;
    defer sdl.SDL_Quit();
    _ = sdl.SDL_GL_SetAttribute(sdl.SDL_GL_CONTEXT_MAJOR_VERSION, 4);
    _ = sdl.SDL_GL_SetAttribute(sdl.SDL_GL_CONTEXT_MINOR_VERSION, 1);
    _ = sdl.SDL_GL_SetAttribute(sdl.SDL_GL_CONTEXT_PROFILE_MASK, sdl.SDL_GL_CONTEXT_PROFILE_CORE);
    const window = sdl.SDL_CreateWindow("ZSX cimgui", 800, 600, sdl.SDL_WINDOW_OPENGL) orelse return error.SdlWindow;
    defer sdl.SDL_DestroyWindow(window);
    const glctx = sdl.SDL_GL_CreateContext(window) orelse return error.SdlGlContext;
    defer _ = sdl.SDL_GL_DestroyContext(glctx);
    _ = sdl.SDL_GL_MakeCurrent(window, glctx);
    _ = sdl.SDL_GL_SetSwapInterval(1);

    _ = cimgui.igCreateContext(null);
    defer cimgui.igDestroyContext(null);
    if (!ImGui_ImplSDL3_InitForOpenGL(window, glctx)) return error.ImguiSdlInit;
    defer ImGui_ImplSDL3_Shutdown();
    if (!ImGui_ImplOpenGL3_Init("#version 410")) return error.ImguiGlInit;
    defer ImGui_ImplOpenGL3_Shutdown();

    var total_vtx: c_int = 0;
    var done: usize = 0;
    while (done < frames) {
        var ev: sdl.SDL_Event = undefined;
        while (sdl.SDL_PollEvent(&ev)) {
            ImGui_ImplSDL3_ProcessEvent(&ev);
            if (ev.type == sdl.SDL_EVENT_QUIT) break;
        }
        ImGui_ImplOpenGL3_NewFrame();
        ImGui_ImplSDL3_NewFrame();
        cimgui.igNewFrame();
        _ = cimgui.igBegin("ZSX", null, 0);
        try adapter.drawScene(cimgui, a, &scene, 800, 600);
        cimgui.igEnd();
        cimgui.igRender();
        const dd = cimgui.igGetDrawData();
        if (dd != null) {
            total_vtx = dd[0].TotalVtxCount;
            ImGui_ImplOpenGL3_RenderDrawData(dd);
        }
        _ = sdl.SDL_GL_SwapWindow(window);
        done += 1;
    }
    if (total_vtx <= 0) return error.NoDrawVertices;
    std.debug.print("cimgui windowed frames ok ({d} frames, draw vertices: {d})\n", .{ done, total_vtx });
}
