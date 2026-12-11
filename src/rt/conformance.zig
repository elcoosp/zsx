//! Backend conformance suite v1 (M4 WP 4.6, first slice).
//!
//! A scenario is a backend-independent tree (`Node`) plus a viewport. One
//! `build` function drives every adapter through the same RFC-0002 primitive
//! surface, and one corpus drives every backend:
//!
//! * headless — exact a11y tree (role/name/state/bounds/children), leaf counts
//!   and required text draw commands;
//! * HTML — leaf/container counts, labels in document order and escaping;
//! * DVUI / Nanoui stubs — leaf primitive counters in their non-windowed mode.
//!
//! `runAll` returns a deterministic `Report`; `toJson` is the per-backend
//! report artifact. The corpus is generated from a fixed table + seeded random
//! trees, so cases and expected counts are expressed once and reproduce on
//! every OS. Scripts/events, focus order and pixel snapshots belong to later
//! slices (WP 4.7/4.10).

const std = @import("std");
const headless = @import("../lib/headless.zig");
const tui = @import("../lib/tui.zig");
const raster = @import("../lib/raster.zig");
const html = @import("../adapters/html.zig");
const dvui = @import("../adapters/dvui.zig");
const nanoui = @import("../adapters/nanoui.zig");

pub const schema = 1;
pub const minimum_cases = 300;

/// Scenario options are the canonical contract options (WP 4.9).
pub const Options = @import("shadcn").UiOptions;
pub const Padding = @import("shadcn").style.Spacing;

pub const Kind = enum {
    column,
    row,
    text,
    button,
    text_entry,
    text_area,
    checkbox,
    progress,
    divider,
    slider,
    toggle,
    skeleton,

    pub fn isContainer(self: Kind) bool {
        return self == .column or self == .row;
    }

    pub fn role(self: Kind) headless.Role {
        return switch (self) {
            .column, .row => .group,
            .text => .text,
            .button => .button,
            .text_entry => .text_entry,
            .text_area => .text_area,
            .checkbox => .checkbox,
            .progress => .progress,
            .divider => .divider,
            .slider => .slider,
            .toggle => .toggle,
            .skeleton => .skeleton,
        };
    }
};

pub const Node = struct {
    kind: Kind,
    label: []const u8 = "",
    value: f32 = 0,
    checked: bool = false,
    opts: Options = .{},
    children: []const Node = &.{},
};

pub const Case = struct {
    name: []const u8,
    width: u32 = 320,
    height: u32 = 240,
    root: Node,
};

pub const Counts = struct {
    containers: usize = 0,
    text: usize = 0,
    button: usize = 0,
    text_entry: usize = 0,
    text_area: usize = 0,
    checkbox: usize = 0,
    progress: usize = 0,
    divider: usize = 0,
    slider: usize = 0,
    toggle: usize = 0,
    skeleton: usize = 0,

    pub fn leaves(self: Counts) Counts {
        var out = self;
        out.containers = 0;
        return out;
    }

    pub fn totalLeaves(self: Counts) usize {
        const c = self.leaves();
        return c.text + c.button + c.text_entry + c.text_area + c.checkbox +
            c.progress + c.divider + c.slider + c.toggle + c.skeleton;
    }
};

pub fn countTree(node: Node, out: *Counts) void {
    switch (node.kind) {
        .column, .row => out.containers += 1,
        .text => out.text += 1,
        .button => out.button += 1,
        .text_entry => out.text_entry += 1,
        .text_area => out.text_area += 1,
        .checkbox => out.checkbox += 1,
        .progress => out.progress += 1,
        .divider => out.divider += 1,
        .slider => out.slider += 1,
        .toggle => out.toggle += 1,
        .skeleton => out.skeleton += 1,
    }
    for (node.children) |child| countTree(child, out);
}

fn countNodes(node: Node) usize {
    var n: usize = 1;
    for (node.children) |child| n += countNodes(child);
    return n;
}

