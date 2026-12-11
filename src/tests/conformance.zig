//! M4 WP 4.6 first slice: one corpus run against every backend.

const std = @import("std");
const conformance = @import("../rt/conformance.zig");

test "conformance: corpus has at least 300 cases" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const cases = try conformance.corpus(arena.allocator());
    try std.testing.expect(cases.len >= conformance.minimum_cases);
    for (cases) |case| try std.testing.expect(case.name.len != 0);
}

test "conformance: every backend passes the v1 corpus" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const cases = try conformance.corpus(a);
    const report = try conformance.runAll(a, cases);
    if (!report.allPassed()) {
        for (report.backends) |backend| {
            for (backend.failures) |failure| {
                std.debug.print("conformance: {s} failed {s}: {s}\n", .{ backend.backend, failure.case, failure.err });
            }
        }
    }
    try std.testing.expect(report.allPassed());
    try std.testing.expectEqual(@as(usize, 5), report.backends.len);
    try std.testing.expectEqual(cases.len, report.total_cases);
    for (report.backends) |backend| {
        try std.testing.expectEqual(cases.len, backend.cases);
        try std.testing.expectEqual(cases.len, backend.passed);
        try std.testing.expectEqual(@as(usize, 0), backend.failed);
    }
}

test "conformance: report JSON is stable and names every backend" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const cases = try conformance.corpus(a);
    const report = try conformance.runAll(a, cases);
    const json = try report.toJson(a);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"schema\":1") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"headless\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"tui\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"html\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"dvui\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"nanoui\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"failed\":0") != null);
}
