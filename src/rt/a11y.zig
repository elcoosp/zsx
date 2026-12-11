//! A11y tree in the IR + build-time lints (M4 WP 4.8).
//!
//! `build` lowers a HIR view into an accessibility-shaped tree (`Node`):
//! roles, accessible names, states (checked/value), focusability, spans and
//! resolved text/background colors. `lint` walks that tree and emits three
//! warnings through the normal diagnostic list:
//!
//! * `ZSX0025 a11y-missing-name` — button/input without an accessible name;
//! * `ZSX0026 a11y-focus-trap` — focusable nested in focusable, or a positive
//!   static `tabindex`;
//! * `ZSX0027 a11y-low-contrast` — resolvable fg/bg pair below WCAG contrast.
//!
//! False positives are designed out, not tuned away: a name that comes from an
//! expression (`{ctx.title}`, `text={ctx.x}`) is *dynamic* and never flagged,
//! a preceding `<Label>`/text sibling counts as the label for an input, and
//! contrast is only checked when both colors resolve (own class or inherited
//! from an ancestor). `lint` returns `Stats` so callers/tests can track how
//! many candidates were suppressed as dynamic vs emitted — the false-positive
//! rate stays visible instead of anecdotal. Suppress any warning for one
//! block with the usual `// zsx-ignore ZSX0025` directive.

const std = @import("std");
const diag = @import("diag.zig");
const hir = @import("hir.zig");
const style = @import("style.zig");

pub const Role = enum {
    group,
    text,
    button,
    text_entry,
    text_area,
    checkbox,
    switch_,
    slider,
    progressbar,
    separator,
    generic,

    pub fn focusable(self: Role) bool {
        return switch (self) {
            .button, .text_entry, .text_area, .checkbox, .switch_, .slider => true,
            else => false,
        };
    }

    pub fn needsName(self: Role) bool {
        return self.focusable();
    }
};

pub const NameSource = enum { static, dynamic, none };

pub const Checked = union(enum) { known: bool, dynamic };

pub const Node = struct {
    role: Role,
    name: []const u8 = "",
    name_source: NameSource = .none,
    /// True when the name came from a preceding label/text sibling.
    associated: bool = false,
    checked: ?Checked = null,
    value: ?f32 = null,
    value_dynamic: bool = false,
    tabindex: ?i32 = null,
    foreground: ?style.Color = null,
    background: ?style.Color = null,
    /// True when this node's own `class` set the fg/bg (contrast lint only
    /// fires on the owning node, never on inherited-color descendants).
    own_fg: bool = false,
    own_bg: bool = false,
    font_size: ?f32 = null,
    bold: bool = false,
    span_off: usize = 0,
    span_len: usize = 0,
    tag: []const u8 = "",
    children: []const Node = &.{},

    pub fn resolveName(self: *Node, a: std.mem.Allocator, props: []const hir.Prop, hir_children: []const hir.Node, role: Role) !void {
        for ([_][]const u8{ "aria-label", "aria_label", "label", "title", "text" }) |name| {
            if (prop(props, name)) |p| {
                switch (p.value) {
                    .string => |v| {
                        const t = try trimmed(a, v);
                        if (t.len != 0) {
                            self.name = t;
                            self.name_source = .static;
                            return;
                        }
                    },
                    .expression => {
                        self.name_source = .dynamic;
                        return;
                    },
                    .boolean => {},
                }
            }
        }
        if (!role.needsName() and role != .text) return;
        var dynamic = false;
        var parts = std.array_list.Managed([]const u8).init(a);
        try collectText(hir_children, &parts, &dynamic);
        if (dynamic) {
            self.name_source = .dynamic;
            return;
        }
        if (parts.items.len != 0) {
            const joined = try joinTrimmed(a, parts.items);
            if (joined.len != 0) {
                self.name = joined;
                self.name_source = .static;
            }
        }
    }

    /// Name a call node from its already-built a11y children (slot content).
    pub fn nameFromKids(self: *Node, a: std.mem.Allocator) void {
        var dynamic = false;
        var parts = std.array_list.Managed([]const u8).init(a);
        collectA11yText(self.children, &parts, &dynamic) catch {
            self.name_source = .dynamic;
            return;
        };
        if (dynamic) {
            self.name_source = .dynamic;
            return;
        }
        if (parts.items.len != 0) {
            const joined = joinTrimmed(a, parts.items) catch return;
            if (joined.len != 0) {
                self.name = joined;
                self.name_source = .static;
            }
        }
    }

    pub fn dump(self: Node, a: std.mem.Allocator) ![]u8 {
        var out = std.array_list.Managed(u8).init(a);
        errdefer out.deinit();
        try dumpInto(&out, self, 0);
        return out.toOwnedSlice();
    }
};

