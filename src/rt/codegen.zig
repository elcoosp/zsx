const std = @import("std");
pub const ast = @import("ast.zig");
const style = @import("style.zig");

/// A generator-introduced loop scope. `value` is the binding name
/// (`{for items as item}` → `item`), `index` is the loop counter emitted by
/// the generator (`idx_0`, `idx_1`, …). Both are ordinary Zig locals, so a
/// component body emitted inside the loop has to capture them (F3).
const Loop = struct { value: []const u8, index: []const u8 };

fn writeFmt(a: std.mem.Allocator, out: *std.array_list.Managed(u8), comptime fmt: []const u8, args: anytype) !void {
    try out.appendSlice(try std.fmt.allocPrint(a, fmt, args));
}

/// True when `name` occurs in `code` as a whole identifier (token-ish scan, not
/// a substring match: `items` does not mention `item`). Capture analysis is the
/// one place the master plan permits identifier scanning (WP 2.3).
fn mentionsIdentifier(code: []const u8, name: []const u8) bool {
    if (name.len == 0) return false;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, code, i, name)) |pos| {
        const before_ok = pos == 0 or !isIdentChar(code[pos - 1]);
        const after = pos + name.len;
        const after_ok = after >= code.len or !isIdentChar(code[after]);
        if (before_ok and after_ok) return true;
        i = pos + 1;
    }
    return false;
}

fn isIdentChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '_';
}

/// `_ = param;` lines for the parameters a generated body never references.
/// Discarding a parameter that *is* used is a Zig compile error ("pointless
/// discard"), so this must be decided from the emitted body (F4: no
/// substring/`indexOf("ui.")` guessing).
fn discardLines(a: std.mem.Allocator, code: []const u8, self_used: bool, ui: []const u8, c: []const u8, ctx: []const u8) ![]const u8 {
    var out = std.array_list.Managed(u8).init(a);
    if (!mentionsIdentifier(code, ui)) try writeFmt(a, &out, "    _ = {s};\n", .{ui});
    if (!mentionsIdentifier(code, c)) try writeFmt(a, &out, "    _ = {s};\n", .{c});
    if (!mentionsIdentifier(code, ctx)) try writeFmt(a, &out, "    _ = {s};\n", .{ctx});
    if (!self_used) try out.appendSlice("    _ = self;\n");
    return out.toOwnedSlice();
}

/// Stable widget ID for a node: `hash64(src_key, block_index, structural_path)`.
///
/// `src_key` is the source's stable name (its path relative to the project),
/// *not* its index in the build list — reordering `.paths` must not rename
/// widget identities (F1). Hashing also removes the old
/// `file_index * 10_000_000_000_000 + base` overflow at ~184 files.
pub fn stableNodeId(src_key: []const u8, block_index: usize, path_index: usize) u64 {
    var idx_buf: [64]u8 = undefined;
    const idx_key = std.fmt.bufPrint(&idx_buf, "{d}:{d}", .{ block_index, path_index }) catch unreachable;
    var h = std.hash.Wyhash.init(0);
    // Normalize path separators so ids are platform-independent (Windows
    // discovery yields `src\\views\\x.zsx`; goldens were generated with
    // `/`). No-op on Unix.
    var rest = src_key;
    while (std.mem.indexOfScalar(u8, rest, '\\')) |at| {
        h.update(rest[0..at]);
        h.update("/");
        rest = rest[at + 1 ..];
    }
    h.update(rest);
    h.update(":");
    h.update(idx_key);
    return h.final();
}

test "stableNodeId: backslash and slash paths hash identically" {
    const a = stableNodeId("src/views/demo.zsx", 0, 7);
    const b = stableNodeId("src\\views\\demo.zsx", 0, 7);
    try std.testing.expectEqual(a, b);
    try std.testing.expect(a != stableNodeId("src/views/other.zsx", 0, 7));
}

/// Emission writes directly into the emitter's current sink (`body`),
/// so results carry only the next free node id — no per-level string
/// copies (audit: string-returning recursion copied O(depth x output)).
const EmitResult = struct {
    next_id: usize,
};

const BodyValue = struct {
    /// Declarations the caller must emit before the component call (empty for
    /// hoisted bodies).
    pre: []const u8,
    /// Expression to store in the slot/content field.
    value: []const u8,
    next_id: usize,
};

