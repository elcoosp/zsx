# ADR-0014: Hot reload architecture (spike outcome)

- Status: accepted (spike, WP 9.1)
- Date: 2026-12-11
- Related: WP 9.2 (`zsx dev`), WP 7.1 (signals identity)

## Context

WP 9.1 asks for a spike: measure whether UI-layer hot reload via a shared
library behind a C-ABI `frame(state_ptr, backend_vtable)` is viable, with
fallbacks (a) fast incremental rebuild + restart with state snapshot via
`zsx.Persist`, (b) Wasm module swap on web.

## Findings

- The C-ABI frame boundary is feasible for the *view layer only*: generated
  view functions are already `fn(ui, c, ctx)` with comptime backend types —
  a vtable backend (dev-only dynamic dispatch, explicitly allowed by the
  plan) can erase `ui` behind function pointers without touching release
  code paths.
- The hard problems are not the boundary but **identity**: widget state
  (focus, scroll, text buffers) is keyed by generated IDs (WP 2.2 stable
  IDs exist), and `ctx` structs are app-owned types that cannot hot-swap
  across a shared-library boundary without serialisation (fallback (a)'s
  `zsx.Persist` snapshot).
- Fallback (a) — incremental rebuild + restart with persisted state —
  reuses everything already shipped (`zsx watch`, stable IDs, JSON state in
  the todo example) and measured rebuilds of a single view are already in
  the low hundreds of milliseconds on the reference machine.

## Decision

Pursue fallback (a) for `zsx dev` (WP 9.2): watch → regenerate changed
views → rebuild → restart with `zsx.Persist` state snapshot/restore.
The shared-library vtable path is **rejected for now** (go/no-go: no-go):
its identity/serialisation costs are not justified while rebuild+restart
meets the latency budget. Revisit if profile data from `zsx dev` shows
restart cost dominating.

## Consequences

- No dev-only vtable backend to maintain in the contract.
- Widget focus/scroll preservation across reload rides on stable IDs +
  Persist, to be validated in WP 9.2's reference app.
- Web HMR (fallback (b)) remains the browser-side path, tracked with WP 7.7.
