# Changelog

## Unreleased

### Added
- **Backend conformance suite first slice (M4 WP 4.6).** `zsx.conformance`
  expresses 320 scenarios once as backend-independent trees and runs them
  against headless (exact a11y tree, counts, draw text), HTML (semantic counts
  and label order) and the DVUI/Nanoui stubs (primitive counters).
  `zig build conformance` emits/diffs `spec/conformance/report.json` with
  per-backend pass/fail detail. Adapters now accept optional option fields
  uniformly, and HTML toggles carry `role="switch"`.
- **Headless backend first slice (M4 WP 4.5).** `zsx.headless` retains a scene
  tree, lays it out with `zsx.layout`, paints an RGBA `zsx.raster` canvas and
  emits a flat draw list, an accessibility tree (roles, names, values, bounds,
  focusable/checked) and an optional deterministic PNG. `src/adapters/headless.zig`
  implements the full backend contract with all twelve primitives and is
  verified by `zsx.backend.verifyBackend`. No window, GPU, font or platform
  dependency; text painting takes a caller `GlyphSource`.
- **Deterministic CPU rasterizer (M4 WP 4.4, ADR-0011).** `zsx.raster` draws
  RGBA8 rects, rounded rects, strokes, soft shadows, images and glyph text
  with 4×4 coverage and integer source-over blending. Clipping is always
  applied; text/images are caller data. `toPng` writes valid deterministic
  PNGs via stored deflate blocks and CRC32/Adler32.
- **Pure flexbox layout engine (M4 WP 4.3, ADR-0010).** `zsx.layout` lays out a
  flat node tree into caller-owned boxes with no allocation: row/column,
  padding, gap, auto/px/percent sizes, min/max clamps, proportional flex grow,
  align/justify, absolute children, text measurement and aspect ratios.
  Deterministic unit tests cover nesting, percentages and error paths.
- **Backend contract v1 (M4 WP 4.1, RFC-0002).** `zsx.backend` adds
  declarative capability records plus `verifyBackend(B)`, a comptime check for
  missing primitives, wrong arities/types/returns and undeclared capabilities.
  The dvui, nanoui and HTML adapters declare `caps`; tests verify all shipped
  adapters. No runtime dispatch or generated-code change.
- **Capability lints (M4 WP 4.2).** `.zsxmap` schema 4 adds per-element `caps`
  and a sorted `requires_caps` summary. `zsx-gen --caps layout_stack,…` (and
  `Options.caps` in `addViews`) fails generation with a `.zsx` line/column when
  a view needs an undeclared backend capability; `fallback="<tag>"` overrides
  the requirement and is stripped from generated component props.
- **`zsx watch` (M3 WP 3.1).** Portable content-hash polling re-runs `zsx
  check` whenever a `.zsx` file is added, modified or removed. `--interval MS`
  tunes the poll period and `--once` runs a single pass for CI; check errors
  keep the watcher alive instead of terminating it.
- **LSP semantic tokens, rename and document highlights (M3 WP 3.3).**
  Semantic tokens classify tag names, attributes, string values, utility-class
  tokens, expressions and control markers from the shared scanner, so editor
  themes get markup-aware colors without a second parser. `prepareRename` /
  `rename` rewrite every reference to a component tag, intrinsic tag or utility
  class in the open document, and `documentHighlight` returns all occurrences.
- **LSP v1 close-out: class completion, folding, symbols, actions,
  conformance (M3 WP 3.3).** Completion inside `class="…"` offers every
  utility class from the same table the style resolver uses. The server now
  returns fold ranges for blocks, elements and control flow, a document-symbol
  outline, and a `Wrap selection in {if}` code action that inserts matching
  `{if ctx.show}`/`{/if}` markers. A scripted conformance matrix checks every
  registry component, prop, enum value, event and class (≥150 scenarios).
