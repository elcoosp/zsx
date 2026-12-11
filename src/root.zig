const std = @import("std");

pub const style = @import("shadcn").style;

test {
    _ = @import("tests/modules.zig");
}
test {
    _ = @import("tests/demos.zig");
}
test {
    _ = @import("tests/shadcn.zig");
}
test {
    _ = @import("tests/views.zig");
}
test {
    _ = @import("tests/html.zig");
}
test {
    _ = @import("tests/components_demo.zig");
}
test {
    _ = @import("tests/reproducers.zig");
    _ = @import("tests/theme_zon.zig");
    _ = @import("tests/depth.zig");
}
test {
    _ = @import("tests/checker.zig");
}
test {
    _ = @import("tests/fmt.zig");
}
test {
    _ = @import("tests/render.zig");
}
test {
    _ = @import("tests/compat.zig");
}
test {
    _ = @import("tests/lossless.zig");
}
test {
    _ = @import("tests/cost.zig");
}
test {
    _ = @import("tests/migrate.zig");
}
test {
    _ = @import("tests/grammar.zig");
}
test {
    _ = @import("tests/cst.zig");
    // M1 WP 1.5: CST -> AST lowering dumps.
    _ = @import("tests/ast_lowering.zig");
    // M1 WP 1.8: rendered diagnostic snapshots.
    _ = @import("tests/diagnostics_snapshot.zig");
    // M2 WP 2.8: block-level `.zsxmap` manifest.
    _ = @import("tests/sourcemap.zig");
    // M1 WP 1.9: property/mutation fuzz smoke.
    _ = @import("tests/fuzz.zig");
    // M3 WP 3.3: LSP session + stdio framing.
    _ = @import("rt/lsp.zig");
    // M3 WP 3.1: CLI help snapshot + man page.
    _ = @import("tests/cli_help.zig");
    // M2 WP 2.7: lexical scope tracking for expression-view captures.
    _ = @import("rt/zigscope.zig");
    // M2 WP 2.1: typed HIR builder + dump goldens.
    _ = @import("tests/hir.zig");
    // M3 WP 3.1: `zsx watch` content-hash diffing.
    _ = @import("rt/watch.zig");
    // M4 WP 4.3: pure flexbox layout engine.
    _ = @import("tests/layout.zig");
    // M4 WP 4.4: deterministic CPU rasterizer.
    _ = @import("tests/raster.zig");
    // M4 WP 4.5: headless backend (layout + raster + a11y + draw list).
    _ = @import("tests/headless.zig");
    // M4 WP 4.6: one conformance corpus across every backend.
    _ = @import("tests/conformance.zig");
    // M4 WP 4.7: Testing-Library-style headless harness.
    _ = @import("tests/test_harness.zig");
    // M4 WP 4.8: a11y tree in the IR + lints.
    _ = @import("tests/a11y.zig");
    // M4 WP 4.10: visual-regression pipeline.
    _ = @import("tests/visual.zig");
    // M8 WP 8.9/8.11 + fuzz seeds: animation, i18n.
    _ = @import("tests/animation_i18n.zig");
    // M7 WP 7.1/7.4: signals + retained bindings.
    _ = @import("tests/signals.zig");
    // M10 WP 10.3/10.5: layout cache + measure memoization.
    _ = @import("tests/layout_cache.zig");
    // M7 WP 7.9: route matching.
    _ = @import("tests/router.zig");
    // M10 WP 10.4: virtualized windowing.
    _ = @import("tests/virtual.zig");
    // M11 WP 11.4: differential AST/HIR testing.
    _ = @import("tests/differential.zig");
    // M9 WP 9.3: inspector protocol handler.
    _ = @import("rt/inspector.zig");
    // M8 WP 8.13: per-component quality audit.
    _ = @import("tests/component_audit.zig");
    // M6 WP 6.3: raylib draw mapping.
    _ = @import("tests/raylib.zig");
    // M6 WP 6.2: TUI backend renderer.
    _ = @import("tests/tui.zig");
    // M5 WP 5.2: generated style tables (golden parity).
    _ = @import("tests/style_tables.zig");
}

test {
    _ = @import("tests/remap.zig");
}
test {
    _ = @import("tests/doctor.zig");
}
test {
    _ = @import("tests/init.zig");
}
test {
    _ = @import("tests/explain.zig");
}
test {
    // M4 WP 4.1: backend contract v1 + verifyBackend.
    _ = @import("tests/backend.zig");
}
