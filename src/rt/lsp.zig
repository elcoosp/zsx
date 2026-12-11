//! Minimal LSP v1 server (master-plan WP 3.3 first slice).
//!
//! The transport is standard LSP framing (`Content-Length` + JSON-RPC 2.0).
//! The session keeps open documents, publishes parser/checker diagnostics,
//! formats whole documents with the native formatter, and offers markup-aware
//! completion/hover for intrinsic tags, components, props and slots. Zig
//! semantics inside `{expr}` stay with ZLS; this server does not proxy it yet.
//!
//! `Server.handleMessage` is transport-free so tests drive the exact JSON that
//! `zsx lsp` reads from stdin.

const std = @import("std");
const checker = @import("checker.zig");
const diag = @import("diag.zig");
const fmt = @import("fmt.zig");
const registry = @import("registry.zig");
const style = @import("style.zig");
const cst = @import("cst.zig");
const lossless = @import("lossless.zig");
const scan = @import("scan.zig");

pub const Position = struct { line: u32, character: u32 };
pub const Range = struct { start: Position, end: Position };
pub const TextEdit = struct { range: Range, newText: []const u8 };
pub const Diagnostic = struct {
    range: Range,
    severity: u8,
    source: []const u8 = "zsx",
    code: u32,
    message: []const u8,
};
pub const CompletionItem = struct {
    label: []const u8,
    kind: u8,
    detail: []const u8 = "",
};
pub const PublishDiagnostics = struct {
    uri: []const u8,
    diagnostics: []const Diagnostic,
};
pub const FoldingRange = struct {
    startLine: u32,
    endLine: u32,
    kind: []const u8 = "region",
};
pub const DocumentSymbol = struct {
    name: []const u8,
    kind: u8,
    range: Range,
    selectionRange: Range,
    children: []const DocumentSymbol = &.{},
};
pub const DocumentHighlight = struct {
    range: Range,
    kind: u8 = 1,
};
pub const SemanticTokens = struct {
    data: []const u32,
};

const semantic_types = [_][]const u8{
    "keyword", "type", "class", "property", "string", "number", "variable", "comment", "operator",
};
const tok_keyword: u32 = 0;
const tok_type: u32 = 1;
const tok_class: u32 = 2;
const tok_property: u32 = 3;
const tok_string: u32 = 4;
const tok_variable: u32 = 6;

const Doc = struct { text: []const u8, version: i64 = 0 };