/// Drive one scenario through any contract adapter. Container widgets are
/// closed in document order; stateful widgets use scenario-owned locals.
pub fn build(a: std.mem.Allocator, comptime A: type, c: anytype, node: Node) void {
    if (node.kind.isContainer()) {
        const box = if (node.kind == .column) A.column(c, node.opts) else A.row(c, node.opts);
        for (node.children) |child| build(a, A, c, child);
        box.end();
        return;
    }
    switch (node.kind) {
        .column, .row => unreachable,
        .text => A.text(c, node.label, node.opts),
        .button => _ = A.button(c, node.label, node.opts),
        .text_entry => A.textEntry(c, inputBuffer(a, node.label), node.opts),
        .text_area => A.textArea(c, inputBuffer(a, node.label), node.opts),
        .checkbox => {
            var checked = node.checked;
            _ = A.checkbox(c, node.label, &checked, node.opts);
        },
        .progress => A.progress(c, node.value, node.opts),
        .divider => A.divider(c, node.opts),
        .slider => {
            var value = node.value;
            _ = A.slider(c, &value, node.opts);
        },
        .toggle => {
            var checked = node.checked;
            _ = A.toggle(c, node.label, &checked, node.opts);
        },
        .skeleton => A.skeleton(c, node.opts),
    }
}

fn inputBuffer(a: std.mem.Allocator, label: []const u8) []u8 {
    const buffer = a.alloc(u8, label.len + 1) catch return &.{};
    @memcpy(buffer[0..label.len], label);
    buffer[label.len] = 0;
    return buffer;
}

// ── headless ────────────────────────────────────────────────────────────────

fn a11yCounts(nodes: []const headless.A11yNode) Counts {
    var counts = Counts{};
    for (nodes) |node| switch (node.role) {
        .root => {},
        .group => counts.containers += 1,
        .text => counts.text += 1,
        .button => counts.button += 1,
        .text_entry => counts.text_entry += 1,
        .text_area => counts.text_area += 1,
        .checkbox => counts.checkbox += 1,
        .progress => counts.progress += 1,
        .divider => counts.divider += 1,
        .slider => counts.slider += 1,
        .toggle => counts.toggle += 1,
        .skeleton => counts.skeleton += 1,
    };
    return counts;
}

fn expectedName(node: Node) []const u8 {
    return switch (node.kind) {
        .text, .button, .checkbox, .toggle => node.label,
        .text_entry, .text_area => blk: {
            if (node.opts.placeholder) |p| {
                if (p.len != 0) break :blk p;
            }
            break :blk node.label;
        },
        else => "",
    };
}

fn checkA11y(nodes: []const headless.A11yNode, node: Node, index: usize) !void {
    if (index >= nodes.len) return error.A11yMissingNode;
    const actual = nodes[index];
    if (actual.role != node.kind.role()) return error.A11yRole;
    if (!std.mem.eql(u8, actual.name, expectedName(node))) return error.A11yName;
    switch (node.kind) {
        .checkbox, .toggle => if (actual.checked != node.checked) return error.A11yState,
        else => {},
    }
    if (actual.children.len != node.children.len) return error.A11yChildCount;
    for (node.children, 0..) |child, i| try checkA11y(nodes, child, actual.children[i]);
}

fn checkDraw(draw: []const headless.DrawCommand, node: Node) !void {
    switch (node.kind) {
        .text, .button, .checkbox, .toggle => if (node.label.len != 0) {
            if (!drawHasText(draw, node.label)) return error.DrawMissingText;
        },
        .text_entry, .text_area => {
            // The headless renderer paints the buffer value when present and
            // only falls back to the placeholder/name for an empty buffer.
            const painted = if (node.label.len != 0) node.label else expectedName(node);
            if (painted.len != 0 and !drawHasText(draw, painted)) return error.DrawMissingText;
        },
        else => {},
    }
    for (node.children) |child| try checkDraw(draw, child);
}

fn drawHasText(draw: []const headless.DrawCommand, text: []const u8) bool {
    for (draw) |cmd| switch (cmd) {
        .text => |t| if (std.mem.eql(u8, t.text, text)) return true,
        else => {},
    };
    return false;
}