- **`zsx doc` + CLI contract snapshots (M3 WP 3.1, first slice).** `zsx doc`
  lists all built-in components; `zsx doc Button` prints props, enum values,
  slots, events and common attributes straight from `registry.components`, so
  the reference cannot drift from checker/codegen. `zsx --help` is now a
  constant pinned by `spec/cli/help.txt`, and `docs/man/zsx.1` documents every
  command; tests fail if either drifts.
- **LSP second slice: incremental sync, context-aware completion, class
  hover (M3 WP 3.3).** `textDocumentSync` now advertises incremental changes;
  ranged `didChange` edits are applied through `diag.LineIndex` before the
  checker runs. Completion is context-aware: after a component tag it offers
  that component's props, slots, enum values and event names instead of every
  tag. Hover now resolves utility classes through the real `style.Style`
  table (font size/weight, padding, gap, radius, colors) alongside component
  props/slots.
- **Incremental reparse benchmark + property test (M3 WP 3.4, first slice).**
  `lossless.Document.reparse` already re-segmented only an edited block and
  shifted later segments; it now has a 300-case randomized equivalence test
  against a full `Document.init` (segments and block bounds), and a
  `reparse_5k` benchmark that enforces the master-plan `< 2 ms` edit target
  (≈226 µs measured). The case runs in `bench-smoke`; the committed baseline
  records the target result.
- **`zsx lsp` language server (M3 WP 3.3, first slice).** Speaks LSP over
  stdin/stdout with `Content-Length` framing. It tracks open documents,
  publishes native checker diagnostics with `.zsx` line/character ranges,
  formats whole documents through the native formatter, and offers
  component/intrinsic completion plus component hover (props and slots).
  `src/rt/lsp.zig` keeps protocol/session logic transport-free so scripted
  JSON tests run in `zig build test`; `initialize`/`shutdown`/`exit` and
  unknown-method errors are covered.
- **M1 gate closed.** The fail-fast `src/rt/parser.zig` is retired; its AST
  types now live in `src/rt/ast.zig` and every consumer (codegen, style, HIR,
  source maps, tests) reads the recovery CST through `cst.lowerBlock`. The
  Python formatter/checker scripts are deleted, and the README/AGENTS file
  maps show the single-parser architecture. Golden output is unchanged.
- **`zsx explain` + error docs (M3 WP 3.9).** Every emitted `ZSX0xxx` code now
  has a page under `docs/errors/` with severity, cause, fix and an example;
  `zsx explain ZSX0001` prints one (also accepts `zsx1`/`1`). `check-docs` fails
  when a code has no page and checks the index links. Public as `zsx.explain`.
- **`zsx init` (M3 WP 3.7, app/lib/web slice).** Creates an app, library or
  static-web project that depends on the current ZSX checkout by canonical
  relative path, so the first `zig build` is offline. The `web` template wires
  the HTML adapter to a small writer and prints markup from `zig build run`.
  Template files are planned by `src/rt/init.zig` (public `zsx.init`) and
  written by the CLI; `--force` overwrites. Verified by generating and building
  every template locally.
- **`zsx doctor` (M3 WP 3.8).** Reports the ZSX version, Zig version (minimum
  `0.17.0`), optional ZLS, optional SDL3 (`pkg-config`), editor configuration,
  and the `.zsx` file count. Missing required checks exit 1; optional gaps only
  annotate. The report renderer is public as `zsx.doctor`, with a deterministic
  snapshot test.
- **`zsx build` diagnostics remapping (M3 WP 3.2, first slice).** The CLI now
  wraps `zig build`, recognizes generated cache files by their trailing
  `// generated by zsx from …` header, and rewrites compiler diagnostics to
  `.zsx` paths/lines/columns using the sibling `.zsxmap` (I1 line identity as a
  fallback). Mapped errors replace Zig's generated-code snippet with a `.zsx`
  code frame; mapped columns are converted from 0-based map coordinates to the
  1-based diagnostic convention. `zsx.remap` is public;
  `sourcemap.decodeMappings` decodes the VLQ payload this needs. Non-generated
  Zig diagnostics pass through unchanged. A 100-case synthetic broken-view test
  pins path/line/column remapping.
