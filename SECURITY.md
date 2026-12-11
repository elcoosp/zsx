# Security policy

## Reporting a vulnerability

Please report suspected vulnerabilities privately to the maintainers
(open a private security advisory on the GitHub repository, or email the
maintainers listed in `docs/GOVERNANCE.md` if no advisory channel exists).
Do not open a public issue for an unpatched vulnerability.

Include: affected version/commit, reproduction steps, and impact.

## Response targets

- Acknowledgement: within 3 business days.
- Fix or mitigation plan: within 14 days for high severity.
- Coordinated disclosure once a fix is available; credit for reporters.

## Trust boundary (read first)

A `.zsx` file **is code**, equivalent to a `.zig` file from the same
source. Expressions inside `zsx!{…}` (attribute values, event handlers,
control conditions, loop items) are spliced into generated Zig and run
in the consuming application. Consuming `.zsx` files from an untrusted
source is therefore equivalent to consuming `.zig` from that source —
pin and review them like dependencies. The tooling (checker, formatter,
LSP, wasm editor) is hardened against malicious *markup structure*
(crashes, traversal, injection into generated code from data contexts),
but it does not sandbox markup *expressions*, by design.

## Scope notes for auditors

Relevant surfaces: parsing untrusted `.zsx` files (lexer/parser/formatter,
fuzzed under WP 1.9/11.3), generated-code execution at build time,
SSR HTML escaping (WP 7.3 XSS suite), LSP path handling, and the
dependency set pinned in `build.zig.zon` files.
