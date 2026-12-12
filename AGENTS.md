# AGENTS.md — repository operating manual

This file is the entry point for autonomous agents and humans working on ZSX.
Keep it under 300 lines. See `docs/ZSX_MASTER_PLAN.md` for the long-term plan and
`docs/STATE.md` for the current status.

## What ZSX is

ZSX turns `.zsx` files (Zig outer, `zsx!{ <markup> }` inner) into plain Zig at
build time. There is no runtime parser in release binaries. The generated file
lives in `.zig-cache` and is imported by module name.

## Repository map

| Path | Purpose |
|---|---|
| `src/rt/ast.zig` | flat AST types consumed by codegen (produced by `cst.lowerBlock`) |
| `src/rt/preprocess.zig` | scan Zig source for `zsx!{…}` blocks |
| `src/rt/codegen.zig` | AST → plain Zig emitter |
| `src/rt/style.zig` | runtime class → `Style` resolver |
| `src/rt/diag.zig` | structured diagnostics (`ZSX0xxx`, spans) |
| `src/rt/scan.zig` | tolerant markup tokenizer (tooling front-end) |
| `src/rt/cst.zig` | markup CST parser with spans and error recovery; the only parser |
| `src/rt/hir.zig` | typed HIR builder, dumps, static/dynamic + deps invariants |
| `src/rt/astdump.zig` | reviewable lowered-AST dumps (`spec/ast`, fmt equivalence) |
| `src/rt/checker.zig` | structural checker (`zsx check`) + tooling barrel |
| `src/rt/fmt.zig` | native formatter (`zsx fmt`) |
| `src/rt/lsp.zig` | LSP v1 server: stdio framing, diagnostics, formatting, completion/hover |
| `src/rt/fuzz.zig` | property/mutation fuzz harness for the front-end |
| `src/rt/sourcemap.zig` | `.zsxmap` manifest + VLQ source map written by `zsx-gen` |
| `src/rt/lossless.zig` | lossless front-end: typed byte-exact segmentation + re-emission (S1+S2) |
| `src/rt/zigscope.zig` | lexical Zig scope tracker for expression-view captures |
| `src/lib/style.zig` | comptime class → `Style` resolver (components) |
| `src/lib/layout.zig` | pure flexbox layout engine (WP 4.3) |
| `src/lib/raster.zig` | deterministic RGBA rasterizer + PNG (WP 4.4) |
| `src/lib/headless.zig` | headless scene → layout, draw list, a11y, PNG (WP 4.5) |
| `src/rt/conformance.zig` | one 320-case corpus run against every backend (WP 4.6) |
| `src/lib/test_harness.zig` | Testing-Library-style harness over headless (WP 4.7) |
| `src/rt/a11y.zig` | a11y tree in the IR + lints ZSX0025–27 (WP 4.8) |
| `src/rt/style.zig` | shim over the unified resolver + `styleFrom` (WP 5.3); compilations including it must link the `shadcn` module |
| `src/lib/style.zig` | the one unified style resolver (WP 5.3) |
| `src/lib/style_tables.zig` | generated style tables (WP 5.2; regenerate via `zig build gen-style-tables`, never hand-edit) |
| `src/lib/tui.zig` | ANSI cell renderer over headless scenes (WP 6.2) |
| `src/lib/visual.zig` | visual-regression corpus, perceptual diff, baselines + HTML report (WP 4.10) |
| `spec/visual/` | committed visual-baseline PNGs (`zig build visual`) |
| canonical backend `Options` | `zsx.style.Options` (`src/lib/style.zig`), re-exported `shadcn.UiOptions`; adapters import it via `@import("shadcn")` (WP 4.9) |
| `src/gen.zig` | `zsx-gen` host executable |
| `zsx.zig` | `addViews` / `addViewsLocal` build helpers |
| `src/cli.zig` | `zsx` CLI (`fmt`, `check --format json`, `gen`, …) |
| `src/lib/shadcn.zig` | shadcn-inspired components |
| `src/adapters/*.zig` | dvui, nanoui, html, headless backends + stubs |
| `src/views/*.zsx` | demo views used by tests and goldens |
| `src/tests/*.zig` | split test suites (M0 0.6) |
| `spec/golden/` | committed golden output of `zsx-gen` |
| `spec/cli/help.txt` | reviewed `zsx --help` snapshot |
| `spec/grammar/` | RFC-0001 conformance corpus (valid + deliberately invalid fixtures) |
| `spec/conformance/` | per-backend conformance report JSON (`zig build conformance`) |
| `spec/ast/` | CST → AST lowering dump goldens (`.zsx` + `.txt` pairs) |
| `spec/hir/` | HIR dump goldens (`.zsx` + `.txt` pairs), `zig build hir-golden` |
| `spec/diagnostics/` | rendered diagnostic snapshot corpus (all codes × context 0–3) |
| `spec/fuzz/` | saved fuzz crash reproducers (checked in after minimization) |
| `bench/` | benchmark harness + committed baseline |
| `tools/` | build-time helper executables (`check-meta`, `golden`, `bench`, `fuzz`) |
| `docs/adr/` | architecture decision records |
| `docs/man/zsx.1` | CLI man page (kept in sync with `spec/cli/help.txt`) |
| `site/` | Astro Starlight documentation site (EN+FR, docs-toolkit; `pnpm build` in that dir, deployed by `.github/workflows/pages.yml`) |
| `docs/rfc/` | user-facing change proposals |
| `examples/consumer/` | fetchable-path consumer example |
| `examples/checker/` | checker-as-library consumer example |
| `examples/render/` | code-frame renderer consumer example |
| `examples/lossless/` | lossless front-end consumer example |