fn dumpInto(out: *std.array_list.Managed(u8), node: Node, depth: usize) !void {
    for (0..depth) |_| try out.appendSlice("  ");
    const checked = if (node.checked) |c| switch (c) {
        .known => |v| if (v) "true" else "false",
        .dynamic => "dynamic",
    } else "-";
    try out.print("{s} name={s} \"{s}\" checked={s} focusable={s}\n", .{
        @tagName(node.role),
        @tagName(node.name_source),
        node.name,
        checked,
        if (node.role.focusable()) "true" else "false",
    });
    for (node.children) |child| try dumpInto(out, child, depth + 1);
}

const Inherited = struct { background: ?style.Color = null, foreground: ?style.Color = null };

const Builder = struct {
    a: std.mem.Allocator,

    fn list(self: *Builder, nodes: []const hir.Node, inh: Inherited) anyerror![]Node {
        var out = std.array_list.Managed(Node).init(self.a);
        errdefer out.deinit();
        var last_label: ?[]const u8 = null;
        for (nodes) |n| {
            switch (n.kind) {
                .fragment => |f| try out.appendSlice(try self.list(f.children, inh)),
                .if_ => |f| {
                    for (f.branches) |br| try out.appendSlice(try self.list(br.body, inh));
                    try out.appendSlice(try self.list(f.else_body, inh));
                },
                .for_ => |f| {
                    try out.appendSlice(try self.list(f.body, inh));
                    try out.appendSlice(try self.list(f.empty, inh));
                },
                .switch_ => |sw| {
                    for (sw.cases) |c| try out.appendSlice(try self.list(c.body, inh));
                    try out.appendSlice(try self.list(sw.default, inh));
                },
                .text => |t| {
                    const name = try trimmed(self.a, t.value);
                    try out.append(.{
                        .role = .text,
                        .name = name,
                        .name_source = if (name.len == 0) .none else .static,
                        .foreground = inh.foreground,
                        .background = inh.background,
                        .span_off = n.span.off,
                        .span_len = n.span.end - n.span.off,
                    });
                },
                .expr => {
                    try out.append(.{
                        .role = .text,
                        .name_source = .dynamic,
                        .foreground = inh.foreground,
                        .background = inh.background,
                        .span_off = n.span.off,
                        .span_len = n.span.end - n.span.off,
                    });
                },
                .intrinsic => |in| {
                    var node = try self.element(n, in.tag, in.props, in.children, inh, .intrinsic);
                    if (node.name_source == .static and node.name.len != 0 and (eql(stripped(in.tag), "Label") or eql(stripped(in.tag), "label"))) last_label = node.name;
                    if (node.role.needsName() and node.name_source == .none) {
                        if (last_label) |label| {
                            node.name = label;
                            node.name_source = .static;
                            node.associated = true;
                        }
                    }
                    try out.append(node);
                },
                .call => |call| {
                    var node = try self.element(n, call.component, call.props, &.{}, inh, .call);
                    // Slot bodies are the component's rendered children.
                    var kids = std.array_list.Managed(Node).init(self.a);
                    for (call.slots) |slot| try kids.appendSlice(try self.list(slot.body, inh));
                    node.children = try kids.toOwnedSlice();
                    if (node.name_source == .none) node.nameFromKids(self.a);
                    if (node.name_source == .static and node.name.len != 0 and eql(stripped(call.component), "Label")) last_label = node.name;
                    if (node.role.needsName() and node.name_source == .none) {
                        if (last_label) |label| {
                            node.name = label;
                            node.name_source = .static;
                            node.associated = true;
                        }
                    }
                    try out.append(node);
                },
            }
        }
        return out.toOwnedSlice();
    }

    const Form = enum { intrinsic, call };

    fn element(self: *Builder, n: hir.Node, raw_tag: []const u8, props: []const hir.Prop, hir_children: []const hir.Node, inh: Inherited, form: Form) anyerror!Node {
        const tag = stripped(raw_tag);
        const role = roleFor(tag, form);
        const cols = try self.colors(props, inh);
        var node = Node{
            .role = role,
            .tag = raw_tag,
            .foreground = cols.foreground,
            .background = cols.background,
            .own_fg = cols.own_fg,
            .own_bg = cols.own_bg,
            .font_size = cols.font_size,
            .bold = cols.bold,
            .span_off = n.span.off,
            .span_len = 1 + raw_tag.len,
            .tabindex = staticIntProp(props, "tabindex") orelse staticIntProp(props, "tab_index"),
        };
        if (form == .intrinsic) node.children = try self.list(hir_children, .{ .background = cols.background, .foreground = cols.foreground });

        // Checked state (checkbox / switch).
        if (role == .checkbox or role == .switch_) {
            node.checked = checkedProp(props);
        }
        // Numeric state (slider / progress).
        if (role == .slider or role == .progressbar) {
            if (prop(props, "value")) |p| switch (p.value) {
                .string => |v| node.value = std.fmt.parseFloat(f32, std.mem.trim(u8, v, " \t")) catch null,
                .expression => node.value_dynamic = true,
                .boolean => {},
            };
        }
        try node.resolveName(self.a, props, hir_children, role);
        return node;
    }

    const Colors = struct { background: ?style.Color, foreground: ?style.Color, font_size: ?f32, bold: bool, own_bg: bool = false, own_fg: bool = false };

    fn colors(self: *Builder, props: []const hir.Prop, inh: Inherited) !Colors {
        _ = self;
        var bg = inh.background;
        var fg = inh.foreground;
        var font_size: ?f32 = null;
        var bold = false;
        var own_bg = false;
        var own_fg = false;
        if (prop(props, "class")) |p| switch (p.value) {
            .string => |cls| {
                const st = style.parseClasses(cls) catch style.Style{};
                if (st.background) |c| if (c.a != 0) {
                    bg = c;
                    own_bg = true;
                };
                if (st.foreground) |c| {
                    fg = c;
                    own_fg = true;
                }
                font_size = st.font_size;
                if (st.font_weight) |w| bold = w == .bold or w == .semibold;
            },
            else => {},
        };
        if (staticFloatProp(props, "font_size")) |fs| font_size = fs;
        return .{ .background = bg, .foreground = fg, .font_size = font_size, .bold = bold, .own_bg = own_bg, .own_fg = own_fg };
    }
};

