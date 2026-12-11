const std = @import("std");
const zsx = @import("zsx");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const shadcn = b.createModule(.{
        .root_source_file = b.path("src/shadcn.zig"),
        .target = target,
        .optimize = optimize,
    });

    const views = zsx.addViews(b, .{
        .paths = &.{"src/views/editor.zsx"},
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "shadcn", .module = shadcn }},
    });

    const app = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    app.addImport("shadcn", shadcn);
    for (views) |v| app.addImport(v.name, v.module);

    const exe = b.addExecutable(.{ .name = "editor", .root_module = app });
    b.installArtifact(exe);

    const dvui_opt = b.option(bool, "dvui", "Build the real dvui windowed todo (fetches the dvui dependency)") orelse false;
    if (dvui_opt) {
        const dvui_dep = b.dependency("dvui", .{ .target = target, .optimize = optimize, .backend = .sdl3 });
        const zsx_dep = b.dependency("zsx", .{ .target = target, .optimize = optimize });
        const real_shadcn = b.createModule(.{
            .root_source_file = zsx_dep.path("src/lib/shadcn.zig"),
            .target = target,
            .optimize = optimize,
        });
        const dvui_adapter = b.createModule(.{
            .root_source_file = zsx_dep.path("src/adapters/dvui.zig"),
            .target = target,
            .optimize = optimize,
        });
        dvui_adapter.addImport("shadcn", real_shadcn);
        const dvui_mod = b.createModule(.{
            .root_source_file = b.path("src/main_dvui.zig"),
            .target = target,
            .optimize = optimize,
        });
        dvui_mod.addImport("dvui", dvui_dep.module("dvui_sdl3"));
        dvui_mod.addImport("sdl-backend", dvui_dep.module("sdl3"));
        dvui_mod.addImport("dvui_adapter", dvui_adapter);
        dvui_mod.addImport("shadcn", shadcn);
        for (views) |v| dvui_mod.addImport(v.name, v.module);
        const dvui_exe = b.addExecutable(.{ .name = "todo-dvui", .root_module = dvui_mod });
        const install_dvui = b.addInstallArtifact(dvui_exe, .{});
        const run_dvui = b.addRunArtifact(dvui_exe);
        run_dvui.has_side_effects = true;
        const run_dvui_step = b.step("run-dvui", "Run the windowed dvui todo");
        run_dvui_step.dependOn(&run_dvui.step);
        b.step("build-dvui", "Build the windowed dvui todo").dependOn(&install_dvui.step);
    }

    const run = b.addRunArtifact(exe);
    run.has_side_effects = true;
    const run_step = b.step("run", "Run the editor demo (stub adapter)");
    run_step.dependOn(&run.step);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("shadcn", shadcn);
    for (views) |v| test_mod.addImport(v.name, v.module);
    const tests = b.addTest(.{ .root_module = test_mod });
    const test_step = b.step("test", "Run todo tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
