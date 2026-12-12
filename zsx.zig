//! ZSX build helper.
//!
//! Import from your `build.zig` after adding zsx to `build.zig.zon`:
//!
//!     const zsx = @import("zsx");
//!
//!     pub fn build(b: *std.Build) void {
//!         const target = b.standardTargetOptions(.{});
//!         const optimize = b.standardOptimizeOption(.{});
//!         const app = b.createModule(.{
//!             .root_source_file = b.path("src/main.zig"),
//!             .target = target, .optimize = optimize,
//!         });
//!         const views = zsx.addViews(b, .{
//!             .dir = "src/views",          // discover every *.zsx
//!             .target = target, .optimize = optimize,
//!         });
//!         for (views) |v| app.addImport(v.name, v.module);
//!         b.installArtifact(b.addExecutable(.{ .name = "app", .root_module = app }));
//!     }

const std = @import("std");

pub const View = struct {
    name: []const u8,
    module: *std.Build.Module,
    /// Block-level `.zsxmap` (WP 2.8): source↔generated lines plus the
    /// component/event manifest. `null` only when the generator is invoked
    /// outside `addViews`.
    map: ?std.Build.LazyPath = null,
};

/// Zero-allocation event callback: two pointers by value, no closure
/// allocation. `Callback(T).init(ctx, f)` then `.call(arg)`.
pub const Callback = @import("src/lib/callback.zig").Callback;

/// Pure flexbox subset used by the headless backend and test harness (M4).
pub const layout = @import("src/lib/layout.zig");

/// Deterministic CPU rasterizer used by the headless backend (M4).
pub const raster = @import("src/lib/raster.zig");

/// Headless backend: retained scene, a11y tree, draw list and optional PNG.
pub const headless = @import("src/lib/headless.zig");

/// Backend conformance suite: scenarios, runners and report JSON (M4).
pub const conformance = @import("src/rt/conformance.zig");

/// Testing-Library-style harness over the headless backend (M4).
pub const testing = @import("src/lib/test_harness.zig");

/// A11y tree in the IR + lints (`zsx check` emits ZSX0025–ZSX0027) (M4).
pub const a11y = @import("src/rt/a11y.zig");

/// Visual-regression pipeline: corpus, perceptual diff, baselines, reports (M4).
pub const visual = @import("src/lib/visual.zig");

/// TUI backend: ANSI cell renderer over the headless scene (M6).
pub const tui = @import("src/lib/tui.zig");

/// signals (M7/M8/M10).
pub const signals = @import("src/lib/signals.zig");

/// Typed route matching for web apps (M7).
pub const router = @import("src/lib/router.zig");

/// Virtualized-list windowing helpers (M10).
pub const virtual = @import("src/lib/virtual.zig");

pub const retained = @import("src/lib/retained.zig");
pub const animation = @import("src/lib/animation.zig");
pub const i18n = @import("src/lib/i18n.zig");
pub const NamedImport = struct { name: []const u8, module: *std.Build.Module };

/// Lowering strategy (master-plan §3.4). Only `immediate` is implemented in
/// 0.4; the enum and the `--strategy` hand-off exist so `static_html` and
/// `retained` can land without a breaking API change (WP 2.10).
pub const Strategy = enum {
    immediate,
    retained,
    // static_html,

    pub fn name(self: Strategy) []const u8 {
        return @tagName(self);
    }
};

/// One explicitly configured view. `paths`/`dir` use `Options.strategy`;
/// entries here override it per view.
pub const ViewConfig = struct {
    path: []const u8,
    strategy: Strategy = .immediate,
};

pub const Options = struct {
    /// Explicit view paths. Combine with `dir` if needed; both are merged.
    paths: []const []const u8 = &.{},
    /// Per-view configuration merged with `paths`/`dir` (WP 2.10).
    views: []const ViewConfig = &.{},
    /// Directory scanned for `*.zsx` files at configure time. Adding a view
    /// then needs no `build.zig` edit (WP 2.10).
    dir: ?[]const u8 = null,
    /// Recurse into subdirectories of `dir`.
    recursive: bool = false,
    /// File names (not paths) to skip when scanning `dir`.
    exclude: []const []const u8 = &.{},
    /// Optional backend capabilities. When set, generation fails if a view
    /// needs a capability absent here; `fallback="<tag>"` on an element
    /// replaces its requirement. Leave `null` to only record `requires_caps`
    /// in the manifest.
    caps: ?backend.Capabilities = null,
    /// Default strategy for `paths`/`dir` discovery.
    strategy: Strategy = .immediate,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    imports: []const NamedImport = &.{},
};

