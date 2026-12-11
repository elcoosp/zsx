const std = @import("std");
const cst = @import("cst.zig");
const diag = @import("diag.zig");
const codegen = @import("codegen.zig");
const lossless = @import("lossless.zig");
const sourcemap = @import("sourcemap.zig");
const zigscope = @import("zigscope.zig");

/// Preprocesses a `.zsx` source file: hoists preambles (render_* helpers), expands
/// every `zsx!{ ... }` block into the emitted body, passes everything else through
/// verbatim, strips the indent in front of each block (the emitted body supplies
/// its own), and prepends `const std = @import("std");` if any body references
/// `std.`.
///
/// Block detection is delegated to the lossless front-end (`lossless.Document`)
/// so strings, chars and comments are scanned by exactly one implementation —
/// this file no longer carries its own skip helpers (master-plan finding F11).
pub fn preprocess(a: std.mem.Allocator, source: []const u8, src_name: []const u8, file_index: usize) ![]const u8 {
    return (try preprocessWithMap(a, source, src_name, file_index)).code;
}

pub fn preprocessRetained(a: std.mem.Allocator, source: []const u8, src_name: []const u8, file_index: usize, retained: bool) ![]const u8 {
    return (try preprocessWithMapOpts(a, source, src_name, file_index, retained)).code;
}

/// Same as `preprocess`, plus the block-level `.zsxmap` manifest (WP 2.8).
pub const Result = struct {
    code: []const u8,
    map: sourcemap.Map,
};

pub fn preprocessWithMap(a: std.mem.Allocator, source: []const u8, src_name: []const u8, file_index: usize) !Result {
    return preprocessWithMapOpts(a, source, src_name, file_index, false);
}