pub const Server = struct {
    gate: std.heap.ArenaAllocator,
    /// Backing allocator for document texts (freed on replace/close/deinit;
    /// the gate arena only owns map keys/growth — audit: per-keystroke
    /// arena abandonment grew memory without bound).
    gpa: std.mem.Allocator,
    docs: std.StringHashMapUnmanaged(Doc) = .empty,
    initialized: bool = false,
    shutdown_requested: bool = false,
    exit_requested: bool = false,

    pub fn init(gpa: std.mem.Allocator) Server {
        return .{ .gate = std.heap.ArenaAllocator.init(gpa), .gpa = gpa };
    }

    pub fn deinit(self: *Server) void {
        var it = self.docs.valueIterator();
        while (it.next()) |v| self.gpa.free(v.text);
        self.gate.deinit();
    }

    /// Handle one JSON-RPC message. Replies/notifications are appended to
    /// `out` as bare JSON bodies (no framing).
    pub fn handleMessage(self: *Server, a: std.mem.Allocator, raw: []const u8, out: *std.array_list.Managed([]const u8)) !void {
        const parsed = std.json.parseFromSlice(std.json.Value, a, raw, .{}) catch return;
        defer parsed.deinit();
        const obj = switch (parsed.value) {
            .object => |o| o,
            else => return,
        };
        const method_val = obj.get("method") orelse return;
        const method = switch (method_val) {
            .string => |s| s,
            else => return,
        };
        const id = obj.get("id");
        const params = obj.get("params");

        if (std.mem.eql(u8, method, "initialize")) {
            self.initialized = true;
            if (id) |v| try out.append(try self.respond(a, v, .{
                .capabilities = .{
                    .textDocumentSync = .{ .openClose = true, .change = 2 },
                    .documentFormattingProvider = true,
                    .completionProvider = .{ .triggerCharacters = &.{ "<", " ", ".", "-", "\"" } },
                    .hoverProvider = true,
                    .foldingRangeProvider = true,
                    .documentSymbolProvider = true,
                    .codeActionProvider = true,
                    .documentHighlightProvider = true,
                    .renameProvider = .{ .prepareProvider = true },
                    .semanticTokensProvider = .{
                        .legend = .{ .tokenTypes = &semantic_types, .tokenModifiers = &.{} },
                        .full = true,
                    },
                },
                .serverInfo = .{ .name = "zsx", .version = "0.4.0" },
            }));
            return;
        }
        if (std.mem.eql(u8, method, "initialized")) return;
        if (std.mem.eql(u8, method, "shutdown")) {
            self.shutdown_requested = true;
            if (id) |v| try out.append(try self.respond(a, v, null));
            return;
        }
        if (std.mem.eql(u8, method, "exit")) {
            self.exit_requested = true;
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/didOpen")) {
            const td = paramObject(params, "textDocument") orelse return;
            const uri = paramString(td, "uri") orelse return;
            const text = paramString(td, "text") orelse return;
            const version = paramInt(td, "version") orelse 0;
            try self.setDoc(uri, text, version);
            try out.append(try self.publish(a, uri));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/didChange")) {
            const td = paramObject(params, "textDocument") orelse return;
            const uri = paramString(td, "uri") orelse return;
            const version = paramInt(td, "version") orelse 0;
            const changes = paramArray(params, "contentChanges") orelse return;
            if (changes.items.len == 0) return;
            var text: []const u8 = if (self.docs.get(uri)) |doc| doc.text else "";
            for (changes.items) |change| {
                const change_obj = switch (change) {
                    .object => |o| o,
                    else => continue,
                };
                const inserted = paramString(change_obj, "text") orelse continue;
                if (change_obj.get("range")) |rv| {
                    const range = switch (rv) {
                        .object => |o| o,
                        else => continue,
                    };
                    const start_pos = paramObjectRange(range, "start") orelse continue;
                    const end_pos = paramObjectRange(range, "end") orelse continue;
                    const start = offsetFromPos(a, text, start_pos) orelse continue;
                    const end = offsetFromPos(a, text, end_pos) orelse continue;
                    if (end < start or end > text.len) continue;
                    text = try std.mem.concat(a, u8, &.{ text[0..start], inserted, text[end..] });
                } else {
                    text = inserted;
                }
            }
            try self.setDoc(uri, text, version);
            try out.append(try self.publish(a, uri));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/didClose")) {
            const td = paramObject(params, "textDocument") orelse return;
            const uri = paramString(td, "uri") orelse return;
            if (self.docs.get(uri)) |old| self.gpa.free(old.text);
            _ = self.docs.remove(uri);
            try out.append(try notification(a, "textDocument/publishDiagnostics", PublishDiagnostics{ .uri = uri, .diagnostics = &.{} }));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/formatting")) {
            const uri = docUri(params) orelse return;
            const doc = self.docs.get(uri) orelse return;
            const formatted = try fmt.formatSource(a, doc.text, .{});
            if (std.mem.eql(u8, formatted, doc.text)) {
                if (id) |v| try out.append(try self.respond(a, v, &.{}));
                return;
            }
            const idx = try diag.LineIndex.build(a, doc.text);
            const last = idx.lineCol(doc.text.len);
            const edits = [_]TextEdit{.{
                .range = .{
                    .start = .{ .line = 0, .character = 0 },
                    .end = .{ .line = @intCast(last.line - 1), .character = @intCast(last.col - 1) },
                },
                .newText = formatted,
            }};
            if (id) |v| try out.append(try self.respond(a, v, &edits));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/completion")) {
            const uri = docUri(params) orelse return;
            const doc = self.docs.get(uri) orelse return;
            const items = try completions(a, doc.text, params);
            if (id) |v| try out.append(try self.respond(a, v, .{ .isIncomplete = false, .items = items }));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/hover")) {
            const uri = docUri(params) orelse return;
            const doc = self.docs.get(uri) orelse return;
            const text = try hoverText(a, doc.text, params);
            if (id) |v| try out.append(try self.respond(a, v, if (text) |t| .{ .contents = .{ .kind = "markdown", .value = t } } else null));
            return;
        }

        if (std.mem.eql(u8, method, "textDocument/foldingRange")) {
            const uri = docUri(params) orelse return;
            const doc = self.docs.get(uri) orelse return;
            const ranges = try foldRanges(a, doc.text, uri);
            if (id) |v| try out.append(try self.respond(a, v, ranges));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/documentSymbol")) {
            const uri = docUri(params) orelse return;
            const doc = self.docs.get(uri) orelse return;
            const symbols = try documentSymbols(a, doc.text, uri);
            if (id) |v| try out.append(try self.respond(a, v, symbols));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/documentHighlight")) {
            const uri = docUri(params) orelse return;
            const doc = self.docs.get(uri) orelse return;
            const off = offsetAt(a, doc.text, params) orelse return;
            const word = wordAt(doc.text, off);
            if (!isRenamable(word)) {
                if (id) |v| try out.append(try self.respond(a, v, null));
                return;
            }
            const edits = try wordEdits(a, doc.text, word);
            const highlights = try a.alloc(DocumentHighlight, edits.len);
            for (edits, 0..) |e, i| highlights[i] = .{ .range = e.range };
            if (id) |v| try out.append(try self.respond(a, v, highlights));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/prepareRename")) {
            const uri = docUri(params) orelse return;
            const doc = self.docs.get(uri) orelse return;
            const off = offsetAt(a, doc.text, params) orelse return;
            const word = wordAt(doc.text, off);
            if (!isRenamable(word)) {
                if (id) |v| try out.append(try self.respond(a, v, null));
                return;
            }
            const idx = try diag.LineIndex.build(a, doc.text);
            const start = idx.lineCol(wordStart(doc.text, off));
            const end = idx.lineCol(wordStart(doc.text, off) + word.len);
            const range = Range{
                .start = .{ .line = @intCast(start.line - 1), .character = @intCast(start.col - 1) },
                .end = .{ .line = @intCast(end.line - 1), .character = @intCast(end.col - 1) },
            };
            if (id) |v| try out.append(try self.respond(a, v, range));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/rename")) {
            const uri = docUri(params) orelse return;
            const doc = self.docs.get(uri) orelse return;
            const off = offsetAt(a, doc.text, params) orelse return;
            const word = wordAt(doc.text, off);
            if (!isRenamable(word)) {
                if (id) |v| try out.append(try self.respond(a, v, null));
                return;
            }
            const params_obj = switch (params.?) {
                .object => |o| o,
                else => return,
            };
            const new_name = paramString(params_obj, "newName") orelse return;
            const edits = try renameEdits(a, doc.text, word, new_name);
            if (id) |v| try out.append(try self.workspaceEdit(a, v, uri, edits));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/semanticTokens/full")) {
            const uri = docUri(params) orelse return;
            const doc = self.docs.get(uri) orelse return;
            const tokens = try semanticTokens(a, doc.text, uri);
            if (id) |v| try out.append(try self.respond(a, v, tokens));
            return;
        }
        if (std.mem.eql(u8, method, "textDocument/codeAction")) {
            const uri = docUri(params) orelse return;
            const range = paramObject(params, "range") orelse return;
            const start = positionFrom(paramObjectRange(range, "start") orelse return) orelse return;
            const end = positionFrom(paramObjectRange(range, "end") orelse return) orelse return;
            const edits = [_]TextEdit{
                .{ .range = .{ .start = start, .end = start }, .newText = "{if ctx.show}" },
                .{ .range = .{ .start = end, .end = end }, .newText = "{/if}" },
            };
            if (id) |v| try out.append(try self.codeAction(a, v, uri, &edits));
            return;
        }

        if (id) |v| try out.append(try self.respondError(a, v, -32601, "method not found"));
    }

    fn setDoc(self: *Server, uri: []const u8, text: []const u8, version: i64) !void {
        const owned_text = try self.gpa.dupe(u8, text);
        if (self.docs.getPtr(uri)) |doc| {
            self.gpa.free(doc.text);
            doc.* = .{ .text = owned_text, .version = version };
            return;
        }
        const a = self.gate.allocator();
        const owned_uri = try a.dupe(u8, uri);
        try self.docs.put(a, owned_uri, .{ .text = owned_text, .version = version });
    }

    fn publish(self: *Server, a: std.mem.Allocator, uri: []const u8) ![]const u8 {
        const doc = self.docs.get(uri) orelse return notification(a, "textDocument/publishDiagnostics", PublishDiagnostics{ .uri = uri, .diagnostics = &.{} });
        var list = diag.List.init(a);
        try checker.checkSource(a, doc.text, uri, .{ .check_zig_syntax = true }, &list);
        const idx = try diag.LineIndex.build(a, doc.text);
        const out = try a.alloc(Diagnostic, list.count());
        for (list.items.items, 0..) |d, i| {
            const end = idx.lineCol(d.offset + @max(d.len, 1));
            out[i] = .{
                .range = .{
                    .start = .{ .line = @intCast(d.line - 1), .character = @intCast(d.col - 1) },
                    .end = .{ .line = @intCast(end.line - 1), .character = @intCast(end.col - 1) },
                },
                .severity = if (d.severity == .err) 1 else 2,
                .code = d.code.number(),
                .message = d.message,
            };
        }
        return notification(a, "textDocument/publishDiagnostics", PublishDiagnostics{ .uri = uri, .diagnostics = out });
    }

    fn respond(self: *Server, a: std.mem.Allocator, id: std.json.Value, result: anytype) ![]const u8 {
        _ = self;
        var w = std.Io.Writer.Allocating.init(a);
        errdefer w.deinit();
        try w.writer.writeAll("{\"jsonrpc\":\"2.0\",\"id\":");
        try std.json.Stringify.value(id, .{}, &w.writer);
        try w.writer.writeAll(",\"result\":");
        try std.json.Stringify.value(result, .{}, &w.writer);
        try w.writer.writeAll("}");
        return try w.toOwnedSlice();
    }

    fn codeAction(self: *Server, a: std.mem.Allocator, id: std.json.Value, uri: []const u8, edits: []const TextEdit) ![]const u8 {
        _ = self;
        var w = std.Io.Writer.Allocating.init(a);
        errdefer w.deinit();
        try w.writer.writeAll("{\"jsonrpc\":\"2.0\",\"id\":");
        try std.json.Stringify.value(id, .{}, &w.writer);
        try w.writer.writeAll(",\"result\":[{\"title\":\"Wrap selection in {if}\",\"kind\":\"refactor.rewrite\",\"edit\":{\"changes\":{");
        try std.json.Stringify.value(uri, .{}, &w.writer);
        try w.writer.writeAll(":");
        try std.json.Stringify.value(edits, .{}, &w.writer);
        try w.writer.writeAll("}}}]}");
        return try w.toOwnedSlice();
    }

    fn workspaceEdit(self: *Server, a: std.mem.Allocator, id: std.json.Value, uri: []const u8, edits: []const TextEdit) ![]const u8 {
        _ = self;
        var w = std.Io.Writer.Allocating.init(a);
        errdefer w.deinit();
        try w.writer.writeAll("{\"jsonrpc\":\"2.0\",\"id\":");
        try std.json.Stringify.value(id, .{}, &w.writer);
        try w.writer.writeAll(",\"result\":{\"changes\":{");
        try std.json.Stringify.value(uri, .{}, &w.writer);
        try w.writer.writeAll(":");
        try std.json.Stringify.value(edits, .{}, &w.writer);
        try w.writer.writeAll("}}}");
        return try w.toOwnedSlice();
    }

    fn respondError(self: *Server, a: std.mem.Allocator, id: std.json.Value, code: i32, message: []const u8) ![]const u8 {
        _ = self;
        var w = std.Io.Writer.Allocating.init(a);
        errdefer w.deinit();
        try w.writer.writeAll("{\"jsonrpc\":\"2.0\",\"id\":");
        try std.json.Stringify.value(id, .{}, &w.writer);
        try w.writer.print(",\"error\":{{\"code\":{d},\"message\":", .{code});
        try std.json.Stringify.value(message, .{}, &w.writer);
        try w.writer.writeAll("}}");
        return try w.toOwnedSlice();
    }
};