// --- Tooling front-end (M1) ---------------------------------------------
//
// The `zsx` CLI ships the same seam, but consumers can call it directly:
// validate `.zsx` sources in tests, editor plugins, or codegen pipelines
// without spawning a process.

/// Structured diagnostics: stable `ZSX0xxx` codes, severities, byte spans,
/// and the byte-offset → line/col index they render against.
pub const diag = @import("src/rt/diag.zig");

/// Tolerant markup tokenizer: never fails, keeps byte offsets, classifies
/// `{if}`/`{:else}`/`{/if}` control flow. Shared front-end for the checker
/// and the formatter.
pub const scan = @import("src/rt/scan.zig");

/// Structural checker: balanced tags, matched control flow, `{:else}`/`{:case}`
/// placement, unknown-class and legacy-alias warnings. The native
/// implementation behind `zsx check`.
pub const checker = @import("src/rt/checker.zig");

/// Native formatter for `zsx!{ }` markup: idempotent, Zig outside blocks
/// byte-exact. The implementation behind `zsx fmt`.
pub const fmt = checker.fmt;

/// Codemod behind `zsx migrate`: rewrites legacy `on_click=` to
/// `on:click=` and `{endif}`/`{endfor}`/`{endswitch}` to the current closers,
/// leaving the Zig side and untouched markup byte-exact.
pub const migrate = @import("src/rt/migrate.zig");

/// Static compile-cost analyzer behind `zsx check --explain-cost`: counts
/// markup elements/components/attrs, nesting, control flow and
/// `@setEvalBranchQuota` occurrences, and returns a deterministic score.
pub const cost = @import("src/rt/cost.zig");

/// Code-frame renderer: `render.Renderer.init(a, source)` once per file, then
/// `renderer.render(d, .{})` per diagnostic produces the header, the optional
/// `  help:` line and the annotated source snippet with a caret span. The
/// implementation behind `zsx check` output.
pub const render = checker.render;

/// Block-level `.zsxmap` manifest (WP 2.8): source↔generated line ranges and
/// the component/event list for a view. Serialized by `zsx-gen --map`.
pub const sourcemap = @import("src/rt/sourcemap.zig");

/// Compiler-diagnostic remapping behind `zsx build` (M3 WP 3.2): recognizes
/// generated cache files by their trailing header and maps line/column through
/// the sibling `.zsxmap` (falling back to I1 line identity).
pub const remap = @import("src/rt/remap.zig");

/// Diagnostic-code documentation behind `zsx explain` (M3 WP 3.9): parses
/// `ZSX0xxx` spellings and reads `docs/errors/ZSXxxxx.md`.
pub const explain = @import("src/rt/explain.zig");

/// Environment probes behind `zsx doctor` (M3 WP 3.8): Zig version policy,
/// optional ZLS/SDL3/editor checks, and a deterministic report renderer.
pub const doctor = @import("src/rt/doctor.zig");

/// Backend contract v1 (M4 WP 4.1, RFC-0002): capability flags plus
/// `verifyBackend(B)`, a comptime check for missing primitives, wrong
/// signatures and undeclared capabilities. No runtime dispatch.
pub const backend = @import("src/rt/backend.zig");

/// Typed HIR over lowered markup (M2 WP 2.1, first slice): structural nodes
/// (`intrinsic`, `call`, `text`, `expr`, `fragment`, `if_`, `for_`, `switch_`),
/// stable content-addressed IDs, sorted coarse `ctx.*` dependencies, slots,
/// and a reviewable `dump` used by `spec/hir` goldens. Build from markup with
/// `hir.buildMarkup(a, markup, name, block)`.
pub const hir = @import("src/rt/hir.zig");

