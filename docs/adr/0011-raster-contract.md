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
emits a valid PNG (8-bit RGBA, filter 0) with CRC32/Adler32. (Amendment
2026-12-12: deflate blocks are now compressed via `std.compress.flate`
at a fixed level — a pure function of the input bytes, verified
byte-identical across processes, so reproducibility is unchanged while
PNGs shrink ~100×. The visual decoder uses std's decompressor, which
also reads legacy stored-block baselines.)

## Consequences

- Positive: same draw list → same bytes on every OS; tests need no GPU or
  window; headless and golden pipelines share one renderer.
- Negative: 4×4 coverage is coarse for very thin shapes.
- Follow-up: general paths, gradients, four-sided borders, transforms,
  sub-pixel text and the headless draw-list IR (WP 4.5). (Compressed PNG
  landed 2026-12-12 per the amendment above.)
