# Testing views with `zsx-test`

`zsx.testing` (M4 WP 4.7) is a Testing-Library-style harness over the
[headless backend](adr/0012-headless-backend.md). It owns a retained scene,
renders it on demand, and answers queries against the accessibility tree — no
window, GPU, font or real clock involved, so tests run anywhere with
`zig build test`.

## Cookbook

```zig
const std = @import("std");
const zsx = @import("zsx");

test "save flow" {
    var h = try zsx.testing.Harness.init(std.testing.allocator, 320, 200);
    defer h.deinit();

    const ui = zsx.headless.Adapter(zsx.headless.Scene);
    const col = ui.column(h.scenePtr(), .{ .gap = 4 });
    ui.text(h.scenePtr(), "Hello", .{});
    _ = ui.button(h.scenePtr(), "Save", .{});
    var name_buf: [32]u8 = undefined;
    @memset(&name_buf, 0);
    ui.textEntry(h.scenePtr(), &name_buf, .{ .placeholder = "Name" });
    col.end();

    // Queries (fail with error.NotFound / error.MultipleFound)
    const save = try h.getByRole(.button, .{ .name = "Save" });
    const hello = try h.getByText("Hello");
    try h.expectText(hello, "Hello");
    try std.testing.expect((try h.queryByRole(.button, .{ .name = "Nope" })) == null);

    // Actions mutate the scene and re-render lazily
    try h.click(save);
    const entry = try h.getByRole(.text_entry, .{ .name = "Name" });
    try h.typeText(entry, "Ada");
    try h.press(entry, "Backspace"); // "Ad"
    try h.press(entry, "Tab");       // focus moves in document order

    // Snapshots
    const a11y = try h.snapshotA11y();
    defer h.a.free(a11y);
    const pixels = try h.snapshot(.pixels);
    defer h.a.free(pixels);
}
```

## Queries

- `getByRole(role, .{ .name = ... })`, `queryByRole` (nullable),
  `getAllByRole` — matched against a11y role + accessible name.
- `getByText(text)` — matches a node's name or value.
- `expectText(element, expected)` — asserts name/value equality.
- `box(element)` — the laid-out box from the a11y bounds.

## Actions

- `click(el)` — focuses the element; toggles checkbox/switch state.
- `typeText(el, text)` — replaces a text entry/textarea value (focuses it).
- `press(el, key)` — `Enter`/`Space` activate, `Tab` moves focus to the next
  focusable element, `Arrow*` nudges a slider, `Backspace` edits text,
  `Escape` blurs. Focus state is exposed as `focused` in a11y snapshots.

## Snapshots

- `snapshotA11y()` / `expectA11y(expected)` — deterministic indented tree
  (`role "name" value="…" checked=… focused=… children=N`).
- `snapshotPixels()` — raw RGBA8 bytes; `expectPixels(ref, tolerance)` compares
  two canvases per channel with a tolerance. `png()` returns deterministic
  PNG bytes when you need a file-shaped artifact.

## Fake clock

`h.advance(ms)` advances the harness clock (`h.clock.now_ms`) deterministically
— for animation/timer logic under test, never wall-clock time.

The harness is covered by `src/tests/test_harness.zig` and the
[conformance corpus](STATE.md) drives the same primitives against every
backend. Build-time accessibility problems in the markup itself are linted
separately: see the a11y codes in [`docs/errors/`](errors/README.md)
(ZSX0025–ZSX0027, WP 4.8).

## Visual regression (pixel snapshots in CI)

For rendered-output drift, `zig build visual` renders the deterministic
corpus in `zsx.visual` and diffs it against the PNG baselines in
`spec/visual/` (perceptual delta + per-channel tolerance). It always writes
`zig-out/visual/report.html` — baseline/actual/diff images for every failing
case — which CI uploads as an artifact on failure. After an intended visual
change, run `zig build visual -Dupdate-visual` and review the PNG diff in
the PR before committing the new baselines.
