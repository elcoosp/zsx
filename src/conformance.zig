//! Module-root shim for the conformance suite.
//!
//! Zig modules cannot import files above their root directory. The suite lives
//! under `src/rt/` but imports `src/lib` and `src/adapters`, so tools/examples
//! use this `src/`-rooted module to keep all imports inside the module.

pub const conformance = @import("rt/conformance.zig");
