//! `zsx explain ZSX0xxx` (M3 WP 3.9): map a diagnostic code to its docs page.
//! The pages live in `docs/errors/`; a missing page is reported, not guessed.

const std = @import("std");
const diag = @import("diag.zig");

/// Accept `ZSX0001`, `zsx1`, `0001` and `1`.
pub fn parse(input: []const u8) ?diag.Code {
    var s = std.mem.trim(u8, input, " \t\r\n");
    if (s.len >= 3 and std.ascii.eqlIgnoreCase(s[0..3], "zsx")) s = s[3..];
    const n = std.fmt.parseInt(u16, s, 10) catch return null;
    inline for (@typeInfo(diag.Code).@"enum".field_values) |v| {
        if (v == n) return @fromBackingInt(@intCast(n));
    }
    return null;
}

pub fn docPath(a: std.mem.Allocator, code: diag.Code) ![]const u8 {
    return std.fmt.allocPrint(a, "docs/errors/ZSX{d:0>4}.md", .{code.number()});
}

/// Null when the page is absent (for example a binary installed without docs).
pub fn read(a: std.mem.Allocator, io: std.Io, code: diag.Code) !?[]const u8 {
    const path = try docPath(a, code);
    return std.Io.Dir.cwd().readFileAlloc(io, path, a, .limited(512 * 1024)) catch null;
}
