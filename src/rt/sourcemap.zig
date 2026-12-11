//! `.zsxmap` manifest (master-plan WP 2.8, first slice).
//!
//! The immediate emitter cannot make every statement line-exact (generated
//! code is flat builder calls), but it can commit to a **block-level** map and
//! a structural manifest. `zsx-gen --map <path>` writes this JSON next to the
//! generated `.zig`; editors and build logs use it to jump from a generated
//! line to the `.zsx` block that produced it and to list the components and
//! event names a view uses.
//!
//! Schema is versioned: bump `schema` on any incompatible change. The document
//! is deterministic (sorted, de-duplicated manifests; fixed key order).
//!
//! Schema 2 adds a standard source-map v3 `sources`/`mappings` pair. The
//! emitter marks each generated statement with its originating source offset;
//! the preprocessor strips the markers and VLQ-encodes one segment per
//! generated line (`genCol=0`, source index 0, source line/col).
//!
//! Schema 3 adds `elements`: document-order element/component instances with
//! their source offset, closed props (name, kind, value, offset) and the slots
//! a component is given. `components`/`events` remain as sorted summary lists.
//!
//! Schema 4 adds capability metadata (M4 WP 4.2): each element records the
//! backend capabilities its tag requires (after `fallback=` override) and the
//! document carries a sorted, de-duplicated `requires_caps` summary.

const std = @import("std");
const ast = @import("ast.zig");
const registry = @import("registry.zig");
const backend = @import("backend.zig");

pub const schema = 4;

pub const BlockMap = struct {
    index: usize,
    /// 1-based inclusive line range in the `.zsx` source.
    source_start: usize,
    source_end: usize,
    /// 1-based inclusive line range in the generated `.zig`.
    generated_start: usize,
    generated_end: usize,
};

/// One generated line mapped back to a source byte offset. `generated_line`
/// is 1-based; `source_line`/`source_col` are 1-based/0-based respectively.
pub const Mapping = struct {
    generated_line: usize,
    block_index: usize,
    source_line: usize,
    source_col: usize,
};

pub const PropKind = enum { boolean, string, expression };

/// One attribute on a recorded element. `value` is empty for booleans; events
/// keep their `on:`/`on_` name and the full expression/string value.
pub const PropMap = struct {
    name: []const u8,
    kind: PropKind,
    value: []const u8,
    source_off: usize,
};

/// One element in document order. `component` mirrors the summary list; slots
/// are explicit `<Slot name="…">` names plus `content` when other children are
/// present. Intrinsics have no slots.
pub const ElementMap = struct {
    tag: []const u8,
    source_off: usize,
    component: bool,
    props: []const PropMap = &.{},
    slots: []const []const u8 = &.{},
    /// Capability names required by this element's tag (after `fallback=`).
    caps: []const []const u8 = &.{},
};

