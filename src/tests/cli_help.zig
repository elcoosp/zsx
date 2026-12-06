//! WP 3.1: the CLI contract is a reviewed snapshot, not ad-hoc `print`
//! statements. Any command/flag change must update `spec/cli/help.txt` and
//! the man page together.

const std = @import("std");
const cli = @import("../cli.zig");

fn readFile(a: std.mem.Allocator, path: []const u8) ![]const u8 {
    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, a, .limited(512 * 1024));
}

test "cli: --help matches the committed snapshot" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const expected = try readFile(arena.allocator(), "spec/cli/help.txt");
    try std.testing.expectEqualStrings(expected, cli.help_text);
}

test "cli: man page mentions every command" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const man = try readFile(arena.allocator(), "docs/man/zsx.1");
    const commands = [_][]const u8{
        "fmt", "check", "watch", "migrate", "build", "doctor", "doc", "init", "explain", "lsp", "version",
    };
    for (commands) |cmd| {
        const needle = try std.fmt.allocPrint(arena.allocator(), ".B {s}", .{cmd});
        try std.testing.expect(std.mem.indexOf(u8, man, needle) != null);
    }
}