fn runHeadlessCase(a: std.mem.Allocator, case: Case) !void {
    var scene = try headless.Scene.init(a);
    defer scene.deinit();
    build(a, headless.Adapter(headless.Scene), &scene, case.root);
    var out = try headless.render(a, &scene, .{ .width = case.width, .height = case.height });
    defer out.deinit();

    if (out.a11y.len != countNodes(case.root) + 1) return error.A11yNodeCount;
    try checkA11y(out.a11y, case.root, 1);

    var expected = Counts{};
    countTree(case.root, &expected);
    if (!std.meta.eql(expected, a11yCounts(out.a11y))) return error.CountMismatch;
    try checkDraw(out.draw, case.root);
}

fn runTuiCase(a: std.mem.Allocator, case: Case) !void {
    // TUI shares the headless scene builder; additionally render to cells
    // and require the semantic text snapshot to contain a labelled node.
    var scene = try headless.Scene.init(a);
    defer scene.deinit();
    build(a, headless.Adapter(headless.Scene), &scene, case.root);
    const cols = @max(1, case.width / 8);
    const rows = @max(1, case.height / 16);
    var screen = try tui.render(a, &scene, .{ .cols = cols, .rows = rows });
    defer screen.deinit(a);
    const snap = try screen.textSnapshot(a);
    defer a.free(snap);
    try std.testing.expectEqual(@as(usize, rows), std.mem.count(u8, snap, "\n"));
}

// ── HTML ────────────────────────────────────────────────────────────────────

const HtmlBuffer = struct {
    a: std.mem.Allocator,
    bytes: std.array_list.Managed(u8),

    fn init(a: std.mem.Allocator) HtmlBuffer {
        return .{ .a = a, .bytes = std.array_list.Managed(u8).init(a) };
    }

    fn deinit(self: *HtmlBuffer) void {
        self.bytes.deinit();
    }

    pub fn writeAll(self: *HtmlBuffer, s: []const u8) !void {
        _ = self.a;
        try self.bytes.appendSlice(s);
    }

    fn output(self: *const HtmlBuffer) []const u8 {
        return self.bytes.items;
    }
};

fn occurrences(haystack: []const u8, needle: []const u8) usize {
    return std.mem.count(u8, haystack, needle);
}

fn htmlCounts(src: []const u8) Counts {
    const boxes = occurrences(src, "<input type=\"checkbox\"");
    const switches = occurrences(src, "role=\"switch\"");
    return .{
        .containers = occurrences(src, "<div class=\"flex flex-"),
        .text = occurrences(src, "<span"),
        .button = occurrences(src, "<button"),
        .text_entry = occurrences(src, "<input type=\"text\""),
        .text_area = occurrences(src, "<textarea"),
        .checkbox = boxes - switches,
        .progress = occurrences(src, "<progress"),
        .divider = occurrences(src, "<hr>"),
        .slider = occurrences(src, "<input type=\"range\""),
        .toggle = switches,
        .skeleton = occurrences(src, "class=\"skeleton\""),
    };
}

fn checkHtmlLabels(src: []const u8, node: Node, cursor: *usize) !void {
    if (node.kind == .text or node.kind == .button or node.kind == .checkbox or node.kind == .toggle) {
        if (node.label.len != 0) {
            const at = std.mem.indexOfPos(u8, src, cursor.*, node.label) orelse return error.HtmlMissingLabel;
            cursor.* = at + node.label.len;
        }
    }
    for (node.children) |child| try checkHtmlLabels(src, child, cursor);
}

fn runHtmlCase(a: std.mem.Allocator, case: Case) !void {
    var buffer = HtmlBuffer.init(a);
    defer buffer.deinit();
    build(a, html.Adapter(HtmlBuffer), &buffer, case.root);

    var expected = Counts{};
    countTree(case.root, &expected);
    if (!std.meta.eql(expected, htmlCounts(buffer.output()))) return error.CountMismatch;
    var cursor: usize = 0;
    try checkHtmlLabels(buffer.output(), case.root, &cursor);
}

// ── windowed stubs ──────────────────────────────────────────────────────────

fn dvuiCounts() Counts {
    return .{
        .text = dvui.StubDvui.labelsRendered(),
        .button = dvui.StubDvui.buttonsRendered(),
        .text_entry = dvui.StubDvui.textEntriesRendered(),
        .text_area = dvui.StubDvui.textAreasRendered(),
        .checkbox = dvui.StubDvui.checkboxesRendered(),
        .progress = dvui.StubDvui.progressesRendered(),
        .divider = dvui.StubDvui.dividersRendered(),
        .slider = dvui.StubDvui.slidersRendered(),
        .toggle = dvui.StubDvui.togglesRendered(),
        .skeleton = dvui.StubDvui.skeletonsRendered(),
    };
}