fn notification(a: std.mem.Allocator, method: []const u8, params: anytype) ![]const u8 {
    var w = std.Io.Writer.Allocating.init(a);
    errdefer w.deinit();
    try w.writer.writeAll("{\"jsonrpc\":\"2.0\",\"method\":");
    try std.json.Stringify.value(method, .{}, &w.writer);
    try w.writer.writeAll(",\"params\":");
    try std.json.Stringify.value(params, .{}, &w.writer);
    try w.writer.writeAll("}");
    return try w.toOwnedSlice();
}

fn paramObject(params: ?std.json.Value, key: []const u8) ?std.json.ObjectMap {
    const p = params orelse return null;
    const obj = switch (p) {
        .object => |o| o,
        else => return null,
    };
    const v = obj.get(key) orelse return null;
    return switch (v) {
        .object => |o| o,
        else => null,
    };
}

fn paramString(obj: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const v = obj.get(key) orelse return null;
    return switch (v) {
        .string => |s| s,
        else => null,
    };
}

fn paramInt(obj: std.json.ObjectMap, key: []const u8) ?i64 {
    const v = obj.get(key) orelse return null;
    return switch (v) {
        .integer => |n| n,
        else => null,
    };
}

fn paramArray(params: ?std.json.Value, key: []const u8) ?std.json.Array {
    const p = params orelse return null;
    const obj = switch (p) {
        .object => |o| o,
        else => return null,
    };
    const v = obj.get(key) orelse return null;
    return switch (v) {
        .array => |arr| arr,
        else => null,
    };
}

fn docUri(params: ?std.json.Value) ?[]const u8 {
    const td = paramObject(params, "textDocument") orelse return null;
    return paramString(td, "uri");
}

fn offsetAt(a: std.mem.Allocator, text: []const u8, params: ?std.json.Value) ?usize {
    const pos = paramObject(params, "position") orelse return null;
    return offsetFromPos(a, text, pos);
}