pub fn preprocessWithMapOpts(a: std.mem.Allocator, source: []const u8, src_name: []const u8, file_index: usize, retained: bool) !Result {
    // Kept for API compatibility; widget identity is derived from `src_name`
    // (stable across build-list reordering), not the file index (F1).
    _ = file_index;
    const doc = try lossless.Document.init(a, source);
    // Built once: per-marker line lookups are binary searches, not rescans
    // (audit: lineAt-from-zero per emitted line made generation O(n^2)).
    const line_idx = try diag.LineIndex.build(a, source);
    // Zig-side scope tracker for expression views (WP 2.7 captures). Blocks are
    // masked with a balanced `{}` of the same length so brace scopes stay real.
    const masked = try a.allocSentinel(u8, source.len, 0);
    @memcpy(masked, source);
    for (doc.blocks) |blk| {
        if (!blk.closed or blk.end <= blk.start + 1) continue;
        masked[blk.start] = '{';
        @memset(masked[blk.start + 1 .. blk.end - 1], ' ');
        masked[blk.end - 1] = '}';
    }
    var scope_tracker = try zigscope.Tracker.init(a, masked);
    var out = std.array_list.Managed(u8).init(a);
    var preamble_acc = std.array_list.Managed(u8).init(a);
    var needs_std = false;
    var block_idx: usize = 0;
    var blocks_map = std.array_list.Managed(sourcemap.BlockMap).init(a);
    var mappings = std.array_list.Managed(sourcemap.Mapping).init(a);
    var components = std.array_list.Managed([]const u8).init(a);
    var events = std.array_list.Managed([]const u8).init(a);
    var requires_caps = std.array_list.Managed([]const u8).init(a);
    var elements = std.array_list.Managed(sourcemap.ElementMap).init(a);
    // `cursor` mirrors the byte the pass-through loop has consumed so far. It
    // can run past a segment's start when a block emitted below swallows the
    // optional `;` that directly follows its closing `}`.
    var cursor: usize = 0;
    // Incremental prefix accounting (audit: rescanning/tokenizing the whole
    // output prefix per block made many-block files quadratic).
    var out_newlines: usize = 0;
    var out_counted: usize = 0;
    var expr_from: usize = 0;
    var last_tok: std.zig.Token.Tag = .eof;

    for (doc.segs) |seg| {
        if (seg.end <= cursor) continue;
        if (seg.kind != .zsx_block) {
            try out.appendSlice(source[@max(seg.off, cursor)..seg.end]);
            cursor = seg.end;
            continue;
        }
        const blk = doc.blocks[block_idx];
        block_idx += 1;
        cursor = blk.end;
        if (!blk.closed) return error.ZsxParseError;

        // One parser: the tolerant CST with recovery, lowered to the AST
        // codegen consumes. `gen` has already rendered diagnostics from its
        // checker pass, so a dummy index avoids rebuilding line data here.
        const markup = doc.markup(blk);
        var block_diags = diag.List.init(a);
        const root = try cst.parse(a, markup, blk.markup_off, src_name, .{ .starts = &.{} }, &block_diags);
        if (block_diags.hasErrors()) return error.ZsxParseError;
        const el = cst.lowerBlock(a, root) catch return error.ZsxParseError;

        const split = if (retained) blk: {
            const r = try codegen.emitBlockRetained(a, el, src_name, block_idx - 1);
            break :blk r;
        } else try codegen.emitBlockMapped(a, el, src_name, block_idx - 1, source);
        if (try mentionsStd(a, split.code)) needs_std = true;
        try preamble_acc.appendSlice(split.preamble);
        try sourcemap.collectWalk(a, el, &components, &events, &requires_caps, &elements);

        if (out_counted > out.items.len) out_counted = out.items.len;
        if (out_counted < out.items.len) {
            out_newlines += std.mem.count(u8, out.items[out_counted..], "\n");
            out_counted = out.items.len;
        }
        const generated_start = out_newlines + 1;
        // WP 2.7: `const v = zsx!{…};`, `foo(zsx!{…})`, `return zsx!{…};`.
        // Decided from the Zig token immediately before the block; a statement
        // block keeps the historic lowering and consumes its trailing `;`.
        if (expr_from > out.items.len) expr_from = out.items.len;
        if (expr_from < out.items.len) {
            const chunk = try a.dupeSentinel(u8, out.items[expr_from..], 0);
            defer a.free(chunk);
            var tok = std.zig.Tokenizer.init(chunk);
            while (true) {
                const t = tok.next();
                if (t.tag == .eof) break;
                last_tok = t.tag;
            }
            expr_from = out.items.len;
        }
        const is_expression = switch (last_tok) {
            .equal, .keyword_return, .l_paren, .comma, .colon, .arrow, .l_bracket => true,
            else => false,
        };
        if (is_expression) {
            var caps = std.array_list.Managed([]const u8).init(a);
            try captureNames(a, &scope_tracker, blk.start, split.code, &caps);
            const name = try std.fmt.allocPrint(a, "ZsxView_{d}", .{block_idx - 1});
            try preamble_acc.appendSlice(try viewFactory(a, name, split.code, caps.items));
            try out.appendSlice(try useSite(a, name, caps.items));
        } else {
            if (cursor < source.len and source[cursor] == ';') cursor += 1;
            // Strip the leading indent from `out` — the emitted body starts at
            // the right indent on its own (level=1 in emitBlock).
            var lead: usize = 0;
            while (lead < out.items.len and out.items[out.items.len - 1 - lead] == ' ') lead += 1;
            out.shrinkRetainingCapacity(out.items.len - lead);
            const clean = try stripMarkers(a, source, &line_idx, split.code, generated_start - 1, &mappings, line_idx.lineCol(blk.end - 1).line);
            try out.appendSlice(clean);
        }
        // An expression-position use site has no trailing newline of its own
        // (its factory lives in the preamble); keep the range non-degenerate.
        if (out_counted > out.items.len) out_counted = out.items.len;
        if (out_counted < out.items.len) {
            out_newlines += std.mem.count(u8, out.items[out_counted..], "\n");
            out_counted = out.items.len;
        }
        const generated_end = @max(generated_start, out_newlines);
        try blocks_map.append(.{
            .index = block_idx - 1,
            .source_start = line_idx.lineCol(blk.start).line,
            .source_end = line_idx.lineCol(if (blk.end > 0) blk.end - 1 else 0).line,
            .generated_start = generated_start,
            .generated_end = generated_end,
        });
    }

    // I1: keep the pass-through body first so generated statements stay on
    // their `.zsx` lines. Hoisted helpers are container-level declarations, so
    // they can live at end-of-file without changing line numbers.
    var final = std.array_list.Managed(u8).init(a);
    try final.appendSlice(out.items);
    const with_std = needs_std and !try importsStd(a, out.items);
    if (with_std or preamble_acc.items.len != 0) {
        if (final.items.len != 0 and final.items[final.items.len - 1] != '\n') try final.append('\n');
    }
    const suffix_base = sourcemap.countLines(final.items);
    if (with_std) try final.appendSlice("const std = @import(\"std\");\n");
    const std_lines: usize = if (with_std) 1 else 0;
    // Preamble markers are stripped only now: expression-view bodies are
    // embedded in the factory, and each marker still carries its block index.
    const clean_preamble = try stripMarkers(a, source, &line_idx, preamble_acc.items, suffix_base + std_lines, &mappings, null);
    try final.appendSlice(clean_preamble);

    const generated_lines = sourcemap.countLines(final.items);
    sourcemap.finishCollect(&components, &events, &requires_caps);
    return .{
        .code = try final.toOwnedSlice(),
        .map = .{
            .source = src_name,
            .generated_lines = generated_lines,
            .blocks = try blocks_map.toOwnedSlice(),
            .components = try components.toOwnedSlice(),
            .events = try events.toOwnedSlice(),
            .requires_caps = try requires_caps.toOwnedSlice(),
            .elements = try elements.toOwnedSlice(),
            .mappings = try mappings.toOwnedSlice(),
        },
    };
}