/// Lossless front-end for `.zsx` sources (spikes S1 + S2): one string-, char-
/// and comment-aware pass partitions a file into typed byte-exact segments
/// (`zig_text`, `string`, `char_literal`, `line_comment`, `block_comment`,
/// `zsx_block`) and `Document.render` re-emits the source byte-for-byte.
/// This is the seam the future CST parser (RFC-0001) builds on, and the one
/// block scanner behind `preprocess`, `checker` and `fmt`.
///
///     const doc = try zsx.lossless.Document.init(arena, source);
///     for (doc.blocks) |blk| {
///         std.debug.print("{s}\n", .{doc.markup(blk)});
///     }
///     try std.testing.expectEqualStrings(source, try doc.render(arena));
pub const lossless = @import("src/rt/lossless.zig");

/// Check a `.zsx` source in one call:
///
///     const zsx = @import("zsx");
///
///     var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
///     defer arena.deinit();
///     var list = zsx.diag.List.init(arena.allocator());
///     try zsx.checker.checkSource(
///         arena.allocator(),
///         source,
///         "src/views/home.zsx",
///         .{},
///         &list,
///     );
///     if (list.hasErrors()) return error.InvalidZsx;
pub fn checkSource(a: std.mem.Allocator, source: []const u8, src_name: []const u8, opts: checker.Options, list: *diag.List) !void {
    return checker.checkSource(a, source, src_name, opts, list);
}

pub fn addViewsLocal(b: *std.Build, opts: Options) []View {
    return addViewsFrom(b, opts, b.path("src/gen.zig"), b.path("src/lib/shadcn.zig"));
}

