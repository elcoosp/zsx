const std = @import("std");
const backend = @import("../rt/backend.zig");
const html = @import("../adapters/html.zig");
const dvui = @import("../adapters/dvui.zig");
const nanoui = @import("../adapters/nanoui.zig");
const headless = @import("../adapters/headless.zig");

const Writer = struct {
    pub fn writeAll(_: *Writer, _: []const u8) !void {}
};

test "backend: shipped adapters satisfy contract v1" {
    backend.verifyBackend(html.Adapter(Writer));
    backend.verifyBackend(dvui.Adapter(dvui.StubDvui));
    backend.verifyBackend(nanoui.Adapter(nanoui.StubNanoui));
    backend.verifyBackend(headless.Adapter(headless.Scene));
    try std.testing.expectEqual(backend.Issue.none, backend.audit(html.Adapter(Writer)).issue);
    try std.testing.expectEqual(backend.Issue.none, backend.audit(dvui.Adapter(dvui.StubDvui)).issue);
    try std.testing.expectEqual(backend.Issue.none, backend.audit(nanoui.Adapter(nanoui.StubNanoui)).issue);
}

test "backend: capabilities count is stable" {
    const caps: backend.Capabilities = .{ .layout_stack = true, .content_text = true };
    try std.testing.expect(caps.has(.layout_stack));
    try std.testing.expect(!caps.has(.input_button));
    try std.testing.expectEqual(@as(usize, 2), caps.count());
}
