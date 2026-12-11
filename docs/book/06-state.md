# State and signals

Immediate backends re-run the whole view each frame; state lives in your
`ctx` struct and reads are plain field accesses. Retained backends (web)
track signal reads per dynamic hole (`zsx.state`, RFC-0004): `Signal`,
`Memo`, `Effect`, `Store` — identical API, batching collapses bursts of
writes into one notification, and equal-value writes are no-ops.

Next: [Performance](07-performance.md).
