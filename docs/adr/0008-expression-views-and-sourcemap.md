# ADR 0008 — Expression views, `.zsxmap`, closed prop values

- Status: accepted
- Date: 2026-11-22
- Work packages: M2 WP 2.7, WP 2.8 (first slice), WP 2.5 (slice 2)

## Context

Three M2 gaps remained after events v2:

1. `zsx!{…}` only worked as a statement; `const v = zsx!{…}` was a syntax
   error in the generated file.
2. Generated code had no mapping back to `.zsx` lines, and tooling had no
   machine-readable list of what a view uses.
3. Unknown enum-style prop strings (`variant="primry"`) silently fell back to
   the component default instead of erroring.

## Decision

### 2.7 Expression position

The Zig token immediately before the block decides the lowering: `=`,
`return`, `(`, `,`, `:`, `=>` and `[` mean expression position; anything else
keeps the statement lowering. This is a token test, never a substring probe.

An expression block becomes a **container-level generic factory** emitted in
the preamble, plus a value at the use site:

```zig
fn ZsxView_0(comptime Ui: type, comptime C: type, comptime Ctx: type, comptime Cap0: type) type {
    return struct {
        ctx: Ctx,
        title: Cap0,
        pub fn render(self: @This(), ui: Ui, c: C) void {
            const ctx = self.ctx;
            const title = self.title;
            /* body */
        }
    };
}
const v = ZsxView_0(@TypeOf(ui), @TypeOf(c), @TypeOf(ctx), @TypeOf(title)){ .ctx = ctx, .title = title };
```

The factory is at file scope, so its `ui`/`c` parameters do not shadow the
containing function's parameters (Zig forbids shadowing). `ctx` is captured by
value (a pointer in normal views). The value exposes `render(ui, c)`, which is
enough to store it, pass it as a prop, or render it immediately.

Captures: `src/rt/zigscope.zig` tokenizes the block-masked Zig source and
follows brace scopes, function parameters, `const`/`var` declarations and
`for`/`if`/`while`/`switch` payloads. At a block offset it yields the local
names in scope; names the body reads as variables (not as `.field`) and does
not declare itself become capture fields. Container-level declarations are
never captured because they are already visible at the use site. This is a
lexical approximation: a mistaken extra capture is rejected by the Zig
compiler rather than silently changing resolution.

### 2.8 `.zsxmap`

`zsx-gen --map <path>` writes a versioned JSON manifest:

```json
{"schema":3,"source":"src/views/home.zsx","generated_lines":42,
 "blocks":[{"index":0,"source":[3,9],"generated":[3,8]}],
 "components":["Card","shadcn.Button"],"events":["click"],
 "elements":[{"tag":"Card","source":40,"component":true,
   "props":[{"name":"title","kind":"string","value":"Hi","source":45}],
   "slots":["header","content"]}],
 "sources":["src/views/home.zsx"],"mappings":";;;AAEQ;AACI;..."}
```

- Lines are 1-based and inclusive. I1 keeps pass-through Zig and generated
  statements on their source lines, so a statement block's generated range
  starts at its source start; the hoisted preamble and generator header live
  at end-of-file and do not shift the body.
- `sourcemap.collect` walks the lowered AST and records registry-known or
  capitalised/namespaced tags (excluding structural `Slot`) and event names
  without the `on:`/`on_` prefix. Lists are sorted and de-duplicated.
- The schema number is bumped on incompatible changes. Block ranges give
  coarse editor jumps; schema 2 adds per-line VLQ segments for column-accurate
  navigation.

Schema 2 adds a standard source-map v3 pair. The emitter prepends
`//@zsxmap:<block>:<offset>` markers to every generated statement (element,
text, expression and control-flow line); the preprocessor strips them and
emits one Base64-VLQ segment per generated line with generated column 0,
source index 0, and the `.zsx` line/column of the marker. Markers survive into
the hoisted preamble, so expression-view bodies map too. Hoisted event-handler
factories at end-of-file are marked line-by-line against the event attribute.
Lines emitted by helper factories without a user construct remain unmapped.

Schema 3 adds `elements`: the document-order element/component instances with
their opening-tag byte offset, closed props (`name`, `kind`, `value`, offset)
and slot names (`<Slot name="…">` plus `content` when a component has non-slot
children). `components`/`events` remain sorted summary lists for quick
filtering. Attribute spans are carried by the CST lowering; the legacy parser
sets offset 0.

### 2.5 Closed prop values

The registry gains `enums` per component. The checker validates `.string`
attribute values for those props and reports `ZSX0024 invalid_prop_value` with
a did-you-mean. An empty string means "use the default"; `.expression` values
are not statically checkable and pass. `zsx-gen` runs the same checker, so the
error is a build error at the `.zsx` line.

## Consequences

- Expression views need the names `ui`, `c` and `ctx` in scope at the use site
  (the same convention as generated view functions).
- Every generated view now has a companion `.zsxmap` in the build cache and
  `View.map` points at it, so later tooling (LSP, debugger) can consume it
  without re-running codegen.
- Closed prop values are a registry responsibility, not a type-system one;
  typed `Component.Props{}` literals remain future work because event fields
  need a typed callback representation.
