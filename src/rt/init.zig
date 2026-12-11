//! `zsx init` templates (M3 WP 3.7, app/lib/web slice). Pure planning: the CLI
//! owns filesystem checks so this module is snapshot-testable.
//!
//! Projects depend on the local ZSX checkout by relative path, so a fresh
//! project builds offline; published-package templates are deferred.

const std = @import("std");

pub const Kind = enum { app, lib, web, backend };

pub const File = struct {
    path: []const u8,
    contents: []const u8,
};

pub fn parseKind(s: []const u8) ?Kind {
    if (std.mem.eql(u8, s, "app")) return .app;
    if (std.mem.eql(u8, s, "lib")) return .lib;
    if (std.mem.eql(u8, s, "web")) return .web;
    if (std.mem.eql(u8, s, "backend")) return .backend;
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
            .backend => "backend",
        },
        switch (kind) {
            .app => "0xc96e70cf7c52146d",
            .lib => "0xa90f3bccb2be488d",
            .web => "0x15c938510fad7958",
            .backend => "0x8fe5c971c33fe027",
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
    \\    const zsx_dep = b.dependency("zsx", .{ .target = target, .optimize = optimize });
    \\    const shadcn_mod = b.createModule(.{
    \\        .root_source_file = zsx_dep.path("src/lib/shadcn.zig"),
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\    const main_mod = b.createModule(.{
    \\        .root_source_file = b.path("src/main.zig"),
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\    main_mod.addImport("shadcn", shadcn_mod);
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
    \\    const shadcn_mod = b.createModule(.{
    \\        .root_source_file = zsx_dep.path("src/lib/shadcn.zig"),
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\    const html_mod = b.createModule(.{
    \\        .root_source_file = zsx_dep.path("src/adapters/html.zig"),
    \\        .target = target,
    \\        .optimize = optimize,
    \\    });
    \\    html_mod.addImport("shadcn", shadcn_mod);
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
    \\    const a = init.arena.allocator();
    \\    var css = html.Css.init(a);
    \\    var buf = Output{ .bytes = std.array_list.Managed(u8).init(a) };
    \\    var out = html.Output(Output){ .w = &buf, .css = &css };
    \\    const Html = html.Adapter(@TypeOf(out));
    \\    var ctx = struct {}{};
    \\    home.view(Html, &out, &ctx);
    \\    const sheet = try css.stylesheet(a);
    \\    const filename = try css.filename(a);
    \\    const f = try std.Io.Dir.cwd().createFile(init.io, filename, .{ .truncate = true });
    \\    defer f.close(init.io);
    \\    try f.writeStreamingAll(init.io, sheet);
    \\    try std.Io.File.stdout().writeStreamingAll(init.io, try std.fmt.allocPrint(a, "<link rel=\"stylesheet\" href=\"{s}\">\n", .{filename}));
    \\    try std.Io.File.stdout().writeStreamingAll(init.io, buf.bytes.items);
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
    \\    pub fn column(c: *Context, opts: @import("shadcn").UiOptions) Box {
    \\        _ = c;
    \\        _ = opts;
    \\        return .{ .inner = &_box };
    \\    }
    \\    pub fn row(c: *Context, opts: @import("shadcn").UiOptions) Box {
    \\        _ = c;
    \\        _ = opts;
    \\        return .{ .inner = &_box };
    \\    }
    \\    pub fn text(c: *Context, str: []const u8, opts: @import("shadcn").UiOptions) void {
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

fn backendBuild(a: std.mem.Allocator, zsx_path: []const u8) ![]const u8 {
    const p1 =
        \\const std = @import("std");
        \\
        \\pub fn build(b: *std.Build) void {
        \\    const target = b.standardTargetOptions(.{});
        \\    const optimize = b.standardOptimizeOption(.{});
        \\
        \\    const shadcn_mod = b.createModule(.{
        \\        .root_source_file = b.path("
    ;
    const p2 =
        \\/src/lib/shadcn.zig"),
        \\        .target = target,
        \\        .optimize = optimize,
        \\    });
        \\    const backend_mod = b.createModule(.{
        \\        .root_source_file = b.path("src/backend.zig"),
        \\        .target = target,
        \\        .optimize = optimize,
        \\    });
        \\    backend_mod.addImport("shadcn", shadcn_mod);
        \\    backend_mod.addImport("zsx_backend", b.createModule(.{
        \\        .root_source_file = b.path("
    ;
    const p3 =
        \\/src/rt/backend.zig"),
        \\        .target = target,
        \\        .optimize = optimize,
        \\    }));
        \\
        \\    const main_mod = b.createModule(.{
        \\        .root_source_file = b.path("src/main.zig"),
        \\        .target = target,
        \\        .optimize = optimize,
        \\    });
        \\    main_mod.addImport("backend", backend_mod);
        \\
        \\    const exe = b.addExecutable(.{ .name = "backend-demo", .root_module = main_mod });
        \\    b.installArtifact(exe);
        \\    const run = b.addRunArtifact(exe);
        \\    run.has_side_effects = true;
        \\    b.step("run", "Run the backend demo").dependOn(&run.step);
        \\
        \\    const tests = b.addTest(.{ .root_module = backend_mod });
        \\    const test_step = b.step("test", "Verify the backend contract");
        \\    test_step.dependOn(&b.addRunArtifact(tests).step);
        \\}
        \\
    ;
    return std.fmt.allocPrint(a, "{s}{s}{s}{s}{s}", .{ p1, zsx_path, p2, zsx_path, p3 });
}

const backend_zig =
    \\//! Backend skeleton (WP 6.6 authoring kit). Implement the primitives
    \\//! against your toolkit; keep `caps` honest and the contract test green.
    \\const std = @import("std");
    \\
    \\
    \\pub const Writer = struct {
    \\    labels: usize = 0,
    \\    buttons: usize = 0,
    \\
    \\    pub fn writeAll(self: *Writer, bytes: []const u8) !void {
    \\        _ = self;
    \\        _ = bytes;
    \\    }
    \\};
    \\
    \\pub fn Adapter(comptime W: type) type {
    \\    return struct {
    \\        pub const UiOptions = @import("shadcn").UiOptions;
    \\        pub const mergeOptions = @import("shadcn").mergeOptions;
    \\        pub const caps = .{
    \\            .layout_stack = true,
    \\            .layout_row = true,
    \\            .content_text = true,
    \\            .content_divider = true,
    \\            .input_button = true,
    \\            .input_text_entry = true,
    \\            .input_textarea = true,
    \\            .input_checkbox = true,
    \\            .input_slider = true,
    \\            .input_toggle = true,
    \\            .feedback_progress = true,
    \\            .feedback_skeleton = true,
    \\        };
    \\        pub const Box = struct {
    \\            w: *W,
    \\            pub fn end(self: Box) void {
    \\                _ = self;
    \\            }
    \\        };
    \\        pub fn column(c: *W, opts: UiOptions) Box {
    \\            _ = opts;
    \\            return .{ .w = c };
    \\        }
    \\        pub fn row(c: *W, opts: UiOptions) Box {
    \\            _ = opts;
    \\            return .{ .w = c };
    \\        }
    \\        pub fn text(c: *W, str: []const u8, opts: UiOptions) void {
    \\            _ = opts;
    \\            if (@hasField(W, "labels")) c.labels += 1;
    \\            _ = str;
    \\        }
    \\        pub fn button(c: *W, title: []const u8, opts: UiOptions) bool {
    \\            _ = opts;
    \\            _ = title;
    \\            if (@hasField(W, "buttons")) c.buttons += 1;
    \\            return false;
    \\        }
    \\        pub fn textEntry(c: *W, buffer: []u8, opts: UiOptions) void {
    \\            _ = c;
    \\            _ = buffer;
    \\            _ = opts;
    \\        }
    \\        pub fn textArea(c: *W, buffer: []u8, opts: UiOptions) void {
    \\            textEntry(c, buffer, opts);
    \\        }
    \\        pub fn checkbox(c: *W, title: []const u8, value: *bool, opts: UiOptions) bool {
    \\            _ = c;
    \\            _ = title;
    \\            _ = value;
    \\            _ = opts;
    \\            return false;
    \\        }
    \\        pub fn progress(c: *W, value: f32, opts: UiOptions) void {
    \\            _ = c;
    \\            _ = value;
    \\            _ = opts;
    \\        }
    \\        pub fn divider(c: *W, opts: UiOptions) void {
    \\            _ = c;
    \\            _ = opts;
    \\        }
    \\        pub fn slider(c: *W, value: *f32, opts: UiOptions) bool {
    \\            _ = c;
    \\            _ = value;
    \\            _ = opts;
    \\            return false;
    \\        }
    \\        pub fn toggle(c: *W, label: []const u8, value: *bool, opts: UiOptions) bool {
    \\            _ = c;
    \\            _ = label;
    \\            _ = value;
    \\            _ = opts;
    \\            return false;
    \\        }
    \\        pub fn skeleton(c: *W, opts: UiOptions) void {
    \\            _ = c;
    \\            _ = opts;
    \\        }
    \\    };
    \\}
    \\
    \\test "backend: satisfies contract v1" {
    \\    const backend = @import("zsx_backend");
    \\    backend.verifyBackend(Adapter(Writer));
    \\}
    \\
;

const backend_main =
    \\const std = @import("std");
    \\const backend = @import("backend");
    \\
    \\pub fn main() !void {
    \\    const A = backend.Adapter(backend.Writer);
    \\    var w: backend.Writer = .{};
    \\    const col = A.column(&w, .{});
    \\    A.text(&w, "Hello from your backend", .{});
    \\    _ = A.button(&w, "OK", .{});
    \\    col.end();
    \\    std.debug.print("labels={d} buttons={d}\n", .{ w.labels, w.buttons });
    \\}
    \\
;

const backend_readme =
    \\# Backend authoring kit
    \\
    \\Generated by `zsx init --template backend`. This is a complete,
    \\contract-conformant skeleton: `src/backend.zig` implements every
    \\required primitive as a recording no-op over a writer context.
    \\
    \\## Checklist
    \\
    \\1. `zig build test` — the contract audit in the skeleton's test must pass.
    \\2. Replace each primitive body with your toolkit call. Keep `caps` honest:
    \\   flip a capability to `false` only with a plan for the views that need it.
    \\3. Keep signatures exactly as-is (`UiOptions` from the shadcn module);
    \\   `verifyBackend` will reject drift at compile time.
    \\4. Add this backend to your conformance run (see `src/rt/conformance.zig`
    \\   in the zsx repo for the runner pattern) and aim for the tier bar:
    \\   Tier 1 = full conformance (100%), Tier 2 = 90%+.
    \\5. Dogfood: render a real view (see `src/views/playground.zsx` upstream)
    \\   before calling it done.
    \\
    \\Run the demo: `zig build run`
    \\
;

pub fn plan(a: std.mem.Allocator, kind: Kind, zsx_path: []const u8) ![]File {
    if (kind == .backend) {
        const files = [_]File{
            .{ .path = "build.zig.zon", .contents = try buildZon(a, kind, zsx_path) },
            .{ .path = "build.zig", .contents = try backendBuild(a, zsx_path) },
            .{ .path = "src/backend.zig", .contents = backend_zig },
            .{ .path = "src/main.zig", .contents = backend_main },
            .{ .path = "README.md", .contents = backend_readme },
        };
        return a.dupe(File, &files);
    }
    var files = std.array_list.Managed(File).init(a);
    try files.append(.{ .path = "build.zig.zon", .contents = try buildZon(a, kind, zsx_path) });
    try files.append(.{
        .path = "build.zig",
        .contents = switch (kind) {
            .app => app_build,
            .lib => lib_build,
            .web => web_build,
            .backend => "", // unreachable: handled above
        },
    });
    try files.append(.{ .path = "src/stub.zig", .contents = stub_zig });
    try files.append(.{ .path = "src/views/home.zsx", .contents = home_zsx });
    try files.append(switch (kind) {
        .app => .{ .path = "src/main.zig", .contents = main_zig },
        .lib => .{ .path = "src/lib.zig", .contents = lib_zig },
        .web => .{ .path = "src/main.zig", .contents = web_main },
        .backend => .{ .path = "src/main.zig", .contents = backend_main },
    });
    return files.toOwnedSlice();
}
