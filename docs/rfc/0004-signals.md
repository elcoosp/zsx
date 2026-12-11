# RFC 0004 — `zsx.state` signals

- **Status:** accepted (semantics frozen; implementation lands M7)
- **Author(s):** ZSX maintainers
- **Created:** 2026-12-11
- **Target milestone:** M7
- **Related:** [RFC-0002](0002-backend-contract.md) (backends),
  [ADR-0012](../adr/0012-headless-backend.md) (headless reference backend)

## Summary

ZSX gains a small reactive-state API — `Signal(T)`, `Memo`, `Effect`,
`Store` — with **identical semantics on immediate and retained backends**.
On immediate backends (dvui, raylib, TUI, headless) a signal is a plain
value: reading it in a frame is an ordinary field access with zero tracking
overhead, because the whole view re-runs every frame anyway. On retained
backends (web/Wasm), reads are tracked: a dynamic hole records the signals
it read, and writes schedule only the affected bindings. The API surface,
ownership rules and batching semantics are identical; only the read cost
differs, and it is documented per backend.

## Motivation

Today state lives in a hand-written `ctx` struct and views re-run blindly.
That is correct and fast on immediate backends, but the web/retained
strategy (WP 7.4) needs fine-grained updates: re-rendering a whole retained
tree per keystroke defeats the retained model. Signals give both worlds one
vocabulary — and, crucially, one test story: the same semantics tests run
against the headless reference backend and against the retained binding
table.

## Guide-level explanation

```zig
const count = zsx.state.Signal(i32).init(0);
const doubled = zsx.state.Memo(i32).init(count, struct {
    fn compute(c: *const Signal(i32)) i32 { return c.get() * 2; }
}.compute);

count.set(21);
std.debug.print("{d}", .{doubled.get()}); // 42 — memo recomputes lazily
```

In a view, dynamic holes read signals like fields:

```zsx
<column>
  <label>{count.get()}</label>
  <button on:click={count.inc()}>Increment</button>
</column>
```

`count.inc()` is sugar the view author defines on their store type; the
library provides get/set/update and batching, not per-type helpers.

## Reference-level explanation

### Types

- `Signal(T)` — a mutable cell. `get()` reads (tracked on retained
  backends, untracked plain read elsewhere), `set(v)` writes and notifies,
  `update(f)` is `set(f(get()))` under one batch.
- `Memo(T)` — a derived cell computed from other cells. Lazy: recomputation
  happens on first `get()` after a dependency changed, never eagerly.
  Cycles are a programming error caught by a debug assertion (tracked
  evaluation stack), not a runtime rescue.
- `Effect(fn)` — runs `fn` immediately, re-runs when any signal read inside
  it changes. Effects own their subscriptions; `dispose()` unsubscribes.
- `Store` — a struct of signals with a single arena per store scope.
  Stores are the unit views receive (today's `ctx`); converting a `ctx`
  field to a signal does not change view syntax.

### Semantics

- **Batching**: writes inside `batch(fn)` (or inside one event handler)
  notify once, after the outermost batch ends. Nested batches flatten.
  Effects and retained bindings never observe intermediate values.
- **Equality**: `set` with a value equal to the current one (via `==` for
  comparable `T`, pointer identity otherwise) is a no-op — no notification.
  This is what makes render loops convergent on retained backends.
- **Tracking scope**: reads are tracked only while an effect/memo/binding is
  evaluating. Reads elsewhere are plain. On immediate backends there is no
  tracking at all (the flag is comptime-false), so `get()` is a field load.
- **Ownership**: a signal owns its value storage inline (`T` stored by
  value; no boxing, no hidden allocation). Subscriptions are allocated from
  the arena passed at `Signal.init` time, scoped to the owning component.
  Disposal frees the whole scope at once — no per-signal free.
- **Threading**: single-threaded by contract (all ZSX backends are
  single-threaded UI loops in v1). No locks, no atomics.

### Retained binding (WP 7.4 interaction)

Each dynamic hole in a retained view evaluates inside an implicit effect
whose reads become that hole's dependency set — the HIR dependency analysis
(WP 7.2) classifies holes as static (no signal reads → evaluated once) or
dynamic (tracked). A write then schedules exactly the holes whose sets
contain the signal. No VDOM, no whole-tree diff.

### Testing

Semantics tests (this RFC's acceptance spec) run against headless first:
batching collapses notifications, memo laziness (compute count), effect
disposal stops re-runs, equality no-op, nested batches flatten. The same
suite runs against the retained backend in WP 7.4 with identical
expectations.

## Drawbacks

- Two execution models share one API; authors must understand that
  immediate backends re-run everything (cheap) while retained backends
  re-run only tracked holes. The model is simple, but surprises are
  possible when porting stateful logic between them.
- No async/derived-async story in v1: effects are synchronous.

## Alternatives

- **External store only (zustand-style `ctx` + subscribe).** Rejected as the
  *sole* mechanism: retained bindings need per-hole granularity, which a
  whole-store subscription cannot express.
- **Full reactive graph with computed/glitch-free propagation ordering.**
  Rejected for v1: topological scheduling machinery is unjustified until a
  backend demonstrates glitches; lazy memos + batching cover the cases the
  retained lowering (7.4) actually hits.
- **DOM-style event listeners per widget.** Rejected: backend-specific,
  breaks the one-API rule.

## Unresolved questions

- Signal identity across hot reload (WP 9.1): state preservation keys —
  stable IDs from HIR (WP 2.2) are the leading candidate.
- Whether `Store` should offer selector subscriptions for retained lists
  (keyed `{for}` reconcile in 7.4 may subsume this).

## Acceptance / test plan

This RFC is accepted when the semantics above are frozen (this document).
Implementation acceptance (M7): the semantics test suite (batching, memo
laziness, disposal, equality, nesting) green on headless, then identical on
the retained backend.
