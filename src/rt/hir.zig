//! Typed, scope-aware HIR (master-plan WP 2.1, first slice).
//!
//! Codegen still consumes the flat lowered AST; this module lowers that AST
//! into the structured shape the plan calls for so the compiler has a place to
//! attach stable IDs, static/dynamic classification, coarse `ctx` dependencies
//! and capabilities. HIR dumps are reviewable goldens (`spec/hir/*.txt`).
//!
//! The HIR is deliberately *structural*: control-flow markers become real
//! `if`/`for`/`switch` nodes, slots become `Slot` records, and every node owns
//! its span, stable ID and dependency set. Typed props and capability checking
//! land on top of this shape in later M2/M4 work.

const std = @import("std");
const ast = @import("ast.zig");
const codegen = @import("codegen.zig");

pub const Span = struct { off: usize, end: usize };

pub const PropValue = union(enum) {
    boolean,
    string: []const u8,
    expression: []const u8,
};

pub const Prop = struct {
    name: []const u8,
    value: PropValue,
    /// `on:click` / `on_click`; kept separate so typed event fields can be
    /// introduced without re-parsing attribute names.
    event: bool = false,
};

pub const Branch = struct { cond: []const u8, body: []const Node };
pub const Case = struct { pattern: []const u8, body: []const Node };
pub const Slot = struct { name: []const u8, body: []const Node };

pub const Kind = union(enum) {
    intrinsic: struct { tag: []const u8, props: []Prop, children: []Node },
    call: struct { component: []const u8, path: bool, props: []Prop, slots: []Slot },
    text: struct { value: []const u8 },
    /// Dynamic content expression (`{ctx.title}`) that is not control flow.
    expr: struct { raw: []const u8 },
    fragment: struct { children: []Node },
    if_: struct { branches: []Branch, else_body: []const Node },
    for_: struct {
        iter: []const u8,
        binding: []const u8,
        index: []const u8,
        body: []const Node,
        empty: []const Node,
    },
    switch_: struct { expr: []const u8, cases: []Case, default: []const Node },
};

pub const Node = struct {
    kind: Kind,
    span: Span,
    /// `codegen.stableNodeId(src_key, block, structural_path)`.
    id: u64,
    /// True when no expression, event or control flow participates.
    static: bool,
    /// Sorted, de-duplicated coarse `ctx.a.b` paths referenced by this subtree.
    deps: []const []const u8,
};

pub const View = struct {
    source: []const u8,
    block: usize,
    root: Node,
};

/// Build the HIR for one lowered block. `src` is used to recover spans from
/// expression/text slices (the AST slices point into it).
/// Build a HIR view from raw markup. Convenience for tooling and tests; the
/// compiler pipeline may pass an already-lowered element to `build` instead.
pub fn buildMarkup(a: std.mem.Allocator, markup: []const u8, src_key: []const u8, block_index: usize) !View {
    const diag = @import("diag.zig");
    var list = diag.List.init(a);
    return buildMarkupList(a, markup, src_key, block_index, &list);
}

/// Like `buildMarkup` but CST diagnostics (e.g. nesting-too-deep) are
/// appended to the caller's list instead of being discarded.
pub fn buildMarkupList(a: std.mem.Allocator, markup: []const u8, src_key: []const u8, block_index: usize, list: *@import("diag.zig").List) !View {
    const diag = @import("diag.zig");
    const cst = @import("cst.zig");
    const idx = try diag.LineIndex.build(a, markup);
    const root = try cst.parse(a, markup, 0, src_key, idx, list);
    if (list.hasErrors()) return error.ParseFailed;
    return build(a, try cst.lowerBlock(a, root), src_key, block_index, markup);
}

pub fn build(a: std.mem.Allocator, root: ast.Element, src_key: []const u8, block_index: usize, src: []const u8) !View {
    var b = Builder{ .a = a, .src_key = src_key, .block = block_index, .src = src };
    return .{ .source = src_key, .block = block_index, .root = try b.buildElement(root, 0) };
}

