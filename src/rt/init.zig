//! `zsx init` templates (M3 WP 3.7, app/lib slice). Pure planning: the CLI
//! owns filesystem checks so this module is snapshot-testable.
//!
//! Projects depend on the local ZSX checkout by relative path, so a fresh
//! project builds offline; published-package templates are deferred.

const std = @import("std");

pub const Kind = enum { app, lib };

pub const File = struct {
    path: []const u8,
    contents: []const u8,
};

pub fn parseKind(s: []const u8) ?Kind {
    if (std.mem.eql(u8, s, "app")) return .app;
    if (std.mem.eql(u8, s, "lib")) return .lib;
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
        if (kind == .app) "app" else "lib",
        if (kind == .app) "0xc96e70cf7c52146d" else "0xa90f3bccb2be488d",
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
    try files.append(.{ .path = "build.zig", .contents = if (kind == .app) app_build else lib_build });
    try files.append(.{ .path = "src/stub.zig", .contents = stub_zig });
    try files.append(.{ .path = "src/views/home.zsx", .contents = home_zsx });
    try files.append(.{
        .path = if (kind == .app) "src/main.zig" else "src/lib.zig",
        .contents = if (kind == .app) main_zig else lib_zig,
    });
    return files.toOwnedSlice();
}
