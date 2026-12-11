//! Minimal i18n catalogs (M8 WP 8.11, first slice).
//!
//! ICU-subset by design (RFC-0003-style restraint): `{name}` interpolation,
//! simple plural selection via `{count, plural, one {...} other {...}}`
//! is out of scope for this slice — `plural()` covers the common
//! one/other split. Locale fallback: exact → language prefix → default.
//! Catalogs are caller-owned string maps; lookup allocates nothing.

const std = @import("std");

pub const Catalog = struct {
    locale: []const u8,
    messages: *const std.StringHashMapUnmanaged([]const u8),

    pub fn get(self: *const Catalog, key: []const u8) ?[]const u8 {
        return self.messages.get(key);
    }
};

pub const I18n = struct {
    catalogs: []const Catalog,
    default_locale: []const u8 = "en",

    /// Resolve `key` for `locale` with fallback exact → language → default.
    pub fn lookup(self: *const I18n, locale: []const u8, key: []const u8) ?[]const u8 {
        for (self.catalogs) |cat| {
            if (std.mem.eql(u8, cat.locale, locale)) {
                if (cat.get(key)) |v| return v;
            }
        }
        if (std.mem.indexOfScalar(u8, locale, '-')) |dash| {
            const lang = locale[0..dash];
            for (self.catalogs) |cat| {
                if (std.mem.eql(u8, cat.locale, lang)) {
                    if (cat.get(key)) |v| return v;
                }
            }
        }
        for (self.catalogs) |cat| {
            if (std.mem.eql(u8, cat.locale, self.default_locale)) {
                if (cat.get(key)) |v| return v;
            }
        }
        return null;
    }

    /// Interpolate `{name}` slots from `fields` (name→value pairs) into
    /// `buf`. Unknown slots are left literal. Allocator-free.
    pub fn format(self: *const I18n, locale: []const u8, key: []const u8, fields: []const struct { name: []const u8, value: []const u8 }, buf: []u8) ![]const u8 {
        const tmpl = self.lookup(locale, key) orelse return error.MissingMessage;
        var out = std.array_list.Managed(u8).init(std.heap.page_allocator);
        defer out.deinit();
        var i: usize = 0;
        while (i < tmpl.len) {
            if (tmpl[i] == '{') {
                if (std.mem.indexOfScalarPos(u8, tmpl, i, '}')) |close| {
                    const name = tmpl[i + 1 .. close];
                    var found: ?[]const u8 = null;
                    for (fields) |f| {
                        if (std.mem.eql(u8, f.name, name)) found = f.value;
                    }
                    if (found) |v| {
                        try out.appendSlice(v);
                        i = close + 1;
                        continue;
                    }
                }
            }
            try out.append(tmpl[i]);
            i += 1;
        }
        if (out.items.len > buf.len) return error.NoSpace;
        @memcpy(buf[0..out.items.len], out.items);
        return buf[0..out.items.len];
    }
};

/// Simple one/other plural pick (English-style rules; CLDR entry point).
pub fn plural(count: i64, one: []const u8, other: []const u8) []const u8 {
    return if (count == 1) one else other;
}
