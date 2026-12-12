# Changelog

## Unreleased

### Performance
- **PNG compression + measured-residual fixes.** `toPng` now emits
  deterministic zlib/deflate (visual baselines ~100x smaller, still
  byte-reproducible; decoder accepts legacy stored PNGs). Checker
  suppression is O(W) (precomputed directives + compaction); HIR dep
  propagation no longer dupes/scans per add.
- **Perf residuals closed.** Single-writer codegen emitter (deep-nesting
  generation ~25x), remap diagnostic cache, batched `zsx-gen` (one
  process per project), stat-first `zsx watch` polling.
- **Performance audit remediation.** Generation quadratic eliminated
  (gen_10k 814 ms → 28 ms), many-blocks preprocess ~800×, formatter
  O(n²) → linear (fmt_16k ~324 ms → 4.9 ms), `suggestClass` ~8×,
  layout memoization (deep chains ~64×), raster border-band stroke and
  interior fast paths (pixel-identical), LSP arena hygiene. New bench
  guards `gen_manyblocks`/`fmt_16k`. Report: `docs/perf-audit-2026-12-11.md`.

### Security
- **Independent audit remediation (F0–F11).** Depth cap (ZSX0028,
  stack-overflow DoS), `font_family` HTML/CSS injection sanitization,
  identifier validation for tags/slots/attrs/bindings, web-server
  traversal+symlink containment, inspector JSON escaping, LSP message
  caps, VLQ overflow fix, generator argv bounds, CI token scoping,
  wasm host-contract clamps, remap frame containment. Full report:
  `docs/security-audit-2026-12-11.md`; trust boundary in `SECURITY.md`.

### Added
- **Documentation site rebuilt on Astro Starlight** (mirrors glyim-docs:
  docs-toolkit, Diataxis IA, EN + full FR mirror, Pagefind, llms.txt,
  OG images). Lives in `site/`; Pages workflow builds it with the wasm
  playground/editor modules. Two documented pnpm patches handle the
  `/zsx` Pages sub-path.
- **XL batch 11.** `theme.zon` loading (`style.parseThemeZon` partial
  overrides over a base theme, gate-tested).
- **XL batch 10.** Generator-side unknown-class suggestions with code
  frames, `gen_playground` compile-time bench case, refreshed release
  scorecard.
- **XL batch 9.** Windowed cimgui presentation (SDL3+OpenGL3 live
  frames in a real window, CI-wired) and CI repairs: decimal fuzz seed,
  LF-forced checkouts for Windows goldens, package-root-relative view
  discovery for dependency builds.
- **XL batch 8 (remaining-items pass).** DOM hydration client + smoke
  (7.6), in-browser .zsx editor with the real checker/formatter in
  wasm, browser-verified (9.6), raylib screenshot run committed as
  evidence (6.3), cimgui live frames verified in-process (6.4), bench
  trend automation workflow (10.1), GitHub Pages enabled + deploy
  workflow (12.4), signing key uploaded to CI secrets (11.6), expanded
  security review (11.5), RC bug-bash soak run (13.2).
- **XL batch 7.** Positioning engine (8.1), retained bindings by stable ID
  (7.4 depth), wasm host wiring verified in Chrome + Node (7.5/9.6),
  editor reference app (12.3), and a 1M-case fuzz pass (11.3).
- **XL batch 6 (RC1 prep).** Browser-verified wasm playground (axe-clean),
  hydration by stable ID, live-verified `zsx web serve`, inspector socket
  smoke-verified, Ed25519 release signing wired (public key committed,
  private key via CI secrets), and RC1 scorecard final pass.
- **XL batch 5.** Wasm retained module + joystick-free Node smoke (7.5),
  hydration by stable ID (7.6/7.4 depth), HTTP dev server (7.7), axe CI step
  (7.8), inspector socket loop (9.3), component depth batch (8.x), dashboard
  reference app (12.3), Book chapters (12.1), release workflow (11.6/13.x prep).
- **XL batch 4.** Real raylib build wiring (6.3), freestanding wasm32
  retained-render module at 9 KB gzip (7.5), hydration ID checks (7.6),
  `zsx web serve` static dev server (7.7), axe CI step (7.8, driver-managed),
  inspector protocol (9.3), profiler overlay (9.4), and the docs landing page (12.4).
