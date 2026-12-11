//! TUI adapter (WP 6.2): the headless scene builder plus the ANSI cell
//! renderer in `zsx.tui`. Bind a view's `ui` to `Adapter(Scene)`, keep the
//! scene, and render it with `zsx.tui.render` at the terminal size.

const tui = @import("../lib/tui.zig");

pub const Scene = tui.Scene;
pub const Adapter = tui.Adapter;
pub const render = tui.render;
pub const Screen = tui.Screen;
pub const ColorMode = tui.ColorMode;
pub const parseInput = tui.parseInput;
