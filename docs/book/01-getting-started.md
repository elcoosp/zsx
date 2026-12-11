# Getting started

ZSX turns `.zsx` files (Zig outside, markup inside `zsx!{ ... }`) into plain
Zig at build time — no runtime parser in release binaries.

```bash
zig build zsx -Dcmd=init --template app   # or: zsx init --template app
cd <project> && zig build run
```

A first view:

```zsx
pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
    zsx!{
        <column class="p-4 gap-2">
            <label>Hello, ZSX</label>
            <button on:click={ctx.save()}>Save</button>
        </column>
    }
}
```

Next: [Views and markup](02-views.md).