- **XL batch 3.** Retained-strategy codegen (`--strategy retained` emits
  `bindText` registrations for `.get()` holes, WP 7.4), animation
  primitives (8.9), i18n catalogs (8.11), theme gallery (8.12), fuzz seed
  corpus (11.3), and the M10 perf slices (layout cache 10.3, measure memo
  10.5, virtualization 10.4, dead-branch elimination 10.2).
- **XL batch 2: components + tooling.** Focus typeahead/layers (8.1), new
  primitives and form/feedback components (8.2/8.3/8.7), `zsx inspect`
  (9.3), harness profiler (9.4), hydration ID checks (7.6), generated API
  reference (12.2), migration guide + talks kit (12.5/12.9), soak test (11.10).
- **XL batch: perf + tooling.** Layout cache + measure memoization (10.3/10.5),
  dead-branch elimination in codegen (10.2), `zsx inspect` (9.3), harness
  profiler (9.4), router matching (7.9), ReleaseSmall profile measured
  −24% on the dvui hello binary (10.7), and hardening docs (11.5–11.8).
- **M6/M7 continuation batch 2.** `zsx dev` (watch + rebuild loop, WP 9.2),
  HIR static-ratio in `--explain-cost` (7.2), signals + retained binding
  runtime first slices (7.1/7.4), differential AST/HIR testing (11.4), and
  the static bench dashboard (10.1).
- **M6 continuation batch.** TUI backend (6.2, cell renderer + conformance
  backend), raylib draw mapping + ADR-0013 (6.3; cimgui deferred honestly,
  6.4), nanoui Tier 2 evidence (6.5: stateless, real build green),
  `zsx init --template backend` authoring kit (6.6), zero-allocation proof
  harness API (6.7), generated support matrix + cross-backend parity (6.8/6.9).
- **RFC-0004 signals (7.1)**, HTML XSS suite (7.3), component audit (8.13),
  hot-reload spike ADR-0014 (9.1), record/replay in `zsx.testing` (9.5),
  perf budgets (10.9), API inventory + diff gate (11.1), governance +
  security docs (12.6), Book skeleton (12.1), RC scorecard (13.1).
- **TUI backend first slice (M6 WP 6.2).** `zsx.tui` renders headless scenes
  to ANSI cell grids (truecolor/256/16 fallbacks, Unicode widths, semantic
  text snapshot, input parsing) and joins the conformance corpus as a fifth
  backend. `zig build example-tui` prints a showcase frame.
- **dvui Tier 1 first slice (M6 WP 6.1).** The real dvui app builds again
  (drift from WP 4.8/5.4 fixed), bold text uses the theme heading font, and
  the todo example gains a real windowed dvui variant
  (`zig build build-dvui -Ddvui=true`) wired into real-backend CI. AccessKit
  a11y passes through dvui's own support.
- **Unknown-class DX (M5 WP 5.10).** `zsx check` ZSX0009 warnings (and LSP
  class hover) now suggest the nearest known class — including variant-form
  rewrites like `hover-blue-500` → `hover:bg-blue-500` — with far-off tokens
  getting no suggestion. M5 is complete.
- **Atomic CSS emission (M5 WP 5.9).** The HTML adapter gains an opt-in
  atomic mode (`html.Output` + `html.Css` collector): one hashed class per
  unique declaration, deterministic sorted stylesheet, content-hashed
  filename (`zsx-<hash>.css`), theme-token CSS variables with dark
  overrides. `zsx init --template web` renders atomic CSS by default.
- **Style interning (M5 WP 5.8).** Repeated styles (used 2+ times in a block)
  are emitted once into a per-block `ZsxStyleTable` and referenced by index;
  single-use styles stay inline. Dead entries cannot occur by construction.
- **Dynamic classes `zsx.cls` (M5 WP 5.7).** `class={zsx.cls(.{ "p-2",
  .when(ctx.busy, "opacity-50"), .either(...) })}` on intrinsic elements:
  candidates are validated at generation time (a typo anywhere fails the
  build), always-parts fold into the static style, and conditional parts
  merge at runtime via a typed prelude + `mergeOptions`. Components reject
  dynamic `class` in this slice.
