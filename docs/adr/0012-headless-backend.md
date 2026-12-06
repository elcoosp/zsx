# ADR-0012: Headless backend contract

- Status: accepted (first slice, WP 4.5)
- Date: 2026-12-02
- Supersedes: none
- Related: RFC-0002, ADR-0010 (layout), ADR-0011 (raster)

## Context

The windowed adapters (dvui, nanoui) and the HTML adapter prove that one view
can target several toolkits, but none gives the project a deterministic
reference picture. Conformance, visual regression and a11y tests need a backend
whose output is a value, not a window: layout boxes, a paint list, an
accessibility tree and optionally pixels.

Building that backend directly on `zsx.layout` and `zsx.raster` keeps one
flexbox implementation and one rasterizer, and avoids a fourth ad-hoc renderer.

## Decision

1. **Scene is retained.** The adapter appends role nodes (`root`, `group`,
   `text`, `button`, `text_entry`, `text_area`, `checkbox`, `toggle`,
   `progress`, `divider`, `slider`, `skeleton`) to a `Scene`. Each node stores
   layout style, role state and paint colors; it is not immediate mode.
2. **Layout is shared.** `render` copies the scene into flat `layout.Node`s and
   calls the same `zsx.layout` engine as future backends. The scene adds no
   sizing rules beyond role defaults and reflected `opts` (`padding`, `gap`,
   `radius`, `font_size`, `color_fill`, `color_text`, `width`, `height`).
3. **Output is inspectable.** `render` returns a `DrawCommand` list
   (`fill_rect`, `stroke_rect`, `text`), an `A11yNode` tree (role, name, value,
   bounds, focusable, checked, child indices) and an RGBA canvas; PNG encoding
   is opt-in. Text painting needs a caller `GlyphSource`, but text commands are
   emitted regardless, so tests can assert semantics without a font.
4. **The adapter is the contract.** `headless.Adapter(Scene)` implements the
   twelve RFC-0002 primitives and declares all v1 capabilities; tests call
   `zsx.backend.verifyBackend` on it. No runtime dispatch is introduced.
5. **Determinism first.** No globals, no clocks, no allocation between
   `render` calls except the caller allocator; identical scenes produce
   byte-identical PNGs.

## Consequences

- Conformance and visual tests can run in `zig build test`, on every OS, with
  no window/GPU/network dependency.
- Painting is deliberately a flat list, not a retained display list or a full
  scene graph. Transforms, clipping stacks, overlays and animation are future
  work and may extend the command union.
- Interaction semantics (focus, keyboard, IME) are not modelled yet; the a11y
  tree exposes `focusable` and control state so a future event layer can build
  on it.
- Images are not part of the first slice; text uses the rasterizer's existing
  `GlyphSource` hook.

## Alternatives

- **Snapshot the windowed adapters.** Rejected: requires a window/GPU, is
  flaky across machines and does not yield an a11y tree.
- **A separate immediate renderer.** Rejected: duplicates layout/raster logic
  and drifts from the contract.
- **Return HTML.** Rejected: useful for the web adapter, but not a primitive
  conformance reference and not pixel-deterministic.