- **I1 statement-level line preservation (M2 WP 2.8).** Pass-through Zig keeps
  its exact bytes/lines, generated element statements are padded or joined so
  each starts on its `.zsx` source line, and hoisted factories plus the
  generator header now live at end-of-file. Block maps and VLQ mappings use the
  same coordinates; a nested `if`/`else` test pins element and body lines.
- **Type-erased slots/handlers + typed slot/event props (M2 WP 2.5/2.6,
  slice 4).** Generated content/slot bodies and event handlers now build a
  local state struct and pass a type-erased `Slot` / `Handler`
  (`{context, invoke_fn}`), so props can name concrete callables. `Card`,
  `Section` and `Tabs` take `*Props` with `Slot` fields; `Checkbox`, `Slider`
  and `Switch` take `*Props` with `Handler` fields. `invokeSlot` /
  `invokeHandler` still accept legacy functions and capture structs. The
  slot factory handles a backend namespace passed as a type (`ui`) as well as
  values. `Button` remains structural only because its `class` overrides are
  parsed at comptime.
- **Typed props for non-event components (M2 WP 2.5, slice 3).** `Badge`,
  `Breadcrumb`, `Caption`, `Divider`, `Heading`, `Input`, `Label`, `Link`,
  `Pagination`, `Progress`, `Skeleton`, `Textarea` and `Alert` now take
  concrete `*Props` structs with defaults instead of `props: anytype`.
  Generated `.{}` literals are type-checked at the call site; slot/event
  components keep `anytype` until callables are type-erased.
- **`.zsxmap` schema 3: elements, props and slots (M2 WP 2.8).** The manifest
  now records every element/component in document order with its source offset,
  closed props (`name`, `kind`, `value`, offset) and slot names (`<Slot
  name="…">` plus `content`). Hoisted event-handler functions are mapped
  line-by-line back to their `on:` attribute. `components`/`events` remain as
  sorted summaries. Attribute spans are carried from the CST lowering.
- **Typed HIR first slice (M2 WP 2.1).** `src/rt/hir.zig` builds a structured
  view tree from lowered markup: intrinsic/call/text/dynamic-expression/fragment
  nodes plus `if`/`for`/`switch`, stable content-addressed IDs, static/dynamic
  classification, statically-known slotted content, and sorted coarse `ctx.*`
  dependency sets with invariants. `zsx.hir.buildMarkup` is public and
  `zig build hir-golden` regenerates the reviewable `spec/hir/*.txt` dumps.
  Codegen still runs on the flat AST; consuming the HIR is the next slice.
- **Expression-position `zsx!{}` (M2 WP 2.7).** `const v = zsx!{…};` now
  produces a view value with `render(ui, c)` (a container-level generic
  `ZsxView_N` factory plus `{ .ctx = ctx }`), so views can be stored, passed
  as props, and rendered where needed. Expression views also **capture
  surrounding Zig locals** — function parameters, `const`/`var`, and
  `for`/`if` payloads — via a token-level lexical scope tracker
  (`src/rt/zigscope.zig`); captures are passed at the use site and aliased in
  `render`. `expr_view_demo` + `expr_capture_demo` + tests. See
  `docs/adr/0008-expression-views-and-sourcemap.md`.
- **`.zsxmap` manifests (M2 WP 2.8).** `zsx-gen --map <path>` writes a
  versioned JSON document with per-block source↔generated line ranges and the
  sorted component/event list; `zsx.sourcemap` is public and `zsx.View.map`
  exposes the build output. **Schema 2** adds standard source-map v3
  `sources`/`mappings`: every emitted statement is tagged with its source
  offset, markers are stripped from the generated file, and Base64-VLQ
  segments map each generated line to the `.zsx` line/column (expression-view
  bodies included). Block ranges account for the header/preamble. Deferred:
  full props/slots schema and hoisted handler-line mappings.
