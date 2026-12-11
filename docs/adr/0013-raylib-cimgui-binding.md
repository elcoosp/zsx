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
2. **cimgui (WP 6.4)**: same scene-builder + draw-list mapping shape is the
   intended design (ImGui calls are structurally identical to dvui's).
   Investigation (2026-12-11): the only Zig packaging found
   (`FenosoaTiavina/zimgui`, fetched and inspected) generates its cimgui
   sources at build time via `generator.sh` after a `git submodule update`
   — non-hermetic and fragile in CI. No stub is shipped pretending to be a
   cimgui backend; the WP stays open until a hermetic, pinned binding
   (pre-generated sources in the package) is available.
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
