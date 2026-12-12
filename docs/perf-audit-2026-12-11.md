# Performance audit — 2026-12-11

Independent fresh-context review plus maintainer measurements (bench
harness, scaling harnesses, macOS `sample` profile). All confirmed
items below were reproduced and fixed with before/after numbers;
remaining items are documented with their expected impact.

## Fixed

| # | Issue | Fix | Result |
|---|---|---|---|
| 1 | Generation O(n²): `stripMarkers` called `sourcemap.lineAt` (scan from byte 0) per emitted line | `diag.LineIndex` built once per file, binary-search lookups threaded through `stripMarkers` and block-map building | `gen_10k` 814 ms → 28 ms; `gen_1k` 10.6 ms → 2.8 ms; scaling linear to 16k lines |
| 2 | Many-blocks files O(blocks × prefix): whole-output tokenize + `countLines` rescans + sort/dedupe per block in preprocess | Incremental last-token tracking (tokenize only the appended delta), running newline counter, append-only `collectWalk` + one `finishCollect` at end | 6 400-block file: ~9.0 s → 11 ms. Guarded by new `gen_manyblocks` bench case |
| 3 | Formatter O(n²) on flat files: per-line `cstDepthAt` linear sibling scans; scan fallback counted newlines per token | Binary search over ordered CST spans (`childContaining`); `LineIndex` in scan fallback | `fmt_1k` 1.34 ms → 0.28 ms; `fmt_16k` ~324 ms → 4.9 ms. Guarded by new `fmt_16k` bench case |
| 4 | `suggestClass` ~75 µs/token (~300× a class parse): per-candidate `allocPrint` + unpruned O(L²) edit distance | Length-difference pruning against current best; stack-buffer candidate formatting (no per-candidate allocation) | ~75 µs → ~9 µs/token |
| 5 | Layout re-measures subtrees at every ancestor: O(N·depth) (chain depth 800: 16 ms class) | Measure-once per child in `place()` (stack cache); new `layoutMemo` with open-addressed (node, avail-size) hash memo, wired into headless render (arena scratch); `layout()` stays allocation-free | Chain depth 800: 6.3 ms → 98 µs (measured) |
| 6 | Raster: stroke scanned full bbox ×16 supersamples; fill sampled every pixel; shadow SDF per subsample everywhere | Stroke iterates border band only (partitioned against inner *core* — corner cutouts preserved); fill interior fast path (all-16 when fully in core+clip); shadow saturated/zero fast paths | Pixel-identical (visual goldens green); 800×800 1px stroke: ~3.9 ms → border-band only |
| 7 | LSP: message bodies from process arena (never freed); doc texts abandoned in arena per keystroke | Per-message arena covers the body read; doc texts owned by backing GPA, freed on replace/close/deinit | Bounded memory per message/doc-version |

## Remaining (documented, with expected impact)

- **Codegen string copying per nesting level** — **FIXED** (follow-up):
  emitter refactored to a single shared sink (`Emitter.body`, swapped only
  for slot bodies); `EmitResult` carries just `next_id`. Depth-200
  generation ~17 ms → ~0.7 ms; goldens byte-identical.
- **Remap per-diagnostic rereads** — **FIXED** (follow-up): single-entry
  memo (generated path → source + decoded points + frame bytes) threaded
  through `rewriteDiagnostics`; error storms are now O(file + errors).
- **Build/watch duplication** — **FIXED** (follow-up): `zsx-gen` accepts
  repeated job groups and `addViews` runs **one batched process** for all
  views (zig step caching retained); `zsx watch` stats first (mtime+size)
  and re-reads/hashes only changed files. The checker pass inside
  `zsx-gen` is kept deliberately: it is the F7 unknown-prop/enum build
  gate and the ZSX0009 suggestion source (~30% of gen time).
- **PNG stored-deflate** — **FIXED** (follow-up): `std.compress.flate`
  at a fixed level; byte-identical across processes (verified via
  cross-process sha256 + python zlib). Visual baselines 77 KB → ~0.8 KB.
  Decoder is std's decompressor (reads legacy stored baselines too).
  ADR-0011 amended.
- **HIR deps / checker suppression** — **MEASURED + FIXED** (follow-up):
  HIR chain builds measure linear (~0.44 µs/node to depth 400) — dep
  sets are tiny; propagation now appends borrowed slices (no per-add
  linear dedupe scan, no double-dupe). Checker suppression rewritten:
  directives precomputed once per block + in-place compaction filter
  (was per-warning source rescans + `orderedRemove` memmoves); measured
  per-warning cost now flat (~19–25 µs dominated by `suggestClass`)
  instead of growing with warning count.

## Already sound (measured)

`LineIndex` (O(n) build, O(log n) query), lossless segmentation
(1.8 GB/s) and incremental reparse (160 µs @ 5k lines, bench-enforced),
checker/tokenizer path (~70 MB/s flat-linear), style resolver core
(allocation-free prefix dispatch, 158–248 ns per 5 tokens), layout flat
case (15 ns/node), test-harness render caching.

## Bench evidence

`bench/baseline.json` (regenerated): `gen_1k` 21.3 MB/s, `gen_10k`
20.1 MB/s (was 0.73), `gen_manyblocks` 66.0 MB/s, `fmt_16k` 193 MB/s,
`fmt_1k` 209 MB/s (was 44), `check_1k` 71.5 MB/s, `lossless_1k`
1826 MB/s, `reparse_5k` 1824 MB/s.
