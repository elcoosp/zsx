//! Typed route matching (M7 WP 7.9, first slice).
//!
//! Patterns are `/`-separated segments; `{name}` captures one segment,
//! a trailing `*` captures the rest. Matching is pure and allocation-free
//! for the common case (params borrow the path). History integration and
//! nested layouts ride on top in later slices.

const std = @import("std");

pub const Params = struct {
    keys: [8][]const u8 = undefined,
    vals: [8][]const u8 = undefined,
    len: usize = 0,

    pub fn get(self: *const Params, key: []const u8) ?[]const u8 {
        for (self.keys[0..self.len], 0..) |k, i| {
            if (std.mem.eql(u8, k, key)) return self.vals[i];
        }
        return null;
    }
};

/// Match `path` against `pattern`. Returns params on match.
pub fn match(pattern: []const u8, path: []const u8) ?Params {
    var params = Params{};
    var pi: usize = 0;
    var si: usize = 0;
    while (true) {
        const pseg_end = std.mem.indexOfScalarPos(u8, pattern, pi, '/') orelse pattern.len;
        const pseg = pattern[pi..pseg_end];
        const sseg_end = std.mem.indexOfScalarPos(u8, path, si, '/') orelse path.len;
        const sseg = if (si <= path.len) path[si..sseg_end] else "";
        const p_done = pseg_end >= pattern.len;
        const s_done = sseg_end >= path.len;
        if (std.mem.eql(u8, pseg, "*")) {
            if (params.len < 8) {
                params.keys[params.len] = "*";
                params.vals[params.len] = path[si..];
                params.len += 1;
            }
            return params;
        }
        if (pseg.len > 2 and pseg[0] == '{' and pseg[pseg.len - 1] == '}') {
            if (params.len >= 8) return null;
            params.keys[params.len] = pseg[1 .. pseg.len - 1];
            params.vals[params.len] = sseg;
            params.len += 1;
        } else if (!std.mem.eql(u8, pseg, sseg)) return null;
        if (p_done and s_done) return params;
        if (p_done or s_done) return null;
        pi = pseg_end + 1;
        si = sseg_end + 1;
    }
}

/// Join a base path and a sub-path with exactly one separating slash.
pub fn join(base: []const u8, sub: []const u8, buf: []u8) ![]const u8 {
    const b = std.mem.trimEnd(u8, base, "/");
    const s = std.mem.trimStart(u8, sub, "/");
    if (b.len == 0) return bufPrint(buf, "/{s}", .{s});
    if (s.len == 0) return bufPrint(buf, "{s}", .{b});
    return bufPrint(buf, "{s}/{s}", .{ b, s });
}

fn bufPrint(buf: []u8, comptime fmt: []const u8, args: anytype) ![]const u8 {
    return std.fmt.bufPrint(buf, fmt, args) catch error.OutOfMemory;
}
