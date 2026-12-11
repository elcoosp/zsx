//! Structured diagnostics shared by ZSX tooling.
//!
//! Tooling used to print ad hoc `std.debug.print` lines and return a bare
//! `error.ZsxParseError`, so callers could not inspect file/line/col
//! programmatically. Every check now produces `Diagnostic` values with
//! a stable code, severity, source span and help text; the caller decides how
//! to render them (CLI stderr, JSON, future LSP).
//!
//! Codes follow the `ZSX0xxx` numbering reserved by `docs/ZSX_MASTER_PLAN.md`
//! (WP 1.3: "each error has code `ZSX0xxx`, span, help text"). Rendering keeps
//! the repo's existing `path:line:col` convention, e.g.
//!
//!     src/views/dashboard.zsx:14:8: error[ZSX0003]: <row> never closed
//!       help: add `</row>` or make the element self-closing
//!
//! Diagnostics must not abort a check: tooling collects as many as possible
//! per file (error recovery), then reports. Warnings never change the exit
//! code — only `severity == .err` does.

const std = @import("std");

/// Stable diagnostic identifiers. Numbers are part of the public contract:
/// never renumber a code, only add new ones at the end.
pub const Code = enum(u16) {
    /// `</tag>` appeared with no matching open tag on the stack.
    stray_close_tag = 1,
    /// `</tag>` closed a different element than the one opened.
    tag_mismatch = 2,
    /// An open tag was never closed before end of block.
    unclosed_tag = 3,
    /// `{/if}`-style closer with no matching control-flow opener.
    stray_ctrl_close = 4,
    /// `{/for}`-style closer whose kind does not match the opener.
    ctrl_mismatch = 5,
    /// `{if}`/`{for}`/`{switch}` was never closed before end of block.
    unclosed_ctrl = 6,
    /// `{:else}` outside an `{if}` or `{switch}` body.
    misplaced_else = 7,
    /// `{:case}` outside a `{switch}` body.
    misplaced_case = 8,
    /// Class token that does not resolve in the built-in table
    /// (`src/rt/style.zig`). Warning: codegen turns it into
    /// `error.ZsxUnknownClass` at build time.
    unknown_class = 9,
    /// Legacy `{endif}`/`{endfor}`/`{endswitch}` alias. Warning: still
    /// supported, slated for removal per RFC-0001.
    legacy_alias = 10,
    /// `zsx!{` block whose matching `}` was never found.
    unterminated_block = 11,
    /// Markup the tolerant scanner could not make sense of (stray `<`,
    /// unterminated tag or attribute). Errors, not warnings: AGENTS.md
    /// forbids silently ignoring malformed input.
    junk_syntax = 12,
    /// Attribute that the built-in component does not accept (F7). Error:
    /// AGENTS.md forbids unknown props being silent no-ops.
    unknown_prop = 13,
    /// A `zsx!{…}` block with more than one root element (RFC-0001 S1).
    multiple_roots = 14,
    /// Text, an expression or control flow at block top level, outside the
    /// single root element (RFC-0001 S1).
    stray_top_level = 15,
    /// A `zsx!{…}` block with no root element at all (RFC-0001 S1).
    missing_root = 16,
    /// `{for … as name}` binding never referenced in the loop body. Warning.
    unused_binding = 20,
    /// `{for …}` with no content in its body. Warning.
    empty_for_body = 21,
    /// Raw text directly inside a layout container such as `<column>`.
    /// Warning: layout containers do not render text; wrap it in `<label>`.
    text_in_layout_container = 22,
    /// Syntax error in the *Zig* part of a `.zsx` file, found by parsing the
    /// source with every `zsx!{…}` block replaced by a balanced `{}` (WP 1.4).
    zig_syntax = 23,
    /// A closed enum-style prop (`variant`, `color`) has a value outside its
    /// allowed set (WP 2.5).
    invalid_prop_value = 24,
    /// A focusable button/input has no statically resolvable accessible name
    /// (WP 4.8). Warning: dynamic names are not flagged.
    a11y_missing_name = 25,
    /// A focusable element nested inside another focusable element, or with
    /// a positive `tabindex` (WP 4.8). Warning.
    a11y_focus_trap = 26,
    /// Statically resolvable text/background color pair below the WCAG
    /// contrast threshold (WP 4.8). Warning.
    a11y_low_contrast = 27,
    /// Markup nested deeper than the front-end depth cap (512). Error:
    /// every downstream consumer recurses on tree depth, so unbounded
    /// nesting is a stack-exhaustion denial of service on untrusted
    /// `.zsx` input (security audit F1).
    nesting_too_deep = 28,

    /// `ZSX0xxx` string form, zero-padded to four digits.
    pub fn number(self: Code) u16 {
        return @backingInt(self);
    }

    /// Short machine-readable name (used by tests and future JSON output).
    pub fn name(self: Code) []const u8 {
        return switch (self) {
            .stray_close_tag => "stray-close-tag",
            .tag_mismatch => "tag-mismatch",
            .unclosed_tag => "unclosed-tag",
            .stray_ctrl_close => "stray-ctrl-close",
            .ctrl_mismatch => "ctrl-mismatch",
            .unclosed_ctrl => "unclosed-ctrl",
            .misplaced_else => "misplaced-else",
            .misplaced_case => "misplaced-case",
            .unknown_class => "unknown-class",
            .legacy_alias => "legacy-alias",
            .unterminated_block => "unterminated-block",
            .junk_syntax => "junk-syntax",
            .unknown_prop => "unknown-prop",
            .multiple_roots => "multiple-roots",
            .stray_top_level => "stray-top-level",
            .missing_root => "missing-root",
            .unused_binding => "unused-binding",
            .empty_for_body => "empty-for-body",
            .text_in_layout_container => "text-in-layout-container",
            .zig_syntax => "zig-syntax",
            .invalid_prop_value => "invalid-prop-value",
            .nesting_too_deep => "nesting-too-deep",
            .a11y_missing_name => "a11y-missing-name",
            .a11y_focus_trap => "a11y-focus-trap",
            .a11y_low_contrast => "a11y-low-contrast",
        };
    }
};