fn offsetFromPos(a: std.mem.Allocator, text: []const u8, pos: std.json.ObjectMap) ?usize {
    const line = paramInt(pos, "line") orelse return null;
    const character = paramInt(pos, "character") orelse return null;
    const idx = diag.LineIndex.build(a, text) catch return null;
    if (line < 0 or line >= idx.starts.len) return null;
    const start = idx.starts[@intCast(line)];
    const end = if (@as(usize, @intCast(line)) + 1 < idx.starts.len) idx.starts[@intCast(line + 1)] else text.len;
    return @min(start + @as(usize, @intCast(character)), end);
}

fn paramObjectRange(obj: std.json.ObjectMap, key: []const u8) ?std.json.ObjectMap {
    const v = obj.get(key) orelse return null;
    return switch (v) {
        .object => |o| o,
        else => null,
    };
}

fn positionFrom(pos: std.json.ObjectMap) ?Position {
    const line = paramInt(pos, "line") orelse return null;
    const character = paramInt(pos, "character") orelse return null;
    if (line < 0 or character < 0) return null;
    return .{ .line = @intCast(line), .character = @intCast(character) };
}

fn wordAt(text: []const u8, off: usize) []const u8 {
    var s = @min(off, text.len);
    var e = s;
    // Class tokens may also contain '/', '[', ']', '#' and '%' (fractions
    // and arbitrary values, WP 5.4), so words span those too.
    const is_word = struct {
        fn f(ch: u8) bool {
            return std.ascii.isAlphanumeric(ch) or ch == '.' or ch == '_' or ch == ':' or ch == '-' or ch == '/' or ch == '[' or ch == ']' or ch == '#' or ch == '%';
        }
    }.f;
    while (s > 0 and is_word(text[s - 1])) s -= 1;
    while (e < text.len and is_word(text[e])) e += 1;
    return text[s..e];
}

const intrinsic_tags = [_][]const u8{ "column", "row", "label", "text", "input", "fragment" };
const event_names = [_][]const u8{ "click", "change", "input", "submit", "key", "focus", "blur", "hover", "drag" };

fn completions(a: std.mem.Allocator, text: []const u8, params: ?std.json.Value) ![]CompletionItem {
    const off = offsetAt(a, text, params) orelse text.len;
    var items = std.array_list.Managed(CompletionItem).init(a);
    if (insideClassValue(text, off)) {
        for (style.class_names) |name| try items.append(.{ .label = name, .kind = 12, .detail = "class" });
        return try items.toOwnedSlice();
    }
    if (tagNameBefore(text, off)) |name| {
        if (registry.find(name)) |comp| {
            for (comp.props) |prop| try items.append(.{ .label = prop, .kind = 5, .detail = "prop" });
            for (comp.slots) |slot| try items.append(.{ .label = slot, .kind = 5, .detail = "slot" });
            for (comp.enums) |e| {
                for (e.values) |v| try items.append(.{ .label = v, .kind = 12, .detail = e.name });
            }
            for (event_names) |ev| try items.append(.{ .label = ev, .kind = 10, .detail = "event" });
            return try items.toOwnedSlice();
        }
    }
    for (intrinsic_tags) |t| try items.append(.{ .label = t, .kind = 14, .detail = "intrinsic" });
    for (registry.components) |c| try items.append(.{ .label = c.name, .kind = 7, .detail = "component" });
    return try items.toOwnedSlice();
}

fn insideClassValue(text: []const u8, off: usize) bool {
    const limit = @min(off, text.len);
    const lt = std.mem.lastIndexOfScalar(u8, text[0..limit], '<') orelse return false;
    if (std.mem.lastIndexOfScalar(u8, text[0..limit], '>')) |gt| {
        if (gt > lt) return false;
    }
    const tag = text[lt..limit];
    const marker = std.mem.lastIndexOf(u8, tag, "class=\"") orelse return false;
    const value_start = lt + marker + "class=\"".len;
    return std.mem.lastIndexOfScalar(u8, text[value_start..limit], '"') == null;
}

/// Name of the element whose opening tag contains `off`, or null when the
/// cursor is outside any tag (or still typing the tag name).
fn tagNameBefore(text: []const u8, off: usize) ?[]const u8 {
    const limit = @min(off, text.len);
    const lt = std.mem.lastIndexOfScalar(u8, text[0..limit], '<') orelse return null;
    if (std.mem.lastIndexOfScalar(u8, text[0..limit], '>')) |gt| {
        if (gt > lt) return null;
    }
    var start = lt + 1;
    while (start < limit and std.ascii.isWhitespace(text[start])) start += 1;
    var end = start;
    while (end < limit and (std.ascii.isAlphanumeric(text[end]) or text[end] == '.' or text[end] == '_')) end += 1;
    if (end == start or end >= limit) return null;
    return text[start..end];
}

fn hoverText(a: std.mem.Allocator, text: []const u8, params: ?std.json.Value) !?[]const u8 {
    const off = offsetAt(a, text, params) orelse return null;
    const word = wordAt(text, off);
    if (word.len == 0) return null;
    if (parseClassHover(a, word, insideClassValue(text, off))) |markdown| return markdown;
    if (registry.find(word)) |c| {
        var buf = std.Io.Writer.Allocating.init(a);
        try buf.writer.print("**{s}** component\n\n", .{c.name});
        if (c.props.len > 0) {
            try buf.writer.writeAll("Props: ");
            for (c.props, 0..) |p, i| {
                if (i != 0) try buf.writer.writeAll(", ");
                try buf.writer.writeAll(p);
            }
            try buf.writer.writeByte('\n');
        }
        if (c.slots.len > 0) {
            try buf.writer.writeAll("Slots: ");
            for (c.slots, 0..) |s, i| {
                if (i != 0) try buf.writer.writeAll(", ");
                try buf.writer.writeAll(s);
            }
            try buf.writer.writeByte('\n');
        }
        return try buf.toOwnedSlice();
    }
    return null;
}

