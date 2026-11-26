//! `zsx doc` — component documentation from the same registry the checker and
//! generator use (master-plan WP 3.1). No hand-maintained table: adding a
//! component to `registry.components` documents it automatically.

const std = @import("std");
const registry = @import("registry.zig");

/// Find a component by exact name (`Button`, `shadcn.Button`) or
/// case-insensitively (`button`). Unknown names return null.
pub fn lookup(name: []const u8) ?registry.Component {
    if (registry.find(name)) |c| return c;
    const base = if (std.mem.lastIndexOfScalar(u8, name, '.')) |dot| name[dot + 1 ..] else name;
    for (registry.components) |c| {
        if (std.ascii.eqlIgnoreCase(base, c.name)) return c;
    }
    return null;
}

/// One-screen overview of every built-in component.
pub fn renderIndex(a: std.mem.Allocator) ![]const u8 {
    var w = std.Io.Writer.Allocating.init(a);
    try w.writer.print("zsx components ({d})\n\n", .{registry.components.len});
    var width: usize = 0;
    for (registry.components) |c| width = @max(width, c.name.len);
    for (registry.components) |c| {
        try w.writer.writeAll("  ");
        try w.writer.writeAll(c.name);
        try w.writer.splatByteAll(' ', width - c.name.len + 2);
        if (c.props.len > 0) {
            for (c.props, 0..) |prop, i| {
                if (i != 0) try w.writer.writeAll(", ");
                try w.writer.writeAll(prop);
            }
        } else {
            try w.writer.writeAll("(no props)");
        }
        try w.writer.writeByte('\n');
    }
    try w.writer.writeAll("\nUse `zsx doc <Component>` for slots, enum values and events.\n");
    return try w.toOwnedSlice();
}

/// Full description of one component: props (with enum values), slots,
/// accepted events and common attributes.
pub fn renderComponent(a: std.mem.Allocator, c: registry.Component) ![]const u8 {
    var w = std.Io.Writer.Allocating.init(a);
    try w.writer.print("{s}\n  component\n\n", .{c.name});
    if (c.props.len == 0) {
        try w.writer.writeAll("props:\n  (none)\n");
    } else {
        try w.writer.writeAll("props:\n");
        for (c.props) |prop| {
            try w.writer.print("  {s}", .{prop});
            if (enumValues(c, prop)) |values| {
                try w.writer.writeAll(" (");
                for (values, 0..) |v, i| {
                    if (i != 0) try w.writer.writeAll(", ");
                    try w.writer.writeAll(v);
                }
                try w.writer.writeByte(')');
            }
            try w.writer.writeByte('\n');
        }
    }
    try w.writer.writeAll("\nslots:\n");
    if (c.slots.len == 0) {
        try w.writer.writeAll("  (none)\n");
    } else {
        for (c.slots) |slot| try w.writer.print("  {s}\n", .{slot});
    }
    try w.writer.writeAll("\nevents:\n  on:click, on:change, on:input, on:submit, on:key, on:focus, on:blur, on:hover, on:drag\n");
    try w.writer.writeAll("\ncommon:\n  ");
    for (registry.common_props, 0..) |prop, i| {
        if (i != 0) try w.writer.writeAll(", ");
        try w.writer.writeAll(prop);
    }
    try w.writer.writeByte('\n');
    return try w.toOwnedSlice();
}

fn enumValues(c: registry.Component, prop: []const u8) ?[]const []const u8 {
    for (c.enums) |e| {
        if (std.mem.eql(u8, e.name, prop)) return e.values;
    }
    return null;
}

test "doc: lookup is namespace- and case-insensitive" {
    try std.testing.expect(lookup("Button") != null);
    try std.testing.expect(lookup("button") != null);
    try std.testing.expect(lookup("shadcn.Button") != null);
    try std.testing.expect(lookup("NotAComponent") == null);
}

test "doc: component page lists enum values, slots and events" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const text = try renderComponent(arena.allocator(), lookup("Button").?);
    try std.testing.expect(std.mem.indexOf(u8, text, "variant (primary, secondary, ghost, danger)") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "events:") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "class, id_extra") != null);
}

test "doc: index includes every registry component" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const text = try renderIndex(arena.allocator());
    for (registry.components) |c| {
        try std.testing.expect(std.mem.indexOf(u8, text, c.name) != null);
    }
}