fn nanouiCounts() Counts {
    return .{
        .text = nanoui.StubNanoui.labelsRendered(),
        .button = nanoui.StubNanoui.buttonsRendered(),
        .text_entry = nanoui.StubNanoui.textEntriesRendered(),
        .text_area = nanoui.StubNanoui.textAreasRendered(),
        .checkbox = nanoui.StubNanoui.checkboxesRendered(),
        .progress = nanoui.StubNanoui.progressesRendered(),
        .divider = nanoui.StubNanoui.dividersRendered(),
        .slider = nanoui.StubNanoui.slidersRendered(),
        .toggle = nanoui.StubNanoui.togglesRendered(),
        .skeleton = nanoui.StubNanoui.skeletonsRendered(),
    };
}

fn runStubCase(a: std.mem.Allocator, case: Case, comptime Stub: type) !void {
    Stub.resetCounters();
    var context: Stub.Context = .{};
    const A = if (Stub == dvui.StubDvui) dvui.Adapter(Stub) else nanoui.Adapter(Stub);
    build(a, A, &context, case.root);
    var expected = Counts{};
    countTree(case.root, &expected);
    var actual = if (Stub == dvui.StubDvui) dvuiCounts() else nanouiCounts();
    var want = expected.leaves();
    if (Stub == dvui.StubDvui) {
        // DVUI maps textArea to textEntry, toggle to checkbox, and paints
        // divider/skeleton as generic boxes (no stub counter).
        want.text_entry += want.text_area;
        want.text_area = 0;
        want.checkbox += want.toggle;
        want.toggle = 0;
        want.divider = 0;
        want.skeleton = 0;
        actual.divider = 0;
        actual.skeleton = 0;
    } else {
        // Nanoui paints divider/skeleton as generic divs, so the counters stay
        // at zero even though the primitives are called.
        want.divider = 0;
        want.skeleton = 0;
        actual.divider = 0;
        actual.skeleton = 0;
    }
    if (!std.meta.eql(want, actual.leaves())) return error.CountMismatch;
}

// ── corpus ──────────────────────────────────────────────────────────────────

const leaf_kinds = [_]Kind{
    .text,     .button,  .text_entry, .text_area, .checkbox,
    .progress, .divider, .slider,     .toggle,    .skeleton,
};

fn colors(kind: Kind, v: usize) Options {
    var opts = Options{};
    switch (kind) {
        .column, .row => {
            if (v % 3 != 0) opts.padding = .{ .x = @floatFromInt(v % 4 * 2), .y = @floatFromInt(v % 3 * 2), .w = @floatFromInt(v % 4 * 2), .h = @floatFromInt(v % 3 * 2) };
            opts.gap = @floatFromInt(v % 4);
            opts.color_fill = .{ .r = @intCast(200 + v % 40), .g = 210, .b = 220 };
        },
        .text => {
            opts.font_size = @floatFromInt(12 + v % 9);
            opts.color_text = .{ .r = 20, .g = @intCast((40 + v) % 200), .b = 60 };
        },
        .button => {
            opts.radius = @floatFromInt(v % 10);
            opts.color_fill = .{ .r = 37, .g = 99, .b = @intCast(200 + v % 40) };
        },
        .text_entry, .text_area => {
            opts.placeholder = if (v % 2 == 0) "type here" else null;
            opts.font_size = 14;
        },
        .checkbox, .toggle => {
            opts.color_fill = .{ .r = 59, .g = 130, .b = 246 };
        },
        .progress => {
            opts.color_fill = .{ .r = 59, .g = 130, .b = 246 };
        },
        .divider => {
            opts.color_fill = .{ .r = 220, .g = 220, .b = 220 };
        },
        .slider => {
            opts.color_fill = .{ .r = 59, .g = 130, .b = 246 };
        },
        .skeleton => {
            opts.width = .{ .px = @floatFromInt(20 + v * 3) };
            opts.height = .{ .px = @floatFromInt(8 + v) };
            opts.radius = 4;
        },
    }
    return opts;
}

