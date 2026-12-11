# Talks and articles kit (WP 12.9)

Reusable outlines for talks/articles about ZSX. Each is ~20 minutes of
material plus live demos from this repo.

## 1. "No runtime parser" (codegen deep-dive)
- The problem: markup-as-strings and runtime reflection in UI libraries.
- Demo: edit `src/views/playground.zsx`, `zig build golden` diff.
- Line-preserving emission + sourcemaps (WP 2.8); token-based, never substring.

## 2. "One layout engine, four backends"
- Layout as a pure function (WP 4.3); headless reference backend (4.5).
- Demo: same view through dvui/TUI/HTML/headless; conformance report.

## 3. "Styles without a cascade"
- RFC-0003 in practice: last-token-wins, variants as layers, theme tokens.
- Demo: utilities_demo + dark: swap; unknown-class suggestions live.

## 4. "Testing UI like a library"
- Testing-Library-style harness, conformance corpus, visual baselines.
- Demo: record/replay, expectNoAllocs, tampered baseline → HTML report.
