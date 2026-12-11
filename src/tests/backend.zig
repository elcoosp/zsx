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

test "backend: anytype options are rejected (WP 4.9 concrete opts)" {
    const AnyOpts = struct {
        pub const caps = backend.Capabilities{ .layout_stack = true };
        const Widget = struct {
            pub fn end(self: Widget) void {
                _ = self;
            }
        };
        pub fn column(_: *u8, _: anytype) Widget {
            return .{};
        }
    };
    try std.testing.expectEqual(backend.Issue.wrong_param, backend.audit(AnyOpts).issue);
    try std.testing.expectEqualStrings("column", backend.audit(AnyOpts).primitive);
}

test "backend: style.Options shape matches the contract mirror" {
    const style = @import("shadcn").style;
    const a = @typeInfo(style.Options).@"struct".field_names;
    const b = @typeInfo(backend.Options).@"struct".field_names;
    try std.testing.expectEqual(a.len, b.len);
    for (a) |name| {
        var found = false;
        for (b) |other| if (std.mem.eql(u8, name, other)) {
            found = true;
        };
        try std.testing.expect(found);
    }
}

test "backend: capabilities count is stable" {
    const caps: backend.Capabilities = .{ .layout_stack = true, .content_text = true };
    try std.testing.expect(caps.has(.layout_stack));
    try std.testing.expect(!caps.has(.input_button));
    try std.testing.expectEqual(@as(usize, 2), caps.count());
}
