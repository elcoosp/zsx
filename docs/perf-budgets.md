# Performance budgets (WP 10.9)

Budgets are enforced by the bench harness (`zig build bench`, baseline in
`bench/baseline.json`) and the conformance/visual suites. Numbers below are
the current committed baselines' order of magnitude; the bench is the
source of truth, this page is the policy.

| Surface | Budget | Gate |
|---|---|---|
| `zig build test` | < 120 s wall on CI macOS/Linux | CI job timeout |
| Generator (`gen_1k`) | no > 2% regression vs baseline | `zig build bench` diff |
| Conformance suite (320 cases × 5 backends) | < 60 s | `zig build conformance` |
| Visual suite (8 cases) | < 10 s | `zig build visual` |
| Bench smoke | < 30 s | `zig build bench-smoke` |
| Binary size (hello, stub) | tracked, no silent growth > 5% per release | `bench/baseline.json` size entries |
| Style interning | repeated styles stored once per block | WP 5.8 dedup test |

Regression policy: a > 2% bench regression blocks merge unless justified
in the PR description and the baseline is updated in the same PR
(`zig build bench` rewrites `bench/baseline.json`).