pub const Map = struct {
    source: []const u8,
    generated_lines: usize,
    blocks: []const BlockMap,
    components: []const []const u8 = &.{},
    events: []const []const u8 = &.{},
    requires_caps: []const []const u8 = &.{},
    elements: []const ElementMap = &.{},
    mappings: []const Mapping = &.{},

    pub fn toJson(self: Map, a: std.mem.Allocator) ![]const u8 {
        var out = std.array_list.Managed(u8).init(a);
        try out.print("{{\"schema\":{d},\"source\":", .{schema});
        try appendString(&out, self.source);
        try out.print(",\"generated_lines\":{d},\"blocks\":[", .{self.generated_lines});
        for (self.blocks, 0..) |b, i| {
            if (i != 0) try out.append(',');
            try out.print("{{\"index\":{d},\"source\":[{d},{d}],\"generated\":[{d},{d}]}}", .{ b.index, b.source_start, b.source_end, b.generated_start, b.generated_end });
        }
        try out.appendSlice("],\"components\":[");
        for (self.components, 0..) |c, i| {
            if (i != 0) try out.append(',');
            try appendString(&out, c);
        }
        try out.appendSlice("],\"events\":[");
        for (self.events, 0..) |e, i| {
            if (i != 0) try out.append(',');
            try appendString(&out, e);
        }
        try out.appendSlice("],\"requires_caps\":[");
        for (self.requires_caps, 0..) |cap, i| {
            if (i != 0) try out.append(',');
            try appendString(&out, cap);
        }
        try out.appendSlice("],\"elements\":[");
        for (self.elements, 0..) |el, i| {
            if (i != 0) try out.append(',');
            try out.print("{{\"tag\":", .{});
            try appendString(&out, el.tag);
            try out.print(",\"source\":{d},\"component\":{s},\"props\":[", .{ el.source_off, if (el.component) "true" else "false" });
            for (el.props, 0..) |p, j| {
                if (j != 0) try out.append(',');
                try out.appendSlice("{\"name\":");
                try appendString(&out, p.name);
                try out.print(",\"kind\":\"{s}\",\"value\":", .{@tagName(p.kind)});
                try appendString(&out, p.value);
                try out.print(",\"source\":{d}}}", .{p.source_off});
            }
            try out.appendSlice("],\"slots\":[");
            for (el.slots, 0..) |slot, j| {
                if (j != 0) try out.append(',');
                try appendString(&out, slot);
            }
            try out.appendSlice("],\"caps\":[");
            for (el.caps, 0..) |cap, j| {
                if (j != 0) try out.append(',');
                try appendString(&out, cap);
            }
            try out.appendSlice("]}");
        }
        try out.appendSlice("],\"sources\":[");
        try appendString(&out, self.source);
        try out.appendSlice("],\"mappings\":");
        try appendString(&out, try encodeMappings(a, self.generated_lines, self.mappings));
        try out.appendSlice("}");
        return out.toOwnedSlice();
    }
};

/// One decoded source-map segment. Generated/source lines are 1-based, source
/// column is 0-based (matching the source-map v3 spec).
pub const Point = struct {
    generated_line: usize,
    source_line: usize,
    source_col: usize,
};

/// Decode our own source-map v3 `mappings` string (one segment per generated
/// line, generated/source index 0). Used by `remap` to turn compiler
/// coordinates back into `.zsx` coordinates.
pub fn decodeMappings(a: std.mem.Allocator, vlq: []const u8) ![]Point {
    var out = std.array_list.Managed(Point).init(a);
    var prev_line: i64 = 0;
    var prev_col: i64 = 0;
    var generated_line: usize = 1;
    var rest = vlq;
    while (true) {
        const semi = std.mem.indexOfScalar(u8, rest, ';');
        const segment = if (semi) |i| rest[0..i] else rest;
        if (segment.len != 0) {
            var idx: usize = 0;
            // generated column and source index are always encoded as 0.
            _ = try decodeVlq(segment, &idx);
            _ = try decodeVlq(segment, &idx);
            const sl = try decodeVlq(segment, &idx);
            const sc = try decodeVlq(segment, &idx);
            const line_sum = @addWithOverflow(prev_line, sl);
            if (line_sum[1] != 0) return error.InvalidVlq;
            prev_line = line_sum[0];
            const col_sum = @addWithOverflow(prev_col, sc);
            if (col_sum[1] != 0) return error.InvalidVlq;
            prev_col = col_sum[0];
            if (prev_line >= 0 and prev_col >= 0) {
                try out.append(.{
                    .generated_line = generated_line,
                    .source_line = @intCast(prev_line + 1),
                    .source_col = @intCast(prev_col),
                });
            }
        }
        if (semi == null) break;
        rest = rest[semi.? + 1 ..];
        generated_line += 1;
    }
    return out.toOwnedSlice();
}

fn decodeVlq(s: []const u8, idx: *usize) !i64 {
    // u64 accumulator + usize shift: the previous u6 shift wrapped at 65
    // before its own guard could fire (audit F7).
    var result: u64 = 0;
    var shift: usize = 0;
    while (idx.* < s.len) {
        const c = s[idx.*];
        idx.* += 1;
        const v = vlqValue(c) orelse return error.InvalidVlq;
        if (shift > 60) return error.InvalidVlq;
        result |= @as(u64, v & 31) << @intCast(shift);
        if (v & 32 == 0) {
            const negative = result & 1 != 0;
            result >>= 1;
            const mag: i64 = @intCast(@min(result, @as(u64, @intCast(std.math.maxInt(i64)))));
            return if (negative) -mag else mag;
        }
        shift += 5;
    }
    return error.InvalidVlq;
}