const Builder = struct {
    a: std.mem.Allocator,
    src_key: []const u8,
    block: usize,
    src: []const u8,
    next_id: usize = 0,

    fn takeId(self: *Builder) u64 {
        defer self.next_id += 1;
        return codegen.stableNodeId(self.src_key, self.block, self.next_id);
    }

    fn offOf(self: *const Builder, bytes: []const u8) usize {
        if (bytes.len == 0) return 0;
        const b = @intFromPtr(bytes.ptr);
        const s = @intFromPtr(self.src.ptr);
        if (b >= s and b + bytes.len <= s + self.src.len) return b - s;
        return 0;
    }

    fn buildElement(self: *Builder, el: ast.Element, loop_depth: usize) anyerror!Node {
        const id = self.takeId();
        if (el.tag.len == 0) {
            const children = try self.buildSeq(el.children, loop_depth);
            const n = Node{
                .kind = .{ .fragment = .{ .children = children } },
                .span = .{ .off = el.span_off, .end = el.span_off },
                .id = id,
                .static = allStatic(children),
                .deps = try collectDeps(self.a, children),
            };
            return n;
        }
        if (std.mem.eql(u8, el.tag, "Slot")) return error.UnexpectedSlot;
        if (isCall(el.tag)) return self.buildCall(el, id, loop_depth);
        const props = try self.buildProps(el.attributes);
        const children = try self.buildSeq(el.children, loop_depth);
        const n = Node{
            .kind = .{ .intrinsic = .{ .tag = el.tag, .props = props, .children = children } },
            .span = .{ .off = el.span_off, .end = el.span_off },
            .id = id,
            .static = propsStatic(props) and allStatic(children),
            .deps = try depsWithProps(self.a, children, props),
        };
        return n;
    }

    fn buildCall(self: *Builder, el: ast.Element, id: u64, loop_depth: usize) anyerror!Node {
        const props = try self.buildProps(el.attributes);
        var slots = std.array_list.Managed(Slot).init(self.a);
        var content = std.array_list.Managed(Node).init(self.a);
        for (el.children) |c| switch (c) {
            .element => |child| {
                if (std.mem.eql(u8, child.tag, "Slot")) {
                    const name = slotName(child) orelse return error.SlotWithoutName;
                    try slots.append(.{ .name = name, .body = try self.buildSeq(child.children, loop_depth) });
                } else {
                    try content.append(try self.buildElement(child, loop_depth));
                }
            },
            .text => |t| if (std.mem.trim(u8, t, " \t\r\n").len != 0) {
                try content.append(try self.textNode(t));
            },
            .expression => |raw| try content.append(try self.exprNode(raw)),
        };
        if (content.items.len != 0) {
            try slots.append(.{ .name = "content", .body = try content.toOwnedSlice() });
        }
        var all_children = std.array_list.Managed(Node).init(self.a);
        for (slots.items) |s| try all_children.appendSlice(s.body);
        return .{
            .kind = .{ .call = .{
                .component = el.tag,
                .path = std.mem.indexOfScalar(u8, el.tag, '.') != null,
                .props = props,
                .slots = try slots.toOwnedSlice(),
            } },
            .span = .{ .off = el.span_off, .end = el.span_off },
            .id = id,
            .static = false,
            .deps = try depsWithProps(self.a, all_children.items, props),
        };
    }

    fn textNode(self: *Builder, t: []const u8) !Node {
        const id = self.takeId();
        const off = self.offOf(t);
        return .{
            .kind = .{ .text = .{ .value = t } },
            .span = .{ .off = off, .end = off + t.len },
            .id = id,
            .static = true,
            .deps = &.{},
        };
    }

    fn exprNode(self: *Builder, raw: []const u8) !Node {
        const id = self.takeId();
        const e = std.mem.trim(u8, raw, " \t\r\n");
        const off = self.offOf(raw);
        var list = std.array_list.Managed([]const u8).init(self.a);
        try addDepsFromExpr(self.a, &list, e);
        const deps = try finishDeps(&list);
        return .{
            .kind = .{ .expr = .{ .raw = e } },
            .span = .{ .off = off, .end = off + raw.len },
            .id = id,
            .static = false,
            .deps = deps,
        };
    }

    fn buildProps(self: *Builder, attrs: []ast.Attribute) ![]Prop {
        var props = std.array_list.Managed(Prop).init(self.a);
        for (attrs) |at| {
            try props.append(.{
                .name = at.name,
                .value = switch (at.value) {
                    .boolean => .boolean,
                    .string => |v| .{ .string = v },
                    .expression => |v| .{ .expression = v },
                },
                .event = std.mem.startsWith(u8, at.name, "on:") or std.mem.startsWith(u8, at.name, "on_"),
            });
        }
        return props.toOwnedSlice();
    }

    /// Parse a flat child stream into structured control nodes.
    fn buildSeq(self: *Builder, children: []ast.Child, loop_depth: usize) anyerror![]Node {
        var i: usize = 0;
        return self.parseSeq(children, &i, loop_depth, .top);
    }

    const Stop = enum { top, if_, for_, switch_ };

    fn parseSeq(self: *Builder, children: []ast.Child, i: *usize, loop_depth: usize, stop: Stop) anyerror![]Node {
        var out = std.array_list.Managed(Node).init(self.a);
        while (i.* < children.len) {
            const child = children[i.*];
            switch (child) {
                .element => |el| {
                    try out.append(try self.buildElement(el, loop_depth));
                    i.* += 1;
                },
                .text => |t| {
                    try out.append(try self.textNode(t));
                    i.* += 1;
                },
                .expression => |raw| {
                    const e = std.mem.trim(u8, raw, " \t\r\n");
                    if (isCloser(e)) {
                        if (closerMatches(e, stop)) return out.toOwnedSlice();
                        return error.UnbalancedControl;
                    }
                    if (isBranch(e)) {
                        if (stop == .top) return error.UnbalancedControl;
                        return out.toOwnedSlice();
                    }
                    if (std.mem.startsWith(u8, e, "if ")) {
                        try out.append(try self.parseIf(children, i, loop_depth));
                    } else if (std.mem.startsWith(u8, e, "for ") and std.mem.indexOf(u8, e, " as ") != null) {
                        try out.append(try self.parseFor(children, i, loop_depth));
                    } else if (std.mem.startsWith(u8, e, "switch ")) {
                        try out.append(try self.parseSwitch(children, i, loop_depth));
                    } else {
                        try out.append(try self.exprNode(raw));
                        i.* += 1;
                    }
                },
            }
        }
        if (stop != .top) return error.UnbalancedControl;
        return out.toOwnedSlice();
    }

    fn parseIf(self: *Builder, children: []ast.Child, i: *usize, loop_depth: usize) anyerror!Node {
        const id = self.takeId();
        const raw = exprAt(children, i.*) orelse return error.UnexpectedExpression;
        const cond = std.mem.trim(u8, raw[3..], " \t\r\n");
        i.* += 1;
        var branches = std.array_list.Managed(Branch).init(self.a);
        try branches.append(.{ .cond = cond, .body = try self.parseSeq(children, i, loop_depth, .if_) });
        var else_body: []const Node = &.{};
        while (i.* < children.len) {
            const e = exprAt(children, i.*) orelse break;
            if (std.mem.startsWith(u8, e, ":else if ") or std.mem.startsWith(u8, e, "else if ")) {
                const c = std.mem.trim(u8, if (std.mem.startsWith(u8, e, ":")) e[9..] else e[8..], " \t\r\n");
                i.* += 1;
                try branches.append(.{ .cond = c, .body = try self.parseSeq(children, i, loop_depth, .if_) });
            } else if (std.mem.eql(u8, e, ":else") or std.mem.eql(u8, e, "else")) {
                i.* += 1;
                else_body = try self.parseSeq(children, i, loop_depth, .if_);
                break;
            } else break;
        }
        try expectCloser(children, i, "/if", "endif");
        var all = std.array_list.Managed(Node).init(self.a);
        for (branches.items) |br| try all.appendSlice(br.body);
        try all.appendSlice(else_body);
        return .{
            .kind = .{ .if_ = .{ .branches = try branches.toOwnedSlice(), .else_body = else_body } },
            .span = .{ .off = self.offOf(raw), .end = self.offOf(raw) + raw.len },
            .id = id,
            .static = false,
            .deps = try depsWithExprs(self.a, all.items, &.{cond}),
        };
    }

    fn parseFor(self: *Builder, children: []ast.Child, i: *usize, loop_depth: usize) anyerror!Node {
        const id = self.takeId();
        const raw = exprAt(children, i.*) orelse return error.UnexpectedExpression;
        const body_txt = std.mem.trim(u8, raw[4..], " \t\r\n");
        const as_idx = std.mem.indexOf(u8, body_txt, " as ") orelse return error.BadFor;
        const iter = std.mem.trim(u8, body_txt[0..as_idx], " \t\r\n");
        var binding = std.mem.trim(u8, body_txt[as_idx + 4 ..], " \t\r\n");
        // Optional `key=expr`: not part of the body yet, but parse it so HIR is
        // ready for keyed loops.
        if (std.mem.indexOfScalar(u8, binding, ' ')) |sp| binding = binding[0..sp];
        if (iter.len == 0 or binding.len == 0) return error.BadFor;
        i.* += 1;
        const body = try self.parseSeq(children, i, loop_depth + 1, .for_);
        var empty: []const Node = &.{};
        if (i.* < children.len) {
            const e = exprAt(children, i.*) orelse "";
            if (std.mem.eql(u8, e, ":empty") or std.mem.eql(u8, e, "empty")) {
                i.* += 1;
                empty = try self.parseSeq(children, i, loop_depth + 1, .for_);
            }
        }
        try expectCloser(children, i, "/for", "endfor");
        const idx = try std.fmt.allocPrint(self.a, "idx_{d}", .{loop_depth});
        var all = std.array_list.Managed(Node).init(self.a);
        try all.appendSlice(body);
        try all.appendSlice(empty);
        return .{
            .kind = .{ .for_ = .{
                .iter = iter,
                .binding = binding,
                .index = idx,
                .body = body,
                .empty = empty,
            } },
            .span = .{ .off = self.offOf(raw), .end = self.offOf(raw) + raw.len },
            .id = id,
            .static = false,
            .deps = try depsWithExprs(self.a, all.items, &.{iter}),
        };
    }

    fn parseSwitch(self: *Builder, children: []ast.Child, i: *usize, loop_depth: usize) anyerror!Node {
        const id = self.takeId();
        const raw = exprAt(children, i.*) orelse return error.UnexpectedExpression;
        const expr = std.mem.trim(u8, raw[7..], " \t\r\n");
        i.* += 1;
        var cases = std.array_list.Managed(Case).init(self.a);
        var default: []const Node = &.{};
        while (i.* < children.len) {
            skipWhitespace(children, i);
            const e = exprAt(children, i.*) orelse break;
            if (std.mem.startsWith(u8, e, ":case ") or std.mem.startsWith(u8, e, "case ")) {
                const pat = std.mem.trim(u8, if (std.mem.startsWith(u8, e, ":")) e[6..] else e[5..], " \t\r\n");
                i.* += 1;
                try cases.append(.{ .pattern = pat, .body = try self.parseSeq(children, i, loop_depth, .switch_) });
            } else if (std.mem.eql(u8, e, ":else") or std.mem.eql(u8, e, "else")) {
                i.* += 1;
                default = try self.parseSeq(children, i, loop_depth, .switch_);
                break;
            } else break;
        }
        try expectCloser(children, i, "/switch", "endswitch");
        var all = std.array_list.Managed(Node).init(self.a);
        for (cases.items) |c| try all.appendSlice(c.body);
        try all.appendSlice(default);
        return .{
            .kind = .{ .switch_ = .{ .expr = expr, .cases = try cases.toOwnedSlice(), .default = default } },
            .span = .{ .off = self.offOf(raw), .end = self.offOf(raw) + raw.len },
            .id = id,
            .static = false,
            .deps = try depsWithExprs(self.a, all.items, &.{expr}),
        };
    }
};

