const std = @import("std");
const diag = @import("../rt/diag.zig");
const explain = @import("../rt/explain.zig");

test "explain: accepts prefixed and bare code spellings" {
    try std.testing.expectEqual(diag.Code.stray_close_tag, explain.parse("ZSX0001").?);
    try std.testing.expectEqual(diag.Code.unknown_prop, explain.parse("zsx13").?);
    try std.testing.expectEqual(diag.Code.invalid_prop_value, explain.parse("24").?);
    try std.testing.expect(explain.parse("ZSX9999") == null);
    try std.testing.expect(explain.parse("nope") == null);
}

test "explain: every emitted code has a docs page" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    inline for (@typeInfo(diag.Code).@"enum".field_values) |v| {
        const code: diag.Code = @fromBackingInt(@intCast(v));
        const path = try explain.docPath(a, code);
        const src = std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, a, .limited(512 * 1024)) catch {
            std.debug.print("missing error page: {s}\n", .{path});
            return error.MissingErrorPage;
        };
        const expected = try std.fmt.allocPrint(a, "# ZSX{d:0>4} ", .{code.number()});
        try std.testing.expect(std.mem.startsWith(u8, src, expected));
    }
}