fn parseClassHover(a: std.mem.Allocator, word: []const u8, in_class: bool) ?[]const u8 {
    if (!style.isKnownClass(word)) {
        if (!in_class) return null;
        const sug = style.suggestClass(a, word) catch null;
        if (sug) |sg| {
            return std.fmt.allocPrint(a, "**class** `{s}` is unknown\n\ndid you mean `{s}`?{s}", .{ word, sg.text, if (sg.variant_hint) " (this utility exists with a variant)" else "" }) catch null;
        }
        return null;
    }
    const s = style.parseClasses(word) catch return null;
    var buf = std.Io.Writer.Allocating.init(a);
    buf.writer.print("**class** `{s}`\n\n", .{word}) catch return null;
    if (s.font_size) |v| buf.writer.print("- font-size: {d}px\n", .{v}) catch return null;
    if (s.font_weight) |v| buf.writer.print("- font-weight: {s}\n", .{@tagName(v)}) catch return null;
    if (s.gap) |v| buf.writer.print("- gap: {d}px\n", .{v}) catch return null;
    if (s.radius) |v| buf.writer.print("- radius: {d}px\n", .{v}) catch return null;
    if (s.padding) |v| buf.writer.print("- padding: {d}px {d}px\n", .{ v.x, v.y }) catch return null;
    if (s.background) |c| buf.writer.print("- background: #{x:0>2}{x:0>2}{x:0>2}\n", .{ c.r, c.g, c.b }) catch return null;
    if (s.foreground) |c| buf.writer.print("- foreground: #{x:0>2}{x:0>2}{x:0>2}\n", .{ c.r, c.g, c.b }) catch return null;
    if (s.expand) |v| buf.writer.print("- expand: {s}\n", .{@tagName(v)}) catch return null;
    return buf.toOwnedSlice() catch null;
}

fn foldRanges(a: std.mem.Allocator, text: []const u8, uri: []const u8) ![]FoldingRange {
    var out = std.array_list.Managed(FoldingRange).init(a);
    const idx = try diag.LineIndex.build(a, text);
    const doc = try lossless.Document.init(a, text);
    var list = diag.List.init(a);
    for (doc.blocks) |blk| {
        const start = idx.lineCol(blk.start).line;
        const end = idx.lineCol(blk.end).line;
        if (end > start) try out.append(.{ .startLine = @intCast(start - 1), .endLine = @intCast(end - 1) });
        const root = cst.parse(a, doc.markup(blk), blk.markup_off, uri, idx, &list) catch continue;
        try collectFolds(a, idx, root, &out);
    }
    return try out.toOwnedSlice();
}

fn collectFolds(a: std.mem.Allocator, idx: diag.LineIndex, node: cst.Node, out: *std.array_list.Managed(FoldingRange)) !void {
    switch (node.kind) {
        .element, .fragment, .control_if, .control_for, .control_switch => {
            const start = idx.lineCol(node.span.off).line;
            const end = idx.lineCol(node.span.end).line;
            if (end > start) try out.append(.{ .startLine = @intCast(start - 1), .endLine = @intCast(end - 1) });
        },
        else => {},
    }
    for (node.children) |child| try collectFolds(a, idx, child, out);
}

fn documentSymbols(a: std.mem.Allocator, text: []const u8, uri: []const u8) ![]DocumentSymbol {
    var out = std.array_list.Managed(DocumentSymbol).init(a);
    const idx = try diag.LineIndex.build(a, text);
    const doc = try lossless.Document.init(a, text);
    var list = diag.List.init(a);
    for (doc.blocks) |blk| {
        const root = cst.parse(a, doc.markup(blk), blk.markup_off, uri, idx, &list) catch continue;
        for (root.children) |child| try collectSymbols(a, idx, child, &out);
    }
    return try out.toOwnedSlice();
}

fn collectSymbols(a: std.mem.Allocator, idx: diag.LineIndex, node: cst.Node, out: *std.array_list.Managed(DocumentSymbol)) !void {
    const name: ?[]const u8 = switch (node.kind) {
        .element => node.tag,
        .fragment => "%fragment",
        .control_if => "{if}",
        .control_for => "{for}",
        .control_switch => "{switch}",
        else => null,
    };
    if (name) |n| {
        const range = makeRange(idx, node.span);
        try out.append(.{
            .name = n,
            .kind = switch (node.kind) {
                .control_if, .control_for, .control_switch => 12,
                else => 7,
            },
            .range = range,
            .selectionRange = range,
        });
    }
    for (node.children) |child| try collectSymbols(a, idx, child, out);
}

fn makeRange(idx: diag.LineIndex, span: cst.Span) Range {
    const start = idx.lineCol(span.off);
    const end = idx.lineCol(span.end);
    return .{
        .start = .{ .line = @intCast(start.line - 1), .character = @intCast(start.col - 1) },
        .end = .{ .line = @intCast(end.line - 1), .character = @intCast(end.col - 1) },
    };
}

fn isRenamable(word: []const u8) bool {
    if (word.len == 0) return false;
    if (registry.find(word) != null) return true;
    for (intrinsic_tags) |tag| if (std.mem.eql(u8, tag, word)) return true;
    return style.isKnownClass(word);
}

fn wordStart(text: []const u8, off: usize) usize {
    var s = @min(off, text.len);
    while (s > 0 and isWordChar(text[s - 1])) s -= 1;
    return s;
}

fn isWordChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == ':' or c == '-' or c == '.';
}

fn wordEdits(a: std.mem.Allocator, text: []const u8, word: []const u8) ![]TextEdit {
    var edits = std.array_list.Managed(TextEdit).init(a);
    const idx = try diag.LineIndex.build(a, text);
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, text, pos, word)) |at| {
        const before_ok = at == 0 or !isWordChar(text[at - 1]);
        const after_ok = at + word.len == text.len or !isWordChar(text[at + word.len]);
        if (before_ok and after_ok) {
            const s = idx.lineCol(at);
            const e = idx.lineCol(at + word.len);
            try edits.append(.{
                .range = .{
                    .start = .{ .line = @intCast(s.line - 1), .character = @intCast(s.col - 1) },
                    .end = .{ .line = @intCast(e.line - 1), .character = @intCast(e.col - 1) },
                },
                .newText = "",
            });
        }
        pos = at + 1;
    }
    return try edits.toOwnedSlice();
}

