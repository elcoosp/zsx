# ZSX governance

ZSX is developed in the open. This document describes how decisions are
made; it is intentionally lightweight until v1.0.

## Decision process

- **ADRs** (`docs/adr/`) record architecture decisions with context,
  options and consequences. A decision that contradicts an accepted ADR
  needs a superseding ADR.
- **RFCs** (`docs/rfc/`) are required for user-facing language/API changes:
  grammar, style language, backend contract, state model, public API
  surface. An RFC starts as a PR discussion, is marked *accepted* by a
  maintainer merge, and implementation follows in the milestone it targets.
- Day-to-day changes follow the work-package loop in `AGENTS.md`
  (tests first, small PRs, local gate green, docs + changelog updated).

## Roles

- **Maintainers** merge PRs, accept RFCs/ADRs, cut releases.
- **Contributors** open PRs against the work-package loop; first-time
  contributors are matched with a maintainer review buddy.

## Releases and support

- Versions follow SemVer; pre-1.0 minors may break with a changelog entry and
  a `zsx migrate` codemod where mechanical.
- The two most recent minor lines are supported with fixes; critical
  security fixes are backported to the current release line.
- A long-term-support policy for 1.x will be published with the 1.0
  release (WP 13.5); until then, support targets `main`.

## Security

See `SECURITY.md`. Reports are private until a fix ships.

## Code of conduct

Be kind, be technical, assume good faith. Disagreements about design go to
the RFC/ADR documents, not to people. Maintainers may remove comments or
contributions that violate this.
