# ADR 0010 — Layout engine contract

- **Status:** accepted
- **Date:** 2026-11-29
- **Work packages:** M4 WP 4.3 (first slice), WP 4.5
- **Related:** RFC-0002, `src/lib/layout.zig`

## Context

The headless backend (WP 4.5), the test harness and the pixel pipeline all need
the same box geometry. Running each backend's native layout would make golden
tests depend on platforms and UI libraries. The plan requires a pure engine
with no per-frame allocation and deterministic output.

Options considered:

1. **Wrap each backend's layout** — fast to ship, but geometry differs between
   dvui/nanoui/html and cannot be golden-tested.
2. **Embed an existing C/CSS engine** — broad coverage, but adds a dependency,
   allocation behaviour and build-system burden to a pure-Zig project.
3. **Pure-Zig flexbox subset owned by ZSX (chosen)** — small, testable, no
   allocation, with an explicit supported surface. Missing CSS features fail
   or are documented rather than guessed.

## Decision

`src/lib/layout.zig` exposes a data-only API: a flat `[]const Node` tree
(root index 0), an output `[]Box` of at least the same length, a viewport and
an optional text-measurement callback. `layout` is a pure function; it never
allocates, reads clocks or keeps global state.

The first slice supports row/column flex, padding, gap, px/percent/auto sizing,
min/max clamps, proportional `flex_grow`, align start/center/end/stretch,
justify start/center/end/space-between/space-around, absolute children,
text leaves and single-axis aspect ratios. Shrink, wrap, grids, scroll,
margins and baselines are deferred; adding them must remain source-compatible.

Errors are structural (`InvalidNode`, `Cycle`, `OutputTooSmall`). The engine
does not silently clamp a cyclic tree or an undersized output slice.

## Consequences

- Positive: every backend can share one deterministic geometry; tests can
  assert boxes with plain floats; no allocator enters the frame loop.
- Negative: the subset is smaller than CSS; views using unsupported features
  need follow-up slices or a documented fallback.
- Follow-up: browser differential fixtures (≥ 500 random layouts) and the
  `zsx-raster` consumer land next; grid/scroll enter through the same API.
