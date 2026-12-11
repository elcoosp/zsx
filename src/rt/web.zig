//! Static file server for `zsx web dev` (WP 7.7, first slice).
//!
//! Serves a `dist/` directory over HTTP with a traversal guard: request
//! paths are normalized to a relative path inside the served root, `..`
//! segments are rejected, and `/` maps to `index.html`. The pure helpers
//! (`resolvePath`, `contentTypeFor`) are unit-tested; the socket loop is a
//! thin shell over `std.http.Server`.

const std = @import("std");

pub const Error = error{ Traversal, NotFound };

/// Resolve a request target to a safe relative path under the root.
/// Query strings are stripped. Returns `index.html` for `/`.
pub fn resolvePath(a: std.mem.Allocator, target: []const u8) ![]const u8 {
    var path = target;
    if (std.mem.indexOfScalar(u8, path, '?')) |q| path = path[0..q];
    if (path.len == 0 or std.mem.eql(u8, path, "/")) return "index.html";
    var it = std.mem.splitScalar(u8, path, '/');
    while (it.next()) |seg| {
        if (std.mem.eql(u8, seg, "..")) return error.Traversal;
    }
    const trimmed = std.mem.trimStart(u8, path, "/");
    if (trimmed.len == 0) return "index.html";
    return a.dupe(u8, trimmed);
}

pub fn contentTypeFor(name: []const u8) []const u8 {
    if (std.mem.endsWith(u8, name, ".html")) return "text/html; charset=utf-8";
    if (std.mem.endsWith(u8, name, ".css")) return "text/css";
    if (std.mem.endsWith(u8, name, ".js")) return "text/javascript";
    if (std.mem.endsWith(u8, name, ".wasm")) return "application/wasm";
    if (std.mem.endsWith(u8, name, ".png")) return "image/png";
    if (std.mem.endsWith(u8, name, ".svg")) return "image/svg+xml";
    if (std.mem.endsWith(u8, name, ".json")) return "application/json";
    return "application/octet-stream";
}

pub fn serve(io: std.Io, a: std.mem.Allocator, root: []const u8, port: u16) !void {
    var addr = try std.Io.net.IpAddress.parse("127.0.0.1", port);
    var server = try addr.listen(io, .{ .reuse_address = true });
    defer server.deinit(io);
    const dir = if (std.fs.path.isAbsolute(root))
        try std.Io.Dir.openDirAbsolute(io, root, .{})
    else
        try std.Io.Dir.cwd().openDir(io, root, .{});
    while (true) {
        var stream = try server.accept(io);
        defer stream.close(io);
        var rbuf: [8192]u8 = undefined;
        var wbuf: [8192]u8 = undefined;
        var reader = stream.reader(io, &rbuf);
        var writer = stream.writer(io, &wbuf);
        var http = std.http.Server.init(&reader.interface, &writer.interface);
        var request = http.receiveHead() catch continue;
        const rel = resolvePath(a, request.head.target) catch {
            try request.respond("403 forbidden", .{ .status = .forbidden });
            continue;
        };
        const body = dir.readFileAlloc(io, rel, a, .limited(64 * 1024 * 1024)) catch {
            try request.respond("404 not found", .{ .status = .not_found });
            continue;
        };
        defer a.free(body);
        try request.respond(body, .{
            .extra_headers = &.{.{ .name = "content-type", .value = contentTypeFor(rel) }},
        });
    }
}