fn vlqValue(c: u8) ?u6 {
    return switch (c) {
        'A'...'Z' => @intCast(c - 'A'),
        'a'...'z' => @intCast(c - 'a' + 26),
        '0'...'9' => @intCast(c - '0' + 52),
        '+' => 62,
        '/' => 63,
        else => null,
    };
}

/// Standard source-map v3 Base64 VLQ, one segment per generated line. We keep
/// source index 0 and generated column 0, so the first two fields are 0.
fn encodeMappings(a: std.mem.Allocator, generated_lines: usize, maps: []const Mapping) ![]const u8 {
    var out = std.array_list.Managed(u8).init(a);
    var cursor: usize = 0;
    var prev_line: i64 = 0;
    var prev_col: i64 = 0;
    var line: usize = 1;
    while (line <= generated_lines) : (line += 1) {
        if (line != 1) try out.append(';');
        if (cursor >= maps.len or maps[cursor].generated_line != line) continue;
        try appendVlq(&out, 0);
        try appendVlq(&out, 0);
        const sl: i64 = @as(i64, @intCast(maps[cursor].source_line)) - 1;
        const sc: i64 = @intCast(maps[cursor].source_col);
        try appendVlq(&out, sl - prev_line);
        try appendVlq(&out, sc - prev_col);
        prev_line = sl;
        prev_col = sc;
        while (cursor < maps.len and maps[cursor].generated_line == line) cursor += 1;
    }
    return out.toOwnedSlice();
}

fn appendVlq(out: *std.array_list.Managed(u8), value: i64) !void {
    const b64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    var v: u64 = if (value < 0)
        (@as(u64, @intCast(-value)) << 1) | 1
    else
        @as(u64, @intCast(value)) << 1;
    while (true) {
        var digit: u8 = @intCast(v & 31);
        v >>= 5;
        if (v != 0) digit |= 32;
        try out.append(b64[digit]);
        if (v == 0) break;
    }
}

/// 1-based line number of `off` (clamped to the source length).
pub fn lineAt(source: []const u8, off: usize) usize {
    var line: usize = 1;
    const end = @min(off, source.len);
    for (source[0..end]) |c| if (c == '\n') {
        line += 1;
    };
    return line;
}

/// 0-based column of `off` within its line (clamped).
pub fn colAt(source: []const u8, off: usize) usize {
    const end = @min(off, source.len);
    var start = end;
    while (start > 0 and source[start - 1] != '\n') start -= 1;
    return end - start;
}

pub fn countLines(bytes: []const u8) usize {
    var n: usize = 0;
    for (bytes) |c| if (c == '\n') {
        n += 1;
    };
    return n;
}

/// Collect component tags and event names from a lowered markup AST. A tag is
/// a component when it is namespaced (`shadcn.Card`) or capitalised and either
/// known to the registry or not an intrinsic. Events are recorded without the
/// `on:`/`on_` prefix. Both lists are sorted and de-duplicated.
pub fn collect(
    a: std.mem.Allocator,
    root: ast.Element,
    components: *std.array_list.Managed([]const u8),
    events: *std.array_list.Managed([]const u8),
    requires_caps: *std.array_list.Managed([]const u8),
    elements: *std.array_list.Managed(ElementMap),
) !void {
    try walk(a, root, components, events, requires_caps, elements);
    finishCollect(components, events, requires_caps);
}

/// Sort + dedupe the collected lists. Split from `collect` so multi-block
/// files can walk every block first and pay the sort once (audit: per-block
/// sort/dedupe made generation O(blocks^2 log)).
pub fn finishCollect(
    components: *std.array_list.Managed([]const u8),
    events: *std.array_list.Managed([]const u8),
    requires_caps: *std.array_list.Managed([]const u8),
) void {
    std.mem.sort([]const u8, components.items, {}, lessThan);
    std.mem.sort([]const u8, events.items, {}, lessThan);
    std.mem.sort([]const u8, requires_caps.items, {}, lessThan);
    dedupe(components);
    dedupe(events);
    dedupe(requires_caps);
}

