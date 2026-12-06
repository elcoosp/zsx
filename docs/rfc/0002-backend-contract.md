# RFC 0002 — Backend contract v1

- **Status:** accepted (v1 core implemented; optional primitives reserved)
- **Author(s):** ZSX maintainers
- **Created:** 2026-11-28
- **Target milestone:** M4
- **Related ADR(s):** [ADR 0003](../adr/0003-scope-aware-codegen.md)

## Summary

Backends stay compile-time duck-typed: generated views call `ui.column(c,
opts)`, `ui.text(c, str, opts)` and so on directly. This RFC makes that shape
a declared contract. Every backend publishes `pub const caps`, implements the
required core primitives with the signatures below, and passes
`zsx.backend.verifyBackend(Backend)` in a comptime test. Verification is
compile-time only: there is no runtime interface object, vtable, allocation or
dispatch, so release binaries are unchanged.

## Motivation

Adapters grew independently (dvui, nanoui, HTML, stub). They reflect over
`opts` with `@hasField`, so a missing primitive or a changed parameter only
surfaces as a confusing error at a generated call site. There is no capability
metadata, so a view can use a primitive a backend does not implement, and the
docs cannot generate a support matrix. This is finding **F13** in the master
plan.

A declared contract plus comptime verification gives:

- one readable error at the backend, not at the caller;
- capability flags that the generator can emit as `requires_caps`;
- a basis for the conformance suite (WP 4.6) and generated support matrices;
- no performance cost, preserving the rejected-design boundary: declarative
  metadata is consumed at build time, never dispatched at runtime.

## Guide-level explanation

A backend is any type with the required primitives and a capability record:

```zig
pub fn Adapter(comptime W: type) type {
    return struct {
        pub const caps = .{
            .layout_stack = true,
            .layout_row = true,
            .content_text = true,
            .input_button = true,
            // ... every primitive this backend implements
        };

        pub fn column(c: *W, opts: anytype) Box { ... }
        pub fn row(c: *W, opts: anytype) Box { ... }
        pub fn text(c: *W, str: []const u8, opts: anytype) void { ... }
        // ...
    };
}
```

A backend author adds one test:

```zig
test "backend contract" {
    zsx.backend.verifyBackend(my_backend.Adapter(MyWriter));
}
```

Missing declarations, wrong parameter counts/types, wrong return types and
missing capability flags fail at compile time with a message naming the
primitive, for example:

```
zsx backend contract v1: `button` has a parameter with the wrong type
```

Capabilities are also usable by the generator (WP 4.2): if a view needs
`.input_select` and the selected backend's `caps` is false, the build fails
with the view span and suggests `fallback=`. The manifest (schema 4) records
per-element `caps` and a sorted `requires_caps`; `zsx-gen --caps` (wired from
`Options.caps`) performs the check before writing output. `fallback="<tag>"`
replaces the element's requirement; the attribute is consumed by the linter
and never emitted as a component field.

## Reference-level explanation

### Core primitives (required, verified)

`ctx` is the backend-defined context/writer (often `*Context`, `*Writer` or an
`anytype` resolved at the call site); `opts` is an anonymous option struct
whose fields are backend-specific. `Widget` is any struct with
`pub fn end(self: Widget) void`.

| Primitive | Signature | Return | Capability |
|---|---|---|---|
| `column` | `(ctx, opts)` | `Widget` | `layout_stack` |
| `row` | `(ctx, opts)` | `Widget` | `layout_row` |
| `text` | `(ctx, str: []const u8, opts)` | `void` | `content_text` |
| `button` | `(ctx, title: []const u8, opts)` | `bool` (clicked) | `input_button` |
| `textEntry` | `(ctx, buffer: []u8, opts)` | `void` | `input_text_entry` |
| `textArea` | `(ctx, buffer: []u8, opts)` | `void` | `input_textarea` |
| `checkbox` | `(ctx, title: []const u8, value: *bool, opts)` | `bool` (changed) | `input_checkbox` |
| `progress` | `(ctx, value: f32, opts)` | `void` | `feedback_progress` |
| `divider` | `(ctx, opts)` | `void` | `content_divider` |
| `slider` | `(ctx, value: *f32, opts)` | `bool` (changed) | `input_slider` |
| `toggle` | `(ctx, label: []const u8, value: *bool, opts)` | `bool` (changed) | `input_toggle` |
| `skeleton` | `(ctx, opts)` | `void` | `feedback_skeleton` |

