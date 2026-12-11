# ADR-0013: raylib and cimgui binding strategy

- Status: accepted (first slices / deferred wiring)
- Date: 2026-12-11
- Related: WP 6.3, WP 6.4, ADR-0012 (headless backend)

## Context

The master plan records a blocker for raylib: "no usable pub fn surface".
That was true of raw raylib C bindings at planning time. The ecosystem now
ships `raylib_zig`, a maintained Zig wrapper exposing the full C surface as
plain `pub fn`s (`drawRectangle`, `drawRectangleRounded`,
`drawRectangleLines`, `drawText`, …) plus a `Color` extern struct. cimgui
(`imgui` C API) has no vendored copy in this repository's dependency cache
and no offline fetch path in the development environment used for this
slice.

## Decision

1. **raylib (WP 6.3)**: bind through the `raylib_zig` wrapper's draw calls.
   The adapter reuses the headless `Scene` builder (shared layout, one
   flexbox implementation) and maps the headless draw list onto raylib
   immediate calls (`src/adapters/raylib.zig`). Feature detection
   (`@hasDecl`) keeps partial wrappers compiling. Text uses raylib's
   default font via `drawText`; shaped text is deferred.
2. **cimgui (WP 6.4)**: same scene-builder + draw-list mapping shape.
   Investigation (2026-12-11): `FenosoaTiavina/zimgui` generates sources at
   build time (non-hermetic, rejected). `dinau/imguinz` vendors pre-generated
   cimgui sources + a translated Zig binding (`impl_cimgui.zig`) — hermetic
   and pinned (`imguinz` dependency in `build.zig.zon`). The adapter
   (`src/adapters/cimgui.zig`) maps the draw list onto
   `igGetWindowDrawList`/`ImDrawList_AddRectFilled`/`ImDrawList_AddText_Vec2`
   and the compile-check binary links and runs (context lifecycle).
   Platform backend landed: `imgui_impl_sdl3` + `imgui_impl_opengl3`
   from the same vendored package compiled into the cimgui module
   (`IMGUI_IMPL_API=extern "C"`), SDL3 pinned identically to dvui's lazy
   dependency. `zig build build-app-cimgui-window -Dreal=true` builds
   `zsx-cimgui-window`, which opens a real SDL window + GL context and
   presents live frames (verified locally: 3 frames, 96 draw vertices).
3. Real raylib compilation is verified against a recording fake of the
   wrapper surface in tests. Wiring the real `raylib_zig` dependency into
   `build.zig.zon` (including its upstream URL) and a playground screenshot
   are the remaining Tier-2 acceptance items.

## Consequences

- One layout engine and one scene format serve headless, TUI and raylib;
  backend-specific code is only the final draw mapping.
- raylib text fidelity is limited to the default font until a Font/ex
  pathway is wired.
- cimgui remains honestly unimplemented rather than stubbed.
