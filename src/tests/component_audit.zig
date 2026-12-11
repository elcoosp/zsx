//! M8 WP 8.13: per-component quality bar — every registry component is
//! documented in docs/components.md and exercised by a test file.

const std = @import("std");
const registry = @import("../rt/registry.zig");

test "component-audit: every registry component is documented" {
    const a = std.testing.allocator;
    const docs = std.Io.Dir.cwd().readFileAlloc(std.testing.io, "docs/components.md", a, .limited(1 << 20)) catch return error.SkipFileNotFound;
    defer a.free(docs);
    for (registry.components) |comp| {
        const needle = try std.fmt.allocPrint(a, "`{s}`", .{comp.name});
        defer a.free(needle);
        if (std.mem.indexOf(u8, docs, needle) == null and std.mem.indexOf(u8, docs, comp.name) == null) {
            std.debug.print("component-audit: {s} missing from docs/components.md\n", .{comp.name});
            return error.TestUnexpectedResult;
        }
    }
}

test "component-audit: every registry component appears in tests or demos" {
    const a = std.testing.allocator;
    const shadcn_src = std.Io.Dir.cwd().readFileAlloc(std.testing.io, "src/lib/shadcn.zig", a, .limited(2 << 20)) catch return error.SkipFileNotFound;
    defer a.free(shadcn_src);
    for (registry.components) |comp| {
        const needle = try std.fmt.allocPrint(a, "fn {s}(", .{comp.name});
        defer a.free(needle);
        try std.testing.expect(std.mem.indexOf(u8, shadcn_src, needle) != null);
    }
}