/// Append-only walk (no sort/dedupe); pair with `finishCollect`.
pub fn collectWalk(
    a: std.mem.Allocator,
    root: ast.Element,
    components: *std.array_list.Managed([]const u8),
    events: *std.array_list.Managed([]const u8),
    requires_caps: *std.array_list.Managed([]const u8),
    elements: *std.array_list.Managed(ElementMap),
) !void {
    try walk(a, root, components, events, requires_caps, elements);
}

fn walk(
    a: std.mem.Allocator,
    el: ast.Element,
    components: *std.array_list.Managed([]const u8),
    events: *std.array_list.Managed([]const u8),
    requires_caps: *std.array_list.Managed([]const u8),
    elements: *std.array_list.Managed(ElementMap),
) !void {
    const has_tag = el.tag.len != 0;
    const component = has_tag and isComponentTag(el.tag);
    if (component) try components.append(try a.dupe(u8, el.tag));

    var props = std.array_list.Managed(PropMap).init(a);
    for (el.attributes) |attr| {
        if (std.mem.startsWith(u8, attr.name, "on:")) {
            try events.append(try a.dupe(u8, attr.name[3..]));
        } else if (std.mem.startsWith(u8, attr.name, "on_")) {
            try events.append(try a.dupe(u8, attr.name[3..]));
        }
        try props.append(.{
            .name = attr.name,
            .kind = switch (attr.value) {
                .boolean => .boolean,
                .string => .string,
                .expression => .expression,
            },
            .value = switch (attr.value) {
                .boolean => "",
                .string => |v| v,
                .expression => |v| v,
            },
            .source_off = attr.span_off,
        });
    }

    var cap_list = std.array_list.Managed([]const u8).init(a);
    if (has_tag and !std.mem.eql(u8, el.tag, "Slot")) {
        if (elementCapability(el)) |cap| {
            const name = @tagName(cap);
            try cap_list.append(@tagName(cap));
            try requires_caps.append(try a.dupe(u8, name));
        }
    }

    if (has_tag and !std.mem.eql(u8, el.tag, "Slot")) {
        var slots = std.array_list.Managed([]const u8).init(a);
        var has_content = false;
        for (el.children) |c| switch (c) {
            .element => |child| {
                if (std.mem.eql(u8, child.tag, "Slot")) {
                    if (slotName(child)) |name| try appendUniqueString(a, &slots, name);
                } else has_content = true;
            },
            .text => |t| if (std.mem.trim(u8, t, " \t\r\n").len != 0) {
                has_content = true;
            },
            .expression => has_content = true,
        };
        if (component and has_content) try appendUniqueString(a, &slots, "content");
        try elements.append(.{
            .tag = el.tag,
            .source_off = el.span_off,
            .component = component,
            .props = try props.toOwnedSlice(),
            .slots = try slots.toOwnedSlice(),
            .caps = try cap_list.toOwnedSlice(),
        });
    }

    for (el.children) |c| switch (c) {
        .element => |child| try walk(a, child, components, events, requires_caps, elements),
        else => {},
    };
}

/// Capability for an element, honouring `fallback="tag"`: a fallback replaces
/// the tag's requirement so a view can opt into a backend-provided substitute.
fn elementCapability(el: ast.Element) ?backend.Capability {
    for (el.attributes) |attr| {
        if (!std.mem.eql(u8, attr.name, "fallback")) continue;
        return switch (attr.value) {
            .string => |v| backend.tagCapability(v),
            else => null,
        };
    }
    return backend.tagCapability(el.tag);
}

/// First element whose required capability is absent from `caps`. Used by
/// `zsx-gen --caps` to fail a build with a `.zsx` span instead of a backend
/// call-site error.
pub const MissingCap = struct {
    cap: []const u8,
    tag: []const u8,
    source_off: usize,
};

pub fn firstMissingCapability(map: Map, caps: backend.Capabilities) ?MissingCap {
    for (map.elements) |el| {
        for (el.caps) |cap| {
            if (!caps.hasName(cap)) return .{ .cap = cap, .tag = el.tag, .source_off = el.source_off };
        }
    }
    return null;
}

fn slotName(el: ast.Element) ?[]const u8 {
    for (el.attributes) |attr| {
        if (!std.mem.eql(u8, attr.name, "name")) continue;
        return switch (attr.value) {
            .string => |v| v,
            else => null,
        };
    }
    return null;
}