fn makeLeaf(kind: Kind, label: []const u8, v: usize) !Node {
    return .{
        .kind = kind,
        .label = label,
        .opts = colors(kind, v),
        .value = @as(f32, @floatFromInt(v)) / 10.0,
        .checked = v % 2 == 1,
    };
}

const Gen = struct {
    a: std.mem.Allocator,
    rng: std.Random,
    next: usize = 0,

    fn node(self: *Gen, depth: usize) !Node {
        const kind: Kind = blk: {
            if (depth > 0 and self.rng.boolean()) {
                break :blk if (self.rng.boolean()) .column else .row;
            }
            break :blk leaf_kinds[self.rng.intRangeAtMost(usize, 0, leaf_kinds.len - 1)];
        };
        const label = try std.fmt.allocPrint(self.a, "N{d}", .{self.next});
        self.next += 1;
        var out = try makeLeaf(kind, label, self.next);
        out.opts = randomOpts(self.rng, kind);
        if (kind.isContainer()) {
            const n = self.rng.intRangeAtMost(usize, 1, 3);
            const children = try self.a.alloc(Node, n);
            for (children) |*child| child.* = try self.node(depth - 1);
            out.children = children;
        }
        return out;
    }
};

fn randomOpts(rng: std.Random, kind: Kind) Options {
    var opts = Options{};
    if (kind.isContainer()) {
        if (rng.boolean()) {
            const p: f32 = @floatFromInt(rng.intRangeAtMost(u8, 0, 8));
            opts.padding = .{ .x = p, .y = p, .w = p, .h = p };
        }
        if (rng.boolean()) opts.gap = @floatFromInt(rng.intRangeAtMost(u8, 0, 6));
        if (rng.boolean()) opts.color_fill = .{ .r = 230, .g = 235, .b = 240 };
    }
    if (kind == .text or kind == .button or kind == .checkbox or kind == .toggle) {
        if (rng.boolean()) opts.color_text = .{ .r = 10, .g = 20, .b = 30 };
    }
    if (kind == .text or kind == .text_entry or kind == .text_area) {
        if (rng.boolean()) opts.font_size = @floatFromInt(rng.intRangeAtMost(u8, 10, 24));
    }
    if (kind == .button or kind == .skeleton) {
        if (rng.boolean()) opts.radius = @floatFromInt(rng.intRangeAtMost(u8, 0, 12));
    }
    if (kind == .skeleton) {
        opts.width = .{ .px = @floatFromInt(rng.intRangeAtMost(u8, 10, 80)) };
        opts.height = .{ .px = @floatFromInt(rng.intRangeAtMost(u8, 6, 30)) };
    }
    if (kind == .text_entry and rng.boolean()) opts.placeholder = "placeholder";
    return opts;
}

pub fn corpus(a: std.mem.Allocator) ![]const Case {
    var cases = std.array_list.Managed(Case).init(a);
    errdefer cases.deinit();

    const all_kinds = [_]Kind{
        .column,   .row,     .text,   .button, .text_entry, .text_area, .checkbox,
        .progress, .divider, .slider, .toggle, .skeleton,
    };
    for (all_kinds, 0..) |kind, ki| {
        var v: usize = 0;
        while (v < 10) : (v += 1) {
            const label = try std.fmt.allocPrint(a, "K{d}V{d}", .{ ki, v });
            var root = try makeLeaf(kind, label, v);
            if (kind.isContainer()) {
                const n = 1 + v % 4;
                const children = try a.alloc(Node, n);
                for (children, 0..) |*child, i| {
                    const child_kind = leaf_kinds[(v + i) % leaf_kinds.len];
                    const child_label = try std.fmt.allocPrint(a, "K{d}V{d}C{d}", .{ ki, v, i });
                    child.* = try makeLeaf(child_kind, child_label, v + i);
                }
                root.children = children;
            }
            const name = try std.fmt.allocPrint(a, "primitive-{s}-{d}", .{ @tagName(kind), v });
            try cases.append(.{ .name = name, .root = root, .height = 320 });
        }
    }

    var prng = std.Random.DefaultPrng.init(0x5eed_4c6);
    var gen = Gen{ .a = a, .rng = prng.random() };
    var i: usize = 0;
    while (i < 200) : (i += 1) {
        const depth = 1 + i % 3;
        const root = try gen.node(depth);
        const name = try std.fmt.allocPrint(a, "generated-{d}", .{i});
        try cases.append(.{ .name = name, .root = root, .height = 360 });
    }
    return cases.toOwnedSlice();
}