fn renameEdits(a: std.mem.Allocator, text: []const u8, word: []const u8, new_name: []const u8) ![]TextEdit {
    var edits = std.array_list.Managed(TextEdit).init(a);
    const idx = try diag.LineIndex.build(a, text);
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, text, pos, word)) |at| {
        const before_ok = at == 0 or !isWordChar(text[at - 1]);
        const after_ok = at + word.len == text.len or !isWordChar(text[at + word.len]);
        if (before_ok and after_ok) {
            const s = idx.lineCol(at);
            const e = idx.lineCol(at + word.len);
            try edits.append(.{
                .range = .{
                    .start = .{ .line = @intCast(s.line - 1), .character = @intCast(s.col - 1) },
                    .end = .{ .line = @intCast(e.line - 1), .character = @intCast(e.col - 1) },
                },
                .newText = new_name,
            });
        }
        pos = at + 1;
    }
    return try edits.toOwnedSlice();
}

const TokenEmitter = struct {
    a: std.mem.Allocator,
    idx: diag.LineIndex,
    text: []const u8,
    data: std.array_list.Managed(u32),
    prev_line: u32 = 0,
    prev_char: u32 = 0,

    fn emit(self: *TokenEmitter, off: usize, len: usize, kind: u32) !void {
        if (len == 0) return;
        const s = self.idx.lineCol(off);
        const e = self.idx.lineCol(off + len);
        if (s.line != e.line) return;
        const line: u32 = @intCast(s.line - 1);
        const col: u32 = @intCast(s.col - 1);
        const delta_line = line - self.prev_line;
        const delta_char = if (delta_line == 0) col - self.prev_char else col;
        try self.data.appendSlice(&.{ delta_line, delta_char, @intCast(len), kind, 0 });
        self.prev_line = line;
        self.prev_char = col;
    }

    fn emitValue(self: *TokenEmitter, value: []const u8, kind: u32) !void {
        const base = @intFromPtr(self.text.ptr);
        const ptr = @intFromPtr(value.ptr);
        if (ptr < base or ptr + value.len > base + self.text.len) return;
        try self.emit(ptr - base, value.len, kind);
    }
};

fn semanticTokens(a: std.mem.Allocator, text: []const u8, uri: []const u8) !SemanticTokens {
    const idx = try diag.LineIndex.build(a, text);
    const doc = try lossless.Document.init(a, text);
    var emitter = TokenEmitter{
        .a = a,
        .idx = idx,
        .text = text,
        .data = std.array_list.Managed(u32).init(a),
    };
    for (doc.blocks) |blk| {
        var s = scan.Scanner.init(a, doc.markup(blk), blk.markup_off);
        const toks = s.run() catch continue;
        for (toks) |tok| switch (tok) {
            .open_tag => |ot| {
                if (ot.tag.len > 0) {
                    const at = std.mem.indexOfPos(u8, text, ot.off + 1, ot.tag) orelse ot.off + 1;
                    try emitter.emit(at, ot.tag.len, tok_type);
                }
                for (ot.attrs) |attr| {
                    try emitter.emitValue(attr.name, tok_property);
                    switch (attr.value) {
                        .string => |v| {
                            try emitter.emitValue(v, tok_string);
                            if (std.mem.eql(u8, attr.name, "class")) {
                                var rest = v;
                                while (rest.len > 0) {
                                    const sp = std.mem.indexOfScalar(u8, rest, ' ') orelse rest.len;
                                    const token = rest[0..sp];
                                    if (token.len > 0) try emitter.emitValue(token, tok_class);
                                    if (sp == rest.len) break;
                                    rest = rest[sp + 1 ..];
                                }
                            }
                        },
                        .expression => |v| try emitter.emitValue(v, tok_variable),
                        .boolean => {},
                    }
                }
            },
            .close_tag => |ct| {
                if (ct.tag.len > 0) {
                    const at = std.mem.indexOfPos(u8, text, ct.off + 2, ct.tag) orelse ct.off + 2;
                    try emitter.emit(at, ct.tag.len, tok_type);
                }
            },
            .ctrl_open => |co| try emitter.emit(co.off, co.end - co.off, tok_keyword),
            .ctrl_mid => |cm| try emitter.emit(cm.off, cm.end - cm.off, tok_keyword),
            .ctrl_close => |cc| try emitter.emit(cc.off, cc.end - cc.off, tok_keyword),
            .expression => |ex| try emitter.emit(ex.off, ex.end - ex.off, tok_variable),
            .text, .junk => {},
        };
    }
    _ = uri;
    return .{ .data = try emitter.data.toOwnedSlice() };
}

// -- stdio transport -------------------------------------------------------

pub fn run(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    var server = Server.init(a);
    defer server.deinit();
    var buf: [64 * 1024]u8 = undefined;
    var r = std.Io.File.stdin().readerStreaming(io, &buf);
    const out_file = std.Io.File.stdout();

    while (true) {
        // Per-message arena covers the body itself (audit: bodies were
        // allocated from the process arena and never freed).
        var msg_arena = std.heap.ArenaAllocator.init(a);
        defer msg_arena.deinit();
        const ma = msg_arena.allocator();
        const body = readMessage(&r.interface, ma) catch |e| switch (e) {
            error.EndOfStream => return,
            else => return e,
        } orelse return;
        var out = std.array_list.Managed([]const u8).init(ma);
        try server.handleMessage(ma, body, &out);
        for (out.items) |msg| try writeMessage(io, out_file, msg);
        if (server.exit_requested) return;
    }
}

/// Hard cap on one LSP message body (audit F6): the transport is stdio
/// from the user's editor, but an unbounded Content-Length must not be
/// able to force a giant allocation.
const max_message_bytes: usize = 64 * 1024 * 1024;

fn readMessage(r: *std.Io.Reader, a: std.mem.Allocator) !?[]u8 {
    var content_length: ?usize = null;
    var header_lines: usize = 0;
    while (true) {
        header_lines += 1;
        if (header_lines > 32) return error.MessageTooLarge;
        const line = r.takeDelimiterInclusive('\n') catch |e| switch (e) {
            error.EndOfStream => return null,
            else => return e,
        };
        const trimmed = std.mem.trimEnd(u8, line, "\r\n");
        if (trimmed.len == 0) break;
        if (std.mem.startsWith(u8, trimmed, "Content-Length:")) {
            content_length = try std.fmt.parseInt(usize, std.mem.trim(u8, trimmed["Content-Length:".len..], " "), 10);
        }
    }
    const n = content_length orelse return error.MissingContentLength;
    if (n > max_message_bytes) return error.MessageTooLarge;
    return try r.readAllocAll(a, n);
}