pub const Severity = enum { err, warning };

/// One reported issue. `line`/`col` are 1-based; `offset`/`len` are byte
/// spans into the checked source (len 0 = point). All slices are allocated
/// in the caller-provided arena and share its lifetime.
pub const Diagnostic = struct {
    code: Code,
    severity: Severity,
    message: []const u8,
    help: ?[]const u8 = null,
    file: []const u8,
    line: usize,
    col: usize,
    offset: usize,
    len: usize = 0,

    /// Render one line of `path:line:col: severity[code]: message` text,
    /// matching the repo's existing source-span convention.
    pub fn renderHeader(self: Diagnostic, a: std.mem.Allocator) ![]const u8 {
        return std.fmt.allocPrint(a, "{s}:{d}:{d}: {s}[ZSX{d:0>4}]: {s}", .{
            self.file,
            self.line,
            self.col,
            switch (self.severity) {
                .err => "error",
                .warning => "warning",
            },
            self.code.number(),
            self.message,
        });
    }
};

/// Byte-offset → (line, column) index. Built once per file with a O(n) scan,
/// then queried in O(log n), replacing the old O(offset) rescans.
pub const LineIndex = struct {
    /// Byte offset of the first byte of each line; starts[0] == 0.
    starts: []const usize,

    pub fn build(a: std.mem.Allocator, src: []const u8) !LineIndex {
        var starts = std.array_list.Managed(usize).init(a);
        try starts.append(0);
        for (src, 0..) |c, i| {
            if (c == '\n') try starts.append(i + 1);
        }
        return .{ .starts = try starts.toOwnedSlice() };
    }

    /// 1-based line and column for a byte offset (clamped to the source end).
    pub fn lineCol(self: LineIndex, offset: usize) struct { line: usize, col: usize } {
        const off = @min(offset, if (self.starts.len == 0) 0 else self.starts[self.starts.len - 1]);
        var lo: usize = 0;
        var hi: usize = self.starts.len;
        while (lo + 1 < hi) {
            const mid = lo + (hi - lo) / 2;
            if (self.starts[mid] <= off) lo = mid else hi = mid;
        }
        return .{ .line = lo + 1, .col = off - self.starts[lo] + 1 };
    }
};

