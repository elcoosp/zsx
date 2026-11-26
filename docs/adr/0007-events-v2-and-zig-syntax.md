# ADR 0007 — Events v2, build strategy plumbing, Zig-side syntax check

- Status: accepted
- Date: 2026-11-22
- Work packages: M2 WP 2.6 (rest), WP 2.10 (strategy), WP 1.4 (S1 outcome)

## Context

Three gaps remained after the 0.4.0 slice:

1. `on:click={ctx.save}` was emitted literally, so Zig saw a method value where
   an expression statement was expected. Handlers also had no typed way to be
   passed to an adapter, and only `Button` delivered an event.
2. Discovery was non-recursive and `zsx-gen` had no notion of a lowering
   strategy, so per-view configuration could not be expressed.
3. A Zig typo outside `zsx!{…}` was only diagnosed after codegen, against the
   generated file, not the `.zsx` line the user wrote.

## Decision

1. **Bare method refs.** `codegen.normalizeHandlerExpr` tokenizes the handler
   expression; if it consists only of identifiers separated by `.` (at least
   one dot) it is called by appending `()`. Anything else (`ctx.save()`,
   `ctx.remove(item)`, a function name, a block) is unchanged. This is a token
   test, not a substring probe.
2. **Type-erased markup handlers.** Markup-generated handlers use
   `callback.Handler` (`{ context, invoke_fn }`, `invoke()` with no arguments).
   The expression's `ctx` and loop locals are captured in a local state struct
   produced by a container-level `ZsxHandlerFactory_…`; `invokeHandler` also
   accepts legacy `call(ctx)` structs and plain functions.
3. **`Callback(T)`.** `src/lib/callback.zig` defines a zero-allocation
   `{ context: ?*anyopaque, call_fn }` pair with `init(ctx, f)` / `call(arg)`.
   It is exported as `zsx.Callback` and `shadcn.Callback`, and is the type
   adapters use for value-carrying events.
4. **Non-click events.** `Checkbox`, `Switch` and `Slider` capture the adapter
   return value and invoke `on_change` through `shadcn.invokeHandler` when the
   props type has that field. The DVUI stub gained `queue_change()` /
   `takeChange()` so tests drive changes deterministically; the real adapter
   queues the same way.
5. **Strategy plumbing.** `zsx.Options.strategy` (default `.immediate`) and
   per-view `ViewConfig.strategy` are forwarded to `zsx-gen --strategy`. The
   generator accepts only `immediate` in 0.4 and returns
   `error.UnsupportedStrategy` otherwise, so an unknown strategy cannot silently
   produce `.immediate` output.
6. **Recursive discovery.** `Options.recursive` walks subdirectories of `.dir`;
   module names remain the file stem (duplicate stems stay the consumer's
   responsibility, now across the whole recursive set).
7. **Zig syntax check.** `checker.checkZigSyntax` allocates a sentinel copy of
   the source, overwrites each closed block with `{` + spaces + `}` (same byte
   length), parses with `std.zig.Ast`, and reports each parser error at the
   original offset as `ZSX0023 zig-syntax`. It runs in `zsx check` (opt out
   with `--no-zig-check`) and in `zsx-gen`. Only syntax is checked; types and
   names remain the Zig compiler's job. Unclosed blocks are skipped because the
   markup checker already reports them.

## Consequences

- `on:click={ctx.save}` now means "call it"; users who wanted the value must
  write a wrapper expression.
- `Callback(T)` is deliberately not `anytype`-erased at the call site: the
  context pointer is unchecked, matching usual C-style callbacks; the `call`
  function is monomorphized per `T`.
- A future strategy can be added by extending `Strategy` and teaching the
  generator, without changing the build API.
- Zig syntax errors surface before codegen and point at the `.zsx` file; the
  cost is one extra `Ast.parse` of the file per check (no AST is retained).
- The block→`{}` rewrite means syntax *inside* markup is not checked by this
  pass; that is the markup parser's job, and the two diagnostics never overlap.
