# Reproducible builds (WP 11.6)

Goal: two independent builders from the same commit produce byte-identical
artifacts.

## Current state

- Dependency hashes are pinned in every `build.zig.zon`.
- Generated code is deterministic (golden diffs in CI).
- `zig build` itself is reproducible given the same Zig version and
  flags; embeds no timestamps by default.

## Verification

CI's stub job builds the hello binary twice and compares SHA-256 hashes;
mismatch fails the job. Release artifacts (from WP 13.x) will be signed
with maintainer keys and published with checksums.

## Vendoring policy

Dependencies are fetched by hash from their upstreams; vendoring a copy
into the repo requires an ADR (supply-chain review) — none are vendored
today except committed generated tables/goldens, which are inputs, not code.
