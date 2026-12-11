# Backends

Every backend implements the same twelve primitives and declares its
capabilities ([RFC-0002](../rfc/0002-backend-contract.md)); the compiler
verifies the contract at comptime. Shipped backends: dvui, nanoui, HTML,
headless (reference), TUI, raylib (draw mapping). The
[support matrix](../support-matrix.md) is generated from the conformance
report. Writing your own: `zsx init --template backend`.

Next: [Forms](05-forms.md).
