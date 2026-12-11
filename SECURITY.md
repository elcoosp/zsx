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

## Scope notes for auditors

Relevant surfaces: parsing untrusted `.zsx` files (lexer/parser/formatter,
fuzzed under WP 1.9/11.3), generated-code execution at build time,
SSR HTML escaping (WP 7.3 XSS suite), LSP path handling, and the
dependency set pinned in `build.zig.zon` files.