/// Accumulates diagnostics for one or more files. Allocator is expected to be
/// an arena owned by the caller; `deinit` only frees the list bookkeeping.
pub const List = struct {
    items: std.array_list.Managed(Diagnostic),
    a: std.mem.Allocator,

    pub fn init(a: std.mem.Allocator) List {
        return .{ .items = std.array_list.Managed(Diagnostic).init(a), .a = a };
    }

    pub fn deinit(self: *List) void {
        self.items.deinit();
    }

    /// Append a pre-built diagnostic.
    pub fn add(self: *List, d: Diagnostic) !void {
        try self.items.append(d);
    }

    /// Append an error at a source position.
    pub fn err(self: *List, idx: LineIndex, file: []const u8, offset: usize, len: usize, code: Code, comptime fmt: []const u8, args: anytype) !void {
        try self.appendAt(.err, idx, file, offset, len, code, fmt, args, null);
    }

    /// Append a warning at a source position.
    pub fn warn(self: *List, idx: LineIndex, file: []const u8, offset: usize, len: usize, code: Code, comptime fmt: []const u8, args: anytype) !void {
        try self.appendAt(.warning, idx, file, offset, len, code, fmt, args, null);
    }

    /// Append an error with a `help:` line (e.g. did-you-mean suggestions).
    pub fn errHelp(self: *List, idx: LineIndex, file: []const u8, offset: usize, len: usize, code: Code, comptime fmt: []const u8, args: anytype, help: []const u8) !void {
        try self.appendAt(.err, idx, file, offset, len, code, fmt, args, help);
    }

    /// Append a warning at a source position, with a `help:` line.
    pub fn warnHelp(self: *List, idx: LineIndex, file: []const u8, offset: usize, len: usize, code: Code, comptime fmt: []const u8, args: anytype, help: []const u8) !void {
        try self.appendAt(.warning, idx, file, offset, len, code, fmt, args, help);
    }

    fn appendAt(self: *List, severity: Severity, idx: LineIndex, file: []const u8, offset: usize, len: usize, code: Code, comptime fmt: []const u8, args: anytype, help: ?[]const u8) !void {
        const pos = idx.lineCol(offset);
        const lc = pos.line;
        const cc = pos.col;
        try self.items.append(.{
            .code = code,
            .severity = severity,
            .message = try std.fmt.allocPrint(self.a, fmt, args),
            .help = help,
            .file = file,
            .line = lc,
            .col = cc,
            .offset = offset,
            .len = len,
        });
    }

    pub fn count(self: *const List) usize {
        return self.items.items.len;
    }

    pub fn errorCount(self: *const List) usize {
        var n: usize = 0;
        for (self.items.items) |d| {
            if (d.severity == .err) n += 1;
        }
        return n;
    }

    pub fn warningCount(self: *const List) usize {
        return self.count() - self.errorCount();
    }

    pub fn hasErrors(self: *const List) bool {
        return self.errorCount() != 0;
    }

    /// Machine-readable presentation (`zsx check --format json`): the whole
    /// list as one compact JSON document. Every diagnostic becomes an object
    /// with the stable identity tooling needs — the `ZSX0xxx` code, the
    /// snake-case name (`Code.name`), the severity, the file plus its 1-based
    /// line/col and byte span, the message and the optional help text. Field
    /// order is fixed and the output is single-line, so consumers can pin it
    /// in golden tests; `schema` bumps on any incompatible shape change.
    ///
    /// Strings are JSON-escaped (`"`, `\` and the C0 controls; UTF-8 passes
    /// through verbatim). The document is returned as freshly allocated
    /// bytes; diagnostics themselves are never mutated.
    ///
    ///     var list = zsx.diag.List.init(arena);
    ///     try zsx.checker.checkSource(arena, src, name, .{}, &list);
    ///     try stdout.writeAll(try list.toJson(arena));
    pub fn toJson(self: *const List, a: std.mem.Allocator) ![]const u8 {
        var out = std.array_list.Managed(u8).init(a);
        try out.appendSlice("{\"schema\":1,\"diagnostics\":[");
        for (self.items.items, 0..) |d, i| {
            if (i != 0) try out.append(',');
            try out.appendSlice("{\"code\":\"ZSX");
            try out.print("{d:0>4}", .{d.code.number()});
            try out.appendSlice("\",\"name\":");
            try appendJsonString(&out, d.code.name());
            try out.appendSlice(",\"severity\":");
            try appendJsonString(&out, switch (d.severity) {
                .err => "error",
                .warning => "warning",
            });
            try out.appendSlice(",\"file\":");
            try appendJsonString(&out, d.file);
            try out.print(",\"line\":{d},\"col\":{d},\"offset\":{d},\"len\":{d},\"message\":", .{ d.line, d.col, d.offset, d.len });
            try appendJsonString(&out, d.message);
            try out.appendSlice(",\"help\":");
            if (d.help) |h| try appendJsonString(&out, h) else try out.appendSlice("null");
            try out.append('}');
        }
        try out.appendSlice("]}");
        return try out.toOwnedSlice();
    }
};

/// Append `s` as a JSON string literal (with the surrounding quotes). Escapes
/// `"` and `\` plus the C0 control bytes as `\n`, `\r`, `\t` or `\u00xx`;
/// multi-byte UTF-8 passes through unescaped.
fn appendJsonString(out: *std.array_list.Managed(u8), s: []const u8) !void {
    try out.append('"');
    for (s) |c| {
        switch (c) {
            '"' => try out.appendSlice("\\\""),
            '\\' => try out.appendSlice("\\\\"),
            '\n' => try out.appendSlice("\\n"),
            '\r' => try out.appendSlice("\\r"),
            '\t' => try out.appendSlice("\\t"),
            else => if (c < 0x20) {
                try out.print("\\u{x:0>4}", .{c});
            } else {
                try out.append(c);
            },
        }
    }
    try out.append('"');
}

