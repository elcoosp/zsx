# Independent security audit — 2026-12-11

**Method.** A fresh-context reviewer with no authorship stake in the code
performed a read-only adversarial review of the CLI/tooling front-end,
codegen, HTML adapter, browser assets, wasm modules, dev servers, build
helpers, and CI workflows, including live runs of the built `zsx` binary
against crafted inputs. The maintainer then adjudicated every finding:
each CONFIRMED item was reproduced independently and fixed with a
regression test before this report was finalized. This is an
independent-model review, **not** a human external audit firm engagement;
that engagement remains an open item before 1.0.

**Headline.** No critical RCE or sandbox escape was found within the
intended trust model (a `.zsx` file is code — see `SECURITY.md`). The
load-bearing defects were one stack-overflow DoS, one HTML injection via
`font_family`, data-to-code splices in codegen, and dev-server/resource
hardening gaps. All confirmed findings below are fixed.

## Confirmed findings and dispositions

| ID | Sev | Finding | Disposition |
|---|---|---|---|
| F0 | Info | `.zsx` expressions are arbitrary Zig by design (trust boundary) | Documented in `SECURITY.md` |
| F1 | Medium | Deep nesting (≥3000) segfaults checker/gen/LSP/wasm via unbounded recursion in HIR/a11y/codegen consumers | **Fixed:** 512 depth cap in `cst.Parser.push` with new `ZSX0028 nesting_too_deep` diagnostic; error-token recovery without diagnostic flood; `lintMarkup` surfaces only the depth diagnostic (no double-reporting). Regression tests in `src/tests/depth.zig`; live repro now exits 1 with one error |
| F2 | Medium | `font_family` (from theme.zon/app data) interpolated unescaped into `style="…"` and atomic CSS → attribute breakout / CSS injection | **Fixed:** safe-charset filter (alnum, space, `-_,'()`) at the HTML adapter boundary — covers inline and atomic modes (both share the builder). XSS-suite regression test |
| F3 | Medium | Slot names, attribute names, dotted tag segments, loop bindings spliced as identifiers without validation | **Fixed:** identifier validation in checker (tag paths → `ZSX0012`, Slot names → `ZSX0024`) and codegen defense-in-depth (`propsLiteral` field names, slot fields, tag paths, loop bindings → generation error). Regression tests in `src/tests/checker.zig` |
| F4 | Medium-Low | `zsx web serve`: backslash traversal (Windows), symlink escape, per-request arena leak, sequential accept loop | **Fixed** traversal + symlink (canonicalize via `realPathFileAlloc`, prefix-contain under root; reject `\`, `%`, `:` segments) + per-request arena. Sequential loop retained (loopback dev server) — residual noted |
| F5 | Low-Med | Inspector socket: incomplete JSON escaping in responses; sequential loop | **Fixed** escaping (full JSON string escape incl. controls). Loopback-only bind retained; sequential loop residual documented |
| F6 | Low | LSP: unbounded `Content-Length` + header lines against process arena | **Fixed:** 64 MiB message cap, 32-header-line cap, `error.MessageTooLarge` |
| F7 | Low | VLQ decoder: `u6` shift wraps before its guard; i64 accumulation overflow | **Fixed:** `u64` accumulator + `usize` shift guarded before use; checked accumulation → `error.InvalidVlq`. Regression test (20 continuation chars) |
| F8 | Low | `zsx-gen` argv parser past-the-end index on trailing flag | **Fixed:** per-flag bounds checks with usage-style error |
| F9 | Low | CI: no top-level token permissions in `ci.yml` (executes PR build code) | **Fixed:** `permissions: contents: read`. Actions still tag-pinned (SHA-pinning tracked as hardening backlog) |
| F10 | Low-Med | Wasm host contract trusts pointer/length; playground host wrote without cap | **Fixed:** exports validate scratch-pointer identity + length cap; `zsx_set_text` length clamped (64 KiB); playground host truncates input to its buffer region |
| F11 | Info/Low | Diagnostic remapper renders frames for header-named paths without containment | **Fixed:** frame rendering requires the canonical source path to be inside the current tree |

## Suspected / residual (not confirmed exploitable)

- **S1** Windows drive-letter paths in the web server — mitigated by the
  `:`-segment rejection in the F4 fix; not separately reproduced.
- **S2** `zsx fmt --write` / `migrate --write` follow symlinks for
  explicitly-passed paths and write non-atomically. Auto-collected paths
  skip non-regular files. Residual: document + consider temp+rename.
- **S3** `zsx init --force` into a pre-seeded tree with symlinked subdirs
  could redirect template writes. Residual (requires hostile target dir).
- **S4** Unbounded line reads (inspector commands, LSP headers) — LSP now
  capped (F6); inspector relies on its 8 KiB buffered reader chunking.
- **S5** `zsx dev`/`watch` executes the watched checkout's `build.zig` on
  change — standard dev-loop behavior; documented here.
- **S6** Float→int conversions in HTML adapter can panic on NaN/huge
  app-supplied style values (developer-controlled input only).

## Surfaces verified sound

Codegen string escaping (`escapeString`); HTML text/attribute escaping
(no `href`/`src` surface); browser assets (no `innerHTML`); process
execution via argv arrays only (no shell); generator invocation via
typed build args; 10 MiB bounded file reads; discovery walks skip
non-regular entries; sourcemap JSON writer escaping; checker zig-syntax
masking. No secrets in the repository (only the Ed25519 public key);
all dependencies hash-pinned and lazy.

## Reproduction artifacts

- F1: 3000-deep generated `.zsx` — before: segfault; after: single
  `ZSX0028` error, exit 1.
- F2: `font_family = "x\" onmouseover=\"alert(1)…"` — stripped to safe
  charset at render.
- F7: VLQ string of 13+ continuation chars — before: panic/wrap; after:
  `error.InvalidVlq`.
