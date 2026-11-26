const std = @import("std");
const doctor = @import("../rt/doctor.zig");

test "doctor: version comparison" {
    try std.testing.expect(doctor.versionAtLeast("0.17.1", "0.17.0"));
    try std.testing.expect(doctor.versionAtLeast("0.17.0", "0.17.0"));
    try std.testing.expect(doctor.versionAtLeast("0.18.0-dev.1", "0.17.9"));
    try std.testing.expect(!doctor.versionAtLeast("0.16.9", "0.17.0"));
    try std.testing.expect(!doctor.versionAtLeast("not-a-version", "0.17.0"));
}

test "doctor: report snapshot" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const report = doctor.Report{
        .zsx_version = "0.4.0",
        .checks = &.{
            .{ .label = "zig", .value = "0.17.1", .required = true },
            .{ .label = "zls", .value = "not found", .note = "optional: editor completion" },
            .{ .label = "sdl3", .value = "not found", .note = "optional: -Dreal DVUI backend" },
            .{ .label = "editors", .value = "not detected", .note = "optional: ZLS/VS Code extension" },
        },
        .views = 3,
    };
    const text = try doctor.render(a, report);
    try std.testing.expectEqualStrings(
        \\zsx doctor
        \\  zsx      0.4.0
        \\  zig      0.17.1
        \\  zls      not found (optional: editor completion)
        \\  sdl3     not found (optional: -Dreal DVUI backend)
        \\  editors  not detected (optional: ZLS/VS Code extension)
        \\  views    3 .zsx file(s)
        \\status: ok
        \\
    , text);
}