- **Closed enum prop values (M2 WP 2.5, slice 2).** `Button.variant`,
  `Badge.color` and `Alert.variant` now reject unknown strings with
  `ZSX0024 invalid_prop_value` + did-you-mean; empty string keeps meaning
  "default" and expressions are unchecked. Snapshot + checker tests.
- **Events v2 — bare method refs, `Callback(T)`, non-click events (M2 WP 2.6).**
  `on:click={ctx.save}` (no call) now lowers to `ctx.save()`; the new
  `zsx.Callback(T)` type carries a zero-alloc `{ context, fn }` pair for
  adapter callbacks; `Checkbox`, `Switch` and `Slider` fire `on:change` with
  their new value, and the DVUI stub exposes `queue_change()`/`takeChange()`.
  New `change_event_demo` view + tests cover all four paths. See
  `docs/adr/0007-events-v2-and-zig-syntax.md`.
- **`addViews` v2 — recursive discovery + per-view strategy (M2 WP 2.10).**
  `zsx.addViews(.{ .dir = "src/views", .recursive = true })` walks nested
  directories; `Options.strategy` and per-view `ViewConfig.strategy` select the
  lowering and are passed to `zsx-gen --strategy`. Only `.immediate` exists in
  0.4; any other value fails the build loudly instead of emitting wrong code.
- **Zig-side syntax check for `.zsx` files (M2 WP 1.4, S1 outcome).** The
  checker replaces every closed `zsx!{…}` block with a same-length balanced
  `{}` and parses the result with `std.zig.Ast`, reporting `ZSX0023 zig-syntax`
  at the original `.zsx` line. Runs in `zsx check` (disable with
  `--no-zig-check`) and in `zsx-gen`, so Zig typos fail before the generated
  file does. New snapshot case covers ZSX0023 at contexts 0–3.

### Changed
- `spec/diagnostics/snapshots.txt` regenerated with the ZSX0023 case.

## [0.4.0] — 2026-11-14

### Fixed
- **F1 — widget IDs no longer overflow or depend on build order (M2 WP 2.2).**
  IDs are now `@truncate(hash64(src_key, block_index, structural_path))`;
  loop indices are mixed with wrapping arithmetic. Reordering `.paths` no
  longer renames widgets, and the old ~184-file overflow is gone. See
  `docs/adr/0003-scope-aware-codegen.md`.
- **F2 — one control-flow lowering (M2 WP 2.4).** `emitContentChildren` is
  deleted; `emitChildren` is shared by element and slot/content bodies with
  unbounded loop depth and distinct `idx_N` per loop, so nested loops inside a
  slot no longer collide on identity.
- **F3 — slot/content bodies capture loop locals (M2 WP 2.3).** A body emitted
  inside `{for … as item}` now becomes a container-level generic capture
  struct (`ZsxBody_N(T…)`) constructed at the call site, instead of an
  uncaptured hoisted `fn(ui, c, ctx)`. `shadcn.invokeSlot` accepts both plain
  functions and capture structs.
- Unused-parameter discards in generated bodies are decided by an
  identifier-token scan over the body rather than substring probes.

- **F4 — `std` import detection is token-based (M2 WP 2.9).** `preprocess`
  tokenizes the generated body and looks for identifier `std` followed by `.`
  (and `@import("std")` in pass-through Zig), so text/string literals such as
  `"std.out"` no longer inject an import. This closes the last substring
  heuristic in the compiler path.
- **Event handlers v1 (M2 WP 2.6).** `on:<event>` is accepted alongside
  `on_<event>`. Component handlers accept arbitrary Zig expressions and
  arguments (`on:click={ctx.remove(item)}`); expressions inside `{for}` capture
  the loop binding through `ZsxHandler_N` structs. `shadcn.invokeHandler`
  dispatches function and capture-struct handlers; `Button` uses it. See
  `docs/adr/0004-event-handlers-v1.md`.

