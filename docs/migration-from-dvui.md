# Migrating from hand-written dvui code

Your dvui widgets stay dvui widgets — the migration is in how they're
described, not in what renders.

## The mapping

| dvui (hand-written) | ZSX |
|---|---|
| `dvui.box(src, .{.dir=.vertical}, opts)` + `defer box.deinit()` | `<column>…</column>` via the dvui adapter |
| `dvui.labelNoFmt(src, text, .{}, opts)` | `<label>text</label>` |
| `dvui.button(src, label, .{}, opts)` + `if (clicked)` | `<button on:click={expr}>label</button>` |
| `dvui.textEntry(src, init, opts)` | `<Input buffer={&ctx.buf} placeholder="…" />` |
| `dvui.scrollArea(...)` around content | scroll framing in the app loop (adapter containers are plain boxes) |
| Manual `Options{}` per widget | utility classes (`p-4`, `bg-blue-500`, `rounded-md`) resolved at build time |

## Steps

1. Add ZSX as a path/URL dependency and `zsx.addViews(...)` to your build.
2. Extract one screen into a `.zsx` view; keep the `ctx` struct you already
   have (fields + methods map 1:1 to `{ctx.field}` holes and handlers).
3. Replace dvui widget calls screen-by-screen with markup; run
   `zsx check` per file as you go.
4. Keep hand-written dvui for anything markup can't express yet (custom
   canvas drawing) — the two compose in the same frame function.

The todo example (`examples/todo`) is a worked version of this migration.