/// Lower a HIR view to its a11y tree. The returned root is a synthetic
/// `group` whose children are the view's top-level a11y nodes.
pub fn build(a: std.mem.Allocator, view: hir.View) !Node {
    var b = Builder{ .a = a };
    const kids = try b.list(&.{view.root}, .{});
    return .{ .role = .group, .tag = "root", .children = kids };
}

fn roleFor(tag: []const u8, form: Builder.Form) Role {
    if (form == .call) {
        if (eql(tag, "Button")) return .button;
        if (eql(tag, "Checkbox")) return .checkbox;
        if (eql(tag, "Switch")) return .switch_;
        if (eql(tag, "Input")) return .text_entry;
        if (eql(tag, "Textarea")) return .text_area;
        if (eql(tag, "Slider")) return .slider;
        if (eql(tag, "Progress")) return .progressbar;
        if (eql(tag, "Divider")) return .separator;
        if (eql(tag, "Heading") or eql(tag, "Label") or eql(tag, "Badge") or eql(tag, "Caption") or eql(tag, "Link")) return .text;
        return .generic;
    }
    if (eql(tag, "column") or eql(tag, "row")) return .group;
    if (eql(tag, "label") or eql(tag, "text") or eql(tag, "heading")) return .text;
    if (eql(tag, "button")) return .button;
    if (eql(tag, "textEntry") or eql(tag, "input")) return .text_entry;
    if (eql(tag, "textArea")) return .text_area;
    if (eql(tag, "checkbox")) return .checkbox;
    if (eql(tag, "toggle")) return .switch_;
    if (eql(tag, "slider")) return .slider;
    if (eql(tag, "progress")) return .progressbar;
    if (eql(tag, "divider")) return .separator;
    return .generic;
}