- **F7 — unknown props on built-in components are errors (M2 WP 2.5, first
  slice).** A registry (`src/rt/registry.zig`) lists the props of every
  `shadcn` component; the checker reports `ZSX0013 unknown_prop` with a
  did-you-mean help line, and `zsx-gen` runs the same check, so a typo fails
  the build at its `.zsx` line. `--no-prop-check` opts out. See
  `docs/adr/0005-component-prop-registry.md`.

- **`zsx.addViews` v2 directory discovery (M2 WP 2.10).** `.dir = "src/views"`
  discovers every `*.zsx` (sorted, with `.exclude`), and
  `dependOnDirectoryMetadata` re-runs configure when files are added/removed,
  so adding a view needs no `build.zig` edit. `zsx.discoverViews` is exported;
  the repo gate and `examples/consumer` use it. See
  `docs/adr/0006-addviews-directory-discovery.md`.

- **Compile-cost guardrails (M2 WP 2.12).** `src/rt/cost.zig` counts markup
  elements/components/attributes, element and control-flow depth, events and
  `@setEvalBranchQuota` occurrences (token-based), and produces a
  deterministic weighted score. `zsx check --explain-cost` prints per-file and
  total reports; `--cost-budget N` fails CI when the total exceeds `N`.
  Exported as `zsx.cost`; README documents both flags.

- **`zsx migrate` codemod (M2 WP 2.11).** `src/rt/migrate.zig` rewrites
  `on_click=` → `on:click=` (plus the other known events) and legacy
  `{endif}`/`{endfor}`/`{endswitch}` closers, locating edits with the tolerant
  scanner and applying them to the original bytes. `zsx migrate`
  (`--write`/`--check`, default dry-run) is idempotent and leaves the Zig side
  byte-exact; exported as `zsx.migrate`.

### Added
- **Zig-side scanner hardening (M1 WP 1.4 slice).** The lossless
  front-end now recognizes Zig multiline strings (`\\` line runs) and nested
  block comments, so `zsx!{` text inside either is never mistaken for a real
  block. `preprocess` and `findBlocks` inherit the fix from the shared
  scanner; the F6 reproducer is green and lossless round-trips remain
  byte-exact. Deferred: `std.zig.Ast` syntax-error remapping and the external
  200-file Zig corpus.
- **Property/fuzz infrastructure (M1 WP 1.9 slice).** `src/rt/fuzz.zig`
  drives a grammar-shaped valid generator plus byte mutations through the
  scanner, CST parser, checker, lowering and formatter. `zig build fuzz`
  runs 20 000 cases (`-Dfuzz-iterations`, `-Dfuzz-seed`), the normal test
  suite keeps a deterministic 200-case smoke, and a nightly workflow runs
  10⁶. On failure the harness saves the input under `spec/fuzz/failures/`
  and exits non-zero. Fuzzing immediately exposed two CST span bugs, both
  fixed: unclosed frames now end at their last child instead of collapsing
  to a zero-width span, `{/…}` closers are appended only after inner frames
  unwind, and control keywords (`if`/`for`/`switch`, including `for … as`)
  accept newlines and tabs as separators instead of only a single space.
- **Checker lints (M1 WP 1.7 slice).** Three warnings ride the existing token
  pass: unused `{for … as name}` bindings (`ZSX0020`), empty `{for}` bodies
  (`ZSX0021`), and raw text directly inside `<column>` (`ZSX0022`).
  `zsx check --no-lint` disables them; `// zsx-ignore ZSX0022` on the line
  directly above `zsx!{` suppresses matching warnings for that block. Lints
  add no second parse, so `check_1k` stays ≈ 0.29 ms/1k lines.
- **Diagnostic snapshots (M1 WP 1.8 slice).**
  `spec/diagnostics/snapshots.txt` pins rendered headers, help lines, gutters
  and caret windows for every code at context 0–3; the snapshot test checks
  each case actually emits its expected code.