- **Theme tokens, first slice (M5 WP 5.6).** Built-in light/dark themes with
  colour/radius/spacing/font tokens (`bg-primary`, `rounded-card`, `p-card`,
  `font-display`); `dark:` layers resolve against the dark theme. Tokens flow
  through `Options` as indirection: headless switches theme at render time
  with no view rebuild, HTML emits `var(--zsx-*)` CSS variables with dark
  media overrides. `theme.zon` custom themes are a later slice.
- **Variants & states, first slice (M5 WP 5.5).** `hover:`, `focus:`,
  `active:`, `disabled:`, `focus-within:`, `group-hover:`, `dark:`, breakpoint
  (`sm:`–`xl:`) and structural (`first:`/`last:`/`odd:`/`even:`) variants
  resolve into style layers plumbed through codegen as `Options.variants`.
  The HTML adapter emits deterministic hashed classes with real CSS rules
  (pseudo-classes, `prefers-color-scheme` and min-width media queries);
  headless stores the layers. Variant stacking and layout utilities under
  variants are documented slice-1 errors.
- **Full utility surface, first slice (M5 WP 5.4).** The resolver now accepts
  the RFC-0003 families: full palette and spacing scale, per-side
  padding/margin, sizing incl. fractions, flex/grid/border/shadow/opacity/
  overflow/position/aspect utilities, and arbitrary values (`p-[13px]`,
  `bg-[#3b82f6]`). New fields flow through codegen into every adapter;
  coverage matrix in `docs/style-coverage.md`.
- **Unified style engine (M5 WP 5.3, kill F9).** `src/lib/style.zig` and
  `src/rt/style.zig` are merged into one table-driven resolver used by the
  generator, checker and comptime components; the rt file is now a shim.
  Golden output is unchanged.
- **Style table generator (M5 WP 5.2).** `zig build gen-style-tables`
  deterministically regenerates `src/lib/style_tables.zig` (22-hue × 11-shade
  palette, spacing/radii/font/shadow/breakpoint scales per RFC-0003) with
  golden parity for every previously shipped token value.
- **RFC-0003 style language (M5 WP 5.1).** The style language is now specified
  in `docs/rfc/0003-style-language.md`: token grammar, utility families and
  scales, variants, arbitrary values, theme-token references and `zsx.cls`
  dynamic composition — with an explicit no-cascade resolution model and a
  list of intentionally unsupported features. Implementation follows in
  WP 5.2–5.4 (table generator, unified resolver, full utility surface).
- **Visual-regression pipeline (M4 WP 4.10).** `zig build visual` renders a
  deterministic headless corpus and diffs it against committed PNG baselines
  (`spec/visual/`) with perceptual + per-channel tolerance, writing a
  self-contained HTML report (baseline/actual/diff images) that CI attaches
  on failure. `-Dupdate-visual` rewrites baselines behind a review notice.
  M4 is complete: headless is the reference backend.
- **Adapters ported to contract v1 (M4 WP 4.9).** Generated views, shadcn and
  all four adapters now share one concrete `UiOptions` struct
  (`zsx.style.Options`); `backend.audit` rejects `anytype` options. Options
  reflection (`@hasField` unwrapping) is removed from every adapter, and the
  nanoui adapter no longer keeps a leaked global text-buffer cache (F13) —
  buffers are per-call and synced back to the caller. `zsx init` templates
  link the shadcn module the adapters import.
- **`zsx-test` harness first slice (M4 WP 4.7).** `zsx.testing` drives the
  headless backend Testing-Library-style: role/name/text queries, click, type
  and press (with focus tracking), a11y/pixel snapshots with tolerance,
  deterministic PNG and a fake clock. Cookbook: `docs/testing.md`.
- **A11y tree in the IR + lints (M4 WP 4.8).** `zsx.a11y` lowers HIR to an
  accessibility tree (roles, names, states, resolved colors) and `zsx check`
  warns on missing accessible names (ZSX0025), focus traps (ZSX0026) and
  low-contrast color pairs (ZSX0027). Dynamic/expression names are never
  flagged; a preceding `<Label>` names the following input.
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