// (expression-position detection is incremental in preprocessWithMapOpts:
// only the output appended since the previous block is tokenized.)

/// Remove `//@zsxmap:<block>:<off>` marker lines and append one mapping per
/// remaining line (using the most recent marker). `line_base` is the number of
/// generated lines before this fragment, so `generated_line` is final.
fn stripMarkers(
    a: std.mem.Allocator,
    source: []const u8,
    idx: *const diag.LineIndex,
    bytes: []const u8,
    line_base: usize,
    maps: *std.array_list.Managed(sourcemap.Mapping),
    align_end: ?usize,
) ![]const u8 {
    var out = std.array_list.Managed(u8).init(a);
    var pos: usize = 0;
    var newlines: usize = 0;
    var current_block: ?usize = null;
    var current_off: usize = 0;
    while (pos < bytes.len) {
        const nl = std.mem.indexOfScalarPos(u8, bytes, pos, '\n');
        const end = nl orelse bytes.len;
        const line = bytes[pos..end];
        const trimmed = std.mem.trimStart(u8, line, " \t");
        if (std.mem.startsWith(u8, trimmed, "//@zsxmap:")) {
            const rest = trimmed["//@zsxmap:".len..];
            if (std.mem.indexOfScalar(u8, rest, ':')) |colon| {
                const block = std.fmt.parseInt(usize, rest[0..colon], 10) catch null;
                const off = std.fmt.parseInt(usize, rest[colon + 1 ..], 10) catch null;
                if (block != null and off != null) {
                    current_block = block;
                    current_off = off.?;
                }
            }
        } else {
            var joined = false;
            if (align_end != null and current_block != null) {
                const target = idx.lineCol(current_off).line;
                var current = line_base + newlines + 1;
                if (target > current) {
                    var pad = target - current;
                    while (pad > 0) : (pad -= 1) {
                        try out.append('\n');
                        newlines += 1;
                    }
                } else while (target < current and newlines > 0) {
                    // Same source line (or recovery): join onto the previous
                    // generated line instead of shifting later statements.
                    _ = out.pop();
                    newlines -= 1;
                    try out.append(' ');
                    joined = true;
                    current = line_base + newlines + 1;
                }
                if (current_block) |block| {
                    try maps.append(.{
                        .generated_line = line_base + newlines + 1,
                        .block_index = block,
                        .source_line = target,
                        .source_col = sourcemap.colAt(source, current_off),
                    });
                }
            } else if (current_block) |block| {
                try maps.append(.{
                    .generated_line = line_base + newlines + 1,
                    .block_index = block,
                    .source_line = idx.lineCol(current_off).line,
                    .source_col = sourcemap.colAt(source, current_off),
                });
            }
            try out.appendSlice(if (joined) std.mem.trimStart(u8, line, " \t") else line);
            if (nl != null) {
                try out.append('\n');
                newlines += 1;
            }
        }
        pos = if (nl) |n| n + 1 else bytes.len;
    }

    if (align_end) |last| {
        // The replaced block loses its final newline to the pass-through
        // source; end the emitted body on the line before the block's `}`.
        const want = if (last > line_base + 1) last - line_base - 1 else 0;
        while (newlines > want) {
            if (out.items.len == 0 or out.items[out.items.len - 1] != '\n') break;
            _ = out.pop();
            newlines -= 1;
        }
        while (newlines < want) : (newlines += 1) try out.append('\n');
    }
    return out.toOwnedSlice();
}