fn skipWhitespace(children: []ast.Child, i: *usize) void {
    while (i.* < children.len) {
        switch (children[i.*]) {
            .text => |t| {
                if (std.mem.trim(u8, t, " \t\r\n").len == 0) i.* += 1 else return;
            },
            else => return,
        }
    }
}

fn exprAt(children: []ast.Child, i: usize) ?[]const u8 {
    if (i >= children.len) return null;
    return switch (children[i]) {
        .expression => |raw| std.mem.trim(u8, raw, " \t\r\n"),
        else => null,
    };
}

fn isCloser(e: []const u8) bool {
    return std.mem.startsWith(u8, e, "/if") or std.mem.startsWith(u8, e, "/for") or
        std.mem.startsWith(u8, e, "/switch") or std.mem.eql(u8, e, "endif") or
        std.mem.eql(u8, e, "endfor") or std.mem.eql(u8, e, "endswitch");
}

fn closerMatches(e: []const u8, stop: Builder.Stop) bool {
    return switch (stop) {
        .if_ => std.mem.startsWith(u8, e, "/if") or std.mem.eql(u8, e, "endif"),
        .for_ => std.mem.startsWith(u8, e, "/for") or std.mem.eql(u8, e, "endfor"),
        .switch_ => std.mem.startsWith(u8, e, "/switch") or std.mem.eql(u8, e, "endswitch"),
        .top => false,
    };
}

