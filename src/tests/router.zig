//! M7 WP 7.9: typed route matching.

const std = @import("std");
const router = @import("../lib/router.zig");

test "router: literal and param segments" {
    const m = router.match("/users/{id}/posts/{pid}", "/users/42/posts/7").?;
    try std.testing.expectEqualStrings("42", m.get("id").?);
    try std.testing.expectEqualStrings("7", m.get("pid").?);
    try std.testing.expect(router.match("/users/{id}", "/teams/42") == null);
    try std.testing.expect(router.match("/users/{id}", "/users") == null);
    try std.testing.expect(router.match("/users/{id}", "/users/42/extra") == null);
}

test "router: wildcard captures the rest, join normalizes slashes" {
    const m = router.match("/files/*", "/files/a/b/c").?;
    try std.testing.expectEqualStrings("a/b/c", m.get("*").?);
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("/app/home", try router.join("/app/", "/home", &buf));
    try std.testing.expectEqualStrings("/app", try router.join("/app", "", &buf));
}

test "web: path resolution rejects traversal and maps index" {
    const web = @import("../rt/web.zig");
    const a = std.testing.allocator;
    try std.testing.expectEqualStrings("index.html", try web.resolvePath(a, "/"));
    const idx = try web.resolvePath(a, "/index.html");
    defer a.free(idx);
    try std.testing.expectEqualStrings("index.html", idx);
    const css = try web.resolvePath(a, "/app.css?v=1");
    defer a.free(css);
    try std.testing.expectEqualStrings("app.css", css);
    try std.testing.expectError(error.Traversal, web.resolvePath(a, "/../secret"));
    try std.testing.expectError(error.Traversal, web.resolvePath(a, "/a/../../b"));
    // Audit F4: Windows backslash traversal, percent-encoded traversal,
    // and drive-letter tricks are all rejected before touching the fs.
    try std.testing.expectError(error.Traversal, web.resolvePath(a, "/..\\secret.txt"));
    try std.testing.expectError(error.Traversal, web.resolvePath(a, "/%2e%2e/secret"));
    try std.testing.expectError(error.Traversal, web.resolvePath(a, "/C:/windows/win.ini"));
    try std.testing.expect(web.isContained("/srv/www", "/srv/www/index.html"));
    try std.testing.expect(!web.isContained("/srv/www", "/srv/www-evil/secret"));
    try std.testing.expect(!web.isContained("/srv/www", "/etc/passwd"));
    try std.testing.expectEqualStrings("text/css", web.contentTypeFor("x.css"));
    try std.testing.expectEqualStrings("application/wasm", web.contentTypeFor("x.wasm"));
}
