//! `zsx init` templates (M3 WP 3.7, app/lib/web slice). Pure planning: the CLI
//! owns filesystem checks so this module is snapshot-testable.
//!
//! Projects depend on the local ZSX checkout by relative path, so a fresh
//! project builds offline; published-package templates are deferred.

const std = @import("std");

pub const Kind = enum { app, lib, web };

pub const File = struct {
    path: []const u8,
    contents: []const u8,
};

pub fn parseKind(s: []const u8) ?Kind {
    if (std.mem.eql(u8, s, "app")) return .app;
    if (std.mem.eql(u8, s, "lib")) return .lib;
    if (std.mem.eql(u8, s, "web")) return .web;
    return null;
}

fn buildZon(a: std.mem.Allocator, kind: Kind, zsx_path: []const u8) ![]const u8 {
    return std.fmt.allocPrint(a,
        \\.{{
        \\    .name = .{s},
        \\    .version = "0.0.0",
        \\    .fingerprint = {s},
        \\    .minimum_zig_version = "0.17.0",
        \\    .paths = .{{ "build.zig", "build.zig.zon", "src" }},
        \\    .dependencies = .{{
        \\        .zsx = .{{ .path = "{s}" }},
        \\    }},
        \\}}
        \\
    , .{
        switch (kind) {
            .app => "app",
            .lib => "lib",
            .web => "web",
        },
        switch (kind) {
            .app => "0xc96e70cf7c52146d",
            .lib => "0xa90f3bccb2be488d",
            .web => "0x15c938510fad7958",
        },
        zsx_path,
    });
}