`verifyBackend` checks, for each row:

1. `caps` exists and is a struct;
2. the declaration exists and is a function;
3. the parameter count matches;
4. concrete parameter types match (`anytype` is accepted for `ctx`/`opts`);
5. the return type matches (`bool`, `void`, or a struct with `end`);
6. the mapped capability is `true` in `caps`.

The check returns the first failure as `Audit{ issue, primitive }`;
`verifyBackend` turns it into a `@compileError`. `audit` is public so tests can
exercise negative cases without a compile failure.

### Reserved primitives (capability-gated, signatures before M6)

RFC-0002 reserves these names and capabilities. A backend may implement them
once its capability is declared; the contract verifier does not require them
in v1. Exact signatures are frozen by the conformance suite (WP 4.6) before
any Tier-1 backend claims them.

- Layout: `grid`, `scroll`, `spacer`, `portal` — `layout_grid`,
  `layout_scroll`, `layout_spacer`, `layout_portal`.
- Content: `richText`, `image`, `icon`, `canvas` — `content_rich_text`,
  `content_image`, `content_icon`, `content_canvas`.
- Input: `radio`, `select` — `input_radio`, `input_select`.
- Feedback: `spinner` — `feedback_spinner`.
- Hooks: overlay/focus/keyboard/IME/clipboard — `overlay`, `focus`,
  `keyboard`, `ime`, `clipboard`.
- Cross-cutting: `a11y`, `animation`.

Hooks use the same ownership rule as primitives: they consume borrowed
pointers valid for the frame and return nothing that outlives it.

### Ownership and id semantics

- `ctx` is borrowed; primitives must not store it beyond the call/frame.
- Slices (`[]const u8`, `[]u8`, `[]const Option`) are borrowed for the call
  unless a primitive documents a copy.
- `*bool`/`*f32` inputs are in-out: the backend writes only when the user
  changes the value.
- `Widget` scopes are LIFO; `end` is idempotent-by-convention and never
  allocates.
- `opts.id_extra: ?usize` is the only id input in v1. The generator owns the
  stable-id scheme (WP 2.2); backends must treat ids as opaque and must not
  derive layout or identity from pointer values.

### Error model

The contract errors are compile-time strings. They name the primitive and the
class of failure; they never mention generated file paths. Build-time
capability linting (WP 4.2) is a separate layer that reports at the `.zsx`
span.

## Drawbacks

- Adding a required primitive is a breaking change for every backend. v1 is
  deliberately limited to the primitives already shipped, so all existing
  adapters conform today.
- Capability booleans can drift from real behaviour; the conformance suite is
  what keeps them honest, not the type system.
- The verifier cannot enforce semantics (for example that `toggle` writes only
  on change), only shape.

## Alternatives

- **Runtime trait object / vtable.** Rejected in the master plan: it adds
  dispatch, allocation and a second ABI for no benefit in a compile-time
  framework.
- **Required exact `opts` struct per primitive.** Rejected for v1: options
  differ per backend and are still being narrowed (WP 4.9). v1 checks fixed
  value parameters and return shapes; option structs are validated by the
  conformance suite instead.
- **Zig `anytype` only.** Rejected: the point of the contract is to fail at
  the backend with a readable message rather than at a generated call site.

## Unresolved questions

- Final signatures for reserved primitives and hooks (WP 4.6/4.9).
- Whether image/icon sources are enums, handles or borrowed slices.
- Whether animation hooks belong in the primitive set or in a separate
  scheduler interface.
- Capability fallback syntax details (`fallback=` attribute) land with WP 4.2.

## Acceptance / test plan

- Unit tests in `src/rt/backend.zig`: complete fake backend passes; missing
  caps, missing primitive, wrong arity, wrong parameter and missing capability
  are reported as distinct `Issue` values.
- Adapter tests in `src/tests/backend.zig`: `html.Adapter(Writer)`,
  `dvui.Adapter(StubDvui)` and `nanoui.Adapter(StubNanoui)` pass
  `verifyBackend`.
- Capability count/defaults are unit-tested.
- Future WPs add ≥ 30 negative-compile cases (4.2) and conformance tests
  (4.6).

## Migration

None for 0.x users. Backends gain a `caps` declaration; the shipped adapters
already do. No generated code changes.