fn collectA11yText(nodes: []const Node, parts: *std.array_list.Managed([]const u8), dynamic: *bool) !void {
    const a = parts.allocator;
    _ = a;
    for (nodes) |n| {
        if (n.role == .text and n.name_source == .dynamic) dynamic.* = true;
        if (n.role == .text and n.name_source == .static and n.name.len != 0) try parts.append(n.name);
        try collectA11yText(n.children, parts, dynamic);
    }
}

fn collectText(nodes: []const hir.Node, parts: *std.array_list.Managed([]const u8), dynamic: *bool) !void {
    for (nodes) |n| switch (n.kind) {
        .text => |t| if (std.mem.trim(u8, t.value, " \t\r\n").len != 0) try parts.append(t.value),
        .expr => dynamic.* = true,
        .fragment => |f| try collectText(f.children, parts, dynamic),
        .intrinsic => |in| try collectText(in.children, parts, dynamic),
        .call => |c| for (c.slots) |s| try collectText(s.body, parts, dynamic),
        .if_ => |f| {
            for (f.branches) |br| try collectText(br.body, parts, dynamic);
            try collectText(f.else_body, parts, dynamic);
        },
        .for_ => |f| {
            dynamic.* = true;
            try collectText(f.body, parts, dynamic);
            try collectText(f.empty, parts, dynamic);
        },
        .switch_ => |sw| {
            for (sw.cases) |c| try collectText(c.body, parts, dynamic);
            try collectText(sw.default, parts, dynamic);
        },
    };
}

fn joinTrimmed(a: std.mem.Allocator, parts: []const []const u8) ![]u8 {
    var out = std.array_list.Managed(u8).init(a);
    errdefer out.deinit();
    for (parts) |p| {
        const t = std.mem.trim(u8, p, " \t\r\n");
        if (t.len == 0) continue;
        if (out.items.len != 0) try out.append(' ');
        try out.appendSlice(t);
    }
    return out.toOwnedSlice();
}

fn trimmed(a: std.mem.Allocator, s: []const u8) ![]u8 {
    const t = std.mem.trim(u8, s, " \t\r\n");
    return a.dupe(u8, t);
}

fn prop(props: []const hir.Prop, name: []const u8) ?hir.Prop {
    for (props) |p| if (std.mem.eql(u8, p.name, name)) return p;
    return null;
}

fn staticIntProp(props: []const hir.Prop, name: []const u8) ?i32 {
    const p = prop(props, name) orelse return null;
    return switch (p.value) {
        .string => |v| std.fmt.parseInt(i32, std.mem.trim(u8, v, " \t"), 10) catch null,
        .boolean => 1,
        .expression => null,
    };
}

fn staticFloatProp(props: []const hir.Prop, name: []const u8) ?f32 {
    const p = prop(props, name) orelse return null;
    return switch (p.value) {
        .string => |v| std.fmt.parseFloat(f32, std.mem.trim(u8, v, " \t")) catch null,
        .boolean => null,
        .expression => null,
    };
}

fn checkedProp(props: []const hir.Prop) Checked {
    const p = prop(props, "checked") orelse prop(props, "value") orelse return .{ .known = false };
    return switch (p.value) {
        .boolean => .{ .known = true },
        .string => |v| .{ .known = eql(v, "true") or eql(v, "1") },
        .expression => |v| blk: {
            const t = std.mem.trim(u8, v, " \t\r\n");
            if (eql(t, "true")) break :blk Checked{ .known = true };
            if (eql(t, "false")) break :blk Checked{ .known = false };
            break :blk Checked.dynamic;
        },
    };
}

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn stripped(tag: []const u8) []const u8 {
    if (std.mem.lastIndexOfScalar(u8, tag, '.')) |dot| return tag[dot + 1 ..];
    return tag;
}

/// WCAG 2.x contrast ratio between two opaque colors (1.0 .. 21.0).
pub fn contrastRatio(fg: style.Color, bg: style.Color) f32 {
    const l1 = luminance(fg);
    const l2 = luminance(bg);
    const hi = @max(l1, l2);
    const lo = @min(l1, l2);
    return (hi + 0.05) / (lo + 0.05);
}