fn writeMessage(io: std.Io, file: std.Io.File, body: []const u8) !void {
    var header: [64]u8 = undefined;
    const h = try std.fmt.bufPrint(&header, "Content-Length: {d}\r\n\r\n", .{body.len});
    try file.writeStreamingAll(io, h);
    try file.writeStreamingAll(io, body);
}

test "lsp: initialize advertises core capabilities" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "documentFormattingProvider") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "completionProvider") != null);
}

test "lsp: didOpen publishes diagnostics at .zsx positions" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    const msg =
        \\{"jsonrpc":"2.0","method":"textDocument/didOpen","params":{"textDocument":{"uri":"file:///a.zsx","languageId":"zsx","version":1,"text":"pub fn v() void {\n    zsx!{ <Button bogus=\"x\">Go</Button> }\n}\n"}}}
    ;
    try server.handleMessage(a, msg, &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "publishDiagnostics") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"code\":13") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"line\":1") != null);
}

test "lsp: formatting returns one full-document edit" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///b.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{<row><label>x</label></row>}\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"textDocument/formatting\",\"params\":{\"textDocument\":{\"uri\":\"file:///b.zsx\"},\"options\":{\"tabSize\":4,\"insertSpaces\":true}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "newText") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "    <row>") != null);
}

test "lsp: completion includes components and intrinsics" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///c.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <column></column> }\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"textDocument/completion\",\"params\":{\"textDocument\":{\"uri\":\"file:///c.zsx\"},\"position\":{\"line\":1,\"character\":8}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "Button") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "column") != null);
}

test "lsp: hover describes a component" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///d.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <Card></Card> }\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"textDocument/hover\",\"params\":{\"textDocument\":{\"uri\":\"file:///d.zsx\"},\"position\":{\"line\":1,\"character\":9}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "Card") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "Slots") != null);
}

test "lsp: framing reads Content-Length body" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const wire = "Content-Length: 17\r\n\r\n{\"jsonrpc\":\"2.0\"}";
    var r = std.Io.Reader.fixed(wire);
    const body = (try readMessage(&r, a)).?;
    try std.testing.expectEqualStrings("{\"jsonrpc\":\"2.0\"}", body);
}

test "lsp: ranged didChange applies incremental edits" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///e.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <Button bogus=\\\"x\\\">Go</Button> }\\n}\\n\"}}}", &out);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"code\":13") != null);
    out.clearRetainingCapacity();
    const change =
        \\{"jsonrpc":"2.0","method":"textDocument/didChange","params":{"textDocument":{"uri":"file:///e.zsx","version":2},"contentChanges":[{"range":{"start":{"line":1,"character":14},"end":{"line":1,"character":23}},"text":"text=\"x\""}]}}
    ;
    try server.handleMessage(a, change, &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"diagnostics\":[]") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "bogus") == null);
}

test "lsp: completion after a tag name offers component props" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///f.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <Button >Go</Button> }\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"textDocument/completion\",\"params\":{\"textDocument\":{\"uri\":\"file:///f.zsx\"},\"position\":{\"line\":1,\"character\":14}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"variant\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"click\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"label\":\"label\"") == null);
}

test "lsp: hover resolves a utility class" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///g.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <label class=\\\"text-sm\\\">x</label> }\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"textDocument/hover\",\"params\":{\"textDocument\":{\"uri\":\"file:///g.zsx\"},\"position\":{\"line\":1,\"character\":24}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "font-size") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "text-sm") != null);
}

test "lsp: class-value completion offers utility classes" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///h.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <label class=\\\"text-\\\">x</label> }\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"textDocument/completion\",\"params\":{\"textDocument\":{\"uri\":\"file:///h.zsx\"},\"position\":{\"line\":1,\"character\":25}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"text-sm\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"detail\":\"class\"") != null);
}

test "lsp: folding ranges cover blocks, elements and controls" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    const text = "fn v() void {\nzsx!{ <column>\n{if ctx.show}\n<label>x</label>\n{/if}\n</column> }\n}\n";
    const open = try std.fmt.allocPrint(a, "{{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{{\"textDocument\":{{\"uri\":\"file:///i.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":{s}}}}}}}", .{try std.json.Stringify.valueAlloc(a, text, .{})});
    try server.handleMessage(a, open, &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"textDocument/foldingRange\",\"params\":{\"textDocument\":{\"uri\":\"file:///i.zsx\"}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"startLine\":1") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"startLine\":2") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"endLine\":4") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"kind\":\"region\"") != null);
}

test "lsp: document symbols outline elements and controls" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    const text = "fn v() void {\nzsx!{ <column>\n{if ctx.show}<label>x</label>{/if}\n</column> }\n}\n";
    const open = try std.fmt.allocPrint(a, "{{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{{\"textDocument\":{{\"uri\":\"file:///j.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":{s}}}}}}}", .{try std.json.Stringify.valueAlloc(a, text, .{})});
    try server.handleMessage(a, open, &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"textDocument/documentSymbol\",\"params\":{\"textDocument\":{\"uri\":\"file:///j.zsx\"}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"name\":\"column\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"name\":\"label\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"name\":\"{if}\"") != null);
}

