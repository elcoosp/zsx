# Performance

Budgets live in `docs/perf-budgets.md`; the bench harness
(`zig build bench`) guards them (>2% regressions block). The main levers:
style interning for repeated styles, layout caching, measurement
memoization, dead-branch elimination at generation time, and the
ReleaseSmall binary profile (measured −24% on the dvui hello binary).

Next: [Internals](08-internals.md).
