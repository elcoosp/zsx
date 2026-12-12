# AGENTS.md — Documentation Authoring Rules

This directory contains the ZSX documentation site (Astro Starlight). Any agent or human adding pages here follows the rules below.

## Information architecture (Diátaxis)

One type per page. Mixing types on one page is forbidden.

| Type | Folder | Purpose |
|------|--------|---------|
| Tutorial | `src/content/docs/tutorials/` | Learning-oriented: one golden path, zero assumptions. |
| How-to | `src/content/docs/guides/` | Task-oriented: solve a specific problem for a reader who knows the basics. |
| Reference | `src/content/docs/reference/` | Information-oriented: complete, precise, table-first, no narrative. |
| Explanation | `src/content/docs/explanation/` | Understanding-oriented: design rationale and background. |

Every page's frontmatter carries `title`, `description` (one sentence, SEO/AI-ready), and `type` (`tutorial`, `how-to`, `reference`, or `explanation`).

## Source-of-truth policy

- Never invent features, flags, options, or diagnostics. Verify every claim against the ZSX repository (`../`, parent of `site/`): registry in `src/rt/registry.zig`, codes in `src/rt/diag.zig`, CLI help in `spec/cli/help.txt`, status in `../docs/STATE.md`.
- Reference tables (components, diagnostics, support matrix) are generated from source — regenerate, don't hand-edit.
- Mark experimental or partial features explicitly with `<Aside type="caution">`.

## i18n policy

- English is the root locale; French mirrors live under `src/content/docs/fr/`.
- Starlight falls back to English for untranslated pages. Translate landing + tutorials + guides first; reference/explanation may lag (fallback), but every new EN page in tutorials/guides needs an FR counterpart in the same change.

## Writing style

- Second person ("you"), present tense, active voice.
- Imperative for instructions ("Run `zig build run`").
- Never use the words "simply", "just", "easy", or "obviously".
- Every page ends with a "Next steps" section using `<LinkCard>`.
- Code blocks always specify a language tag (`bash`, `zig`, `js`, `json`).

## Tooling

- Package manager of record: **pnpm**. No npm or Yarn lockfiles.
- `pnpm build` must pass. Broken internal links fail via the toolkit validators.
- `pnpm typecheck` must pass: TypeScript is pinned to **6.x** because `astro check` does not support TypeScript 7.
- `pnpm lint` runs the docs-toolkit markdown lint.

## Deployment

GitHub Pages (`.github/workflows/pages.yml` in the repo root) builds this site plus the wasm modules (`zsx-wasm-hello.wasm`, `zsx-wasm-editor.wasm`) copied into `dist/`, so `/playground.html` and `/editor.html` work beside the docs. The site base path is `/zsx` (project Pages site).
