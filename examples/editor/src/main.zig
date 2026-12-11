//! Editor reference app (WP 12.3): textarea editing with dirty tracking,
//! rendered through the stub adapter; save is exercised by queued clicks.

const std = @import("std");
const stub = @import("stub.zig");
const editor = @import("editor");
const shadcn = @import("shadcn");

const Ctx = struct {
    pub const Badge = shadcn.Badge;
    pub const Button = shadcn.Button;
    pub const Heading = shadcn.Heading;
    pub const Caption = shadcn.Caption;
    pub const Input = shadcn.Input;
    pub const Textarea = shadcn.Textarea;
    pub const Divider = shadcn.Divider;

    text: [4096]u8 = @splat(0),
    dirty: bool = false,
    status: []const u8 = "clean",
    saved_text: []const u8 = "",

    pub fn save(self: *@This()) void {
        const n = std.mem.indexOfScalar(u8, &self.text, 0) orelse self.text.len;
        self.saved_text = self.text[0..n];
        self.dirty = false;
        self.status = "saved";
    }

    pub fn typeText(self: *@This(), s: []const u8) void {
        const n = @min(s.len, self.text.len);
        @memcpy(self.text[0..n], s[0..n]);
        self.dirty = true;
        self.status = "unsaved";
    }
};

pub fn main(init: std.process.Init) !void {
    var ctx = Ctx{};
    var c: stub.Context = .{};
    stub.resetCounters();
    ctx.typeText("hello editor");
    editor.view(stub.Adapter, &c, &ctx);
    stub.clickButtonByLabel("Save");
    editor.view(stub.Adapter, &c, &ctx);
    try std.Io.File.stdout().writeStreamingAll(init.io, try std.fmt.allocPrint(init.arena.allocator(), "editor: saved={s} dirty={}\n", .{ ctx.saved_text, ctx.dirty }));
}

test "editor: typing marks dirty and Save persists text" {
    var ctx = Ctx{};
    var c: stub.Context = .{};
    stub.resetCounters();
    ctx.typeText("hello editor");
    try std.testing.expect(ctx.dirty);
    editor.view(stub.Adapter, &c, &ctx);
    stub.clickButtonByLabel("Save");
    editor.view(stub.Adapter, &c, &ctx);
    try std.testing.expectEqualStrings("hello editor", ctx.saved_text);
    try std.testing.expect(!ctx.dirty);
    try std.testing.expectEqual(@as(usize, 2), stub.textEntriesRendered()); // two renders
}