test "lsp: scripted conformance matrix for every registry entry" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);

    var cases: usize = 0;
    const components = @import("registry.zig").components;
    for (components) |comp| {
        const text = try std.fmt.allocPrint(a, "fn v() void {{\nzsx!{{ <{s} >x</{s}> }}\n}}\n", .{ comp.name, comp.name });
        const uri = try std.fmt.allocPrint(a, "file:///{s}.zsx", .{comp.name});
        const open = try std.fmt.allocPrint(a, "{{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{{\"textDocument\":{{\"uri\":{s},\"languageId\":\"zsx\",\"version\":1,\"text\":{s}}}}}}}", .{
            try std.json.Stringify.valueAlloc(a, uri, .{}),
            try std.json.Stringify.valueAlloc(a, text, .{}),
        });
        try server.handleMessage(a, open, &out);
        out.clearRetainingCapacity();

        const completion = try std.fmt.allocPrint(a, "{{\"jsonrpc\":\"2.0\",\"id\":10,\"method\":\"textDocument/completion\",\"params\":{{\"textDocument\":{{\"uri\":{s}}},\"position\":{{\"line\":1,\"character\":{d}}}}}}}", .{
            try std.json.Stringify.valueAlloc(a, uri, .{}),
            8 + comp.name.len,
        });
        try server.handleMessage(a, completion, &out);
        try std.testing.expect(out.items.len == 1);
        try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"detail\":\"prop\"") != null or comp.props.len == 0);
        cases += 1;
        for (comp.props) |prop| {
            const needle = try std.fmt.allocPrint(a, "\"label\":\"{s}\"", .{prop});
            try std.testing.expect(std.mem.indexOf(u8, out.items[0], needle) != null);
            cases += 1;
        }
        for (comp.enums) |e| {
            for (e.values) |value| {
                const needle = try std.fmt.allocPrint(a, "\"label\":\"{s}\"", .{value});
                try std.testing.expect(std.mem.indexOf(u8, out.items[0], needle) != null);
                cases += 1;
            }
        }
        for (event_names) |ev| {
            const needle = try std.fmt.allocPrint(a, "\"label\":\"{s}\"", .{ev});
            try std.testing.expect(std.mem.indexOf(u8, out.items[0], needle) != null);
            cases += 1;
        }
        out.clearRetainingCapacity();

        const hover = try std.fmt.allocPrint(a, "{{\"jsonrpc\":\"2.0\",\"id\":11,\"method\":\"textDocument/hover\",\"params\":{{\"textDocument\":{{\"uri\":{s}}},\"position\":{{\"line\":1,\"character\":8}}}}}}", .{
            try std.json.Stringify.valueAlloc(a, uri, .{}),
        });
        try server.handleMessage(a, hover, &out);
        try std.testing.expect(out.items.len == 1);
        try std.testing.expect(std.mem.indexOf(u8, out.items[0], comp.name) != null);
        cases += 1;
        out.clearRetainingCapacity();
    }

    for (style.class_names) |class| {
        const text = try std.fmt.allocPrint(a, "fn v() void {{\nzsx!{{ <label class=\"{s}\">x</label> }}\n}}\n", .{class});
        const uri = try std.fmt.allocPrint(a, "file:///{s}.zsx", .{class});
        const open = try std.fmt.allocPrint(a, "{{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{{\"textDocument\":{{\"uri\":{s},\"languageId\":\"zsx\",\"version\":1,\"text\":{s}}}}}}}", .{
            try std.json.Stringify.valueAlloc(a, uri, .{}),
            try std.json.Stringify.valueAlloc(a, text, .{}),
        });
        try server.handleMessage(a, open, &out);
        out.clearRetainingCapacity();
        const hover = try std.fmt.allocPrint(a, "{{\"jsonrpc\":\"2.0\",\"id\":12,\"method\":\"textDocument/hover\",\"params\":{{\"textDocument\":{{\"uri\":{s}}},\"position\":{{\"line\":1,\"character\":{d}}}}}}}", .{
            try std.json.Stringify.valueAlloc(a, uri, .{}),
            20 + class.len / 2,
        });
        try server.handleMessage(a, hover, &out);
        try std.testing.expect(out.items.len == 1);
        try std.testing.expect(std.mem.indexOf(u8, out.items[0], "**class**") != null);
        cases += 1;
        out.clearRetainingCapacity();
    }

    try std.testing.expect(cases >= 150);
}

test "lsp: code action wraps the selection in an if" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///k.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <label>x</label> }\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    const request =
        \\{"jsonrpc":"2.0","id":13,"method":"textDocument/codeAction","params":{"textDocument":{"uri":"file:///k.zsx"},"range":{"start":{"line":1,"character":7},"end":{"line":1,"character":22}},"context":{"diagnostics":[]}}}
    ;
    try server.handleMessage(a, request, &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "Wrap selection in {if}") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "{if ctx.show}") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "{/if}") != null);
}

test "lsp: rename edits open and close tags" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///r.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <Button>Go</Button> }\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":20,\"method\":\"textDocument/prepareRename\",\"params\":{\"textDocument\":{\"uri\":\"file:///r.zsx\"},\"position\":{\"line\":1,\"character\":9}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"line\":1") != null);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":21,\"method\":\"textDocument/rename\",\"params\":{\"textDocument\":{\"uri\":\"file:///r.zsx\"},\"position\":{\"line\":1,\"character\":9},\"newName\":\"IconButton\"}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, out.items[0], "\"newText\":\"IconButton\""));
}

test "lsp: document highlight returns every reference" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///h2.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <Card><Card></Card></Card> }\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":22,\"method\":\"textDocument/documentHighlight\",\"params\":{\"textDocument\":{\"uri\":\"file:///h2.zsx\"},\"position\":{\"line\":1,\"character\":9}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expectEqual(@as(usize, 4), std.mem.count(u8, out.items[0], "\"kind\":1"));
}

test "lsp: semantic tokens cover markup kinds" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var server = Server.init(std.heap.page_allocator);
    defer server.deinit();
    var out = std.array_list.Managed([]const u8).init(a);
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\"file:///s.zsx\",\"languageId\":\"zsx\",\"version\":1,\"text\":\"fn v() void {\\nzsx!{ <Button class=\\\"text-sm gap-2\\\" on:click={ctx.go}>Go</Button> }\\n}\\n\"}}}", &out);
    out.clearRetainingCapacity();
    try server.handleMessage(a, "{\"jsonrpc\":\"2.0\",\"id\":23,\"method\":\"textDocument/semanticTokens/full\",\"params\":{\"textDocument\":{\"uri\":\"file:///s.zsx\"}}}", &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expect(std.mem.indexOf(u8, out.items[0], "\"data\":[") != null);
    // Button + class + on:click + text-sm + gap-2 + expression + /Button => at least 7 tokens.
    const body = std.mem.indexOf(u8, out.items[0], "\"data\":[").?;
    const comma_count = std.mem.count(u8, out.items[0][body..], ",");
    try std.testing.expect(comma_count >= 7 * 4);
}
