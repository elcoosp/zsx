//! `zsx doctor` (M3 WP 3.8): environment probes with deterministic rendering.
//! Probes shell out only for tool versions; the report itself is pure so
//! snapshot tests never depend on the developer's machine.

const std = @import("std");

pub const min_zig = "0.17.0";

pub const Check = struct {
    label: []const u8,
    value: []const u8,
    /// Missing required checks fail `zsx doctor`; optional ones only annotate.
    required: bool = false,
    ok: bool = true,
    note: ?[]const u8 = null,
};

pub const Report = struct {
    zsx_version: []const u8,
    checks: []const Check,
    views: usize,

    pub fn ok(self: Report) bool {
        for (self.checks) |c| if (c.required and !c.ok) return false;
        return true;
    }
};

/// Compare dotted numeric versions, ignoring pre-release/build suffixes.
pub fn versionAtLeast(actual: []const u8, minimum: []const u8) bool {
    var a = std.mem.splitAny(u8, std.mem.trim(u8, actual, " \t\r\n"), "-+");
    var m = std.mem.splitAny(u8, std.mem.trim(u8, minimum, " \t\r\n"), "-+");
    const a_head = a.next() orelse return false;
    const m_head = m.next() orelse return false;
    var ai = std.mem.splitScalar(u8, a_head, '.');
    var mi = std.mem.splitScalar(u8, m_head, '.');
    while (true) {
        const av_part = ai.next();
        const mv_part = mi.next();
        if (av_part == null and mv_part == null) return true;
        const av = parsePart(av_part) orelse 0;
        const mv = parsePart(mv_part) orelse 0;
        if (av != mv) return av > mv;
    }
}

fn parsePart(part: ?[]const u8) ?u64 {
    const p = part orelse return null;
    if (p.len == 0) return null;
    return std.fmt.parseInt(u64, p, 10) catch null;
}

pub fn render(a: std.mem.Allocator, r: Report) ![]const u8 {
    var out = std.array_list.Managed(u8).init(a);
    try out.appendSlice("zsx doctor\n");
    try out.print("  {s: <8} {s}\n", .{ "zsx", r.zsx_version });
    for (r.checks) |c| {
        try out.print("  {s: <8} {s}", .{ c.label, c.value });
        if (c.note) |n| try out.print(" ({s})", .{n});
        try out.append('\n');
    }
    try out.print("  {s: <8} {d} .zsx file(s)\n", .{ "views", r.views });
    try out.print("status: {s}\n", .{if (r.ok()) "ok" else "needs attention"});
    return out.toOwnedSlice();
}

fn commandOutput(a: std.mem.Allocator, io: std.Io, argv: []const []const u8) ?[]const u8 {
    const res = std.process.run(a, io, .{ .argv = argv }) catch return null;
    defer a.free(res.stdout);
    defer a.free(res.stderr);
    if (!res.term.success()) return null;
    const first = std.mem.trim(u8, res.stdout, " \t\r\n");
    if (first.len == 0) return null;
    return a.dupe(u8, first) catch null;
}

fn hasCommand(a: std.mem.Allocator, io: std.Io, argv: []const []const u8) bool {
    const res = std.process.run(a, io, .{ .argv = argv }) catch return false;
    defer a.free(res.stdout);
    defer a.free(res.stderr);
    return res.term.success();
}

/// Probe the developer environment. `views` is passed in so the filesystem
/// walk stays in the CLI and the report stays easy to snapshot.
pub fn probe(a: std.mem.Allocator, io: std.Io, zsx_version: []const u8, views: usize) !Report {
    var checks = std.array_list.Managed(Check).init(a);

    const zig = commandOutput(a, io, &.{ "zig", "version" });
    try checks.append(.{
        .label = "zig",
        .value = zig orelse "not found",
        .required = true,
        .ok = if (zig) |v| versionAtLeast(v, min_zig) else false,
        .note = if (zig) |v|
            (if (versionAtLeast(v, min_zig)) null else "need >= " ++ min_zig)
        else
            "install Zig " ++ min_zig ++ "+",
    });

    const zls = commandOutput(a, io, &.{ "zls", "--version" });
    try checks.append(.{
        .label = "zls",
        .value = zls orelse "not found",
        .note = if (zls == null) "optional: editor completion" else null,
    });

    const sdl3 = hasCommand(a, io, &.{ "pkg-config", "--exists", "sdl3" });
    try checks.append(.{
        .label = "sdl3",
        .value = if (sdl3) "found" else "not found",
        .note = if (sdl3) null else "optional: -Dreal DVUI backend",
    });

    try checks.append(.{
        .label = "editors",
        .value = if (editorConfigured(io)) "configured" else "not detected",
        .note = "optional: ZLS/VS Code extension",
    });

    return .{
        .zsx_version = zsx_version,
        .checks = try checks.toOwnedSlice(),
        .views = views,
    };
}

fn editorConfigured(io: std.Io) bool {
    const paths = [_][]const u8{
        ".vscode/extensions.json",
        ".zed/settings.json",
        ".helix/languages.toml",
        ".config/helix/languages.toml",
    };
    for (paths) |p| {
        std.Io.Dir.cwd().access(io, p, .{}) catch continue;
        return true;
    }
    return false;
}