fn isBranch(e: []const u8) bool {
    return std.mem.startsWith(u8, e, ":case ") or std.mem.startsWith(u8, e, "case ") or
        std.mem.startsWith(u8, e, ":else if ") or std.mem.startsWith(u8, e, "else if ") or
        std.mem.eql(u8, e, ":else") or std.mem.eql(u8, e, "else") or
        std.mem.eql(u8, e, ":empty") or std.mem.eql(u8, e, "empty");
}

fn expectCloser(children: []ast.Child, i: *usize, a: []const u8, b: []const u8) !void {
    const e = exprAt(children, i.*) orelse return error.UnbalancedControl;
    if (!(std.mem.startsWith(u8, e, a) or std.mem.eql(u8, e, b))) return error.UnbalancedControl;
    i.* += 1;
}

fn isCall(tag: []const u8) bool {
    if (std.mem.indexOfScalar(u8, tag, '.') != null) return true;
    return tag.len != 0 and std.ascii.isUpper(tag[0]);
}

fn slotName(el: ast.Element) ?[]const u8 {
    for (el.attributes) |at| {
        if (std.mem.eql(u8, at.name, "name")) return switch (at.value) {
            .string => |v| v,
            else => null,
        };
    }
    return null;
}

fn propsStatic(props: []const Prop) bool {
    for (props) |p| switch (p.value) {
        .expression => return false,
        else => {},
    };
    return true;
}

