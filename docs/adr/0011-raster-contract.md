# ADR 0011 — Rasterizer contract

- **Status:** accepted
- **Date:** 2026-11-29
- **Work packages:** M4 WP 4.4 (first slice), WP 4.5, WP 4.10
- **Related:** ADR-0010, `src/lib/raster.zig`

## Context

Golden pixel tests must not depend on a GPU, a window server or a platform
text stack. The software renderer is the reference implementation that every
other backend is measured against, so its output has to be byte-identical on
Linux, macOS and Windows.

Options considered:

1. **Delegate to a native canvas** — less code, but platform-specific
   rasterization and text make byte-identical goldens impossible.
2. **Use a C rasterizer** — mature coverage, but adds a dependency and an
   allocator/FFI boundary to a pure-Zig project.
3. **Small owned CPU rasterizer (chosen)** — integer compositing, fixed 4×4
   coverage, caller-supplied glyphs/images and a deterministic PNG encoder.

## Decision

`src/lib/raster.zig` (public `zsx.raster`) owns an RGBA8 buffer and draws with
integer source-over blending. Coverage is always 4×4 sub-sampling (16 levels)
for rects, rounded rects, strokes and image edges, so results do not depend on
CPU SIMD or floating-point fast-math. Drawing is clipped to an intersected
`Rect`; out-of-bounds and degenerate input is a no-op, never an error.

Text and images are data: `GlyphSource` returns alpha bitmaps and `Image`
borrows RGBA8 pixels. The rasterizer never loads fonts or files. `toPng`
emits a valid PNG (8-bit RGBA, filter 0) using stored deflate blocks and
CRC32/Adler32, which is intentionally uncompressed but reproducible.

## Consequences

- Positive: same draw list → same bytes on every OS; tests need no GPU or
  window; headless and golden pipelines share one renderer.
- Negative: 4×4 coverage is coarse for very thin shapes; stored deflate makes
  PNGs larger than zlib-compressed output.
- Follow-up: general paths, gradients, four-sided borders, transforms,
  sub-pixel text, compressed PNG and the headless draw-list IR (WP 4.5).
