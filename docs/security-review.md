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

## Open items

- External audit before 1.0; wasm sandbox boundary review with WP 7.5;
  signed release artifacts (WP 11.6).
