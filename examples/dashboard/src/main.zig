//! Dashboard reference app (WP 12.3): renders the shared dashboard view
//! through the stub adapter, exercises refresh, and self-tests.

const std = @import("std");
const stub = @import("stub.zig");
const dashboard = @import("dashboard");
const shadcn = @import("shadcn");

const Item = struct {
    name: []const u8,
    urgent: bool = false,
    pending: bool = false,
};

const Ctx = struct {
    pub const Badge = shadcn.Badge;
    pub const Button = shadcn.Button;

    user_role: []const u8 = "admin",
    error_message: []const u8 = "",
    items: []const Item = &.{
        .{ .name = "Ship release", .urgent = true },
        .{ .name = "Write docs", .pending = true },
        .{ .name = "Refactor parser" },
    },
    refresh_count: usize = 0,
    count_str: []const u8 = "",

    pub fn refresh(self: *@This()) void {
        self.refresh_count += 1;
        self.count_str = if (self.refresh_count == 1) "1" else if (self.refresh_count == 2) "2" else "many";
    }
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var ctx = Ctx{};
    var c: stub.Context = .{};
    stub.resetCounters();
    dashboard.view(stub.Adapter, &c, &ctx);
    try std.Io.File.stdout().writeStreamingAll(io, try std.fmt.allocPrint(init.arena.allocator(), "dashboard: labels={d} buttons={d}\n", .{ stub.labelsRendered(), stub.buttonsRendered() }));
}

test "dashboard: renders items and refresh increments" {
    var ctx = Ctx{};
    var c: stub.Context = .{};
    stub.resetCounters();
    dashboard.view(stub.Adapter, &c, &ctx);
    // Heading label + "Items" + 3 item names + urgent/pending/done badges as labels via Badge text.
    try std.testing.expect(stub.labelsRendered() >= 5);
    try std.testing.expectEqual(@as(usize, 1), stub.buttonsRendered());
    stub.clickButtonByLabel("Refresh");
    dashboard.view(stub.Adapter, &c, &ctx);
    try std.testing.expectEqual(@as(usize, 1), ctx.refresh_count);
}