pub fn addViews(b: *std.Build, opts: Options) []View {
    const zsx_dep = b.dependency("zsx", .{
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    return addViewsFrom(b, opts, zsx_dep.path("src/gen.zig"), zsx_dep.path("src/lib/shadcn.zig"));
}

/// Scan `dir` for `*.zsx` files, excluding names in `exclude`, sorted by path
/// for a deterministic module/file-index mapping. Intended both for
/// `Options.dir` and for consumers that need the same list elsewhere (e.g. to
/// feed golden tests).
pub fn discoverViews(b: *std.Build, dir: []const u8, exclude: []const []const u8) []const []const u8 {
    return discoverViewsRecursive(b, dir, exclude, false);
}

/// Same as `discoverViews`, optionally walking subdirectories. Paths are
/// sorted for deterministic module ordering; `exclude` matches file names at
/// any depth. The configure phase re-runs when `dir` changes (WP 2.10).
pub fn discoverViewsRecursive(b: *std.Build, dir: []const u8, exclude: []const []const u8, recursive: bool) []const []const u8 {
    b.dependOnDirectoryMetadata(b.path(dir));
    var list = std.array_list.Managed([]const u8).init(b.allocator);
    walkViews(b, dir, exclude, recursive, &list);
    std.mem.sort([]const u8, list.items, {}, struct {
        fn lt(_: void, a: []const u8, c: []const u8) bool {
            return std.mem.lessThan(u8, a, c);
        }
    }.lt);
    return list.toOwnedSlice() catch @panic("OOM");
}

fn walkViews(b: *std.Build, dir: []const u8, exclude: []const []const u8, recursive: bool, list: *std.array_list.Managed([]const u8)) void {
    const io = b.graph.io;
    // Open relative to this package's root dir handle, not the process cwd:
    // as a dependency the configurer runs in the consumer's directory.
    const d = b.root.root_dir.handle.openDir(io, dir, .{ .iterate = true }) catch |e| {
        std.debug.print("zsx: cannot scan view dir '{s}': {any}\n", .{ dir, e });
        @panic("zsx: view dir not found");
    };
    defer d.close(io);
    var it = d.iterate();
    while (it.next(io) catch |e| {
        std.debug.print("zsx: cannot scan view dir '{s}': {any}\n", .{ dir, e });
        @panic("zsx: view dir scan failed");
    }) |entry| {
        const full = std.fs.path.join(b.allocator, &.{ dir, entry.name }) catch @panic("OOM");
        if (entry.kind == .directory) {
            if (recursive) {
                // Track each nested directory too: adding a file there changes
                // that directory's metadata, not the root's.
                b.dependOnDirectoryMetadata(b.path(full));
                walkViews(b, full, exclude, recursive, list);
            }
            continue;
        }
        if (entry.kind != .file) continue;
        if (!std.mem.endsWith(u8, entry.name, ".zsx")) continue;
        var skip = false;
        for (exclude) |ex| {
            if (std.mem.eql(u8, ex, entry.name)) skip = true;
        }
        if (skip) continue;
        list.append(full) catch @panic("OOM");
    }
}

const ResolvedView = struct { path: []const u8, strategy: Strategy };

fn resolvePaths(b: *std.Build, opts: Options) []const ResolvedView {
    var list = std.array_list.Managed(ResolvedView).init(b.allocator);
    for (opts.paths) |p| list.append(.{ .path = p, .strategy = opts.strategy }) catch @panic("OOM");
    for (opts.views) |v| list.append(.{ .path = v.path, .strategy = v.strategy }) catch @panic("OOM");
    if (opts.dir) |dir| {
        for (discoverViewsRecursive(b, dir, opts.exclude, opts.recursive)) |p| {
            list.append(.{ .path = p, .strategy = opts.strategy }) catch @panic("OOM");
        }
    }
    if (list.items.len == 0) {
        std.debug.print("zsx: addViews needs `paths`, `views` and/or `dir`\n", .{});
        @panic("zsx: no views configured");
    }
    std.mem.sort(ResolvedView, list.items, {}, struct {
        fn lt(_: void, a: ResolvedView, c: ResolvedView) bool {
            return std.mem.lessThan(u8, a.path, c.path);
        }
    }.lt);
    return list.toOwnedSlice() catch @panic("OOM");
}

fn capsArg(b: *std.Build, caps: backend.Capabilities) []const u8 {
    var out = std.array_list.Managed(u8).init(b.allocator);
    var first = true;
    inline for (@typeInfo(backend.Capabilities).@"struct".field_names) |name| {
        if (@field(caps, name)) {
            if (!first) out.append(',') catch @panic("OOM");
            out.appendSlice(name) catch @panic("OOM");
            first = false;
        }
    }
    return out.toOwnedSlice() catch @panic("OOM");
}

fn addViewsFrom(b: *std.Build, opts: Options, gen_path: std.Build.LazyPath, shadcn_path: std.Build.LazyPath) []View {
    const gen_mod = b.createModule(.{
        .root_source_file = gen_path,
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    // The rt style shim (WP 5.3) reaches the unified resolver through the
    // `shadcn` named module.
    gen_mod.addImport("shadcn", b.createModule(.{
        .root_source_file = shadcn_path,
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    }));
    const gen_exe = b.addExecutable(.{
        .name = "zsx-gen",
        .root_module = gen_mod,
    });

    const paths = resolvePaths(b, opts);
    const views = b.allocator.alloc(View, paths.len) catch @panic("OOM");
    // One batched generator process for all views (audit: per-view process
    // spawn dominated build time on many-view projects). Job groups repeat
    // --input/--output/--map/--src-name/--file-index/--strategy per file;
    // zig step caching still skips the whole step when nothing changed.
    const run = b.addRunArtifact(gen_exe);
    for (paths, 0..) |rv, idx| {
        const path = rv.path;
        run.addArg("--input");
        run.addFileArg(b.path(path));
        run.addArg("--output");
        const stem = std.fs.path.stem(path);
        const out_path = run.addOutputFileArg(b.fmt("{s}.zig", .{stem}));
        run.addArg("--map");
        const map_path = run.addOutputFileArg(b.fmt("{s}.zsxmap", .{stem}));
        run.addArg("--src-name");
        run.addArg(path);
        run.addArg("--file-index");
        run.addArg(b.fmt("{d}", .{idx}));
        run.addArg("--strategy");
        run.addArg(rv.strategy.name());
        if (opts.caps) |caps| {
            run.addArg("--caps");
            run.addArg(capsArg(b, caps));
        }

        const mod = b.createModule(.{
            .root_source_file = out_path,
            .target = opts.target,
            .optimize = opts.optimize,
        });
        for (opts.imports) |imp| mod.addImport(imp.name, imp.module);

        views[idx] = .{ .name = stem, .module = mod, .map = map_path };
    }
    return views;
}