const app_build =
    \\const std = @import("std");
    \\const zsx = @import("zsx");
    \\
    \\pub fn build(b: *std.Build) void {
    \\    const target = b.standardTargetOptions(.{});
    \\    const optimize = b.standardOptimizeOption(.{});
    \\
    \\    const views = zsx.addViews(b, .{
    \\        .dir = "src/views",
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\
    \\    const main_mod = b.createModule(.{
    \\        .root_source_file = b.path("src/main.zig"),
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\    for (views) |v| main_mod.addImport(v.name, v.module);
    \\
    \\    const exe = b.addExecutable(.{ .name = "app", .root_module = main_mod });
    \\    b.installArtifact(exe);
    \\
    \\    const run = b.addRunArtifact(exe);
    \\    run.has_side_effects = true;
    \\    const run_step = b.step("run", "Run the app");
    \\    run_step.dependOn(&run.step);
    \\}
    \\
;

const lib_build =
    \\const std = @import("std");
    \\const zsx = @import("zsx");
    \\
    \\pub fn build(b: *std.Build) void {
    \\    const target = b.standardTargetOptions(.{});
    \\    const optimize = b.standardOptimizeOption(.{});
    \\
    \\    const views = zsx.addViews(b, .{
    \\        .dir = "src/views",
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\
    \\    const lib_mod = b.createModule(.{
    \\        .root_source_file = b.path("src/lib.zig"),
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\    for (views) |v| lib_mod.addImport(v.name, v.module);
    \\
    \\    const tests = b.addTest(.{ .root_module = lib_mod });
    \\    const test_step = b.step("test", "Run library tests");
    \\    test_step.dependOn(&b.addRunArtifact(tests).step);
    \\}
    \\
;

const web_build =
    \\const std = @import("std");
    \\const zsx = @import("zsx");
    \\
    \\pub fn build(b: *std.Build) void {
    \\    const target = b.standardTargetOptions(.{});
    \\    const optimize = b.standardOptimizeOption(.{});
    \\
    \\    const views = zsx.addViews(b, .{
    \\        .dir = "src/views",
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\
    \\    const zsx_dep = b.dependency("zsx", .{ .target = target, .optimize = optimize });
    \\    const html_mod = b.createModule(.{
    \\        .root_source_file = zsx_dep.path("src/adapters/html.zig"),
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\    const main_mod = b.createModule(.{
    \\        .root_source_file = b.path("src/main.zig"),
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\    main_mod.addImport("html", html_mod);
    \\    for (views) |v| main_mod.addImport(v.name, v.module);
    \\
    \\    const exe = b.addExecutable(.{ .name = "web", .root_module = main_mod });
    \\    b.installArtifact(exe);
    \\
    \\    const run = b.addRunArtifact(exe);
    \\    run.has_side_effects = true;
    \\    const run_step = b.step("run", "Render the view to stdout");
    \\    run_step.dependOn(&run.step);
    \\}
    \\
;

const web_main =
    \\const std = @import("std");
    \\const html = @import("html");
    \\const home = @import("home");
    \\
    \\const Output = struct {
    \\    bytes: std.array_list.Managed(u8),
    \\
    \\    pub fn writeAll(self: *Output, data: []const u8) !void {
    \\        try self.bytes.appendSlice(data);
    \\    }
    \\};
    \\
    \\pub fn main(init: std.process.Init) !void {
    \\    var out = Output{ .bytes = std.array_list.Managed(u8).init(init.arena.allocator()) };
    \\    const Html = html.Adapter(Output);
    \\    var ctx = struct {}{};
    \\    home.view(Html, &out, &ctx);
    \\    try std.Io.File.stdout().writeStreamingAll(init.io, out.bytes.items);
    \\    try std.Io.File.stdout().writeStreamingAll(init.io, "\n");
    \\}
    \\
;

const main_zig =
    \\const stub = @import("stub.zig");
    \\const home = @import("home");
    \\
    \\pub fn main() !void {
    \\    const A = stub.Adapter;
    \\    var c: stub.Context = .{};
    \\    var ctx = struct {}{};
    \\    home.view(A, &c, &ctx);
    \\}
    \\
;

const lib_zig =
    \\const std = @import("std");
    \\const stub = @import("stub.zig");
    \\const home = @import("home");
    \\
    \\pub fn render() void {
    \\    const A = stub.Adapter;
    \\    var c: stub.Context = .{};
    \\    var ctx = struct {}{};
    \\    home.view(A, &c, &ctx);
    \\}
    \\
    \\test "home renders" {
    \\    std.testing.refAllDecls(@This());
    \\    render();
    \\}
    \\
;

const stub_zig =
    \\// Minimal adapter: swap for src/adapters/dvui.zig, nanoui.zig or html.zig.
    \\const std = @import("std");
    \\
    \\pub const Context = struct {};
    \\pub const BoxWidget = struct {};
    \\
    \\var _labels: usize = 0;
    \\var _box: BoxWidget = .{};
    \\
    \\pub fn labelsRendered() usize {
    \\    return _labels;
    \\}
    \\
    \\pub const Adapter = struct {
    \\    pub const Box = struct {
    \\        inner: *BoxWidget,
    \\        pub fn end(self: Box) void {
    \\            _ = self;
    \\        }
    \\    };
    \\
    \\    pub fn column(c: *Context, opts: anytype) Box {
    \\        _ = c;
    \\        _ = opts;
    \\        return .{ .inner = &_box };
    \\    }
    \\    pub fn row(c: *Context, opts: anytype) Box {
    \\        _ = c;
    \\        _ = opts;
    \\        return .{ .inner = &_box };
    \\    }
    \\    pub fn text(c: *Context, str: []const u8, opts: anytype) void {
    \\        _ = c;
    \\        _ = opts;
    \\        _labels += 1;
    \\        std.debug.print("[stub] {s}\n", .{str});
    \\    }
    \\};
    \\
;

const home_zsx =
    \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
    \\    _ = ctx;
    \\    zsx!{
    \\        <column padding={8}>
    \\            <label>Hello from ZSX</label>
    \\        </column>
    \\    }
    \\}
    \\
;

pub fn plan(a: std.mem.Allocator, kind: Kind, zsx_path: []const u8) ![]File {
    var files = std.array_list.Managed(File).init(a);
    try files.append(.{ .path = "build.zig.zon", .contents = try buildZon(a, kind, zsx_path) });
    try files.append(.{
        .path = "build.zig",
        .contents = switch (kind) {
            .app => app_build,
            .lib => lib_build,
            .web => web_build,
        },
    });
    try files.append(.{ .path = "src/stub.zig", .contents = stub_zig });
    try files.append(.{ .path = "src/views/home.zsx", .contents = home_zsx });
    try files.append(switch (kind) {
        .app => .{ .path = "src/main.zig", .contents = main_zig },
        .lib => .{ .path = "src/lib.zig", .contents = lib_zig },
        .web => .{ .path = "src/main.zig", .contents = web_main },
    });
    return files.toOwnedSlice();
}