const Emitter = struct {
    a: std.mem.Allocator,
    src_key: []const u8,
    block_index: usize,
    preamble: std.array_list.Managed(u8),
    /// Current emission sink. `buildBody` swaps it to capture slot bodies;
    /// everything else appends here directly.
    body: *std.array_list.Managed(u8) = undefined,
    // Parameter names used for emitted builder calls. Hoisted helpers and the
    // top-level view use `ui`/`c`/`ctx`; capture structs are declared *inside*
    // the view, where those names would shadow the view's own parameters, so
    // their methods use underscored names instead.
    ui_name: []const u8 = "ui",
    c_name: []const u8 = "c",
    ctx_name: []const u8 = "ctx",
    /// Source text, used to turn expression/text slices back into absolute
    /// offsets for statement-level `.zsxmap` mappings.
    src: ?[]const u8 = null,
    /// Emit `//@zsxmap:<block>:<src_off>` markers when set (WP 2.8 VLQ).
    emit_markers: bool = false,
    /// Unique suffix for local state types emitted inside the view body.
    local_seq: usize = 0,
    /// Style interning (WP 5.8): distinct non-trivial styles by serialized
    /// key, emitted once into a per-block generic table.
    intern_map: std.StringHashMap(usize),
    intern_styles: std.array_list.Managed(style.Style),
    /// Occurrence counts from a pre-walk: only styles used at least twice
    /// are interned (single-use styles stay inline — cheaper in binary).
    intern_counts: std.StringHashMap(usize),
    /// Retained strategy (WP 7.4): emit `bindText` registrations for
    /// `.get()` holes and reject component elements (node indices would
    /// not be predictable across factory boundaries).
    retained: bool = false,
    /// Scene-node creation counter mirroring execution order (root = 0).
    node_counter: usize = 1,

    fn init(a: std.mem.Allocator, src_key: []const u8, block_index: usize) Emitter {
        return .{
            .a = a,
            .src_key = src_key,
            .block_index = block_index,
            .preamble = std.array_list.Managed(u8).init(a),
            .intern_map = std.StringHashMap(usize).init(a),
            .intern_styles = std.array_list.Managed(style.Style).init(a),
            .intern_counts = std.StringHashMap(usize).init(a),
        };
    }
    fn deinit(self: *Emitter) void {
        self.preamble.deinit();
        self.intern_map.deinit();
        self.intern_styles.deinit();
        self.intern_counts.deinit();
    }

    fn collectCounts(self: *Emitter, el: ast.Element) void {
        if (std.mem.eql(u8, el.tag, "column") or std.mem.eql(u8, el.tag, "row") or std.mem.eql(u8, el.tag, "label") or std.mem.eql(u8, el.tag, "button")) {
            if (style.styleFrom(el)) |st| {
                if (!styleIsEmpty(st)) {
                    const key = std.fmt.allocPrint(self.a, "{any}", .{st}) catch "";
                    if (self.intern_counts.getPtr(key)) |n| {
                        n.* += 1;
                    } else {
                        self.intern_counts.put(key, 1) catch {};
                    }
                }
            } else |_| {}
        }
        for (el.children) |child| switch (child) {
            .element => |c| self.collectCounts(c),
            else => {},
        };
    }

    fn styleIsEmpty(s: style.Style) bool {
        if (s.background != null or s.hover_background != null or s.foreground != null) return false;
        if (s.padding != null or s.margin != null or s.radius != null or s.gap != null) return false;
        if (s.width != null or s.height != null or s.min_width != null or s.max_width != null or s.min_height != null or s.max_height != null) return false;
        if (s.font_size != null or s.font_weight != null or s.expand != null) return false;
        if (s.align_items != null or s.justify_content != null or s.flex_grow != null or s.direction != null) return false;
        if (s.position != null or s.top != null or s.right != null or s.bottom != null or s.left != null or s.z_index != null) return false;
        if (s.opacity != null or s.border_width != null or s.border_color != null) return false;
        if (s.overflow != null or s.overflow_x != null or s.overflow_y != null or s.shadow != null) return false;
        if (s.grid_cols != null or s.grid_rows != null or s.aspect_ratio != null) return false;
        if (s.background_token != null or s.foreground_token != null or s.border_color_token != null or s.font_family != null) return false;
        if (s.group) return false;
        for (s.layers) |l| if (l != null) return false;
        return true;
    }

    /// Append the intern table declaration to the preamble (once, at block
    /// finalization). Entries are exactly the styles call sites referenced.
    fn finishPreamble(self: *Emitter, root: ast.Element) !void {
        if (self.intern_styles.items.len == 0) return;
        try self.preamble.appendSlice("fn ZsxStyleTable(comptime U: type) type { return struct { pub const table = [_]U.UiOptions{");
        for (self.intern_styles.items) |st| {
            const lit = try self.inlineLiteral(st, root, 0, &.{}, false);
            try self.preamble.print("{s},", .{lit});
        }
        try self.preamble.appendSlice("}; }; }\n");
    }

    fn srcOff(self: *const Emitter, bytes: []const u8) usize {
        const src = self.src orelse return 0;
        if (bytes.len == 0) return 0;
        const b = @intFromPtr(bytes.ptr);
        const s = @intFromPtr(src.ptr);
        if (b >= s and b + bytes.len <= s + src.len) return b - s;
        return 0;
    }

    /// Append `text` with a source marker before every non-empty line, so
    /// hoisted handler bodies keep source navigation (WP 2.8).
    fn appendMarkedBlock(self: *const Emitter, out: *std.array_list.Managed(u8), off: usize, text: []const u8) !void {
        var it = std.mem.splitScalar(u8, text, '\n');
        var first = true;
        while (it.next()) |line| {
            if (!first) try out.append('\n');
            first = false;
            if (line.len == 0) continue;
            try self.appendMarker(out, off);
            try out.appendSlice(line);
        }
    }

    fn appendMarker(self: *const Emitter, out: *std.array_list.Managed(u8), off: usize) !void {
        if (!self.emit_markers) return;
        try writeFmt(self.a, out, "//@zsxmap:{d}:{d}\n", .{ self.block_index, off });
    }

    fn nodeId(self: *const Emitter, base: usize) u64 {
        return stableNodeId(self.src_key, self.block_index, base);
    }

    /// Emit an ID expression. Loop indices are mixed in with wrapping
    /// arithmetic so arbitrarily deep loops cannot overflow; the final value is
    /// truncated to `usize` so 32-bit targets (wasm) still compile.
    fn idExpr(self: *Emitter, base: usize, loops: []const Loop) ![]const u8 {
        const id = self.nodeId(base);
        if (loops.len == 0) return std.fmt.allocPrint(self.a, "@as(usize, @truncate(@as(u64, {d})))", .{id});

        var out = std.array_list.Managed(u8).init(self.a);
        try writeFmt(self.a, &out, "@as(usize, @truncate(@as(u64, {d})", .{id});
        for (loops, 0..) |lp, depth| {
            const stride: u64 = 1_000_003 + @as(u64, depth) * 7_919;
            try writeFmt(self.a, &out, " +% @as(u64, {s}) *% {d}", .{ lp.index, stride });
        }
        try out.appendSlice("))");
        return out.toOwnedSlice();
    }

    fn escapeString(self: *Emitter, s: []const u8) ![]const u8 {
        var out = std.array_list.Managed(u8).init(self.a);
        for (s) |ch| {
            switch (ch) {
                '"' => try out.appendSlice("\\\""),
                '\\' => try out.appendSlice("\\\\"),
                '\n' => try out.appendSlice("\\n"),
                '\r' => try out.appendSlice("\\r"),
                '\t' => try out.appendSlice("\\t"),
                else => if (ch >= 0x20 and ch < 0x7f) try out.append(ch) else {
                    try writeFmt(self.a, &out, "\\x{x:0>2}", .{ch});
                },
            }
        }
        return out.toOwnedSlice();
    }

    fn isWs(c: u8) bool {
        return c == ' ' or c == '\t' or c == '\n' or c == '\r';
    }
    fn isWhitespaceOnly(s: []const u8) bool {
        for (s) |c| if (!isWs(c)) return false;
        return true;
    }
    fn isUpper(c: u8) bool {
        return c >= 'A' and c <= 'Z';
    }

    fn hasElementChildren(el: ast.Element) bool {
        for (el.children) |c| switch (c) {
            .element => return true,
            else => continue,
        };
        return false;
    }
    fn hasTextChild(el: ast.Element) bool {
        for (el.children) |c| switch (c) {
            .text => |t| if (!isWhitespaceOnly(t)) return true,
            .expression => return true,
            .element => continue,
        };
        return false;
    }
    fn hasSlotChildren(el: ast.Element) bool {
        for (el.children) |c| switch (c) {
            .element => |e| if (std.mem.eql(u8, e.tag, "Slot")) return true,
            else => continue,
        };
        return false;
    }
    fn getSlotName(el: ast.Element) ![]const u8 {
        for (el.attributes) |attr| {
            if (std.mem.eql(u8, attr.name, "name")) return switch (attr.value) {
                .string => |s| if (isIdent(s)) s else error.ZsxParseError,
                else => error.ZsxParseError,
            };
        }
        return error.ZsxParseError;
    }
    /// Audit F3: names spliced into generated Zig as identifiers or field
    /// names must actually be identifiers — quoted attr values can carry
    /// arbitrary bytes (`}`, `;`, `=`) that must never cross into code.
    fn isIdent(s: []const u8) bool {
        if (s.len == 0) return false;
        if (!(std.ascii.isAlphabetic(s[0]) or s[0] == '_')) return false;
        for (s[1..]) |ch| {
            if (!(std.ascii.isAlphanumeric(ch) or ch == '_')) return false;
        }
        return true;
    }

    fn isIdentPath(tag: []const u8) bool {
        var it = std.mem.splitScalar(u8, tag, '.');
        while (it.next()) |seg| {
            if (!isIdent(seg)) return false;
        }
        return true;
    }

    fn sanitizeTag(a: std.mem.Allocator, tag: []const u8) ![]const u8 {
        var out = std.array_list.Managed(u8).init(a);
        for (tag) |ch| {
            if (ch == '.') try out.append('_') else try out.append(ch);
        }
        return try out.toOwnedSlice();
    }

    fn makeIndent(self: *Emitter, level: usize) ![]const u8 {
        const n = level * 4;
        const buf = try self.a.alloc(u8, n);
        @memset(buf, ' ');
        return buf;
    }

    /// If `el` (label/button) has exactly one non-whitespace child which is
    /// an expression ending in `.get()`, return the signal base expression.
    fn signalBase(el: ast.Element) ?[]const u8 {
        var found: ?[]const u8 = null;
        for (el.children) |c| switch (c) {
            .text => |t| if (!isWhitespaceOnly(t)) return null,
            .expression => |e| {
                const trimmed = std.mem.trim(u8, e, " \t\r\n");
                if (!std.mem.endsWith(u8, trimmed, ".get()")) return null;
                if (found != null) return null;
                found = trimmed[0 .. trimmed.len - ".get()".len];
            },
            .element => return null,
        };
        return found;
    }

    fn retainedBind(self: *Emitter, out: *std.array_list.Managed(u8), indent: []const u8, el: ast.Element, base_id: usize, loops: []const Loop) !void {
        if (!self.retained) return;
        const base = signalBase(el) orelse return;
        // Bind by stable element id (not scene index): correct across
        // components and slot factories (WP 7.4 depth).
        try writeFmt(self.a, out, "{s}if (@hasDecl(@TypeOf({s}), \"bindTextById\")) {s}.bindTextById({s}, {s}, &({s}));\n", .{ indent, self.ui_name, self.ui_name, self.c_name, try self.idExpr(base_id, loops), base });
    }

    fn firstTextLiteral(self: *Emitter, el: ast.Element) ![]const u8 {
        for (el.children) |c| switch (c) {
            .text => |t| if (!isWhitespaceOnly(t)) return std.fmt.allocPrint(self.a, "\"{s}\"", .{try self.escapeString(t)}),
            .expression => |e| return e,
            .element => continue,
        };
        return "\"\"";
    }

    fn findAttrExpr(el: ast.Element, name: []const u8) ?[]const u8 {
        for (el.attributes) |attr| {
            if (!std.mem.eql(u8, attr.name, name)) continue;
            return switch (attr.value) {
                .expression => |e| e,
                else => null,
            };
        }
        return null;
    }

    fn findEventExpr(el: ast.Element, event: []const u8) ?[]const u8 {
        for (el.attributes) |attr| {
            const match = attr.name.len == event.len + 3 and
                (std.mem.startsWith(u8, attr.name, "on_") or std.mem.startsWith(u8, attr.name, "on:")) and
                std.mem.eql(u8, attr.name[3..], event);
            if (!match) continue;
            return switch (attr.value) {
                .expression => |e| e,
                else => null,
            };
        }
        return null;
    }

    fn isEventAttr(name: []const u8) bool {
        return std.mem.startsWith(u8, name, "on_") or std.mem.startsWith(u8, name, "on:");
    }

    fn attrFieldName(self: *Emitter, name: []const u8) ![]const u8 {
        if (std.mem.indexOfScalar(u8, name, ':') == null) {
            if (!isIdent(name)) return error.ZsxParseError;
            return name;
        }
        const buf = try self.a.dupe(u8, name);
        for (buf) |*ch| {
            if (ch.* == ':') ch.* = '_';
        }
        if (!isIdent(buf)) return error.ZsxParseError;
        return buf;
    }

    /// Normalise an event expression. A bare dotted method reference
    /// (`ctx.save`, `app.remove`) becomes a call (`ctx.save()`), matching the
    /// event model's "handler expression" semantics without guessing from
    /// substrings: the shape is decided on Zig tokens (WP 2.6).
    fn normalizeHandlerExpr(self: *Emitter, expr: []const u8) ![]const u8 {
        const trimmed = std.mem.trim(u8, expr, " \t\n\r");
        if (!try self.isBareMethodRef(trimmed)) return trimmed;
        return std.fmt.allocPrint(self.a, "{s}()", .{trimmed});
    }

    /// True when `s` is exactly `ident(.ident)+` — a method path with no call
    /// arguments, operators or indexing. Decided by the Zig tokenizer, never
    /// by substring search.
    fn isBareMethodRef(self: *Emitter, s: []const u8) !bool {
        if (s.len == 0) return false;
        const z = try self.a.dupeSentinel(u8, s, 0);
        var tk = std.zig.Tokenizer.init(z);
        var saw_ident = false;
        var saw_period = false;
        var last_is_ident = false;
        while (true) {
            const t = tk.next();
            if (t.tag == .eof) break;
            switch (t.tag) {
                .identifier => {
                    saw_ident = true;
                    last_is_ident = true;
                },
                .period => {
                    saw_period = true;
                    last_is_ident = false;
                },
                else => return false,
            }
        }
        return saw_ident and saw_period and last_is_ident;
    }

    /// Build a zero-return event handler callable `call(ctx)` for a component
    /// prop. Loop locals referenced by the expression are captured on a
    /// container-level factory; expressions without captures become a hoisted
    /// `inline fn`. Arbitrary Zig expressions are accepted, so
    /// `on:click={ctx.remove(item)}` works and handler-in-loop is safe; a bare
    /// method path (`on:click={ctx.save}`) is normalised to a call.
    fn buildHandler(self: *Emitter, expr: []const u8, src_off: usize, base: usize, slot: usize, loops: []const Loop, pre: *std.array_list.Managed(u8)) ![]const u8 {
        const trimmed = try self.normalizeHandlerExpr(expr);

        var caps = std.array_list.Managed([]const u8).init(self.a);
        for (loops) |lp| {
            for ([_][]const u8{ lp.value, lp.index }) |cap| {
                if (!mentionsIdentifier(trimmed, cap)) continue;
                var dup = false;
                for (caps.items) |seen| if (std.mem.eql(u8, seen, cap)) {
                    dup = true;
                };
                if (!dup) try caps.append(cap);
            }
        }

        const use_ctx = mentionsIdentifier(trimmed, "ctx");
        const ty = try std.fmt.allocPrint(self.a, "ZsxHandlerFactory_{d}_{d}", .{ base, slot });
        const state = try std.fmt.allocPrint(self.a, "zsx_handler_state_{d}_{d}", .{ base, slot });

        var tparams = std.array_list.Managed(u8).init(self.a);
        var targs = std.array_list.Managed(u8).init(self.a);
        var fields = std.array_list.Managed(u8).init(self.a);
        var aliases = std.array_list.Managed(u8).init(self.a);
        var inits = std.array_list.Managed(u8).init(self.a);
        var psep: []const u8 = "";
        var isep: []const u8 = "";
        if (use_ctx) {
            try tparams.appendSlice("comptime Ctx: type");
            try targs.appendSlice("@TypeOf(ctx)");
            try fields.appendSlice("        ctx: Ctx,\n");
            try aliases.appendSlice("            const ctx = self.ctx;\n");
            try inits.appendSlice(".ctx = ctx");
            psep = ", ";
            isep = ", ";
        }
        for (caps.items, 0..) |cap, n| {
            try writeFmt(self.a, &tparams, "{s}comptime T{d}: type", .{ psep, n });
            try writeFmt(self.a, &targs, "{s}@TypeOf({s})", .{ psep, cap });
            try writeFmt(self.a, &fields, "        {s}: T{d},\n", .{ cap, n });
            try writeFmt(self.a, &aliases, "            const {s} = self.{s};\n", .{ cap, cap });
            try writeFmt(self.a, &inits, "{s}.{s} = {s}", .{ isep, cap, cap });
            psep = ", ";
            isep = ", ";
        }

        var decl = std.array_list.Managed(u8).init(self.a);
        try writeFmt(
            self.a,
            &decl,
            "fn {s}({s}) type {{\n    return struct {{\n{s}        fn invoke(raw: ?*const anyopaque) void {{\n            const self: *const @This() = @ptrCast(@alignCast(raw.?));\n{s}{s}{s};\n        }}\n    }};\n}}\n\n",
            .{ ty, tparams.items, fields.items, aliases.items, if (aliases.items.len == 0) "    _ = self;\n" else "", trimmed },
        );
        try self.appendMarkedBlock(&self.preamble, src_off, decl.items);
        try writeFmt(self.a, pre, "const {s} = {s}({s}){{ {s} }};\n", .{ state, ty, targs.items, inits.items });
        return std.fmt.allocPrint(self.a, ".{{ .context = @as(?*const anyopaque, @ptrCast(&{s})), .invoke_fn = @TypeOf({s}).invoke }}", .{ state, state });
    }

    const ClsPartGen = union(enum) {
        always: style.Style,
        when: struct { cond: []const u8, style: style.Style },
        either: struct { cond: []const u8, a: style.Style, b: style.Style },
    };

    /// Parse a `zsx.cls(...)` class expression (WP 5.7) token-wise and
    /// validate every candidate string against the resolver at generation
    /// time — a typo in any branch fails generation ("build error").
    fn parseCls(self: *Emitter, expr_in: []const u8) ![]ClsPartGen {
        const expr = std.mem.trim(u8, expr_in, " \t\r\n");
        const sentinel = try self.a.dupeSentinel(u8, expr, 0);
        var tokenizer = std.zig.Tokenizer.init(sentinel);
        var toks = std.array_list.Managed(std.zig.Token).init(self.a);
        while (true) {
            const t = tokenizer.next();
            try toks.append(t);
            if (t.tag == .eof) break;
        }
        const text = struct {
            fn f(src: []const u8, t: std.zig.Token) []const u8 {
                return src[t.loc.start..t.loc.end];
            }
        }.f;
        var i: usize = 0;
        const cur = struct {
            fn f(ts: []const std.zig.Token, idx: usize) std.zig.Token {
                return ts[@min(idx, ts.len - 1)];
            }
        }.f;
        // Optional namespace segments: `zsx.cls(`, `shadcn.cls(`, `cls(`.
        while (cur(toks.items, i).tag == .identifier and cur(toks.items, i + 1).tag == .period) i += 2;
        if (cur(toks.items, i).tag != .identifier or !std.mem.eql(u8, text(sentinel, cur(toks.items, i)), "cls")) return error.ZsxParseError;
        i += 1;
        if (cur(toks.items, i).tag != .l_paren) return error.ZsxParseError;
        i += 1;
        if (cur(toks.items, i).tag != .period or cur(toks.items, i + 1).tag != .l_brace) return error.ZsxParseError;
        i += 2;

        const candidate = struct {
            fn f(src: []const u8, t: std.zig.Token) !style.Style {
                const raw = src[t.loc.start..t.loc.end];
                if (raw.len < 2 or raw[0] != '"' or std.mem.indexOfScalar(u8, raw, '\\') != null) return error.ZsxParseError;
                return style.parseClasses(raw[1 .. raw.len - 1]) catch return error.ZsxParseError;
            }
        }.f;

        var parts = std.array_list.Managed(ClsPartGen).init(self.a);
        while (true) {
            const t = cur(toks.items, i);
            if (t.tag == .r_brace) {
                i += 1;
                break;
            }
            if (t.tag == .string_literal) {
                try parts.append(.{ .always = try candidate(sentinel, t) });
                i += 1;
            } else if (t.tag == .period and cur(toks.items, i + 1).tag == .identifier) {
                const name = text(sentinel, cur(toks.items, i + 1));
                i += 2;
                if (cur(toks.items, i).tag != .l_paren) return error.ZsxParseError;
                i += 1;
                // Condition: source slice up to the first top-level comma.
                const cond_start = cur(toks.items, i).loc.start;
                var depth: usize = 0;
                var j = i;
                while (true) {
                    const ct = cur(toks.items, j);
                    if (ct.tag == .eof) return error.ZsxParseError;
                    switch (ct.tag) {
                        .l_paren, .l_brace, .l_bracket => depth += 1,
                        .r_paren, .r_brace, .r_bracket => {
                            if (depth == 0) return error.ZsxParseError;
                            depth -= 1;
                        },
                        .comma => if (depth == 0) break,
                        else => {},
                    }
                    j += 1;
                }
                const cond = std.mem.trim(u8, expr[cond_start..cur(toks.items, j).loc.start], " \t\r\n");
                if (cond.len == 0) return error.ZsxParseError;
                i = j + 1;
                if (std.mem.eql(u8, name, "when")) {
                    if (cur(toks.items, i).tag != .string_literal) return error.ZsxParseError;
                    const st = try candidate(sentinel, cur(toks.items, i));
                    i += 1;
                    if (cur(toks.items, i).tag != .r_paren) return error.ZsxParseError;
                    i += 1;
                    try parts.append(.{ .when = .{ .cond = cond, .style = st } });
                } else if (std.mem.eql(u8, name, "either")) {
                    if (cur(toks.items, i).tag != .string_literal) return error.ZsxParseError;
                    const sa = try candidate(sentinel, cur(toks.items, i));
                    i += 1;
                    if (cur(toks.items, i).tag != .comma) return error.ZsxParseError;
                    i += 1;
                    if (cur(toks.items, i).tag != .string_literal) return error.ZsxParseError;
                    const sb = try candidate(sentinel, cur(toks.items, i));
                    i += 1;
                    if (cur(toks.items, i).tag != .r_paren) return error.ZsxParseError;
                    i += 1;
                    try parts.append(.{ .either = .{ .cond = cond, .a = sa, .b = sb } });
                } else return error.ZsxParseError;
            } else return error.ZsxParseError;
            if (cur(toks.items, i).tag == .comma) i += 1;
        }
        if (cur(toks.items, i).tag != .r_paren) return error.ZsxParseError;
        return parts.toOwnedSlice();
    }

    /// Options expression for an intrinsic element, handling `zsx.cls`
    /// dynamic classes (WP 5.7): always-parts fold into the static style;
    /// conditional parts become runtime merges in `prelude` (statements to
    /// emit before the element call, at `indent`).
    fn optsWithCls(self: *Emitter, el: ast.Element, base: usize, loops: []const Loop, indent: []const u8, prelude: *std.array_list.Managed(u8)) ![]const u8 {
        var class_expr: ?[]const u8 = null;
        for (el.attributes) |attr| {
            if (std.mem.eql(u8, attr.name, "class")) switch (attr.value) {
                .expression => |e| class_expr = e,
                else => {},
            };
        }
        const expr = class_expr orelse return self.optsLiteral(el, base, loops);
        const parts = try self.parseCls(expr);
        // Static style from every other attribute (class excluded).
        var filtered = std.array_list.Managed(ast.Attribute).init(self.a);
        for (el.attributes) |attr| {
            if (!std.mem.eql(u8, attr.name, "class")) try filtered.append(attr);
        }
        var el2 = el;
        el2.attributes = filtered.items;
        var merged = try style.styleFrom(el2);
        for (parts) |part| switch (part) {
            .always => |st| style.mergeStyle(&merged, st),
            else => {},
        };
        const var_name = try std.fmt.allocPrint(self.a, "opts_{d}", .{base});
        const base_lit = try self.optsLiteralForStyle(merged, el, base, loops);
        try prelude.print("{s}var {s}: {s}.UiOptions = {s};\n", .{ indent, var_name, self.ui_name, base_lit });
        const mergeInto = struct {
            fn f(self_: *Emitter, pre: *std.array_list.Managed(u8), varname: []const u8, ui_name: []const u8, indent_: []const u8, st: style.Style, el_: ast.Element, base_: usize, loops_: []const Loop) !void {
                const lit = try self_.optsLiteralForStyle(st, el_, base_, loops_);
                try pre.print("{s}{s} = {s}.mergeOptions({s}, {s});\n", .{ indent_, varname, ui_name, varname, lit });
            }
        }.f;
        for (parts) |part| switch (part) {
            .always => {},
            .when => |w| {
                try prelude.print("{s}if ({s}) {{\n", .{ indent, w.cond });
                try mergeInto(self, prelude, var_name, self.ui_name, try std.fmt.allocPrint(self.a, "{s}    ", .{indent}), w.style, el, base, loops);
                try prelude.print("{s}}}\n", .{indent});
            },
            .either => |e| {
                try prelude.print("{s}if ({s}) {{\n", .{ indent, e.cond });
                try mergeInto(self, prelude, var_name, self.ui_name, try std.fmt.allocPrint(self.a, "{s}    ", .{indent}), e.a, el, base, loops);
                try prelude.print("{s}}} else {{\n", .{indent});
                try mergeInto(self, prelude, var_name, self.ui_name, try std.fmt.allocPrint(self.a, "{s}    ", .{indent}), e.b, el, base, loops);
                try prelude.print("{s}}}\n", .{indent});
            },
        };
        return var_name;
    }

    fn optsLiteral(self: *Emitter, el: ast.Element, base: usize, loops: []const Loop) ![]const u8 {
        return self.optsLiteralForStyle(try style.styleFrom(el), el, base, loops);
    }

    fn optsLiteralForStyle(self: *Emitter, s: style.Style, el: ast.Element, base: usize, loops: []const Loop) ![]const u8 {
        if (styleIsEmpty(s)) return self.inlineLiteral(s, el, base, loops, true);
        const inline_lit = try self.inlineLiteral(s, el, base, loops, true);
        if (inline_lit.len < 60) return inline_lit;
        const key = try std.fmt.allocPrint(self.a, "{any}", .{s});
        if ((self.intern_counts.get(key) orelse 0) < 2) return inline_lit;
        if (self.intern_map.get(key)) |idx| {
            return self.internRef(idx, base, loops);
        }
        const idx = self.intern_styles.items.len;
        try self.intern_styles.append(s);
        try self.intern_map.put(key, idx);
        return self.internRef(idx, base, loops);
    }

    fn internRef(self: *Emitter, idx: usize, base: usize, loops: []const Loop) ![]const u8 {
        return std.fmt.allocPrint(self.a, "blk: {{ var o = ZsxStyleTable({s}).table[{d}]; o.id_extra = {s}; break :blk o; }}", .{ self.ui_name, idx, try self.idExpr(base, loops) });
    }

    fn inlineLiteral(self: *Emitter, s: style.Style, _: ast.Element, base: usize, loops: []const Loop, include_id: bool) ![]const u8 {
        var out = std.array_list.Managed(u8).init(self.a);
        if (include_id) {
            try writeFmt(self.a, &out, ".{{.id_extra = {s}", .{try self.idExpr(base, loops)});
        } else {
            try out.appendSlice(".{");
        }
        if (s.background) |c| try writeFmt(self.a, &out, ", .color_fill = .{{ .r = {d}, .g = {d}, .b = {d}, .a = {d} }}", .{ c.r, c.g, c.b, c.a });
        if (s.foreground) |c| try writeFmt(self.a, &out, ", .color_text = .{{ .r = {d}, .g = {d}, .b = {d}, .a = {d} }}", .{ c.r, c.g, c.b, c.a });
        if (s.padding) |pad| try writeFmt(self.a, &out, ", .padding = .{{ .x = {d}, .y = {d}, .w = {d}, .h = {d} }}", .{ @as(u32, @intFromFloat(pad.x)), @as(u32, @intFromFloat(pad.y)), @as(u32, @intFromFloat(pad.w)), @as(u32, @intFromFloat(pad.h)) });
        if (s.margin) |m| try writeFmt(self.a, &out, ", .margin = .{{ .x = {d}, .y = {d}, .w = {d}, .h = {d} }}", .{ @as(u32, @intFromFloat(m.x)), @as(u32, @intFromFloat(m.y)), @as(u32, @intFromFloat(m.w)), @as(u32, @intFromFloat(m.h)) });
        if (s.radius) |r| try writeFmt(self.a, &out, ", .radius = {d}", .{@as(u32, @intFromFloat(r))});
        if (s.gap) |g| try writeFmt(self.a, &out, ", .gap = {d}", .{@as(u32, @intFromFloat(g))});
        if (s.expand) |ex| try writeFmt(self.a, &out, ", .expand = .{s}", .{@tagName(ex)});
        if (s.font_size) |fs| try writeFmt(self.a, &out, ", .font_size = {d}", .{@as(u32, @intFromFloat(fs))});
        if (s.font_weight) |fw| {
            const w: u32 = switch (fw) {
                .regular => 400,
                .medium => 500,
                .semibold => 600,
                .bold => 700,
            };
            try writeFmt(self.a, &out, ", .font_weight = {d}", .{w});
        }
        if (s.width) |v| try appendSize(&out, v, "width");
        if (s.height) |v| try appendSize(&out, v, "height");
        if (s.min_width) |v| try appendSize(&out, v, "min_width");
        if (s.max_width) |v| try appendSize(&out, v, "max_width");
        if (s.min_height) |v| try appendSize(&out, v, "min_height");
        if (s.max_height) |v| try appendSize(&out, v, "max_height");
        if (s.align_items) |v| try writeFmt(self.a, &out, ", .align_items = .{s}", .{@tagName(v)});
        if (s.justify_content) |v| try writeFmt(self.a, &out, ", .justify_content = .{s}", .{@tagName(v)});
        if (s.flex_grow) |v| try writeFmt(self.a, &out, ", .flex_grow = {d}", .{v});
        if (s.direction) |v| try writeFmt(self.a, &out, ", .direction = .{s}", .{@tagName(v)});
        if (s.position) |v| try writeFmt(self.a, &out, ", .position = .{s}", .{@tagName(v)});
        if (s.top) |v| try writeFmt(self.a, &out, ", .top = {d}", .{v});
        if (s.right) |v| try writeFmt(self.a, &out, ", .right = {d}", .{v});
        if (s.bottom) |v| try writeFmt(self.a, &out, ", .bottom = {d}", .{v});
        if (s.left) |v| try writeFmt(self.a, &out, ", .left = {d}", .{v});
        if (s.z_index) |v| try writeFmt(self.a, &out, ", .z_index = {d}", .{v});
        if (s.opacity) |v| try writeFmt(self.a, &out, ", .opacity = {d}", .{v});
        if (s.border_width) |v| try writeFmt(self.a, &out, ", .border_width = {d}", .{v});
        if (s.border_color) |c| try writeFmt(self.a, &out, ", .border_color = .{{ .r = {d}, .g = {d}, .b = {d}, .a = {d} }}", .{ c.r, c.g, c.b, c.a });
        if (s.overflow) |v| try writeFmt(self.a, &out, ", .overflow = .{s}", .{@tagName(v)});
        if (s.overflow_x) |v| try writeFmt(self.a, &out, ", .overflow_x = .{s}", .{@tagName(v)});
        if (s.overflow_y) |v| try writeFmt(self.a, &out, ", .overflow_y = .{s}", .{@tagName(v)});
        if (s.shadow) |sh| try writeFmt(self.a, &out, ", .shadow = .{{ .offset_y = {d}, .blur = {d}, .spread = {d}, .alpha = {d} }}", .{ sh.offset_y, sh.blur, sh.spread, sh.alpha });
        if (s.grid_cols) |v| try writeFmt(self.a, &out, ", .grid_cols = {d}", .{v});
        if (s.grid_rows) |v| try writeFmt(self.a, &out, ", .grid_rows = {d}", .{v});
        if (s.aspect_ratio) |v| try writeFmt(self.a, &out, ", .aspect_ratio = {d}", .{v});
        if (s.group) try out.appendSlice(", .group = true");
        if (s.background_token) |t| try writeFmt(self.a, &out, ", .color_fill_token = .{s}", .{@tagName(t)});
        if (s.foreground_token) |t| try writeFmt(self.a, &out, ", .color_text_token = .{s}", .{@tagName(t)});
        if (s.border_color_token) |t| try writeFmt(self.a, &out, ", .border_color_token = .{s}", .{@tagName(t)});
        if (s.font_family) |ff| try writeFmt(self.a, &out, ", .font_family = \"{s}\"", .{try self.escapeString(ff)});
        {
            var any = false;
            for (s.layers) |l| if (l != null) {
                any = true;
            };
            if (any) {
                try out.appendSlice(", .variants = &.{");
                for (s.layers) |maybe| {
                    const l = maybe orelse continue;
                    try writeFmt(self.a, &out, ".{{ .kind = .{s}", .{@tagName(l.kind)});
                    if (l.background) |c| try writeFmt(self.a, &out, ", .background = .{{ .r = {d}, .g = {d}, .b = {d}, .a = {d} }}", .{ c.r, c.g, c.b, c.a });
                    if (l.foreground) |c| try writeFmt(self.a, &out, ", .foreground = .{{ .r = {d}, .g = {d}, .b = {d}, .a = {d} }}", .{ c.r, c.g, c.b, c.a });
                    if (l.border_color) |c| try writeFmt(self.a, &out, ", .border_color = .{{ .r = {d}, .g = {d}, .b = {d}, .a = {d} }}", .{ c.r, c.g, c.b, c.a });
                    if (l.border_width) |v| try writeFmt(self.a, &out, ", .border_width = {d}", .{v});
                    if (l.opacity) |v| try writeFmt(self.a, &out, ", .opacity = {d}", .{v});
                    if (l.shadow) |sh| try writeFmt(self.a, &out, ", .shadow = .{{ .offset_y = {d}, .blur = {d}, .spread = {d}, .alpha = {d} }}", .{ sh.offset_y, sh.blur, sh.spread, sh.alpha });
                    if (l.radius) |v| try writeFmt(self.a, &out, ", .radius = {d}", .{v});
                    if (l.font_size) |v| try writeFmt(self.a, &out, ", .font_size = {d}", .{v});
                    if (l.font_weight) |fw| try writeFmt(self.a, &out, ", .font_weight = .{s}", .{@tagName(fw)});
                    if (l.background_token) |t| try writeFmt(self.a, &out, ", .background_token = .{s}", .{@tagName(t)});
                    if (l.foreground_token) |t| try writeFmt(self.a, &out, ", .foreground_token = .{s}", .{@tagName(t)});
                    if (l.border_color_token) |t| try writeFmt(self.a, &out, ", .border_color_token = .{s}", .{@tagName(t)});
                    if (l.font_family) |ff| try writeFmt(self.a, &out, ", .font_family = \"{s}\"", .{try self.escapeString(ff)});
                    try out.appendSlice(" }");
                }
                try out.appendSlice(" }");
            }
        }
        if (!include_id and out.items.len > 2 and out.items[2] == ',') {
            _ = out.orderedRemove(2);
        }
        try out.append('}');
        return out.toOwnedSlice();
    }

    fn appendSize(out: *std.array_list.Managed(u8), v: style.Size, field: []const u8) !void {
        switch (v) {
            .auto => try out.print(", .{s} = .auto", .{field}),
            .px => |px| try out.print(", .{s} = .{{ .px = {d} }}", .{ field, px }),
            .percent => |pct| try out.print(", .{s} = .{{ .percent = {d} }}", .{ field, pct }),
        }
    }

    const Field = struct { name: []const u8, value: []const u8 };

    fn propsLiteral(self: *Emitter, el: ast.Element, include_text: bool, base: usize, loops: []const Loop, extra: []const Field, pre: *std.array_list.Managed(u8)) ![]const u8 {
        var out = std.array_list.Managed(u8).init(self.a);
        try writeFmt(self.a, &out, ".{{.id_extra = {s}", .{try self.idExpr(base, loops)});
        for (el.attributes, 0..) |attr, ai| {
            // `fallback=` is consumed by the capability linter (WP 4.2); it is
            // not a component field.
            if (std.mem.eql(u8, attr.name, "fallback")) continue;
            // Dynamic classes on components are a later slice (WP 5.7 note):
            // fail generation here instead of emitting a type error downstream.
            if (std.mem.eql(u8, attr.name, "class")) switch (attr.value) {
                .expression => |e| {
                    _ = self.parseCls(e) catch return error.ZsxParseError;
                    return error.ZsxParseError;
                },
                else => {},
            };
            try writeFmt(self.a, &out, ", .{s} = ", .{try self.attrFieldName(attr.name)});
            if (isEventAttr(attr.name)) {
                switch (attr.value) {
                    .expression => |e| try out.appendSlice(try self.buildHandler(e, self.srcOff(e), base, ai, loops, pre)),
                    else => try out.appendSlice("undefined"),
                }
            } else switch (attr.value) {
                .boolean => try out.appendSlice("true"),
                .string => |s| {
                    try out.append('"');
                    try out.appendSlice(try self.escapeString(s));
                    try out.append('"');
                },
                .expression => |e| try out.appendSlice(e),
            }
        }
        for (extra) |f| try writeFmt(self.a, &out, ", .{s} = {s}", .{ f.name, f.value });
        if (include_text and hasTextChild(el)) {
            const text = try self.firstTextLiteral(el);
            if (text.len > 2) try writeFmt(self.a, &out, ", .text = {s}", .{text});
        }
        try out.append('}');
        return out.toOwnedSlice();
    }

    /// Build the callable value for a content/slot body.
    ///
    /// * No surrounding loop locals → a hoisted `inline fn render_*`.
    /// * Surrounding loop locals → a container-level generic *capture struct*
    ///   factory `fn ZsxBody_N(T0, …) type` whose `call` method aliases the
    ///   captured locals from `self`. The value is constructed at the call site
    ///   (`ZsxBody_N(@TypeOf(item), …){ .item = item, … }`), so the body sees
    ///   `item` (F3) without a nested struct shadowing the view's parameters.
    ///   Only captures actually referenced by the body are stored.
    fn buildBody(self: *Emitter, children: []const ast.Child, base: usize, loops: []const Loop, name_hint: []const u8) anyerror!BodyValue {
        _ = name_hint;
        const saved_body = self.body;
        var tmp_body = std.array_list.Managed(u8).init(self.a);
        self.body = &tmp_body;
        const inner = try self.emitChildren(children, 1, base, loops, .render);
        self.body = saved_body;
        const inner_code = try tmp_body.toOwnedSlice();
        const my_id = inner.next_id;

        // Collect the captures this body actually mentions (identifier-token
        // scan over the emitted body — WP 2.3 permits this for captures).
        var caps = std.array_list.Managed([]const u8).init(self.a);
        for (loops) |lp| {
            for ([_][]const u8{ lp.value, lp.index }) |cap| {
                if (!mentionsIdentifier(inner_code, cap)) continue;
                var dup = false;
                for (caps.items) |seen| if (std.mem.eql(u8, seen, cap)) {
                    dup = true;
                };
                if (!dup) try caps.append(cap);
            }
        }

        self.local_seq += 1;
        const n = self.local_seq;
        const ty = try std.fmt.allocPrint(self.a, "ZsxSlotFactory_{d}", .{n});
        const state = try std.fmt.allocPrint(self.a, "zsx_slot_state_{d}", .{n});

        var tparams = std.array_list.Managed(u8).init(self.a);
        var fields = std.array_list.Managed(u8).init(self.a);
        var aliases = std.array_list.Managed(u8).init(self.a);
        var inits = std.array_list.Managed(u8).init(self.a);
        var args = std.array_list.Managed(u8).init(self.a);
        var isep: []const u8 = "";
        for (caps.items, 0..) |cap, ci| {
            try writeFmt(self.a, &tparams, ", comptime T{d}: type", .{ci});
            try writeFmt(self.a, &fields, "        {s}: T{d},\n", .{ cap, ci });
            try writeFmt(self.a, &aliases, "            const {s} = self.{s};\n", .{ cap, cap });
            try writeFmt(self.a, &inits, "{s}.{s} = {s}", .{ isep, cap, cap });
            try writeFmt(self.a, &args, ", @TypeOf({s})", .{cap});
            isep = ", ";
        }
        const discards = try discardLines(self.a, inner_code, caps.items.len != 0, "ui", "c", "ctx");
        var decl = std.array_list.Managed(u8).init(self.a);
        try writeFmt(
            self.a,
            &decl,
            "fn {s}(comptime ui_is_type: bool, comptime Ui: type, comptime c_is_type: bool, comptime C: type, comptime ctx_is_type: bool, comptime Ctx: type{s}) type {{\n    return struct {{\n{s}        fn invoke(raw: ?*const anyopaque, ui_raw: *anyopaque, c_raw: *anyopaque, ctx_raw: *anyopaque) void {{\n            const self: *const @This() = @ptrCast(@alignCast(raw.?));\n{s}            const ui = if (comptime ui_is_type) Ui else @as(*const Ui, @ptrCast(@alignCast(ui_raw))).*;\n            const c = if (comptime c_is_type) C else @as(*const C, @ptrCast(@alignCast(c_raw))).*;\n            const ctx = if (comptime ctx_is_type) Ctx else @as(*const Ctx, @ptrCast(@alignCast(ctx_raw))).*;\n{s}{s}        }}\n    }};\n}}\n\n",
            .{ ty, tparams.items, fields.items, aliases.items, discards, inner_code },
        );
        try self.preamble.appendSlice(decl.items);
        return .{
            .pre = try std.fmt.allocPrint(self.a, "const {s} = {s}(@TypeOf(ui) == type, if (@TypeOf(ui) == type) ui else @TypeOf(ui), @TypeOf(c) == type, if (@TypeOf(c) == type) c else @TypeOf(c), @TypeOf(ctx) == type, if (@TypeOf(ctx) == type) ctx else @TypeOf(ctx){s}){{ {s} }};\n", .{ state, ty, args.items, inits.items }),
            .value = try std.fmt.allocPrint(self.a, ".{{ .context = @as(?*const anyopaque, @ptrCast(&{s})), .invoke_fn = @TypeOf({s}).invoke }}", .{ state, state }),
            .next_id = my_id + 1,
        };
    }

    fn emitElement(self: *Emitter, el: ast.Element, level: usize, base: usize, loops: []const Loop) anyerror!EmitResult {
        if (std.mem.eql(u8, el.tag, "Slot")) return error.ZsxParseError;
        if (el.tag.len == 0) return self.emitChildren(el.children, level, base, loops, .reject);
        const indent = try self.makeIndent(level);

        if (std.mem.eql(u8, el.tag, "column") or std.mem.eql(u8, el.tag, "row")) {
            self.node_counter += 1; // container node (retained index tracking)
            const dir = if (std.mem.eql(u8, el.tag, "column")) "column" else "row";
            var prelude = std.array_list.Managed(u8).init(self.a);
            const inner_indent = try std.fmt.allocPrint(self.a, "{s}    ", .{indent});
            const opts_expr = try self.optsWithCls(el, base, loops, inner_indent, &prelude);
            try self.appendMarker(self.body, el.span_off);
            try writeFmt(self.a, self.body, "{s}{{\n{s}{s}    var b_{d} = {s}.{s}({s}, {s});\n{s}    defer b_{d}.end();\n", .{ indent, prelude.items, indent, base, self.ui_name, dir, self.c_name, opts_expr, indent, base });
            const inner = try self.emitChildren(el.children, level + 1, base + 1, loops, .reject);
            try writeFmt(self.a, self.body, "{s}}}\n", .{indent});
            return .{ .next_id = inner.next_id };
        } else if (std.mem.eql(u8, el.tag, "label")) {
            const text = try self.firstTextLiteral(el);
            var prelude = std.array_list.Managed(u8).init(self.a);
            const opts_expr = try self.optsWithCls(el, base, loops, indent, &prelude);
            self.node_counter += 1;
            try self.appendMarker(self.body, el.span_off);
            try self.body.print("{s}{s}{s}.text({s}, {s}, {s});\n", .{ prelude.items, indent, self.ui_name, self.c_name, text, opts_expr });
            try self.retainedBind(self.body, indent, el, base, loops);
            return .{ .next_id = base + 1 };
        } else if (std.mem.eql(u8, el.tag, "button")) {
            const text = try self.firstTextLiteral(el);
            var prelude = std.array_list.Managed(u8).init(self.a);
            const opts = try self.optsWithCls(el, base, loops, indent, &prelude);
            self.node_counter += 1;
            try self.appendMarker(self.body, el.span_off);
            if (findEventExpr(el, "click")) |h| {
                const call = try self.normalizeHandlerExpr(h);
                try self.body.print("{s}{s}if ({s}.button({s}, {s}, {s})) {s};\n", .{ prelude.items, indent, self.ui_name, self.c_name, text, opts, call });
            } else {
                try self.body.print("{s}{s}_ = {s}.button({s}, {s}, {s});\n", .{ prelude.items, indent, self.ui_name, self.c_name, text, opts });
            }
            try self.retainedBind(self.body, indent, el, base, loops);
            return .{ .next_id = base + 1 };
        } else if (std.mem.indexOf(u8, el.tag, ".") != null) {
            return self.emitComponent(el, level, base, loops, true);
        } else if (isUpper(el.tag[0])) {
            return self.emitComponent(el, level, base, loops, false);
        }
        return error.ZsxParseError;
    }

    fn emitComponent(self: *Emitter, el: ast.Element, level: usize, base: usize, loops: []const Loop, is_path: bool) anyerror!EmitResult {
        if (!isIdentPath(el.tag)) return error.ZsxParseError;
        const indent = try self.makeIndent(level);

        if (hasSlotChildren(el)) {
            var pre = std.array_list.Managed(u8).init(self.a);
            var fields = std.array_list.Managed(Field).init(self.a);
            var id = base + 1;
            for (el.children) |c| switch (c) {
                .element => |slot| {
                    if (!std.mem.eql(u8, slot.tag, "Slot")) return error.ZsxParseError;
                    const name = try getSlotName(slot);
                    const hint = try std.fmt.allocPrint(self.a, "{s}_{s}", .{ el.tag, name });
                    const body = try self.buildBody(slot.children, id, loops, hint);
                    if (body.pre.len != 0) try pre.appendSlice(body.pre);
                    try fields.append(.{ .name = name, .value = body.value });
                    id = body.next_id;
                },
                .text => |t| if (!isWhitespaceOnly(t)) return error.ZsxParseError,
                .expression => return error.ZsxParseError,
            };
            const props = try self.propsLiteral(el, false, base, loops, fields.items, &pre);
            const call = if (is_path)
                try std.fmt.allocPrint(self.a, "{s}({s}, {s}, {s}, {s})", .{ el.tag, self.ctx_name, self.ui_name, self.c_name, props })
            else
                try std.fmt.allocPrint(self.a, "{s}.{s}({s}, {s}, {s})", .{ self.ctx_name, el.tag, self.ui_name, self.c_name, props });
            try self.appendMarker(self.body, el.span_off);
            try self.body.print("{s}{s}{s};\n", .{ pre.items, indent, call });
            return .{ .next_id = id };
        }

        if (hasElementChildren(el)) {
            const body = try self.buildBody(el.children, base + 1, loops, el.tag);
            const fields = [_]Field{.{ .name = "content", .value = body.value }};
            var pre = std.array_list.Managed(u8).init(self.a);
            const props = try self.propsLiteral(el, false, base, loops, &fields, &pre);
            const call = if (is_path)
                try std.fmt.allocPrint(self.a, "{s}({s}, {s}, {s}, {s})", .{ el.tag, self.ctx_name, self.ui_name, self.c_name, props })
            else
                try std.fmt.allocPrint(self.a, "{s}.{s}({s}, {s}, {s})", .{ self.ctx_name, el.tag, self.ui_name, self.c_name, props });
            try self.appendMarker(self.body, el.span_off);
            try self.body.print("{s}{s}{s}{s};\n", .{ pre.items, body.pre, indent, call });
            return .{ .next_id = body.next_id };
        }

        var pre = std.array_list.Managed(u8).init(self.a);
        const props = try self.propsLiteral(el, true, base, loops, &.{}, &pre);
        const call = if (is_path)
            try std.fmt.allocPrint(self.a, "{s}({s}, {s}, {s}, {s})", .{ el.tag, self.ctx_name, self.ui_name, self.c_name, props })
        else
            try std.fmt.allocPrint(self.a, "{s}.{s}({s}, {s}, {s})", .{ self.ctx_name, el.tag, self.ui_name, self.c_name, props });
        try self.appendMarker(self.body, el.span_off);
        try self.body.print("{s}{s}{s};\n", .{ pre.items, indent, call });
        return .{ .next_id = base + 1 };
    }

    const TextMode = enum { reject, render };

    /// The single control-flow lowering used by element bodies *and* slot /
    /// content bodies (F2). Loop depth is unbounded; each `{for}` pushes a
    /// `Loop`, so nested loops get distinct `idx_N` names and distinct IDs.
    /// Remove literal dead branches (`{if false}` / `{if true}` … `{else}` …
    /// `{/if}`) from a flat child stream before emission (WP 10.2). Stream
    /// structure (nesting, ids) is preserved for live code; dead code never
    /// reaches the emitter, so it cannot affect generated output.
    fn filterDeadBranches(self: *Emitter, input: []const ast.Child) ![]const ast.Child {
        const Mode = enum { live, dead, taken, exhausted };
        const Kind = enum { if_, for_, switch_ };
        const Frame = struct {
            kind: Kind,
            mode: Mode,
        };
        var out = std.array_list.Managed(ast.Child).init(self.a);
        var stack: [64]Frame = undefined;
        var depth: usize = 0;
        const anyDead = struct {
            fn f(st: []const Frame, d: usize) bool {
                for (st[0..d]) |fr| {
                    if (fr.mode == .dead or fr.mode == .exhausted) return true;
                }
                return false;
            }
        }.f;

        for (input) |child| {
            switch (child) {
                .element => {
                    if (!anyDead(&stack, depth)) try out.append(child);
                },
                .text => |t| {
                    if (!anyDead(&stack, depth)) {
                        // Coalesce adjacent static text siblings (WP 10.2).
                        if (out.items.len > 0) {
                            switch (out.items[out.items.len - 1]) {
                                .text => |prev| {
                                    const merged = try std.fmt.allocPrint(self.a, "{s}{s}", .{ prev, t });
                                    out.items[out.items.len - 1] = .{ .text = merged };
                                    continue;
                                },
                                else => {},
                            }
                        }
                        try out.append(child);
                    }
                },
                .expression => |raw| {
                    const e = std.mem.trim(u8, raw, " \t\r\n");
                    if (std.mem.startsWith(u8, e, "if ")) {
                        const cond = std.mem.trim(u8, e[3..], " \t\r\n");
                        const parent_dead = anyDead(&stack, depth);
                        const mode: Mode = if (parent_dead) .dead else if (std.mem.eql(u8, cond, "false")) .dead else if (std.mem.eql(u8, cond, "true")) .taken else .live;
                        if (depth < stack.len) {
                            stack[depth] = .{ .kind = .if_, .mode = mode };
                            depth += 1;
                        }
                        if (mode == .live) try out.append(child);
                    } else if (std.mem.startsWith(u8, e, "for ") or std.mem.startsWith(u8, e, "switch ")) {
                        const kind: Kind = if (std.mem.startsWith(u8, e, "switch ")) .switch_ else .for_;
                        if (depth < stack.len) {
                            stack[depth] = .{ .kind = kind, .mode = .live };
                            depth += 1;
                        }
                        if (!anyDead(&stack, depth)) try out.append(child);
                    } else if (std.mem.startsWith(u8, e, ":else if ") or std.mem.startsWith(u8, e, "else if ") or std.mem.eql(u8, e, ":else") or std.mem.eql(u8, e, "else")) {
                        var append_it = false;
                        if (depth > 0 and stack[depth - 1].kind == .switch_) {
                            append_it = !anyDead(&stack, depth);
                        } else if (depth > 0 and stack[depth - 1].kind == .if_) {
                            const frame = &stack[depth - 1];
                            const is_else_if = std.mem.startsWith(u8, e, ":else if ") or std.mem.startsWith(u8, e, "else if ");
                            const cond = if (is_else_if) std.mem.trim(u8, e[if (std.mem.startsWith(u8, e, ":")) 9 else 8..], " \t\r\n") else "";
                            switch (frame.mode) {
                                .dead => {
                                    if (!is_else_if or std.mem.eql(u8, cond, "true")) {
                                        frame.mode = .taken;
                                    }
                                },
                                .taken => frame.mode = .exhausted,
                                .live => append_it = !anyDead(&stack, depth - 1),
                                .exhausted => {},
                            }
                        }
                        if (append_it) try out.append(child);
                    } else if (std.mem.startsWith(u8, e, ":case ") or std.mem.startsWith(u8, e, "case ")) {
                        if (!anyDead(&stack, depth)) try out.append(child);
                    } else if (std.mem.eql(u8, e, "/if") or std.mem.eql(u8, e, "endif") or std.mem.eql(u8, e, "/for") or std.mem.eql(u8, e, "endfor") or std.mem.eql(u8, e, "/switch") or std.mem.eql(u8, e, "endswitch")) {
                        var was_live = false;
                        if (depth > 0) {
                            was_live = stack[depth - 1].mode == .live;
                            depth -= 1;
                        }
                        if (was_live and !anyDead(&stack, depth)) try out.append(child);
                    } else {
                        if (!anyDead(&stack, depth)) try out.append(child);
                    }
                },
            }
        }
        return out.toOwnedSlice();
    }

    fn emitChildren(self: *Emitter, children_in: []const ast.Child, start_level: usize, start_id: usize, incoming_loops: []const Loop, text_mode: TextMode) anyerror!EmitResult {
        const children = try self.filterDeadBranches(children_in);
        var level = start_level;
        var id = start_id;
        var loops = std.array_list.Managed(Loop).init(self.a);
        try loops.appendSlice(incoming_loops);
        var stack: [64]u8 = undefined;
        var stack_depth: usize = 0;
        var switch_exprs: [32][]const u8 = undefined;
        var switch_depth: usize = 0;

        for (children) |child| switch (child) {
            .element => |el| {
                const r = try self.emitElement(el, level, id, loops.items);
                id = r.next_id;
            },
            .text => |t| if (!isWhitespaceOnly(t)) {
                if (text_mode == .reject) return error.ZsxParseError;
                self.node_counter += 1;
                try self.appendMarker(self.body, self.srcOff(t));
                try self.body.appendSlice(try std.fmt.allocPrint(self.a, "{s}{s}.text({s}, \"{s}\", .{{}});\n", .{ try self.makeIndent(level), self.ui_name, self.c_name, try self.escapeString(t) }));
            },
            .expression => |raw| {
                const e = std.mem.trim(u8, raw, " \t\n\r");
                try self.appendMarker(self.body, self.srcOff(raw));
                if (stack_depth >= stack.len) return error.ZsxParseError;
                if (std.mem.startsWith(u8, e, "if ")) {
                    const cond = std.mem.trim(u8, e[3..], " \t\n\r");
                    if (cond.len == 0) return error.ZsxParseError;
                    try writeFmt(self.a, self.body, "{s}if ({s}) {{\n", .{ try self.makeIndent(level), cond });
                    stack[stack_depth] = 'i';
                    stack_depth += 1;
                    level += 1;
                } else if (std.mem.startsWith(u8, e, "for ") and std.mem.indexOf(u8, e, " as ") != null) {
                    const body = std.mem.trim(u8, e[4..], " \t\n\r");
                    const as_idx = std.mem.indexOf(u8, body, " as ").?;
                    const items = std.mem.trim(u8, body[0..as_idx], " \t\n\r");
                    const binding = std.mem.trim(u8, body[as_idx + 4 ..], " \t\n\r");
                    if (items.len == 0 or binding.len == 0 or !isIdent(binding)) return error.ZsxParseError;
                    const idx_name = try std.fmt.allocPrint(self.a, "idx_{d}", .{loops.items.len});
                    try writeFmt(self.a, self.body, "{s}for ({s}, 0..) |{s}, {s}| {{\n", .{ try self.makeIndent(level), items, binding, idx_name });
                    try loops.append(.{ .value = binding, .index = idx_name });
                    stack[stack_depth] = 'f';
                    stack_depth += 1;
                    level += 1;
                } else if (std.mem.startsWith(u8, e, "switch ")) {
                    const expr = std.mem.trim(u8, e[7..], " \t\n\r");
                    if (expr.len == 0 or switch_depth >= switch_exprs.len) return error.ZsxParseError;
                    switch_exprs[switch_depth] = expr;
                    switch_depth += 1;
                    stack[stack_depth] = 'S';
                    stack_depth += 1;
                } else if (std.mem.startsWith(u8, e, ":case ") or std.mem.startsWith(u8, e, "case ")) {
                    const pat = std.mem.trim(u8, if (std.mem.startsWith(u8, e, ":case ")) e[6..] else e[5..], " \t\n\r");
                    if (pat.len == 0 or stack_depth == 0) return error.ZsxParseError;
                    const top = stack[stack_depth - 1];
                    if (top != 'S' and top != 'c') return error.ZsxParseError;
                    const expr = switch_exprs[switch_depth - 1];
                    const predicate = if (pat[0] == '"')
                        try std.fmt.allocPrint(self.a, "std.mem.eql(u8, {s}, {s})", .{ expr, pat })
                    else
                        try std.fmt.allocPrint(self.a, "{s} == {s}", .{ expr, pat });
                    if (top == 'S') {
                        try writeFmt(self.a, self.body, "{s}if ({s}) {{\n", .{ try self.makeIndent(level), predicate });
                        level += 1;
                        stack[stack_depth] = 'c';
                        stack_depth += 1;
                    } else {
                        level -= 1;
                        try writeFmt(self.a, self.body, "{s}}} else if ({s}) {{\n", .{ try self.makeIndent(level), predicate });
                        level += 1;
                    }
                } else if (std.mem.startsWith(u8, e, ":else if ") or std.mem.startsWith(u8, e, "else if ")) {
                    const cond = std.mem.trim(u8, if (std.mem.startsWith(u8, e, ":else if ")) e[9..] else e[8..], " \t\n\r");
                    if (cond.len == 0 or stack_depth == 0 or stack[stack_depth - 1] != 'i') return error.ZsxParseError;
                    level -= 1;
                    try writeFmt(self.a, self.body, "{s}}} else if ({s}) {{\n", .{ try self.makeIndent(level), cond });
                    level += 1;
                } else if (std.mem.eql(u8, e, ":else") or std.mem.eql(u8, e, "else")) {
                    if (stack_depth == 0) return error.ZsxParseError;
                    const top = stack[stack_depth - 1];
                    if (top == 'i' or top == 'c') {
                        stack[stack_depth - 1] = if (top == 'i') 'e' else 'E';
                        level -= 1;
                        try writeFmt(self.a, self.body, "{s}}} else {{\n", .{try self.makeIndent(level)});
                        level += 1;
                    } else return error.ZsxParseError;
                } else if (std.mem.eql(u8, e, "/if") or std.mem.eql(u8, e, "endif")) {
                    if (stack_depth == 0) return error.ZsxParseError;
                    const top = stack[stack_depth - 1];
                    if (top != 'i' and top != 'e') return error.ZsxParseError;
                    stack_depth -= 1;
                    level -= 1;
                    try writeFmt(self.a, self.body, "{s}}}\n", .{try self.makeIndent(level)});
                } else if (std.mem.eql(u8, e, "/for") or std.mem.eql(u8, e, "endfor")) {
                    if (stack_depth == 0 or stack[stack_depth - 1] != 'f') return error.ZsxParseError;
                    stack_depth -= 1;
                    level -= 1;
                    if (loops.items.len == incoming_loops.len) return error.ZsxParseError;
                    _ = loops.pop();
                    try writeFmt(self.a, self.body, "{s}}}\n", .{try self.makeIndent(level)});
                } else if (std.mem.eql(u8, e, "/switch") or std.mem.eql(u8, e, "endswitch")) {
                    if (stack_depth == 0) return error.ZsxParseError;
                    const top = stack[stack_depth - 1];
                    if (top == 'S') return error.ZsxParseError;
                    if (top != 'c' and top != 'E') return error.ZsxParseError;
                    stack_depth -= 1;
                    level -= 1;
                    try writeFmt(self.a, self.body, "{s}}}\n", .{try self.makeIndent(level)});
                    if (stack_depth == 0 or stack[stack_depth - 1] != 'S') return error.ZsxParseError;
                    stack_depth -= 1;
                    switch_depth -= 1;
                } else return error.ZsxParseError;
            },
        };
        if (stack_depth != 0) return error.ZsxParseError;
        return .{ .next_id = id };
    }
};

