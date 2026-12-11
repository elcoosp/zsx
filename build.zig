const std = @import("std");
const zsx = @import("zsx.zig");

pub const addViews = @import("zsx.zig").addViews;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const update_golden = b.option(bool, "update-golden", "Rewrite spec/golden from the current views") orelse false;
    const fuzz_iterations = b.option(usize, "fuzz-iterations", "Iterations for `zig build fuzz`") orelse 20_000;
    const update_conformance = b.option(bool, "update-conformance", "Rewrite spec/conformance/report.json") orelse false;
    const update_visual = b.option(bool, "update-visual", "Rewrite spec/visual baselines (review the diff!)") orelse false;
    const update_api = b.option(bool, "update-api", "Rewrite api/v1.json inventory (review the diff!)") orelse false;
    const fuzz_seed = b.option(u64, "fuzz-seed", "PRNG seed for `zig build fuzz`") orelse 0x5eed_2a17;

    const zsx_files = zsx.discoverViews(b, "src/views", &.{});

    const shadcn_mod = b.createModule(.{ .root_source_file = b.path("src/lib/shadcn.zig"), .target = target, .optimize = optimize });
    const views = zsx.addViewsLocal(b, .{
        .paths = zsx_files,
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "shadcn", .module = shadcn_mod }},
    });

    const test_mod = b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize });
    test_mod.addImport("shadcn", shadcn_mod);
    for (views) |v| test_mod.addImport(v.name, v.module);
    const callback_test = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("src/lib/callback.zig"),
        .target = target,
        .optimize = optimize,
    }) });

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
    test_step.dependOn(&b.addRunArtifact(callback_test).step);

    const hello_mod = b.createModule(.{ .root_source_file = b.path("src/hello.zig"), .target = target, .optimize = optimize });
    hello_mod.addImport("shadcn", shadcn_mod);
    for (views) |v| hello_mod.addImport(v.name, v.module);
    const hello_run = b.addRunArtifact(b.addExecutable(.{ .name = "zsx-hello", .root_module = hello_mod }));
    hello_run.has_side_effects = true;
    b.step("example", "Run the hello example").dependOn(&hello_run.step);

    const wasm_mod = b.createModule(.{
        .root_source_file = b.path("src/wasm_hello.zig"),
        .target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding }),
        .optimize = .ReleaseSmall,
    });
    wasm_mod.export_symbol_names = &.{ "zsx_render_into", "zsx_render", "zsx_set_text", "zsx_buf_ptr", "zsx_memory_len" };
    wasm_mod.addImport("shadcn", shadcn_mod);
    const wasm_exe = b.addExecutable(.{ .name = "zsx-wasm-hello", .root_module = wasm_mod });
    const wasm_install = b.addInstallArtifact(wasm_exe, .{});
    b.step("example-wasm", "Build the wasm32 retained-render module (WP 7.5)").dependOn(&wasm_install.step);

    // In-browser editor backend (WP 9.6): real checker+formatter in wasm.
    const wasm_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const wasm_shadcn_mod = b.createModule(.{ .root_source_file = b.path("src/lib/shadcn.zig"), .target = wasm_target, .optimize = .ReleaseSmall });
    const wasm_editor_mod = b.createModule(.{
        .root_source_file = b.path("src/wasm_editor.zig"),
        .target = wasm_target,
        .optimize = .ReleaseSmall,
    });
    wasm_editor_mod.export_symbol_names = &.{ "zsx_buf_ptr", "zsx_buf_cap", "zsx_scratch_ptr", "zsx_scratch_cap", "zsx_check", "zsx_format" };
    wasm_editor_mod.addImport("shadcn", wasm_shadcn_mod);
    const wasm_editor_exe = b.addExecutable(.{ .name = "zsx-wasm-editor", .root_module = wasm_editor_mod });
    const wasm_editor_install = b.addInstallArtifact(wasm_editor_exe, .{});
    b.step("example-wasm-editor", "Build the wasm32 .zsx checker/formatter module (WP 9.6)").dependOn(&wasm_editor_install.step);

    const tui_hello_mod = b.createModule(.{ .root_source_file = b.path("src/tui_hello.zig"), .target = target, .optimize = optimize });
    tui_hello_mod.addImport("shadcn", shadcn_mod);
    const tui_hello_run = b.addRunArtifact(b.addExecutable(.{ .name = "zsx-tui-hello", .root_module = tui_hello_mod }));
    tui_hello_run.has_side_effects = true;
    b.step("example-tui", "Run the TUI showcase (prints one ANSI frame)").dependOn(&tui_hello_run.step);

    const nanoui_hello_mod = b.createModule(.{ .root_source_file = b.path("src/nanoui_hello.zig"), .target = target, .optimize = optimize });
    nanoui_hello_mod.addImport("shadcn", shadcn_mod);
    for (views) |v| nanoui_hello_mod.addImport(v.name, v.module);
    const nanoui_hello_run = b.addRunArtifact(b.addExecutable(.{ .name = "zsx-nanoui-hello", .root_module = nanoui_hello_mod }));
    nanoui_hello_run.has_side_effects = true;
    b.step("example-nanoui", "Run the nanoui example").dependOn(&nanoui_hello_run.step);

    // Real backends are opt-in so a normal build never fetches dvui/nanoui.
    const real = b.option(bool, "real", "Build the real DVUI/Nanoui backends (fetches lazy dependencies)") orelse false;

    if (real) {
        const dvui = b.dependency("dvui", .{ .target = target, .optimize = optimize, .backend = .sdl3 });
        const real_hello_mod = b.createModule(.{ .root_source_file = b.path("src/hello_dvui.zig"), .target = target, .optimize = optimize });
        real_hello_mod.addImport("dvui", dvui.module("dvui_sdl3"));
        real_hello_mod.addImport("sdl-backend", dvui.module("sdl3"));
        real_hello_mod.addImport("shadcn", shadcn_mod);
        for (views) |v| real_hello_mod.addImport(v.name, v.module);
        const real_hello_exe = b.addExecutable(.{ .name = "zsx-hello-dvui", .root_module = real_hello_mod });
        const install_real = b.addInstallArtifact(real_hello_exe, .{});
        b.step("build-app-dvui", "Build DVUI binary (real backend)").dependOn(&install_real.step);
        b.step("build-app", "Alias for build-app-dvui").dependOn(&install_real.step);

        const release_mod = b.createModule(.{ .root_source_file = b.path("src/hello_dvui.zig"), .target = target, .optimize = .ReleaseSafe });
        release_mod.addImport("dvui", dvui.module("dvui_sdl3"));
        release_mod.addImport("sdl-backend", dvui.module("sdl3"));
        release_mod.addImport("shadcn", shadcn_mod);
        for (views) |v| release_mod.addImport(v.name, v.module);
        const install_release = b.addInstallArtifact(b.addExecutable(.{ .name = "zsx-hello-dvui-release", .root_module = release_mod }), .{});
        b.step("build-app-dvui-release", "Build DVUI binary, ReleaseSafe").dependOn(&install_release.step);

        const small_mod = b.createModule(.{ .root_source_file = b.path("src/hello_dvui.zig"), .target = target, .optimize = .ReleaseSmall });
        small_mod.addImport("dvui", dvui.module("dvui_sdl3"));
        small_mod.addImport("sdl-backend", dvui.module("sdl3"));
        small_mod.addImport("shadcn", shadcn_mod);
        for (views) |v| small_mod.addImport(v.name, v.module);
        const install_small = b.addInstallArtifact(b.addExecutable(.{ .name = "zsx-hello-dvui-small", .root_module = small_mod }), .{});
        b.step("build-app-dvui-small", "Build DVUI binary, ReleaseSmall (binary-size diet, WP 10.7)").dependOn(&install_small.step);

        const nanoui = b.dependency("nanoui", .{ .target = target, .optimize = optimize });
        const real_nanoui_mod = b.createModule(.{ .root_source_file = b.path("src/hello_nanoui.zig"), .target = target, .optimize = optimize, .link_libc = true });
        real_nanoui_mod.addImport("nanoui", nanoui.module("nanoui"));
        real_nanoui_mod.addImport("shadcn", shadcn_mod);
        for (views) |v| real_nanoui_mod.addImport(v.name, v.module);
        const real_nanoui_exe = b.addExecutable(.{ .name = "zsx-hello-nanoui", .root_module = real_nanoui_mod });
        const install_real_nanoui = b.addInstallArtifact(real_nanoui_exe, .{});
        b.step("build-app-nanoui", "Build the real nanoui app").dependOn(&install_real_nanoui.step);

        const raylib_dep = b.dependency("raylib_zig", .{ .target = target, .optimize = optimize });
        const raylib_hello_mod = b.createModule(.{ .root_source_file = b.path("src/raylib_hello.zig"), .target = target, .optimize = optimize });
        raylib_hello_mod.addImport("raylib", raylib_dep.module("raylib"));
        raylib_hello_mod.addImport("shadcn", shadcn_mod);
        for (views) |v| raylib_hello_mod.addImport(v.name, v.module);
        const install_raylib = b.addInstallArtifact(b.addExecutable(.{ .name = "zsx-raylib-hello", .root_module = raylib_hello_mod }), .{});
        b.step("build-app-raylib", "Build raylib binary (real backend)").dependOn(&install_raylib.step);

        // cimgui (WP 6.4): module manually wired from the vendored sources
        // inside the imguinz package (its own build only produces a library;
        // we need the module for the adapter's feature-detected calls).
        const imguinz_dep = b.dependency("imguinz", .{ .target = target, .optimize = optimize });
        const cimgui_mod = b.createModule(.{
            .root_source_file = imguinz_dep.path("src/libzig/cimgui/src/impl_cimgui.zig"),
            .target = target,
            .optimize = optimize,
            .link_libcpp = true,
        });
        cimgui_mod.addIncludePath(imguinz_dep.path("src/libc/cimgui/imgui"));
        cimgui_mod.addIncludePath(imguinz_dep.path("src/libc/cimgui/imgui/backends"));
        cimgui_mod.addIncludePath(imguinz_dep.path("src/libc/cimgui"));
        cimgui_mod.addIncludePath(imguinz_dep.path("src/libzig/utils"));
        for ([_][]const u8{
            "src/libc/cimgui/imgui/imgui.cpp",
            "src/libc/cimgui/imgui/imgui_tables.cpp",
            "src/libc/cimgui/imgui/imgui_demo.cpp",
            "src/libc/cimgui/imgui/imgui_widgets.cpp",
            "src/libc/cimgui/imgui/imgui_draw.cpp",
            "src/libc/cimgui/cimgui.cpp",
            "src/libc/cimgui/cimgui_impl.cpp",
        }) |src_path| {
            cimgui_mod.addCSourceFile(.{ .file = imguinz_dep.path(src_path), .flags = &.{} });
        }
        cimgui_mod.addCSourceFile(.{ .file = b.path("src/cimgui_shim.cpp"), .flags = &.{} });

        const cimgui_hello_mod = b.createModule(.{
            .root_source_file = b.path("src/cimgui_hello.zig"),
            .target = target,
            .optimize = optimize,
        });
        cimgui_hello_mod.addImport("cimgui", cimgui_mod);
        cimgui_hello_mod.addImport("shadcn", shadcn_mod);
        for (views) |v| cimgui_hello_mod.addImport(v.name, v.module);
        const install_cimgui = b.addInstallArtifact(b.addExecutable(.{ .name = "zsx-cimgui-hello", .root_module = cimgui_hello_mod }), .{});
        b.step("build-app-cimgui", "Build cimgui compile-check binary (real backend)").dependOn(&install_cimgui.step);

        // Windowed cimgui (WP 6.4 depth): SDL3 window + OpenGL3 presenting
        // live frames. SDL3 pinned identically to dvui's lazy dependency.
        const sdl3_dep = b.dependency("sdl3", .{ .target = target, .optimize = optimize });
        cimgui_mod.addIncludePath(sdl3_dep.artifact("SDL3").getEmittedIncludeTree());
        cimgui_mod.linkLibrary(sdl3_dep.artifact("SDL3"));
        cimgui_mod.addCMacro("IMGUI_IMPL_API", "extern \"C\"");
        cimgui_mod.addCSourceFile(.{ .file = imguinz_dep.path("src/libc/cimgui/imgui/backends/imgui_impl_sdl3.cpp"), .flags = &.{} });
        cimgui_mod.addCSourceFile(.{ .file = imguinz_dep.path("src/libc/cimgui/imgui/backends/imgui_impl_opengl3.cpp"), .flags = &.{} });
        if (target.result.os.tag == .macos) {
            cimgui_mod.linkFramework("OpenGL", .{});
        }
        const cimgui_window_mod = b.createModule(.{
            .root_source_file = b.path("src/cimgui_window_hello.zig"),
            .target = target,
            .optimize = optimize,
        });
        cimgui_window_mod.addImport("cimgui", cimgui_mod);
        cimgui_window_mod.addImport("sdl3", sdl3_dep.module("sdl3"));
        cimgui_window_mod.addImport("shadcn", shadcn_mod);
        for (views) |v| cimgui_window_mod.addImport(v.name, v.module);
        const install_cimgui_window = b.addInstallArtifact(b.addExecutable(.{ .name = "zsx-cimgui-window", .root_module = cimgui_window_mod }), .{});
        b.step("build-app-cimgui-window", "Build windowed cimgui binary (SDL3+OpenGL3, real backend)").dependOn(&install_cimgui_window.step);

        const build_all_step = b.step("build-all", "Build both real binaries");
        build_all_step.dependOn(&install_real.step);
        build_all_step.dependOn(&install_real_nanoui.step);

        const snapshot_mod = b.createModule(.{ .root_source_file = b.path("src/snapshot_test.zig"), .target = target, .optimize = optimize });
        snapshot_mod.addImport("dvui", dvui.module("dvui_sdl3"));
        snapshot_mod.addImport("sdl-backend", dvui.module("sdl3"));
        snapshot_mod.addImport("nanoui", nanoui.module("nanoui"));
        snapshot_mod.addImport("shadcn", shadcn_mod);
        for (views) |v| snapshot_mod.addImport(v.name, v.module);
        const snapshot_run = b.addRunArtifact(b.addTest(.{ .root_module = snapshot_mod }));
        snapshot_run.has_side_effects = true;
        b.step("snapshot", "Generate component screenshots").dependOn(&snapshot_run.step);
    } else {
        const hint = "real backends are opt-in: rerun with -Dreal=true";
        inline for (.{ "build-app-dvui", "build-app", "build-app-dvui-release", "build-app-nanoui", "build-all", "snapshot" }) |name| {
            b.step(name, "Requires -Dreal=true").dependOn(&b.addFail(hint).step);
        }
    }

    // --- M0 tooling ---------------------------------------------------------

    const check_meta_exe = b.addExecutable(.{
        .name = "zsx-check-meta",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/check_meta.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseFast,
        }),
    });
    const run_check_meta = b.addRunArtifact(check_meta_exe);
    run_check_meta.setCwd(b.path("."));
    run_check_meta.addArg("--root");
    run_check_meta.addArg(".");
    b.step("check-meta", "Fail when version/metadata drift").dependOn(&run_check_meta.step);

    const check_docs_mod = b.createModule(.{
        .root_source_file = b.path("tools/check_docs.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    check_docs_mod.addImport("diag", b.createModule(.{
        .root_source_file = b.path("src/rt/diag.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    }));
    const check_docs_exe = b.addExecutable(.{
        .name = "zsx-check-docs",
        .root_module = check_docs_mod,
    });
    const run_check_docs = b.addRunArtifact(check_docs_exe);
    run_check_docs.setCwd(b.path("."));
    run_check_docs.addArg("--root");
    run_check_docs.addArg(".");
    b.step("check-docs", "Check required docs and relative links").dependOn(&run_check_docs.step);

    const preprocess_mod = b.createModule(.{
        .root_source_file = b.path("src/rt/preprocess.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    preprocess_mod.addImport("shadcn", shadcn_mod);
    const checker_mod = b.createModule(.{
        .root_source_file = b.path("src/rt/checker.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    checker_mod.addImport("shadcn", shadcn_mod);
    const golden_mod = b.createModule(.{
        .root_source_file = b.path("tools/golden.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    golden_mod.addImport("zsx_preprocess", preprocess_mod);
    const golden_exe = b.addExecutable(.{ .name = "zsx-golden", .root_module = golden_mod });
    const run_golden = b.addRunArtifact(golden_exe);
    run_golden.setCwd(b.path("."));
    run_golden.addArg("--root");
    run_golden.addArg(".");
    if (update_golden) run_golden.addArg("--update");
    for (zsx_files) |p| {
        run_golden.addArg("--view");
        run_golden.addArg(p);
    }
    run_golden.has_side_effects = true;
    b.step("golden", "Diff generated views against spec/golden").dependOn(&run_golden.step);

    const hir_golden_mod = b.createModule(.{
        .root_source_file = b.path("src/rt/hir_golden.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    hir_golden_mod.addImport("shadcn", shadcn_mod);
    const hir_golden_exe = b.addExecutable(.{ .name = "zsx-hir-golden", .root_module = hir_golden_mod });
    const run_hir_golden = b.addRunArtifact(hir_golden_exe);
    run_hir_golden.setCwd(b.path("."));
    run_hir_golden.has_side_effects = true;
    b.step("hir-golden", "Regenerate spec/hir/*.txt HIR dumps").dependOn(&run_hir_golden.step);

    const bench_mod = b.createModule(.{
        .root_source_file = b.path("tools/bench.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    bench_mod.addImport("zsx_preprocess", preprocess_mod);
    bench_mod.addImport("zsx_checker", checker_mod);
    const bench_exe = b.addExecutable(.{ .name = "zsx-bench", .root_module = bench_mod });
    const run_bench = b.addRunArtifact(bench_exe);
    run_bench.setCwd(b.path("."));
    run_bench.addArg("--out");
    run_bench.addArg("bench/baseline.json");
    run_bench.has_side_effects = true;
    b.step("bench", "Run the benchmark suite (writes bench/baseline.json)").dependOn(&run_bench.step);

    const run_bench_smoke = b.addRunArtifact(bench_exe);
    run_bench_smoke.setCwd(b.path("."));
    run_bench_smoke.addArg("--smoke");
    run_bench_smoke.has_side_effects = true;
    b.step("bench-smoke", "Fast benchmark sanity check").dependOn(&run_bench_smoke.step);

    const conformance_shim = b.createModule(.{
        .root_source_file = b.path("src/conformance.zig"),
        .target = target,
        .optimize = optimize,
    });
    const conformance_tool = b.createModule(.{
        .root_source_file = b.path("tools/conformance.zig"),
        .target = target,
        .optimize = optimize,
    });
    conformance_shim.addImport("shadcn", shadcn_mod);
    conformance_tool.addImport("zsx_conformance", conformance_shim);
    const conformance_exe = b.addExecutable(.{ .name = "zsx-conformance", .root_module = conformance_tool });
    const run_conformance = b.addRunArtifact(conformance_exe);
    run_conformance.setCwd(b.path("."));
    run_conformance.addArg("--root");
    run_conformance.addArg(".");
    if (update_conformance) run_conformance.addArg("--update");
    run_conformance.has_side_effects = true;
    b.step("conformance", "Run backend conformance + compare spec/conformance/report.json").dependOn(&run_conformance.step);

    const run_support_matrix = b.addRunArtifact(conformance_exe);
    run_support_matrix.setCwd(b.path("."));
    run_support_matrix.addArg("--root");
    run_support_matrix.addArg(".");
    run_support_matrix.addArg("--support-matrix");
    run_support_matrix.addArg("--update");
    run_support_matrix.has_side_effects = true;
    b.step("support-matrix", "Regenerate docs/support-matrix.md from the conformance report").dependOn(&run_support_matrix.step);

    const visual_shim = b.createModule(.{
        .root_source_file = b.path("src/visual.zig"),
        .target = target,
        .optimize = optimize,
    });
    visual_shim.addImport("shadcn", shadcn_mod);
    const visual_tool = b.createModule(.{
        .root_source_file = b.path("tools/visual.zig"),
        .target = target,
        .optimize = optimize,
    });
    visual_tool.addImport("zsx_visual", visual_shim);
    const visual_exe = b.addExecutable(.{ .name = "zsx-visual", .root_module = visual_tool });
    const run_visual = b.addRunArtifact(visual_exe);
    run_visual.setCwd(b.path("."));
    run_visual.addArg("--root");
    run_visual.addArg(".");
    if (update_visual) run_visual.addArg("--update");
    run_visual.has_side_effects = true;
    b.step("visual", "Visual regression: diff headless renders vs spec/visual baselines").dependOn(&run_visual.step);

    const gen_tables_exe = b.addExecutable(.{
        .name = "zsx-gen-style-tables",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/gen_style_tables.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run_gen_tables = b.addRunArtifact(gen_tables_exe);
    run_gen_tables.setCwd(b.path("."));
    run_gen_tables.has_side_effects = true;
    b.step("gen-style-tables", "Regenerate src/lib/style_tables.zig (deterministic; review the diff)").dependOn(&run_gen_tables.step);

    const api_exe = b.addExecutable(.{
        .name = "zsx-api-inventory",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/api_inventory.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run_api = b.addRunArtifact(api_exe);
    run_api.setCwd(b.path("."));
    if (update_api) run_api.addArg("--update");
    run_api.has_side_effects = true;
    b.step("api-diff", "Diff public API inventory against api/v1.json").dependOn(&run_api.step);

    const bench_dash_exe = b.addExecutable(.{
        .name = "zsx-bench-dashboard",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/bench_dashboard.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run_bench_dash = b.addRunArtifact(bench_dash_exe);
    run_bench_dash.setCwd(b.path("."));
    run_bench_dash.has_side_effects = true;
    b.step("bench-dashboard", "Render bench/dashboard.html from bench/baseline.json").dependOn(&run_bench_dash.step);

    const fuzz_mod = b.createModule(.{
        .root_source_file = b.path("src/rt/fuzz.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseSafe,
    });
    fuzz_mod.addImport("shadcn", shadcn_mod);
    const fuzz_exe = b.addExecutable(.{
        .name = "zsx-fuzz",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/fuzz.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseSafe,
        }),
    });
    fuzz_exe.root_module.addImport("zsx_fuzz", fuzz_mod);
    const run_fuzz = b.addRunArtifact(fuzz_exe);
    run_fuzz.setCwd(b.path("."));
    run_fuzz.addArg("--iterations");
    run_fuzz.addArg(b.fmt("{d}", .{fuzz_iterations}));
    run_fuzz.addArg("--seed");
    run_fuzz.addArg(b.fmt("0x{x}", .{fuzz_seed}));
    run_fuzz.has_side_effects = true;
    b.step("fuzz", "Property/mutation fuzz the front-end").dependOn(&run_fuzz.step);

    const cli_mod = b.createModule(.{
        .root_source_file = b.path("src/cli.zig"),
        .target = target,
        .optimize = optimize,
    });
    cli_mod.addImport("shadcn", shadcn_mod);
    const cli_exe = b.addExecutable(.{ .name = "zsx", .root_module = cli_mod });
    const install_cli = b.addInstallArtifact(cli_exe, .{});
    b.getInstallStep().dependOn(&install_cli.step);
    b.step("cli", "Build the zsx CLI").dependOn(&install_cli.step);

    const cli_cmd = b.option([]const u8, "cmd", "CLI subcommand for `zig build zsx`") orelse "";
    const cli_extra = b.option([]const u8, "cmd-args", "Extra space-separated CLI args") orelse "";
    const run_cli = b.addRunArtifact(cli_exe);
    if (cli_cmd.len != 0) run_cli.addArg(cli_cmd);
    if (cli_extra.len != 0) {
        var it = std.mem.tokenizeScalar(u8, cli_extra, ' ');
        while (it.next()) |arg| run_cli.addArg(arg);
    }
    run_cli.has_side_effects = true;
    b.step("zsx", "Run the ZSX CLI").dependOn(&run_cli.step);
}