// -- tests ---------------------------------------------------------------

const ArenaAllocator = std.heap.ArenaAllocator;

test "diag: line index maps offsets to 1-based line/col" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const idx = try LineIndex.build(a, "abc\ndef\n");
    try std.testing.expectEqual(@as(usize, 1), idx.lineCol(0).line);
    try std.testing.expectEqual(@as(usize, 1), idx.lineCol(0).col);
    try std.testing.expectEqual(@as(usize, 1), idx.lineCol(3).line);
    try std.testing.expectEqual(@as(usize, 4), idx.lineCol(3).col);
    try std.testing.expectEqual(@as(usize, 2), idx.lineCol(4).line);
    try std.testing.expectEqual(@as(usize, 1), idx.lineCol(4).col);
    try std.testing.expectEqual(@as(usize, 2), idx.lineCol(6).line);
    try std.testing.expectEqual(@as(usize, 3), idx.lineCol(6).col);
}

test "diag: render header uses path:line:col and code" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const d = Diagnostic{
        .code = .unclosed_tag,
        .severity = .err,
        .message = "<row> never closed",
        .file = "src/views/demo.zsx",
        .line = 14,
        .col = 8,
        .offset = 100,
    };
    const s = try d.renderHeader(a);
    try std.testing.expectEqualStrings(
        "src/views/demo.zsx:14:8: error[ZSX0003]: <row> never closed",
        s,
    );
}

test "diag: list counts errors and warnings separately" {
    var arena = ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const idx = try LineIndex.build(a, "x\ny\n");
    var list = List.init(a);
    defer list.deinit();
    try list.err(idx, "f.zsx", 0, 1, .stray_close_tag, "boom", .{});
    try list.warn(idx, "f.zsx", 2, 1, .unknown_class, "meh", .{});
    try std.testing.expectEqual(@as(usize, 2), list.count());
    try std.testing.expectEqual(@as(usize, 1), list.errorCount());
    try std.testing.expectEqual(@as(usize, 1), list.warningCount());
    try std.testing.expect(list.hasErrors());
}

test "diag: toJson on an empty list emits an empty diagnostics array" {
    var arena = ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    var list = List.init(arena.allocator());
    const json = try list.toJson(arena.allocator());
    try std.testing.expectEqualStrings(
        \\{"schema":1,"diagnostics":[]}
    , json);
}

test "diag: toJson emits code, name, severity, span and message" {
    var arena = ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const idx = try LineIndex.build(a, "x\ny\n");
    var list = List.init(a);
    try list.err(idx, "src/views/demo.zsx", 0, 5, .stray_close_tag, "</row> with no open tag", .{});
    const json = try list.toJson(a);
    try std.testing.expectEqualStrings(
        \\{"schema":1,"diagnostics":[{"code":"ZSX0001","name":"stray-close-tag","severity":"error","file":"src/views/demo.zsx","line":1,"col":1,"offset":0,"len":5,"message":"</row> with no open tag","help":null}]}
    , json);
}

test "diag: toJson escapes JSON specials in message, help and file" {
    var arena = ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const idx = try LineIndex.build(a, "x\n");
    var list = List.init(a);
    try list.err(idx, "we\"ird\\file.zsx", 0, 1, .junk_syntax, "bad \"token\"\nnewline\ttab", .{});
    const json = try list.toJson(a);
    try std.testing.expectEqualStrings(
        \\{"schema":1,"diagnostics":[{"code":"ZSX0012","name":"junk-syntax","severity":"error","file":"we\"ird\\file.zsx","line":1,"col":1,"offset":0,"len":1,"message":"bad \"token\"\nnewline\ttab","help":null}]}
    , json);
}

test "diag: toJson renders warnings and help text" {
    var arena = ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const idx = try LineIndex.build(a, "x\n");
    var list = List.init(a);
    try list.warn(idx, "w.zsx", 0, 4, .unknown_class, "class 'made-up-class' is not in the built-in table", .{});
    list.items.items[0].help = "check the class table in src/rt/style.zig";
    const json = try list.toJson(a);
    try std.testing.expectEqualStrings(
        \\{"schema":1,"diagnostics":[{"code":"ZSX0009","name":"unknown-class","severity":"warning","file":"w.zsx","line":1,"col":1,"offset":0,"len":4,"message":"class 'made-up-class' is not in the built-in table","help":"check the class table in src/rt/style.zig"}]}
    , json);
}
