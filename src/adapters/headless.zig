//! Headless adapter: contract-compliant view builder over `zsx.headless.Scene`.
//!
//! Unlike the windowed adapters there is no platform context; bind a view's
//! `ui` to `Adapter(Scene)` and keep the `Scene` to render later.

const headless = @import("../lib/headless.zig");

pub const Scene = headless.Scene;
pub const Adapter = headless.Adapter;