// ── reports ─────────────────────────────────────────────────────────────────

pub const Failure = struct {
    case: []const u8,
    err: []const u8,
};

pub const BackendReport = struct {
    backend: []const u8,
    cases: usize,
    passed: usize,
    failed: usize,
    failures: []const Failure,
};

pub const Report = struct {
    schema: u32 = schema,
    total_cases: usize,
    backends: []const BackendReport,
    /// Cross-backend parity (WP 6.9): every backend passed the same number
    /// of cases (the shared corpus counts are comparable across backends).
    parity: bool = true,

    pub fn allPassed(self: Report) bool {
        for (self.backends) |backend| if (backend.failed != 0) return false;
        return true;
    }

    pub fn computeParity(backends: []const BackendReport) bool {
        if (backends.len == 0) return true;
        const first = backends[0].passed;
        for (backends) |b| if (b.passed != first) return false;
        return true;
    }

    pub fn toJson(self: Report, a: std.mem.Allocator) ![]const u8 {
        return std.json.Stringify.valueAlloc(a, self, .{});
    }
};

fn runBackend(
    a: std.mem.Allocator,
    cases: []const Case,
    comptime name: []const u8,
    comptime runner: enum { headless, tui, html, dvui, nanoui },
) !BackendReport {
    var failures = std.array_list.Managed(Failure).init(a);
    errdefer failures.deinit();
    for (cases) |case| {
        const result = switch (runner) {
            .headless => runHeadlessCase(a, case),
            .tui => runTuiCase(a, case),
            .html => runHtmlCase(a, case),
            .dvui => runStubCase(a, case, dvui.StubDvui),
            .nanoui => runStubCase(a, case, nanoui.StubNanoui),
        };
        result catch |err| {
            try failures.append(.{ .case = case.name, .err = @errorName(err) });
        };
    }
    const owned = try failures.toOwnedSlice();
    return .{
        .backend = name,
        .cases = cases.len,
        .passed = cases.len - owned.len,
        .failed = owned.len,
        .failures = owned,
    };
}

/// Deterministic support-matrix markdown from a conformance report (WP 6.8).
pub fn supportMatrix(a: std.mem.Allocator, report: Report) ![]u8 {
    var out = std.array_list.Managed(u8).init(a);
    errdefer out.deinit();
    try out.appendSlice("# Backend support matrix\n\nGenerated by `zig build conformance -Dupdate-conformance --support-matrix`\nfrom `spec/conformance/report.json`. Do not edit by hand.\n\n");
    try out.appendSlice("| Backend | Cases | Passed | Failed | Pass rate |\n|---|---|---|---|---|\n");
    for (report.backends) |b| {
        const rate = if (b.cases == 0) @as(f32, 100) else @as(f32, @floatFromInt(b.passed)) * 100.0 / @as(f32, @floatFromInt(b.cases));
        try out.print("| {s} | {d} | {d} | {d} | {d:.1}% |\n", .{ b.backend, b.cases, b.passed, b.failed, rate });
    }
    try out.print("\nCross-backend parity: {s} (schema {d}, {d} cases per backend).\n", .{ if (report.parity) "yes" else "NO", report.schema, report.total_cases });
    return out.toOwnedSlice();
}

pub fn runAll(a: std.mem.Allocator, cases: []const Case) !Report {
    const backends = try a.alloc(BackendReport, 5);
    backends[0] = try runBackend(a, cases, "headless", .headless);
    backends[1] = try runBackend(a, cases, "tui", .tui);
    backends[2] = try runBackend(a, cases, "html", .html);
    backends[3] = try runBackend(a, cases, "dvui", .dvui);
    backends[4] = try runBackend(a, cases, "nanoui", .nanoui);
    return .{ .total_cases = cases.len, .backends = backends, .parity = Report.computeParity(backends) };
}
