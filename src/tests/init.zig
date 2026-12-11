const std = @import("std");
const init_mod = @import("../rt/init.zig");

fn find(files: []const init_mod.File, path: []const u8) ?init_mod.File {
    for (files) |f| if (std.mem.eql(u8, f.path, path)) return f;
    return null;
}

test "init: app plan depends on the checkout by relative path" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const files = try init_mod.plan(a, .app, "../..");
    try std.testing.expect(files.len == 5);
    const zon = find(files, "build.zig.zon").?;
    try std.testing.expect(std.mem.indexOf(u8, zon.contents, ".path = \"../..\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, zon.contents, ".name = .app") != null);
    const build = find(files, "build.zig").?;
    try std.testing.expect(std.mem.indexOf(u8, build.contents, "zsx.addViews") != null);
    try std.testing.expect(find(files, "src/main.zig") != null);
    try std.testing.expect(find(files, "src/views/home.zsx") != null);
    try std.testing.expect(find(files, "src/stub.zig") != null);
}

test "init: lib plan builds tests" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const files = try init_mod.plan(a, .lib, "..");
    const build = find(files, "build.zig").?;
    try std.testing.expect(std.mem.indexOf(u8, build.contents, "b.addTest") != null);
    try std.testing.expect(find(files, "src/lib.zig") != null);
    try std.testing.expect(find(files, "src/main.zig") == null);
}

test "init: web plan renders through the html adapter" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const files = try init_mod.plan(a, .web, "../..");
    try std.testing.expectEqual(@as(usize, 5), files.len);
    const build = find(files, "build.zig").?;
    try std.testing.expect(std.mem.indexOf(u8, build.contents, "zsx.addViews") != null);
    try std.testing.expect(std.mem.indexOf(u8, build.contents, "b.installArtifact") != null);
    const main = find(files, "src/main.zig").?;
    try std.testing.expect(std.mem.indexOf(u8, main.contents, "html.Adapter") != null);
    try std.testing.expect(std.mem.indexOf(u8, main.contents, "home.view") != null);
    try std.testing.expect(find(files, "src/stub.zig") != null);
    try std.testing.expect(find(files, "src/views/home.zsx") != null);
}

test "init: backend plan carries the authoring kit" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqual(init_mod.Kind.backend, init_mod.parseKind("backend").?);
    const files = try init_mod.plan(a, .backend, "../..");
    try std.testing.expectEqual(@as(usize, 5), files.len);
    const backend = find(files, "src/backend.zig").?;
    try std.testing.expect(std.mem.indexOf(u8, backend.contents, "pub const caps") != null);
    try std.testing.expect(std.mem.indexOf(u8, backend.contents, "verifyBackend") != null);
    const build = find(files, "build.zig").?;
    try std.testing.expect(std.mem.indexOf(u8, build.contents, "../../src/lib/shadcn.zig") != null);
    try std.testing.expect(find(files, "README.md") != null);
}