- **CST-driven formatter (M1 WP 1.6 slice).** Valid markup is reindented from
  the CST: nesting depth comes from tree containment (nested `</Card>` is
  attributed to the inner node, closers sit at their container's depth),
  not from the file's current indentation. Malformed markup keeps the old
  scanner fallback so `zsx fmt` still normalizes broken files. The committed
  corpus stays byte-for-byte canonical, and every valid fixture still proves
  `parse(fmt(x)) ≅ parse(x)`.
- **CST lowering in the compiler path (M1 WP 1.5 slice).** `cst.lowerBlock`
  turns the recovery CST back into the AST codegen consumes (control-flow
  markers flattened to the sibling stream codegen expects). `preprocess` now
  parses each block through the CST instead of `parser.zig`, so the compiler
  and tooling share one parser. Goldens are byte-identical. Trade-off: `gen_1k`
  throughput is ≈ 60 MB/s (from ≈ 75) because a CST tree is built and lowered;
  accepted for the single-parser architecture, to be recovered with the
  CST-as-AST/line-preserving emitter work. `spec/ast/*.txt` dump goldens
  cover roots, attributes, text and flattened control markers. The grammar
  suite also checks `parse(fmt(x)) ≅ parse(x)` on all valid fixtures.
- **CST parser with recovery (M1 WP 1.3 slice).** `src/rt/cst.zig` turns scanner
  tokens into a span-carrying tree (elements, fragments, text, expressions,
  control flow, branch markers, error tokens) and never aborts: mismatches
  unwind to the nearest opener, every implicitly closed frame gets a
  diagnostic, and junk becomes an `error_token`. `treeIsOrdered` enforces
  child-span containment. The whole valid grammar corpus parses clean.
- **Lossless markup tokens (M1 WP 1.2 slice).** `scan.Token` gained
  `isTrivia`/`kindName` and `scan.coversSource`: tokens and trivia tile the
  markup block byte-for-byte. UTF-8 text/attributes pass through unchanged; a
  deterministic 5 000-case fuzz test and the 150-file grammar corpus assert
  coverage. Junk inside an opening tag now owns the whole tag span, fixing an
  out-of-order/overlapping token span.
- **RFC-0001 conformance corpus (150 files).** `spec/grammar/{valid,invalid}`
  with 102 valid and 48 invalid sources; invalid files name their expected
  `ZSX0xxx` code on line 1. `src/tests/grammar.zig` checks every valid file
  clean, preprocess-deterministic and fmt-idempotent, and every invalid file
  for its expected diagnostic. Valid fixtures are canonical `zsx fmt` output;
  `spec/grammar/invalid/` is skipped by the default `check`/`fmt` file scan
  (the conformance test still runs it).
- **Formatter: multi-line opening tags** no longer crash (`formatMarkup`
  indexed an empty token line for continuation attribute lines); continuation
  lines are now preserved byte-exact. Regression test added.
- **Root-shape diagnostics (RFC-0001 S1).** `zsx check` now rejects more than
  one root per block (`ZSX0014`), text/expressions/control flow outside the
  root (`ZSX0015`), and empty blocks (`ZSX0016`), matching what codegen has
  always required. Fragment-level `checkMarkup` keeps the old permissive
  default.

### Docs
- **RFC-0001 markup grammar v1.** `docs/rfc/0001-markup-grammar.md` plus the
  normative `docs/spec/grammar.ebnf`: block boundary, lexical classes,
  attributes/events, control flow, slots, semantics S1–S8, the `ZSX0xxx`
  error table and recovery rules. Status: draft; WP 1.1 remains open until
  review, the ≥150-file conformance corpus and the CST parser land.

### Added
- `codegen.stableNodeId`; ADRs 0003 (scope-aware codegen), 0004 (events v1),
  0005 (prop registry) and 0006 (`addViews` discovery).
- `src/rt/migrate.zig`, CLI `zsx migrate`, `zsx.migrate`.
- `src/rt/cost.zig` (`cost.analyze` / `Report.score`), CLI `--explain-cost` and
  `--cost-budget`, `zsx.cost`.
- `zsx.discoverViews`; `Options.dir` / `Options.exclude`.
- `src/rt/registry.zig` (component prop table, lookup, suggestions) and
  `diag.List.errHelp` / `ZSX0013`.
- `codegen.buildHandler`, `isEventAttr`, `attrFieldName`; `preprocess.mentionsStd`
  / `importsStd`.
- Views `slot_capture_demo.zsx`, `slot_loop_demo.zsx`, `event_args_demo.zsx`
  and end-to-end tests (including handler-in-loop).
- `spec/golden/{slot_capture_demo,slot_loop_demo,event_args_demo}.zig`.
- F4 reproducer in `src/tests/reproducers.zig` (token vs substring).

### Changed
- Goldens regenerated for the new ID scheme and loop lowering.
- F1/F2/F3/F4 reproducers in `src/tests/reproducers.zig` now assert the fixed
  behaviour.
- `zsx-gen` validates each source with the checker before emitting code.
- Checker defaults (`check_props`), CLI (`--no-prop-check`) and the README
  validation section updated.
- `shadcn.Button` invokes `on_click` via `invokeHandler`; plain `ctx.method()`
  handlers still lower to a hoisted function.

## [0.3.0] — 2026-11-09

### Added
- **Lossless front-end (M1, spikes S1 + S2).** `src/rt/lossless.zig`: one
  string-, char- and comment-aware pass partitions a `.zsx` file into typed,
  byte-exact segments (`zig_text`, `string`, `char_literal`, `line_comment`,
  `block_comment`, `zsx_block`), and `Document.render` re-emits the source
  byte-for-byte. Exported as `zsx.lossless` and via the checker barrel;
  consumer demo `examples/lossless/`; bench case `lossless_1k`.
- **Machine-readable diagnostics (M1).** `zsx check --format json` prints one
  compact JSON document on stdout (`diag.List.toJson`) with stable `ZSX0xxx`
  codes, names, severities, line/col and byte spans; exit codes are
  unchanged. Library consumers call `list.toJson()` directly; demoed in
  `examples/checker/`.
- **M0 ground-truth tooling.** `AGENTS.md`, `docs/STATE.md`, ADR/RFC templates,
  `zig build check-meta`, `zig build check-docs`, `zig build golden`,
  `zig build bench` / `bench-smoke`, and a `zsx` CLI stub.
- `spec/golden/*.zig` — committed golden output for all 20 views.
- `bench/baseline.json` — committed generator-throughput baseline.
- `src/tests/` — per-feature test suites; `src/root.zig` is now a thin
  aggregator.
- `src/tests/reproducers.zig` — pinned reproducers for F1, F2, F3, F5.
- `src/compat.zig` and ADR 0002 — Zig `current` / `current-1` support policy.
- `VERSION` — single source of truth for release metadata.
- **Code-frame diagnostic rendering (M1).** `src/rt/render.zig`: build a
  `render.Renderer` once per file, then every `diag.Diagnostic` renders as the
  annotated snippet a developer reads — `path:line:col: severity[ZSX0xxx]`
  header, optional `  help:` line, source lines with a caret span clamped to
  the line. Exported as `zsx.render` from the package root; `zsx check` now
  prints frames; new consumer demo `examples/render/`; new `render_1k` case in
  `zig build bench`.

### Changed
- `src/rt/preprocess.zig` delegates block detection to the lossless
  front-end; its two private Zig-side scanners and five skip helpers are gone
  (one scanner instead of drifting copies — master-plan finding F11). Goldens
  are byte-identical.
- `zig build bench` validates the generator inside the timing loop; the
  redundant post-loop preprocess call is removed, and `lossless_1k` joins the
  suite.
- `dvui` and `nanoui` are lazy dependencies; `zig build test` and the consumer
  example no longer fetch either toolkit.
- `build.zig.zon` version aligned with the README and CHANGELOG (was `0.0.1`).
- CI now runs Ubuntu, macOS, and Windows stub jobs plus Linux real-DVUI build.
- `tools/golden.zig` normalizes goldens through the canonical Zig formatter
  (`std.zig.Ast` + `renderAlloc`), so committed goldens are always
  `zig fmt`-clean and a tree-wide `zig fmt --check` can never drift from
  `zig build golden`; all 20 goldens regenerated fmt-clean.
- Vendored example adapters (`examples/{consumer,todo}/src/{stub,shadcn}.zig`)
  are now `zig fmt`-clean.
- `src/rt/scan.zig` exposes the string-aware matcher as free functions
  (`matchBrace`, `skipString`, `skipChar`); the fail-fast parser consumes the
  same implementation.

### Fixed
- **F5 closed in the fail-fast parser** (`src/rt/parser.zig`): expression
  matching is string-aware (`{"}"}` no longer splits the expression) and
  attribute separators accept any whitespace (tabs/newlines between
  attributes used to be parse errors). The two F5 reproducers in
  `src/tests/reproducers.zig` now pin the fixed behaviour; goldens are
  byte-identical.

### Deprecated
- `scripts/zsx-fmt.py` and `scripts/zsx-check.py` now sit behind `zsx fmt` /
  `zsx check`; the native implementations replace them in M1.

## [0.2.0] — 2026-11-09

### Added
- **5 new components**: `Label`, `Alert`, `Breadcrumb`, `Tabs`, `Pagination`. 20 total.
- **`scripts/init.sh`** — one-command project scaffold: copies `examples/consumer/`, patches `.path` relative to build root (realpath-aware for `/tmp` symlink), computes fingerprint, runs `git init`, verifies `zig build` succeeds.
- **DVUI screenshots** — `docs/screenshots/playground-dvui.png` showing 15 components rendered through a real SDL3 window.
- **Real DVUI/Nanoui visual verification** — both backends now have committed screenshots.

### Changed
- `Skeleton` adapter on DVUI: `background = true` + explicit `margin` so stacked bars paint and space correctly. Same class of fix as `TextEntry` (`min_size_content`).
- `Progress` and `Slider` on DVUI: explicit `min_size_content` (240×8 and 240×24) — DVUI widgets have no intrinsic width.
- `hello_dvui.zig`: window 700×1000, wrapped in `scrollArea` so content taller than the display remains reachable.
- **`src/rt/codegen.zig`**: `usesParam` takes `comptime name` (the `++ "."` concat required it). `fixDiscardPrefixes` now uses `usesParam` (6 patterns) instead of `ctx.`-only substring.

### Removed
- `src/snapshot_test.zig` no longer spawns `sips` (broken `std.process.Child.init` on Zig 0.17). Downscale is manual: `sips -Z 900 <in> --out <out>`.

### Fixed
- `Tabs` and `Pagination` take runtime `props: anytype` — they carry `*usize` pointers which can't be comptime-known.
- `Alert` is a leaf (title + text), not a container.
- `Color{...}` typed literals everywhere (anonymous `. { .r, .g, .b }` structs have no `.a` field).

## [0.1.0] — 2026-11-08

### Added
- Fetchable distribution: `zsx.addViews(b, opts)`. No fork.
- Runtime pipeline (`src/rt/`).
- `zsx-gen` CLI.
- `zsx.addViewsLocal` for in-repo.
- HTML adapter.
- Named slots.
- Path-qualified tags.
- Pluggable style resolver.
- `{switch}` control flow.
- DRY control flow syntax.
- Source-span errors.
- Zig 0.17 gotchas in `docs/zig-skill.md`.

### Removed
- Comptime pipeline.
- `src/views/*_gen.zig`.
