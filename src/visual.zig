//! Module-root shim for the visual-regression suite (see `src/conformance.zig`
//! for why a `src/`-rooted module is needed).

pub const visual = @import("lib/visual.zig");