pub const BlockOutput = struct { preamble: []const u8, code: []const u8 };

pub fn emitBlockRetained(a: std.mem.Allocator, root: ast.Element, src_key: []const u8, block_index: usize) !BlockOutput {
    var em = Emitter.init(a, src_key, block_index);
    defer em.deinit();
    em.retained = true;
    em.collectCounts(root);
    var body = std.array_list.Managed(u8).init(a);
    em.body = &body;
    _ = try em.emitElement(root, 1, 0, &.{});
    try em.finishPreamble(root);
    const preamble = try em.preamble.toOwnedSlice();
    return .{ .preamble = preamble, .code = try body.toOwnedSlice() };
}

pub fn emitBlock(a: std.mem.Allocator, root: ast.Element, src_key: []const u8, block_index: usize) !BlockOutput {
    var em = Emitter.init(a, src_key, block_index);
    defer em.deinit();
    em.collectCounts(root);
    var body = std.array_list.Managed(u8).init(a);
    em.body = &body;
    _ = try em.emitElement(root, 1, 0, &.{});
    try em.finishPreamble(root);
    const preamble = try em.preamble.toOwnedSlice();
    return .{ .preamble = preamble, .code = try body.toOwnedSlice() };
}

/// `emitBlock` plus `//@zsxmap:<block>:<src_off>` markers. The preprocessor
/// strips them and turns them into VLQ mappings; callers that render goldens
/// or inspect code keep using `emitBlock`.
pub fn emitBlockMapped(a: std.mem.Allocator, root: ast.Element, src_key: []const u8, block_index: usize, src: []const u8) !BlockOutput {
    var em = Emitter.init(a, src_key, block_index);
    defer em.deinit();
    em.src = src;
    em.emit_markers = true;
    em.collectCounts(root);
    var body = std.array_list.Managed(u8).init(a);
    em.body = &body;
    _ = try em.emitElement(root, 1, 0, &.{});
    try em.finishPreamble(root);
    const preamble = try em.preamble.toOwnedSlice();
    return .{ .preamble = preamble, .code = try body.toOwnedSlice() };
}

pub fn emitBlockJoined(a: std.mem.Allocator, root: ast.Element, src_key: []const u8, block_index: usize) ![]const u8 {
    const split = try emitBlock(a, root, src_key, block_index);
    return std.fmt.allocPrint(a, "{s}{s}", .{ split.preamble, split.code });
}