/// WP 2.7: an expression-position block becomes a container-level generic
/// factory plus a value at the use site:
///
///     fn ZsxView_0(comptime Ui: type, comptime C: type, comptime Ctx: type) type {
///         return struct {
///             ctx: Ctx,
///             pub fn render(self: @This(), ui: Ui, c: C) void { … }
///         };
///     }
///
///     const v = ZsxView_0(@TypeOf(ui), @TypeOf(c), @TypeOf(ctx)){ .ctx = ctx };
///
/// The factory lives at file scope, so its `ui`/`c` parameters do not shadow
/// the containing function's parameters (Zig forbids shadowing).
fn viewFactory(a: std.mem.Allocator, name: []const u8, code: []const u8, caps: []const []const u8) ![]const u8 {
    var out = std.array_list.Managed(u8).init(a);
    try writeFmt(a, &out, "fn {s}(comptime Ui: type, comptime C: type, comptime Ctx: type", .{name});
    for (caps, 0..) |_, i| try writeFmt(a, &out, ", comptime Cap{d}: type", .{i});
    try out.appendSlice(") type {\n");
    try out.appendSlice("    return struct {\n");
    try out.appendSlice("        ctx: Ctx,\n");
    for (caps, 0..) |cap, i| try writeFmt(a, &out, "        {s}: Cap{d},\n", .{ cap, i });
    try out.appendSlice("        pub fn render(self: @This(), ui: Ui, c: C) void {\n");
    try out.appendSlice("            const ctx = self.ctx;\n");
    for (caps) |cap| try writeFmt(a, &out, "            const {s} = self.{s};\n", .{ cap, cap });
    if (!try mentionsName(a, code, "ui")) try out.appendSlice("            _ = ui;\n");
    if (!try mentionsName(a, code, "c")) try out.appendSlice("            _ = c;\n");
    if (!try mentionsName(a, code, "ctx")) try out.appendSlice("            _ = ctx;\n");
    try out.appendSlice(code);
    try out.appendSlice("        }\n");
    try out.appendSlice("    };\n");
    try out.appendSlice("}\n\n");
    return out.toOwnedSlice();
}

/// Local Zig names in scope at `off` that the emitted body actually reads as
/// variables (not struct fields) and does not declare itself. These become
/// capture fields on the generated view factory.
fn captureNames(
    a: std.mem.Allocator,
    tracker: *zigscope.Tracker,
    off: usize,
    code: []const u8,
    out: *std.array_list.Managed([]const u8),
) !void {
    var in_scope = std.array_list.Managed([]const u8).init(a);
    try tracker.collectAt(off, &in_scope);
    var declared = try zigscope.collectBodyDeclared(a, code);
    defer declared.deinit();
    for (in_scope.items) |name| {
        if (isReserved(name)) continue;
        if (declared.contains(name)) continue;
        if (!try mentionsVariable(a, code, name)) continue;
        try out.append(name);
    }
}

fn isReserved(name: []const u8) bool {
    return std.mem.eql(u8, name, "ui") or std.mem.eql(u8, name, "c") or
        std.mem.eql(u8, name, "ctx") or std.mem.eql(u8, name, "self");
}

/// The value constructed at the use site, closing over captured locals.
fn useSite(a: std.mem.Allocator, name: []const u8, caps: []const []const u8) ![]const u8 {
    var out = std.array_list.Managed(u8).init(a);
    try writeFmt(a, &out, "{s}(@TypeOf(ui), @TypeOf(c), @TypeOf(ctx)", .{name});
    for (caps) |cap| try writeFmt(a, &out, ", @TypeOf({s})", .{cap});
    try out.appendSlice("){ .ctx = ctx");
    for (caps) |cap| try writeFmt(a, &out, ", .{s} = {s}", .{ cap, cap });
    try out.appendSlice(" }");
    return out.toOwnedSlice();
}