fn appendUniqueString(a: std.mem.Allocator, list: *std.array_list.Managed([]const u8), value: []const u8) !void {
    for (list.items) |v| if (std.mem.eql(u8, v, value)) return;
    try list.append(try a.dupe(u8, value));
}

fn isComponentTag(tag: []const u8) bool {
    // `Slot` is markup structure, not a component call.
    if (std.mem.eql(u8, tag, "Slot")) return false;
    if (registry.find(tag) != null) return true;
    if (std.mem.indexOfScalar(u8, tag, '.') != null) return true;
    return std.ascii.isUpper(tag[0]);
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

fn dedupe(list: *std.array_list.Managed([]const u8)) void {
    var w: usize = 0;
    for (list.items, 0..) |item, r| {
        if (w != 0 and std.mem.eql(u8, list.items[w - 1], item)) continue;
        list.items[w] = list.items[r];
        w += 1;
    }
    list.shrinkRetainingCapacity(w);
}

/// JSON string escaping shared by the manifest writer: `"`, `\` and the C0
/// controls; multi-byte UTF-8 passes through.
fn appendString(out: *std.array_list.Managed(u8), s: []const u8) !void {
    try out.append('"');
    for (s) |c| switch (c) {
        '"' => try out.appendSlice("\\\""),
        '\\' => try out.appendSlice("\\\\"),
        '\n' => try out.appendSlice("\\n"),
        '\r' => try out.appendSlice("\\r"),
        '\t' => try out.appendSlice("\\t"),
        else => if (c < 0x20) try out.print("\\u{x:0>4}", .{c}) else try out.append(c),
    };
    try out.append('"');
}

test "sourcemap: lineAt and countLines are 1-based/exact" {
    const src = "a\nb\nc";
    try std.testing.expectEqual(@as(usize, 1), lineAt(src, 0));
    try std.testing.expectEqual(@as(usize, 2), lineAt(src, 2));
    try std.testing.expectEqual(@as(usize, 3), lineAt(src, 4));
    try std.testing.expectEqual(@as(usize, 2), countLines(src));
}

test "sourcemap: toJson is deterministic and escapes strings" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const m = Map{
        .source = "we\"ird.zsx",
        .generated_lines = 7,
        .blocks = &.{.{ .index = 0, .source_start = 1, .source_end = 3, .generated_start = 2, .generated_end = 4 }},
        .components = &.{"Card"},
        .events = &.{"click"},
    };
    try std.testing.expectEqualStrings(
        \\{"schema":4,"source":"we\"ird.zsx","generated_lines":7,"blocks":[{"index":0,"source":[1,3],"generated":[2,4]}],"components":["Card"],"events":["click"],"requires_caps":[],"elements":[],"sources":["we\"ird.zsx"],"mappings":";;;;;;"}
    , try m.toJson(a));
}

test "sourcemap: decodeMappings reverses encodeMappings" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const maps = [_]Mapping{
        .{ .generated_line = 1, .block_index = 0, .source_line = 2, .source_col = 4 },
        .{ .generated_line = 3, .block_index = 0, .source_line = 5, .source_col = 8 },
    };
    const vlq = try encodeMappings(a, 4, &maps);
    const decoded = try decodeMappings(a, vlq);
    try std.testing.expectEqual(@as(usize, 2), decoded.len);
    try std.testing.expectEqual(@as(usize, 1), decoded[0].generated_line);
    try std.testing.expectEqual(@as(usize, 2), decoded[0].source_line);
    try std.testing.expectEqual(@as(usize, 4), decoded[0].source_col);
    try std.testing.expectEqual(@as(usize, 3), decoded[1].generated_line);
    try std.testing.expectEqual(@as(usize, 5), decoded[1].source_line);
    try std.testing.expectEqual(@as(usize, 8), decoded[1].source_col);
}

test "sourcemap VLQ: over-long continuation sequences error instead of wrapping (audit F7)" {
    const a = std.testing.allocator;
    var idx: usize = 0;
    // 20 continuation chars ('g' = 32: continuation bit set, value 0).
    try std.testing.expectError(error.InvalidVlq, decodeVlq("gggggggggggggggggggg", &idx));
    // And decodeMappings over such a segment errors, never panics.
    try std.testing.expectError(error.InvalidVlq, decodeMappings(a, "ggggggggggggg"));
}
