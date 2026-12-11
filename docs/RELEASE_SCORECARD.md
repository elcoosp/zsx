# Release scorecard (WP 13.1)

Evidence-linked status against the master plan's V-criteria, as of the
current tree. See `docs/ZSX_MASTER_PLAN.md` §1.2 for criterion text.

| Criterion | Status | Evidence |
|---|---|---|
| V1–V4 (language/codegen/Perf targets) | partial | Goldens + bench baseline in `bench/baseline.json`; hot-reload latency target tracked in ADR-0014 |
| V5/V6/V7 (benchmarks) | partial | `zig build bench` + `bench/perf-budgets` policy in `docs/perf-budgets.md` |
| V8 Backends | in progress | Tier 1: headless + TUI + dvui (compile-verified); Tier 2: nanoui, raylib (draw mapping), cimgui deferred — `docs/support-matrix.md` |
| V9 Web | in progress | SSR HTML shipped; signals RFC-0004 accepted; retained/Wasm deferred (M7 XL items) |
| V10–V12 (DX/docs/community) | in progress | Book skeleton `docs/book/`, governance `docs/GOVERNANCE.md`, security policy `SECURITY.md` |

Feature freeze for an RC candidate requires the deferred XL items (M7
retained/Wasm, cimgui wiring, real-backend runtime verification) to be
either landed or explicitly waived by ADR.
