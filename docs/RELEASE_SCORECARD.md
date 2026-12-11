# Release scorecard (WP 13.1)

Evidence-linked status against the master plan's V-criteria, as of
2026-12-11 (v0.4.0-rc2). See `docs/ZSX_MASTER_PLAN.md` §1.2 for criterion
text. Full CI matrix green (ubuntu/macos/windows, consumer, real-backend
builds); local gate is `zig build test` + `check-meta` + `golden` +
`bench-smoke` per `AGENTS.md`.

| Criterion | Status | Evidence |
|---|---|---|
| V1–V4 (language/codegen/perf targets) | partial | Goldens + bench baseline (`bench/baseline.json`, incl. `gen_playground`) guard regressions; hot-reload latency target tracked in ADR-0014 |
| V5/V6/V7 (benchmarks) | partial | `zig build bench` + budgets in `docs/perf-budgets.md`; weekly trend automation commits `bench/history/<date>.json` + dashboard |
| V8 Backends | landed (slices) | Tier 1: headless (reference), TUI, dvui real build. Tier 2: nanoui real build, raylib draw mapping + verified screenshot run, cimgui in-process live frames + windowed SDL3/OpenGL presentation. Conformance 320/320 × 5 backends (`spec/conformance/report.json`) — `docs/support-matrix.md` |
| V9 Web | landed (slices) | SSR HTML (legacy + atomic CSS), signals runtime (RFC-0004), retained runtime + by-id codegen, wasm retained module (Node + Chrome verified), DOM hydration client, in-browser checker/formatter editor, `zsx web serve/build`. Hosted at https://elcoosp.github.io/zsx/ |
| V10–V12 (DX/docs/community) | landed (slices) | Book (9 chapters), governance + security policy, API inventory gate (`api/v1.json`), LSP/inspector/fmt/check/watch/dev CLI surface |
| Release mechanics | landed | Tag-triggered signed releases: `v0.4.0-rc2` published with checksums verified against `docs/signing-pubkey.txt`; private key only in CI secrets. Reproducible double-build check in CI |

## Remaining before 1.0 (explicit, not waived silently)

- Independent external security audit (self-audit pack: `docs/security-review.md`).
- Elapsed-time portions: RC bug-bash soak continues via nightly CI fuzz
  (1M cases/night); bench trend accumulates weekly.
- Depth items tracked per-WP in `docs/STATE.md` (HIR-consumed codegen,
  variant stacking, theme.zon loading, `zsx add`, LSP workspace indexing).
