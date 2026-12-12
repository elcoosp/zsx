//! `zsx watch` change detection (M3 WP 3.1).
//!
//! Polling keeps the watcher portable (no inotify/FSEvents dependency) and
//! deterministic to test: the CLI snapshots every `.zsx` file's content hash,
//! and this module compares two sorted snapshots. Content hashing catches
//! editors that preserve mtimes and avoids clock-resolution problems.

const std = @import("std");

pub const Entry = struct {
    path: []const u8,
    hash: u64,
    /// Stat snapshot for the watch mtime/size fast path (audit): unchanged
    /// stat reuses `hash` without re-reading the file. Zero = unknown.
    mtime_ns: i64 = 0,
    size: u64 = 0,
};

pub const Kind = enum { added, modified, removed };

pub const Change = struct {
    path: []const u8,
    kind: Kind,
};

pub fn fingerprint(bytes: []const u8) u64 {
    return std.hash.Wyhash.hash(0, bytes);
}

/// Compare two path-sorted snapshots. Both slices must be sorted by `path`
/// (the CLI sorts after walking the tree); equal paths with different hashes
/// are `modified`, missing paths are `removed`, new paths are `added`.
pub fn diff(a: std.mem.Allocator, old: []const Entry, new: []const Entry) ![]const Change {
    var out = std.array_list.Managed(Change).init(a);
    var i: usize = 0;
    var j: usize = 0;
    while (i < old.len and j < new.len) {
        const order = std.mem.order(u8, old[i].path, new[j].path);
        switch (order) {
            .lt => {
                try out.append(.{ .path = old[i].path, .kind = .removed });
                i += 1;
            },
            .gt => {
                try out.append(.{ .path = new[j].path, .kind = .added });
                j += 1;
            },
            .eq => {
                if (old[i].hash != new[j].hash) try out.append(.{ .path = new[j].path, .kind = .modified });
                i += 1;
                j += 1;
            },
        }
    }
    while (i < old.len) : (i += 1) try out.append(.{ .path = old[i].path, .kind = .removed });
    while (j < new.len) : (j += 1) try out.append(.{ .path = new[j].path, .kind = .added });
    return out.toOwnedSlice();
}

fn entryLessThan(_: void, lhs: Entry, rhs: Entry) bool {
    return std.mem.order(u8, lhs.path, rhs.path) == .lt;
}

pub fn sortEntries(entries: []Entry) void {
    std.mem.sort(Entry, entries, {}, entryLessThan);
}

test "watch: fingerprint changes with content" {
    try std.testing.expectEqual(fingerprint("a"), fingerprint("a"));
    try std.testing.expect(fingerprint("a") != fingerprint("b"));
}

test "watch: diff reports added, modified and removed" {
    const a = std.testing.allocator;
    const old = [_]Entry{
        .{ .path = "a.zsx", .hash = 1 },
        .{ .path = "b.zsx", .hash = 2 },
        .{ .path = "gone.zsx", .hash = 3 },
    };
    const new = [_]Entry{
        .{ .path = "a.zsx", .hash = 1 },
        .{ .path = "b.zsx", .hash = 9 },
        .{ .path = "new.zsx", .hash = 4 },
    };
    const changes = try diff(a, &old, &new);
    defer a.free(changes);
    try std.testing.expectEqual(@as(usize, 3), changes.len);
    try std.testing.expectEqualStrings("b.zsx", changes[0].path);
    try std.testing.expectEqual(Kind.modified, changes[0].kind);
    try std.testing.expectEqualStrings("gone.zsx", changes[1].path);
    try std.testing.expectEqual(Kind.removed, changes[1].kind);
    try std.testing.expectEqualStrings("new.zsx", changes[2].path);
    try std.testing.expectEqual(Kind.added, changes[2].kind);
}

test "watch: identical snapshots have no changes" {
    const old = [_]Entry{.{ .path = "a.zsx", .hash = 1 }};
    const new = [_]Entry{.{ .path = "a.zsx", .hash = 1 }};
    const changes = try diff(std.testing.allocator, &old, &new);
    defer std.testing.allocator.free(changes);
    try std.testing.expectEqual(@as(usize, 0), changes.len);
}