fn luminance(c: style.Color) f32 {
    const lin = struct {
        fn f(v: u8) f32 {
            const s: f32 = @as(f32, @floatFromInt(v)) / 255.0;
            return if (s <= 0.03928) s / 12.92 else std.math.pow(f32, (s + 0.055) / 1.055, 2.4);
        }
    }.f;
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
}

pub const Stats = struct {
    focusable: usize = 0,
    missing_names: usize = 0,
    dynamic_names_suppressed: usize = 0,
    focus_traps: usize = 0,
    low_contrast: usize = 0,
    contrast_checked: usize = 0,
};

/// Lint a HIR view, appending warnings to `list`. `base` is the absolute file
/// offset of the markup the view was built from.
pub fn lint(a: std.mem.Allocator, view: hir.View, base: usize, idx: diag.LineIndex, file: []const u8, list: *diag.List) !Stats {
    const tree = try build(a, view);
    var stats = Stats{};
    try lintNode(tree, base, idx, file, list, &stats, false);
    return stats;
}

fn lintNode(node: Node, base: usize, idx: diag.LineIndex, file: []const u8, list: *diag.List, stats: *Stats, ancestor_focusable: bool) !void {
    const off = base + node.span_off;
    if (node.role.focusable()) {
        stats.focusable += 1;
        if (node.name_source == .dynamic) {
            stats.dynamic_names_suppressed += 1;
        } else if (node.name_source == .none) {
            stats.missing_names += 1;
            try list.warn(idx, file, off, node.span_len, .a11y_missing_name, "<{s}> ({s}) has no accessible name; add text content, `text=`/`label=`, or a preceding <Label>", .{ node.tag, @tagName(node.role) });
        }
        if (ancestor_focusable) {
            stats.focus_traps += 1;
            try list.warn(idx, file, off, node.span_len, .a11y_focus_trap, "focusable <{s}> is nested inside another focusable element (focus trap)", .{node.tag});
        }
    }
    if (node.tabindex) |ti| if (ti > 0) {
        stats.focus_traps += 1;
        try list.warn(idx, file, off, node.span_len, .a11y_focus_trap, "positive tabindex={d} on <{s}> breaks natural focus order; use 0 or DOM order", .{ ti, node.tag });
    };
    if (node.foreground) |fg| if (node.background) |bg| if (node.own_fg or node.own_bg) {
        stats.contrast_checked += 1;
        const ratio = contrastRatio(fg, bg);
        const large = (node.font_size orelse 0) >= 24 or ((node.font_size orelse 0) >= 19 and node.bold);
        // Body text follows WCAG AA 4.5:1; control labels and large text
        // follow the 3:1 large-text/UI threshold (white on blue-500 is a
        // legitimate control pairing at 3.68:1).
        const threshold: f32 = if (large or node.role != .text) 3.0 else 4.5;
        if (ratio < threshold) {
            stats.low_contrast += 1;
            try list.warn(idx, file, off, node.span_len, .a11y_low_contrast, "text/background contrast {d:.2}:1 is below {d:.1}:1 on <{s}>", .{ ratio, threshold, node.tag });
        }
    };
    const child_ancestor = ancestor_focusable or node.role.focusable();
    for (node.children) |child| try lintNode(child, base, idx, file, list, stats, child_ancestor);
}

/// Convenience for the checker: build HIR from one markup fragment and lint
/// it. Malformed markup is ignored here — the structural pass already
/// reported it, and a second parser error would only add noise.
pub fn lintMarkup(a: std.mem.Allocator, markup: []const u8, base: usize, idx: diag.LineIndex, file: []const u8, list: *diag.List) !Stats {
    // Filtered: only depth-cap diagnostics pass through — the structural
    // checker pass already reports other CST errors (no double-reporting).
    var local = diag.List.init(a);
    const view = hir.buildMarkupList(a, markup, file, 0, &local) catch {
        for (local.items.items) |d| {
            if (d.code == .nesting_too_deep) try list.add(d);
        }
        return .{};
    };
    return lint(a, view, base, idx, file, list);
}