## Commands

```bash
zig build test              # unit + view tests
zig build check-meta        # version / component-count consistency
zig build check-docs        # required docs exist + relative links resolve
zig build golden            # diff generated views against spec/golden
zig build golden -Dupdate-golden   # regenerate goldens (review the diff!)
zig build hir-golden        # regenerate spec/hir HIR dumps (review the diff!)
zig build conformance       # compare spec/conformance/report.json (all backends)
zig build conformance -Dupdate-conformance  # rewrite the report (review the diff!)
zig build bench-smoke       # fast benchmark sanity check
zig build fuzz              # 20k fuzz cases (-Dfuzz-iterations/-Dfuzz-seed)
zig build bench             # full benchmark, writes bench/baseline.json
zig build zsx -Dcmd=fmt   # run the ZSX CLI
zig build zsx -Dcmd=check
zig build zsx -Dcmd=doctor
zig build zsx -Dcmd=doc -Dcmd-args=Button   # component reference
zig build zsx -Dcmd=lsp          # language server over stdio
zig build zsx -Dcmd=build -Dcmd-args="test"   # remapped zig-build wrapper
zig build build-app-dvui -Dreal=true    # macOS/Linux with SDL3 + freetype
zig build build-app-nanoui -Dreal=true  # macOS only
```

The local gate (run before every PR) is:

```bash
zig build test && zig build check-meta && zig build golden && zig build bench-smoke
```

`zsx fmt --check` / `zsx check` are the native Zig implementations (M1/M2)
and run in CI on every push; the Python formatter/checker scripts are gone.

## Work loop (binding)

1. Read this file, `docs/STATE.md`, and the work package (WP) in the master plan.
2. Write or extend tests first (failing). For bugs, add a reproducer.
3. Implement the smallest change that passes.
4. Run the local gate.
5. Update docs, `CHANGELOG.md`, and `docs/STATE.md`.
6. Small PRs (≤ ~600 changed lines excluding goldens). One WP per PR.
7. If a decision is needed, write an ADR/RFC with options and a recommendation.

## Definition of done

- Tests green on the CI matrix.
- New behaviour has unit tests; compiler changes have golden tests.
- No benchmark regression > 2 % without justification.
- Docs updated; examples compile.
- Public API changes have an RFC reference and a CHANGELOG entry (plus a
  codemod during 0.x).
- No new warnings; no `TODO` without an issue ID.

## Conventions

- Zig 0.17.x. Support `current` and `current-1` per
  `docs/adr/0002-zig-version-policy.md`; compatibility shims live in
  `src/compat.zig`.
- Never process Zig or markup source with substring/regex heuristics. Decide on
  tokens/AST.
- Never add global mutable state in adapters or runtime code.
- Never copy-paste control-flow or style logic; share one implementation.
- Unknown classes and unknown props must be build errors, not silent no-ops.
- Do not loosen a test without an ADR.

## Known gotchas (Zig 0.17)

- `std.process.Init` replaces the old `main` signature; read args via
  `init.minimal.args.toSlice(arena)` and file I/O via `init.io`.
- `std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(n))`.
- `std.process.run(gpa, io, .{ .argv = … })` returns stdout/stderr buffers; the
  caller owns them.
- File writes use `createFile(io, path, .{ .truncate = true })` then
  `writeStreamingAll(io, bytes)`.
- Existing parser quirks are documented reproducers in `src/tests/reproducers.zig`.

## Flake policy

- CI must be deterministic. Any test that needs a window, GPU, or network is
  labelled and does not block the stub-backend jobs.
- A flaky test is quarantined by opening an issue, adding `skip` with the issue
  ID in the skip reason, and linking it in `docs/STATE.md`.
- Real-backend jobs (DVUI, Nanoui) are allowed to be slower; they fail the build
  only on compile/link errors, not on pixel timings.