/// True when `name` is used as a value (identifier not preceded by `.`), so
/// `ctx.item` never captures an unrelated local named `item`.
fn mentionsVariable(a: std.mem.Allocator, code: []const u8, name: []const u8) !bool {
    const z = try a.dupeSentinel(u8, code, 0);
    defer a.free(z);
    var tok = std.zig.Tokenizer.init(z);
    var prev: std.zig.Token.Tag = .eof;
    while (true) {
        const t = tok.next();
        if (t.tag == .eof) return false;
        if (t.tag == .identifier and prev != .period and
            std.mem.eql(u8, code[t.loc.start..t.loc.end], name)) return true;
        prev = t.tag;
    }
}

fn writeFmt(a: std.mem.Allocator, out: *std.array_list.Managed(u8), comptime fmt: []const u8, args: anytype) !void {
    try out.appendSlice(try std.fmt.allocPrint(a, fmt, args));
}

fn mentionsName(a: std.mem.Allocator, code: []const u8, name: []const u8) !bool {
    const z = try a.dupeSentinel(u8, code, 0);
    defer a.free(z);
    var tok = std.zig.Tokenizer.init(z);
    while (true) {
        const t = tok.next();
        if (t.tag == .eof) return false;
        if (t.tag == .identifier and std.mem.eql(u8, code[t.loc.start..t.loc.end], name)) return true;
    }
}

/// Token-level check: does the generated code reference the `std` namespace
/// (identifier `std` followed by `.`)? Comments and string literals are skipped
/// by the tokenizer, so a label containing `"std."` does not pull in an import
/// (WP 2.9, closes the last substring heuristic).
fn mentionsStd(a: std.mem.Allocator, code: []const u8) !bool {
    // Fast negative filter; the positive answer is always confirmed on tokens.
    if (std.mem.indexOf(u8, code, "std") == null) return false;
    const z = try a.dupeSentinel(u8, code, 0);
    defer a.free(z);
    var tok = std.zig.Tokenizer.init(z);
    var prev_std = false;
    while (true) {
        const t = tok.next();
        if (t.tag == .eof) return false;
        if (prev_std and t.tag == .period) return true;
        prev_std = t.tag == .identifier and std.mem.eql(u8, code[t.loc.start..t.loc.end], "std");
    }
}

/// Token-level check for an existing `@import("std")` in pass-through source.
fn importsStd(a: std.mem.Allocator, code: []const u8) !bool {
    if (std.mem.indexOf(u8, code, "@import") == null) return false;
    const z = try a.dupeSentinel(u8, code, 0);
    defer a.free(z);
    var tok = std.zig.Tokenizer.init(z);
    var prev_import = false;
    while (true) {
        const t = tok.next();
        if (t.tag == .eof) return false;
        if (prev_import and t.tag == .string_literal) return std.mem.eql(u8, code[t.loc.start..t.loc.end], "\"std\"");
        prev_import = t.tag == .builtin and std.mem.eql(u8, code[t.loc.start..t.loc.end], "@import");
    }
}

/// Byte range of one `zsx!{ ... }` block: `start` is the offset of the `z`
/// in `zsx!{`, `end` is one past the matching `}`.
pub const Block = struct {
    start: usize,
    end: usize,
    /// False when end-of-source was reached before the closing `}`; callers
    /// should report `error.unterminated_block` and skip the body.
    closed: bool,
};

/// Find every `zsx!{ ... }` block in a `.zsx` source. Shared front-end for
/// tooling (checker, native formatter): strings, chars, line and block
/// comments are skipped first, so a `zsx!{` inside a doc comment is never
/// matched. Thin adapter over the lossless front-end (`lossless.Document`) —
/// the scanner itself lives in `src/rt/lossless.zig` so the preprocessor,
/// checker and formatter share one block finder instead of drifting copies
/// (master-plan finding F11).
pub fn findBlocks(a: std.mem.Allocator, source: []const u8) ![]Block {
    const doc = try lossless.Document.init(a, source);
    var blocks = std.array_list.Managed(Block).init(a);
    for (doc.blocks) |blk| {
        try blocks.append(.{ .start = blk.start, .end = blk.end, .closed = blk.closed });
    }
    return try blocks.toOwnedSlice();
}