fn allStatic(nodes: []const Node) bool {
    for (nodes) |n| if (!n.static) return false;
    return true;
}

fn depsWithProps(a: std.mem.Allocator, nodes: []const Node, props: []const Prop) ![]const []const u8 {
    var list = std.array_list.Managed([]const u8).init(a);
    for (nodes) |n| for (n.deps) |d| try addDep(a, &list, d);
    for (props) |p| switch (p.value) {
        .expression => |v| try addDepsFromExpr(a, &list, v),
        else => {},
    };
    return finishDeps(&list);
}

fn depsWithExprs(a: std.mem.Allocator, nodes: []const Node, exprs: []const []const u8) ![]const []const u8 {
    var list = std.array_list.Managed([]const u8).init(a);
    for (nodes) |n| for (n.deps) |d| try addDep(a, &list, d);
    for (exprs) |e| try addDepsFromExpr(a, &list, e);
    return finishDeps(&list);
}

fn finishDeps(list: *std.array_list.Managed([]const u8)) ![]const []const u8 {
    std.mem.sort([]const u8, list.items, {}, lessThan);
    dedupe(list);
    return list.toOwnedSlice();
}

fn collectDeps(a: std.mem.Allocator, nodes: []const Node) ![]const []const u8 {
    var list = std.array_list.Managed([]const u8).init(a);
    for (nodes) |n| {
        for (n.deps) |d| try addDep(a, &list, d);
        switch (n.kind) {
            .intrinsic => |in| for (in.props) |p| switch (p.value) {
                .expression => |v| try addDepsFromExpr(a, &list, v),
                else => {},
            },
            .call => |call| for (call.props) |p| switch (p.value) {
                .expression => |v| try addDepsFromExpr(a, &list, v),
                else => {},
            },
            else => {},
        }
    }
    std.mem.sort([]const u8, list.items, {}, lessThan);
    dedupe(&list);
    return list.toOwnedSlice();
}

fn addDep(a: std.mem.Allocator, list: *std.array_list.Managed([]const u8), dep: []const u8) !void {
    for (list.items) |d| if (std.mem.eql(u8, d, dep)) return;
    try list.append(try a.dupe(u8, dep));
}

