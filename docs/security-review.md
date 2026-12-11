# Security review (WP 11.5)

Threat model and first-pass review findings. This is a living document;
a full external audit is tracked for the RC phase.

## Assets and entry points

| Surface | Untrusted input | Mitigations in place |
|---|---|---|
| `.zsx` parser/formatter/checker | malicious markup from dependencies | discovery by extension only; bounded reads (10 MiB); recovery parser never crashes (fuzz corpus `spec/fuzz/`, WP 1.9); no eval of markup |
| Generated Zig | build-time code execution by design | views are code — same trust as the app's own Zig; documented in README dependencyuse |
| SSR HTML output | user strings in text/attributes | context escaping everywhere (`<`, `>`, `&`, `"`, `'` in attributes); XSS suite in `src/adapters/html.zig` tests (WP 7.3) |
| `zsx build` diagnostic remapping | attacker-controlled build output | remapping is string-only (no execution); paths from the build are treated as data |
| LSP server | workspace files, protocol messages | length-bounded framing; no filesystem writes outside the workspace document set |
| Dependency fetching | supply chain | lazy deps; hashes pinned in `build.zig.zon`; consumer CI asserts toolkits aren't fetched for stub builds |

## Findings from this pass

- Text and attribute escaping in the HTML adapter covers `<>&"'` in both
  text and attribute positions (XSS tests pin attribute breakout).
- File reads in CLI/check paths are size-limited (`max_file_bytes`).
- The watcher/build loops execute only the project's own `zig build`.
- No shell interpolation anywhere in tooling: subprocesses use argv arrays.

## Findings from the RC-candidate pass (2026-12-11)

- `zsx web serve` traversal guard verified live over HTTP: `../` escapes
  return 403, missing files 404, index/CSS 200; a relative-root crash found
  by the smoke test was fixed (open cwd-relative dirs, never absolute-only).
- DOM hydration client (`docs/hydrate.js`) patches text via `textContent`
  only — binding values are never parsed as HTML (no `innerHTML` anywhere
  in shipped JS); id-order and missing-id mismatches are reported, not
  silently applied.
- In-browser editor (`docs/editor.html` + `zsx-wasm-editor.wasm`): source
  never leaves the page (no fetch of user input, no network writes); the
  wasm module exposes only check/format over a bounded static scratch
  buffer (64 KiB input cap enforced host-side; 256 KiB output buffer).
  A host/allocator overlap found by the Node smoke test (arena pages
  growing into a caller-chosen scratch offset) was fixed by giving the
  module a dedicated static input buffer.
- Inspector socket binds `127.0.0.1` only (loopback; not exposed on LAN).
- Release signing: the Ed25519 private key lives only in CI secrets
  (`ZSX_SIGNING_KEY`, uploaded 2026-12-11) and never in the repo; the
  public key (`docs/signing-pubkey.txt`) verifies release checksums with
  `ssh-keygen -Y verify`. Sign+verify exercised locally before wiring.
- Fuzz evidence: 1M valid + 1M mutated front-end cases pass without a
  crash (`zig build fuzz -Dfuzz-iterations=1000000`); nightly 10^6
  workflow runs in CI.

## Independent audit (2026-12-11)

A fresh-context independent review was performed and every confirmed
finding (F0–F11) fixed with regression tests; suspected/residual items
S1–S6 are tracked there. Full report: `docs/security-audit-2026-12-11.md`.
This was an independent-model review, not a human audit firm — that
engagement remains open below.

## Open items

- Human external audit by an independent firm before 1.0 (this document
  plus the 2026-12-11 audit report are the evidence pack);
  wasm sandbox boundary review with WP 7.5 depth (DOM ops);
  cimgui/raylib platform backends run with the host process's privileges
  like every other adapter (no sandbox claimed).