fn addDepsFromExpr(a: std.mem.Allocator, list: *std.array_list.Managed([]const u8), expr: []const u8) !void {
    const z = try a.dupeSentinel(u8, expr, 0);
    var tok = std.zig.Tokenizer.init(z);
    var toks = std.array_list.Managed(std.zig.Token).init(a);
    while (true) {
        const t = tok.next();
        if (t.tag == .eof) break;
        try toks.append(t);
    }
    var i: usize = 0;
    while (i < toks.items.len) : (i += 1) {
        const t = toks.items[i];
        if (t.tag != .identifier or !std.mem.eql(u8, z[t.loc.start..t.loc.end], "ctx")) continue;
        var path = std.array_list.Managed(u8).init(a);
        try path.appendSlice("ctx");
        var j = i;
        while (j + 2 < toks.items.len and toks.items[j + 1].tag == .period and toks.items[j + 2].tag == .identifier) {
            try path.append('.');
            const id = toks.items[j + 2];
            try path.appendSlice(z[id.loc.start..id.loc.end]);
            j += 2;
        }
        try addDep(a, list, try path.toOwnedSlice());
        i = j;
    }
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

fn dedupe(list: *std.array_list.Managed([]const u8)) void {
    var w: usize = 0;
    for (list.items, 0..) |_, r| {
        const item = list.items[r];
        if (w != 0 and std.mem.eql(u8, list.items[w - 1], item)) continue;
        list.items[w] = item;
        w += 1;
    }
    list.shrinkRetainingCapacity(w);
}

/// Stable, reviewable dump used by `spec/hir/*.txt` goldens.
pub fn dump(a: std.mem.Allocator, view: View) ![]u8 {
    var out = std.array_list.Managed(u8).init(a);
    try out.appendSlice(try std.fmt.allocPrint(a, "hir v1 {s} block={d}\n", .{ view.source, view.block }));
    try dumpNode(a, &out, view.root, 1);
    return out.toOwnedSlice();
}

fn dumpNode(a: std.mem.Allocator, out: *std.array_list.Managed(u8), n: Node, depth: usize) !void {
    try ind(out, depth);
    try out.appendSlice(try std.fmt.allocPrint(a, "id=0x{x}", .{n.id}));
    try out.appendSlice(try std.fmt.allocPrint(a, " static={s} span={d}..{d} deps=", .{ if (n.static) "true" else "false", n.span.off, n.span.end }));
    try dumpDeps(out, n.deps);
    try out.append('\n');
    switch (n.kind) {
        .intrinsic => |in| {
            try dumpHead(a, out, depth + 1, try std.fmt.allocPrint(a, "intrinsic {s}", .{in.tag}));
            for (in.props) |p| try dumpProp(a, out, p, depth + 2);
            for (in.children) |c| try dumpNode(a, out, c, depth + 2);
        },
        .call => |call| {
            try dumpHead(a, out, depth + 1, try std.fmt.allocPrint(a, "call {s} path={s}", .{ call.component, if (call.path) "true" else "false" }));
            for (call.props) |p| try dumpProp(a, out, p, depth + 2);
            for (call.slots) |slot| {
                try dumpHead(a, out, depth + 2, try std.fmt.allocPrint(a, "slot {s}", .{slot.name}));
                for (slot.body) |c| try dumpNode(a, out, c, depth + 3);
            }
        },
        .text => |t| {
            try ind(out, depth + 1);
            try out.appendSlice("text \"");
            try escape(out, t.value);
            try out.appendSlice("\"\n");
        },
        .expr => |e| {
            try dumpHead(a, out, depth + 1, try std.fmt.allocPrint(a, "expr \"{s}\"", .{e.raw}));
        },
        .fragment => |f| {
            try dumpHead(a, out, depth + 1, "fragment");
            for (f.children) |c| try dumpNode(a, out, c, depth + 2);
        },
        .if_ => |f| {
            for (f.branches, 0..) |br, i| {
                try dumpHead(a, out, depth + 1, if (i == 0)
                    try std.fmt.allocPrint(a, "if cond=\"{s}\"", .{br.cond})
                else
                    try std.fmt.allocPrint(a, "else if cond=\"{s}\"", .{br.cond}));
                for (br.body) |c| try dumpNode(a, out, c, depth + 2);
            }
            if (f.else_body.len != 0) {
                try dumpHead(a, out, depth + 1, "else");
                for (f.else_body) |c| try dumpNode(a, out, c, depth + 2);
            }
        },
        .for_ => |f| {
            try dumpHead(a, out, depth + 1, try std.fmt.allocPrint(a, "for iter=\"{s}\" as {s} idx={s}", .{ f.iter, f.binding, f.index }));
            try dumpHead(a, out, depth + 2, "body");
            for (f.body) |c| try dumpNode(a, out, c, depth + 3);
            if (f.empty.len != 0) {
                try dumpHead(a, out, depth + 2, "empty");
                for (f.empty) |c| try dumpNode(a, out, c, depth + 3);
            }
        },
        .switch_ => |s| {
            try dumpHead(a, out, depth + 1, try std.fmt.allocPrint(a, "switch expr=\"{s}\"", .{s.expr}));
            for (s.cases) |c| {
                try dumpHead(a, out, depth + 2, try std.fmt.allocPrint(a, "case {s}", .{c.pattern}));
                for (c.body) |child| try dumpNode(a, out, child, depth + 3);
            }
            if (s.default.len != 0) {
                try dumpHead(a, out, depth + 2, "default");
                for (s.default) |c| try dumpNode(a, out, c, depth + 3);
            }
        },
    }
}

fn dumpHead(a: std.mem.Allocator, out: *std.array_list.Managed(u8), depth: usize, text: []const u8) !void {
    _ = a;
    try ind(out, depth);
    try out.appendSlice(text);
    try out.append('\n');
}

fn dumpProp(a: std.mem.Allocator, out: *std.array_list.Managed(u8), p: Prop, depth: usize) !void {
    try ind(out, depth);
    const kind = if (p.event) "event" else switch (p.value) {
        .boolean => "boolean",
        .string => "string",
        .expression => "expr",
    };
    try out.appendSlice(try std.fmt.allocPrint(a, "prop {s} {s}", .{ p.name, kind }));
    switch (p.value) {
        .boolean => {},
        .string => |v| {
            try out.appendSlice(" \"");
            try escape(out, v);
            try out.append('"');
        },
        .expression => |v| try out.appendSlice(try std.fmt.allocPrint(a, " {s}", .{v})),
    }
    try out.append('\n');
}

fn dumpDeps(out: *std.array_list.Managed(u8), deps: []const []const u8) !void {
    if (deps.len == 0) {
        try out.append('-');
        return;
    }
    for (deps, 0..) |d, i| {
        if (i != 0) try out.append(',');
        try out.appendSlice(d);
    }
}

fn ind(out: *std.array_list.Managed(u8), depth: usize) !void {
    for (0..depth) |_| try out.appendSlice("  ");
}

fn escape(out: *std.array_list.Managed(u8), s: []const u8) !void {
    for (s) |c| switch (c) {
        '\n' => try out.appendSlice("\\n"),
        '\r' => try out.appendSlice("\\r"),
        '\t' => try out.appendSlice("\\t"),
        '"' => try out.appendSlice("\\\""),
        '\\' => try out.appendSlice("\\\\"),
        else => try out.append(c),
    };
}

/// Invariants used by tests and (later) CI: unique IDs, ordered deps.
pub fn checkInvariants(a: std.mem.Allocator, view: View) !void {
    var ids = std.AutoHashMap(u64, void).init(a);
    defer ids.deinit();
    try walkCheck(&ids, view.root);
}

fn walkCheck(ids: *std.AutoHashMap(u64, void), n: Node) !void {
    if (ids.contains(n.id)) return error.DuplicateId;
    try ids.put(n.id, {});
    for (n.deps, 0..) |d, idx| {
        if (idx == 0) continue;
        if (std.mem.lessThan(u8, d, n.deps[idx - 1])) return error.UnsortedDeps;
        if (std.mem.eql(u8, d, n.deps[idx - 1])) return error.DuplicateDep;
    }
    switch (n.kind) {
        .intrinsic => |in| for (in.children) |c| try walkCheck(ids, c),
        .call => |call| for (call.slots) |s| for (s.body) |c| try walkCheck(ids, c),
        .fragment => |f| for (f.children) |c| try walkCheck(ids, c),
        .if_ => |f| {
            for (f.branches) |br| for (br.body) |c| try walkCheck(ids, c);
            for (f.else_body) |c| try walkCheck(ids, c);
        },
        .for_ => |f| {
            for (f.body) |c| try walkCheck(ids, c);
            for (f.empty) |c| try walkCheck(ids, c);
        },
        .switch_ => |s| {
            for (s.cases) |c| for (c.body) |child| try walkCheck(ids, child);
            for (s.default) |c| try walkCheck(ids, c);
        },
        .text, .expr => {},
    }
}
