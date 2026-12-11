//! HTML adapter — emits plain semantic HTML with inline styles.
//!
//! Works with any writer type W that has:
//!     pub fn writeAll(self: *W, bytes: []const u8) !void

const std = @import("std");
const Options = @import("shadcn").UiOptions;
const VariantLayer = @import("shadcn").style.VariantLayer;

/// Atomic-CSS collector (WP 5.9). One hashed class per unique
/// (context, declaration); `stylesheet()` is deterministic (rules sorted by
/// class name) and `filename()` content-hashes it (`zsx-<hash>.css`).
pub const Css = struct {
    a: std.mem.Allocator,
    entries: std.StringHashMap(Entry),
    order: std.array_list.Managed(Entry),
    used_tokens: [10]bool = @splat(false),

    pub const Context = struct {
        suffix: []const u8 = "", // e.g. ":hover", ":nth-child(odd)"
        min_width: u32 = 0, // 0 = no media query
        dark: bool = false,
        group_hover: bool = false,
    };

    const Entry = struct {
        class_name: []const u8,
        ctx: Context,
        decl: []const u8,
    };

    pub fn init(a: std.mem.Allocator) Css {
        return .{
            .a = a,
            .entries = std.StringHashMap(Entry).init(a),
            .order = std.array_list.Managed(Entry).init(a),
        };
    }

    pub fn deinit(self: *Css) void {
        var it = self.entries.iterator();
        while (it.next()) |kv| {
            self.a.free(kv.key_ptr.*);
            self.a.free(kv.value_ptr.class_name);
            self.a.free(kv.value_ptr.ctx.suffix);
            self.a.free(kv.value_ptr.decl);
        }
        self.entries.deinit();
        self.order.deinit();
    }

    pub fn markToken(self: *Css, tok: @import("shadcn").style.ColorToken) void {
        self.used_tokens[@backingInt(tok)] = true;
    }

    /// Register one declaration under a context; returns its atomic class.
    pub fn register(self: *Css, ctx: Context, decl: []const u8) ![]const u8 {
        var key_buf: [512]u8 = undefined;
        const key = std.fmt.bufPrint(&key_buf, "{s}|{d}|{s}|{s}", .{ ctx.suffix, ctx.min_width, if (ctx.dark) "dark" else if (ctx.group_hover) "group" else "", decl }) catch return error.OutOfMemory;
        if (self.entries.get(key)) |existing| return existing.class_name;
        const h = std.hash.Wyhash.hash(0, key);
        var name_buf: [24]u8 = undefined;
        const class_name = try self.a.dupe(u8, std.fmt.bufPrint(&name_buf, "za-{x:0>8}", .{@as(u32, @truncate(h))}) catch unreachable);
        const entry = Entry{
            .class_name = class_name,
            .ctx = .{
                .suffix = try self.a.dupe(u8, ctx.suffix),
                .min_width = ctx.min_width,
                .dark = ctx.dark,
                .group_hover = ctx.group_hover,
            },
            .decl = try self.a.dupe(u8, decl),
        };
        try self.entries.put(try self.a.dupe(u8, key), entry);
        try self.order.append(entry);
        return class_name;
    }

    fn lessThan(_: void, a: Entry, b: Entry) bool {
        return std.mem.lessThan(u8, a.class_name, b.class_name);
    }

    /// The full deterministic stylesheet (token variables first, then rules
    /// sorted by class name). Caller owns the bytes.
    pub fn stylesheet(self: *Css, a: std.mem.Allocator) ![]u8 {
        var out = std.array_list.Managed(u8).init(a);
        errdefer out.deinit();
        const style_mod = @import("shadcn").style;
        var any_token = false;
        for (self.used_tokens) |u| if (u) {
            any_token = true;
        };
        if (any_token) {
            try out.appendSlice(":root{");
            for (self.used_tokens, 0..) |u, i| {
                if (!u) continue;
                const tok: style_mod.ColorToken = @fromBackingInt(@intCast(@as(u8, @intCast(i))));
                const col = style_mod.lightTheme.color(tok);
                try out.print("--zsx-{s}:rgb({d},{d},{d});", .{ @tagName(tok), col.r, col.g, col.b });
            }
            try out.appendSlice("}\n@media (prefers-color-scheme: dark){:root{");
            for (self.used_tokens, 0..) |u, i| {
                if (!u) continue;
                const tok: style_mod.ColorToken = @fromBackingInt(@intCast(@as(u8, @intCast(i))));
                const col = style_mod.darkTheme.color(tok);
                try out.print("--zsx-{s}:rgb({d},{d},{d});", .{ @tagName(tok), col.r, col.g, col.b });
            }
            try out.appendSlice("}}\n");
        }
        const sorted = try self.a.dupe(Entry, self.order.items);
        defer self.a.free(sorted);
        std.mem.sort(Entry, sorted, {}, lessThan);
        for (sorted) |e| {
            if (e.ctx.dark) {
                try out.print("@media (prefers-color-scheme: dark){{.{s}{{{s}}}}}\n", .{ e.class_name, e.decl });
            } else if (e.ctx.min_width != 0) {
                try out.print("@media (min-width:{d}px){{.{s}{{{s}}}}}\n", .{ e.ctx.min_width, e.class_name, e.decl });
            } else if (e.ctx.group_hover) {
                try out.print(".group:hover .{s}{{{s}}}\n", .{ e.class_name, e.decl });
            } else {
                try out.print(".{s}{s}{{{s}}}\n", .{ e.class_name, e.ctx.suffix, e.decl });
            }
        }
        return out.toOwnedSlice();
    }

    /// Content-hashed stylesheet filename: `zsx-<first 12 hex of sha256>.css`.
    pub fn filename(self: *Css, a: std.mem.Allocator) ![]u8 {
        const css = try self.stylesheet(a);
        defer a.free(css);
        var digest: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(css, &digest, .{});
        const hex = try std.fmt.allocPrint(a, "{x}", .{digest});
        defer a.free(hex);
        return std.fmt.allocPrint(a, "zsx-{s}.css", .{hex[0..12]});
    }
};

/// Writer context for atomic mode: forwards writes to `w` and carries the
/// `Css` collector the adapter registers declarations into.
pub fn Output(comptime W: type) type {
    return struct {
        w: *W,
        css: *Css,

        pub fn writeAll(self: *@This(), bytes: []const u8) !void {
            try self.w.writeAll(bytes);
        }
    };
}

const SliceWriter = struct {
    buf: []u8,
    len: usize = 0,

    pub fn writeAll(self: *SliceWriter, bytes: []const u8) !void {
        if (self.len + bytes.len > self.buf.len) return error.NoSpace;
        @memcpy(self.buf[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
    }
};

pub fn Adapter(comptime W: type) type {
    return struct {
        pub const UiOptions = @import("shadcn").UiOptions;
        pub const mergeOptions = @import("shadcn").mergeOptions;
        pub const caps = .{
            .layout_stack = true,
            .layout_row = true,
            .content_text = true,
            .content_divider = true,
            .input_button = true,
            .input_text_entry = true,
            .input_textarea = true,
            .input_checkbox = true,
            .input_slider = true,
            .input_toggle = true,
            .feedback_progress = true,
            .feedback_skeleton = true,
        };
        pub const Box = struct {
            w: *W,
            pub fn end(self: Box) void {
                writeRaw(self.w, "</div>");
            }
        };

        pub fn column(c: *W, opts: Options) Box {
            openBlock(c, "flex flex-col", opts);
            return .{ .w = c };
        }

        pub fn row(c: *W, opts: Options) Box {
            openBlock(c, "flex flex-row", opts);
            return .{ .w = c };
        }

        pub fn text(c: *W, str: []const u8, opts: Options) void {
            openInline(c, "span", opts);
            writeEscaped(c, str);
            writeRaw(c, "</span>");
        }

        pub fn button(c: *W, title: []const u8, opts: Options) bool {
            openInline(c, "button", opts);
            writeEscaped(c, title);
            writeRaw(c, "</button>");
            return false;
        }

        pub fn textEntry(c: *W, buffer: []u8, opts: Options) void {
            writeRaw(c, "<input type=\"text\"");
            writePlaceholder(c, opts);
            writeInputValue(c, buffer);
            writeRaw(c, ">");
        }

        pub fn textArea(c: *W, buffer: []u8, opts: Options) void {
            writeRaw(c, "<textarea");
            writePlaceholder(c, opts);
            writeRaw(c, ">");
            const n = std.mem.indexOfScalar(u8, buffer, 0) orelse buffer.len;
            if (n > 0) writeEscaped(c, buffer[0..n]);
            writeRaw(c, "</textarea>");
        }

        pub fn checkbox(c: *W, title: []const u8, value: *bool, opts: Options) bool {
            _ = opts;
            writeRaw(c, "<label><input type=\"checkbox\"");
            if (value.*) writeRaw(c, " checked");
            writeRaw(c, ">");
            writeEscaped(c, title);
            writeRaw(c, "</label>");
            return false;
        }

        pub fn progress(c: *W, value: f32, opts: Options) void {
            _ = opts;
            const clamped: f32 = if (value < 0.0) 0.0 else if (value > 1.0) 1.0 else value;
            const pct: u32 = @intFromFloat(clamped * 100.0);
            var buf: [64]u8 = undefined;
            const s = std.fmt.bufPrint(&buf, "<progress value=\"{d}\" max=\"100\"></progress>", .{pct}) catch return;
            writeRaw(c, s);
        }

        pub fn divider(c: *W, opts: Options) void {
            _ = opts;
            writeRaw(c, "<hr>");
        }

        pub fn slider(c: *W, value: *f32, opts: Options) bool {
            _ = opts;
            var buf: [96]u8 = undefined;
            const s = std.fmt.bufPrint(&buf, "<input type=\"range\" min=\"0\" max=\"1\" step=\"0.01\" value=\"{d:.2}\">", .{value.*}) catch return false;
            writeRaw(c, s);
            return false;
        }

        pub fn toggle(c: *W, label: []const u8, value: *bool, opts: Options) bool {
            _ = opts;
            writeRaw(c, "<label><input type=\"checkbox\" role=\"switch\"");
            if (value.*) writeRaw(c, " checked");
            writeRaw(c, ">");
            writeEscaped(c, label);
            writeRaw(c, "</label>");
            return false;
        }

        pub fn skeleton(c: *W, opts: Options) void {
            writeRaw(c, "<div class=\"skeleton\"");
            var style_started = false;
            if (opts.width) |w| {
                if (w.pxValue()) |wv| {
                    const w_px: u32 = @intFromFloat(wv);
                    var buf: [32]u8 = undefined;
                    const part = std.fmt.bufPrint(&buf, " style=\"width:{d}px", .{w_px}) catch "";
                    writeRaw(c, part);
                    style_started = true;
                }
            }
            if (opts.height) |h| {
                if (h.pxValue()) |hv| {
                    const h_px: u32 = @intFromFloat(hv);
                    if (style_started) {
                        var buf: [32]u8 = undefined;
                        const part = std.fmt.bufPrint(&buf, ";height:{d}px", .{h_px}) catch "";
                        writeRaw(c, part);
                    }
                }
            }
            if (style_started) writeRaw(c, "\"");
            writeRaw(c, "></div>");
        }

        fn atomicCtx(kind: @import("shadcn").style.VariantKind) Css.Context {
            return switch (kind) {
                .hover => .{ .suffix = ":hover" },
                .focus => .{ .suffix = ":focus" },
                .active => .{ .suffix = ":active" },
                .disabled => .{ .suffix = ":disabled" },
                .focus_within => .{ .suffix = ":focus-within" },
                .group_hover => .{ .group_hover = true },
                .dark => .{ .dark = true },
                .sm => .{ .min_width = 640 },
                .md => .{ .min_width = 768 },
                .lg => .{ .min_width = 1024 },
                .xl => .{ .min_width = 1280 },
                .first => .{ .suffix = ":first-child" },
                .last => .{ .suffix = ":last-child" },
                .odd => .{ .suffix = ":nth-child(odd)" },
                .even => .{ .suffix = ":nth-child(even)" },
            };
        }

        fn writeAtomicTag(c: *W, tag: []const u8, opts: Options, block_dir: ?[]const u8) void {
            var classes_buf: [4096]u8 = undefined;
            var clen: usize = 0;
            const addClass = struct {
                fn f(buf: []u8, len_ptr: *usize, name: []const u8) void {
                    if (len_ptr.* != 0) {
                        buf[len_ptr.*] = ' ';
                        len_ptr.* += 1;
                    }
                    @memcpy(buf[len_ptr.*..][0..name.len], name);
                    len_ptr.* += name.len;
                }
            }.f;
            const reg = struct {
                fn f(c_: *W, ctx: Css.Context, decl: []const u8) ?[]const u8 {
                    return c_.css.register(ctx, decl) catch null;
                }
            }.f;
            if (block_dir) |dir| {
                if (reg(c, .{}, "display:flex")) |cn| addClass(&classes_buf, &clen, cn);
                const fd = if (std.mem.eql(u8, dir, "column")) "flex-direction:column" else "flex-direction:row";
                if (reg(c, .{}, fd)) |cn| addClass(&classes_buf, &clen, cn);
                if (opts.gap) |g| {
                    var b: [64]u8 = undefined;
                    const decl = std.fmt.bufPrint(&b, "gap:{d}px", .{@as(u32, @intFromFloat(g))}) catch "";
                    if (reg(c, .{}, decl)) |cn| addClass(&classes_buf, &clen, cn);
                }
            }
            if (opts.group) addClass(&classes_buf, &clen, "group");
            // Reuse the legacy inline-style builder as the declaration source.
            var tmp_buf: [1024]u8 = undefined;
            var tmp = SliceWriter{ .buf = &tmp_buf };
            writeInlineStyle(&tmp, opts);
            const captured = tmp.buf[0..tmp.len];
            if (std.mem.indexOfScalar(u8, captured, '"')) |q1| {
                if (std.mem.lastIndexOfScalar(u8, captured, '"')) |q2| {
                    if (q2 > q1 + 1) {
                        var it = std.mem.splitScalar(u8, captured[q1 + 1 .. q2], ';');
                        while (it.next()) |decl| {
                            if (decl.len == 0) continue;
                            if (reg(c, .{}, decl)) |cn| addClass(&classes_buf, &clen, cn);
                        }
                    }
                }
            }
            if (opts.padding) |pad| {
                var b: [96]u8 = undefined;
                const decl = std.fmt.bufPrint(&b, "padding:{d}px {d}px", .{ @as(u32, @intFromFloat(pad.y)), @as(u32, @intFromFloat(pad.x)) }) catch "";
                if (reg(c, .{}, decl)) |cn| addClass(&classes_buf, &clen, cn);
            }
            if (opts.color_fill_token) |t| c.css.markToken(t);
            if (opts.color_text_token) |t| c.css.markToken(t);
            if (opts.border_color_token) |t| c.css.markToken(t);
            for (opts.variants) |layer| {
                if (layer.background_token) |t| c.css.markToken(t);
                if (layer.foreground_token) |t| c.css.markToken(t);
                if (layer.border_color_token) |t| c.css.markToken(t);
                var decl_buf: [512]u8 = undefined;
                const decls = layerDecls(layer, &decl_buf);
                var it = std.mem.splitScalar(u8, decls, ';');
                while (it.next()) |decl| {
                    if (decl.len == 0) continue;
                    if (reg(c, atomicCtx(layer.kind), decl)) |cn| addClass(&classes_buf, &clen, cn);
                }
            }
            writeRaw(c, "<");
            writeRaw(c, tag);
            if (clen != 0) {
                writeRaw(c, " class=\"");
                writeRaw(c, classes_buf[0..clen]);
                writeRaw(c, "\"");
            }
            writeDataId(c, opts);
            writeRaw(c, ">");
        }

        fn openBlock(c: *W, comptime classes: []const u8, opts: Options) void {
            if (comptime @hasField(W, "css")) {
                writeAtomicTag(c, "div", opts, if (comptime std.mem.eql(u8, classes, "flex flex-col")) "column" else "row");
                return;
            }
            writeVariantStyles(c, opts);
            writeTokenVars(c, opts);
            writeRaw(c, "<div class=\"");
            writeRaw(c, classes);
            writeVariantClasses(c, opts, false);
            writeRaw(c, "\"");
            writeInlineStyle(c, opts);
            writeDataId(c, opts);
            writeRaw(c, ">");
        }

        fn openInline(c: *W, comptime tag: []const u8, opts: Options) void {
            if (comptime @hasField(W, "css")) {
                writeAtomicTag(c, tag, opts, null);
                return;
            }
            writeVariantStyles(c, opts);
            writeTokenVars(c, opts);
            writeRaw(c, "<");
            writeRaw(c, tag);
            if (opts.group or opts.variants.len != 0) {
                writeRaw(c, " class=\"");
                writeVariantClasses(c, opts, true);
                writeRaw(c, "\"");
            }
            writeInlineStyle(c, opts);
            writeDataId(c, opts);
            writeRaw(c, ">");
        }

        /// Deterministic variant class name from the layer's content hash
        /// (stateless: no counters, repeated rules are harmless duplicates).
        fn layerDecls(layer: VariantLayer, decl_buf: []u8) []const u8 {
            var dlen: usize = 0;
            const emit = struct {
                fn f(out_buf: []u8, len_ptr: *usize, comptime fmt: []const u8, args: anytype) void {
                    const part = std.fmt.bufPrint(out_buf[len_ptr.*..], fmt, args) catch return;
                    len_ptr.* += part.len;
                }
            }.f;
            if (layer.background_token) |t| emit(decl_buf, &dlen, "background:var(--zsx-{s});", .{@tagName(t)}) else if (layer.background) |cf| emit(decl_buf, &dlen, "background:rgb({d},{d},{d});", .{ cf.r, cf.g, cf.b });
            if (layer.foreground_token) |t| emit(decl_buf, &dlen, "color:var(--zsx-{s});", .{@tagName(t)}) else if (layer.foreground) |ct| emit(decl_buf, &dlen, "color:rgb({d},{d},{d});", .{ ct.r, ct.g, ct.b });
            if (layer.opacity) |o| emit(decl_buf, &dlen, "opacity:{d};", .{o});
            if (layer.border_width) |bw| {
                if (layer.border_color_token) |t| {
                    emit(decl_buf, &dlen, "border:{d}px solid var(--zsx-{s});", .{ @as(u32, @intFromFloat(bw)), @tagName(t) });
                } else if (layer.border_color) |bc| emit(decl_buf, &dlen, "border:{d}px solid rgb({d},{d},{d});", .{ @as(u32, @intFromFloat(bw)), bc.r, bc.g, bc.b });
            }
            if (layer.radius) |r| emit(decl_buf, &dlen, "border-radius:{d}px;", .{@as(u32, @intFromFloat(r))});
            if (layer.font_size) |fs| emit(decl_buf, &dlen, "font-size:{d}px;", .{@as(u32, @intFromFloat(fs))});
            if (layer.font_weight) |fw| emit(decl_buf, &dlen, "font-weight:{d};", .{switch (fw) {
                .regular => @as(u32, 400),
                .medium => 500,
                .semibold => 600,
                .bold => 700,
            }});
            if (layer.shadow) |sh| emit(decl_buf, &dlen, "box-shadow:0 {d}px {d}px {d}px rgba(0,0,0,{d});", .{ @as(i32, @intFromFloat(sh.offset_y)), @as(u32, @intFromFloat(sh.blur)), @as(i32, @intFromFloat(sh.spread)), @as(f32, @floatFromInt(sh.alpha)) / 255.0 });
            return decl_buf[0..dlen];
        }

        fn variantClassName(layer: VariantLayer, buf: []u8) []const u8 {
            var decl_buf: [512]u8 = undefined;
            const decls = layerDecls(layer, &decl_buf);
            var seed: [1024]u8 = undefined;
            const seed_text = std.fmt.bufPrint(&seed, "{s}|{s}", .{ @tagName(layer.kind), decls }) catch "";
            const h = std.hash.Wyhash.hash(0, seed_text);
            return std.fmt.bufPrint(buf, "zv-{x:0>16}", .{h}) catch "zv-0";
        }

        fn writeVariantClasses(c: *W, opts: Options, first: bool) void {
            var wrote_any = false;
            if (opts.group) {
                if (!first) writeRaw(c, " ");
                writeRaw(c, "group");
                wrote_any = true;
            }
            for (opts.variants) |layer| {
                var buf: [32]u8 = undefined;
                if (wrote_any or !first) writeRaw(c, " ");
                writeRaw(c, variantClassName(layer, &buf));
                wrote_any = true;
            }
        }

        fn writeTokenVars(c: *W, opts: Options) void {
            var used: [10]bool = @splat(false);
            const mark = struct {
                fn f(flags: *[10]bool, tok: ?@import("shadcn").style.ColorToken) void {
                    if (tok) |t| flags[@backingInt(t)] = true;
                }
            }.f;
            mark(&used, opts.color_fill_token);
            mark(&used, opts.color_text_token);
            mark(&used, opts.border_color_token);
            for (opts.variants) |layer| {
                mark(&used, layer.background_token);
                mark(&used, layer.foreground_token);
                mark(&used, layer.border_color_token);
            }
            var any = false;
            for (used) |u| if (u) {
                any = true;
            };
            if (!any) return;
            const style_mod = @import("shadcn").style;
            const light = style_mod.lightTheme;
            const dark = style_mod.darkTheme;
            writeRaw(c, "<style>:root{");
            for (used, 0..) |u, i| {
                if (!u) continue;
                const tok: style_mod.ColorToken = @fromBackingInt(@intCast(i));
                const col = light.color(tok);
                var buf: [64]u8 = undefined;
                const part = std.fmt.bufPrint(&buf, "--zsx-{s}:rgb({d},{d},{d});", .{ @tagName(tok), col.r, col.g, col.b }) catch "";
                writeRaw(c, part);
            }
            writeRaw(c, "}@media (prefers-color-scheme: dark){:root{");
            for (used, 0..) |u, i| {
                if (!u) continue;
                const tok: style_mod.ColorToken = @fromBackingInt(@intCast(i));
                const col = dark.color(tok);
                var buf: [64]u8 = undefined;
                const part = std.fmt.bufPrint(&buf, "--zsx-{s}:rgb({d},{d},{d});", .{ @tagName(tok), col.r, col.g, col.b }) catch "";
                writeRaw(c, part);
            }
            writeRaw(c, "}}</style>");
        }

        fn writeVariantStyles(c: *W, opts: Options) void {
            if (opts.variants.len == 0) return;
            writeRaw(c, "<style>");
            for (opts.variants) |layer| {
                var name_buf: [32]u8 = undefined;
                const name = variantClassName(layer, &name_buf);
                var decl_buf: [512]u8 = undefined;
                const decls = layerDecls(layer, &decl_buf);
                _ = &decl_buf;

                var rule_buf: [1024]u8 = undefined;
                const rule: []const u8 = switch (layer.kind) {
                    .hover => std.fmt.bufPrint(&rule_buf, ".{s}:hover{{{s}}}", .{ name, decls }) catch "",
                    .focus => std.fmt.bufPrint(&rule_buf, ".{s}:focus{{{s}}}", .{ name, decls }) catch "",
                    .active => std.fmt.bufPrint(&rule_buf, ".{s}:active{{{s}}}", .{ name, decls }) catch "",
                    .disabled => std.fmt.bufPrint(&rule_buf, ".{s}:disabled{{{s}}}", .{ name, decls }) catch "",
                    .focus_within => std.fmt.bufPrint(&rule_buf, ".{s}:focus-within{{{s}}}", .{ name, decls }) catch "",
                    .group_hover => std.fmt.bufPrint(&rule_buf, ".group:hover .{s}{{{s}}}", .{ name, decls }) catch "",
                    .dark => std.fmt.bufPrint(&rule_buf, "@media (prefers-color-scheme: dark){{.{s}{{{s}}}}}", .{ name, decls }) catch "",
                    .sm => std.fmt.bufPrint(&rule_buf, "@media (min-width:640px){{.{s}{{{s}}}}}", .{ name, decls }) catch "",
                    .md => std.fmt.bufPrint(&rule_buf, "@media (min-width:768px){{.{s}{{{s}}}}}", .{ name, decls }) catch "",
                    .lg => std.fmt.bufPrint(&rule_buf, "@media (min-width:1024px){{.{s}{{{s}}}}}", .{ name, decls }) catch "",
                    .xl => std.fmt.bufPrint(&rule_buf, "@media (min-width:1280px){{.{s}{{{s}}}}}", .{ name, decls }) catch "",
                    .first => std.fmt.bufPrint(&rule_buf, ".{s}:first-child{{{s}}}", .{ name, decls }) catch "",
                    .last => std.fmt.bufPrint(&rule_buf, ".{s}:last-child{{{s}}}", .{ name, decls }) catch "",
                    .odd => std.fmt.bufPrint(&rule_buf, ".{s}:nth-child(odd){{{s}}}", .{ name, decls }) catch "",
                    .even => std.fmt.bufPrint(&rule_buf, ".{s}:nth-child(even){{{s}}}", .{ name, decls }) catch "",
                };
                writeRaw(c, rule);
            }
            writeRaw(c, "</style>");
        }

        fn writeInlineStyle(c: anytype, opts: Options) void {
            var buf: [1024]u8 = undefined;
            var len: usize = 0;
            var started = false;
            const emit = struct {
                fn f(out_buf: []u8, len_ptr: *usize, started_ptr: *bool, comptime fmt: []const u8, args: anytype) void {
                    const part = std.fmt.bufPrint(out_buf[len_ptr.*..], fmt, args) catch return;
                    len_ptr.* += part.len;
                    started_ptr.* = true;
                }
            }.f;
            if (opts.color_fill_token) |t| {
                emit(&buf, &len, &started, "background:var(--zsx-{s});", .{@tagName(t)});
            } else if (opts.color_fill) |cf| emit(&buf, &len, &started, "background:rgb({d},{d},{d});", .{ cf.r, cf.g, cf.b });
            if (opts.color_text_token) |t| {
                emit(&buf, &len, &started, "color:var(--zsx-{s});", .{@tagName(t)});
            } else if (opts.color_text) |ct| emit(&buf, &len, &started, "color:rgb({d},{d},{d});", .{ ct.r, ct.g, ct.b });
            if (opts.font_family) |ff| {
                // Audit F2: font stacks can be attacker-influenced (theme
                // files, app data). Emit only a safe charset so the value
                // can never break out of the style attribute or inject
                // extra declarations into atomic-CSS rules.
                var clean: [256]u8 = undefined;
                var clen: usize = 0;
                for (ff) |ch| {
                    const ok = std.ascii.isAlphanumeric(ch) or ch == ' ' or ch == '-' or ch == '_' or ch == ',' or ch == '\'' or ch == '(' or ch == ')';
                    if (ok and clen < clean.len) {
                        clean[clen] = ch;
                        clen += 1;
                    }
                }
                if (clen > 0) emit(&buf, &len, &started, "font-family:{s};", .{clean[0..clen]});
            }
            if (opts.font_size) |fs| emit(&buf, &len, &started, "font-size:{d}px;", .{@as(u32, @intFromFloat(fs))});
            if (opts.margin) |m| emit(&buf, &len, &started, "margin:{d}px {d}px;", .{ @as(u32, @intFromFloat(m.y)), @as(u32, @intFromFloat(m.x)) });
            if (opts.width) |w| emitSize(&buf, &len, &started, "width", w);
            if (opts.height) |h| emitSize(&buf, &len, &started, "height", h);
            if (opts.min_width) |v| emitSize(&buf, &len, &started, "min-width", v);
            if (opts.max_width) |v| emitSize(&buf, &len, &started, "max-width", v);
            if (opts.min_height) |v| emitSize(&buf, &len, &started, "min-height", v);
            if (opts.max_height) |v| emitSize(&buf, &len, &started, "max-height", v);
            if (opts.opacity) |o| emit(&buf, &len, &started, "opacity:{d};", .{o});
            if (opts.border_width) |bw| {
                if (opts.border_color_token) |t| {
                    emit(&buf, &len, &started, "border:{d}px solid var(--zsx-{s});", .{ @as(u32, @intFromFloat(bw)), @tagName(t) });
                } else if (opts.border_color) |bc| {
                    emit(&buf, &len, &started, "border:{d}px solid rgb({d},{d},{d});", .{ @as(u32, @intFromFloat(bw)), bc.r, bc.g, bc.b });
                } else {
                    emit(&buf, &len, &started, "border:{d}px solid;", .{@as(u32, @intFromFloat(bw))});
                }
            }
            if (opts.shadow) |sh| emit(&buf, &len, &started, "box-shadow:0 {d}px {d}px {d}px rgba(0,0,0,{d});", .{ @as(i32, @intFromFloat(sh.offset_y)), @as(u32, @intFromFloat(sh.blur)), @as(i32, @intFromFloat(sh.spread)), @as(f32, @floatFromInt(sh.alpha)) / 255.0 });
            if (opts.overflow) |o| emit(&buf, &len, &started, "overflow:{s};", .{@tagName(o)});
            if (opts.overflow_x) |o| emit(&buf, &len, &started, "overflow-x:{s};", .{@tagName(o)});
            if (opts.overflow_y) |o| emit(&buf, &len, &started, "overflow-y:{s};", .{@tagName(o)});
            if (opts.position) |pos| if (pos != .static) emit(&buf, &len, &started, "position:{s};", .{@tagName(pos)});
            if (opts.top) |v| emit(&buf, &len, &started, "top:{d}px;", .{@as(u32, @intFromFloat(v))});
            if (opts.right) |v| emit(&buf, &len, &started, "right:{d}px;", .{@as(u32, @intFromFloat(v))});
            if (opts.bottom) |v| emit(&buf, &len, &started, "bottom:{d}px;", .{@as(u32, @intFromFloat(v))});
            if (opts.left) |v| emit(&buf, &len, &started, "left:{d}px;", .{@as(u32, @intFromFloat(v))});
            if (opts.z_index) |z| emit(&buf, &len, &started, "z-index:{d};", .{z});
            if (opts.align_items) |a| emit(&buf, &len, &started, "align-items:{s};", .{@tagName(a)});
            if (opts.justify_content) |j| emit(&buf, &len, &started, "justify-content:{s};", .{switch (j) {
                .start => "flex-start",
                .center => "center",
                .end => "flex-end",
                .space_between => "space-between",
                .space_around => "space-around",
            }});
            if (started) {
                writeRaw(c, " style=\"");
                writeRaw(c, buf[0..len]);
                writeRaw(c, "\"");
            }
        }

        fn emitSize(buf: []u8, len: *usize, started: *bool, comptime prop: []const u8, v: @import("shadcn").style.Size) void {
            switch (v) {
                .px => |px| {
                    const part = std.fmt.bufPrint(buf[len.*..], "{s}:{d}px;", .{ prop, @as(u32, @intFromFloat(px)) }) catch return;
                    len.* += part.len;
                    started.* = true;
                },
                .percent => |pct| {
                    const part = std.fmt.bufPrint(buf[len.*..], "{s}:{d}%;", .{ prop, pct }) catch return;
                    len.* += part.len;
                    started.* = true;
                },
                .auto => {},
            }
        }

        fn writeDataId(c: *W, opts: Options) void {
            if (opts.id_extra) |id| writeId(c, id);
        }

        fn writeId(c: *W, id: usize) void {
            var buf: [32]u8 = undefined;
            const part = std.fmt.bufPrint(&buf, " data-id=\"{d}\"", .{id}) catch return;
            writeRaw(c, part);
        }

        fn writePlaceholder(c: *W, opts: Options) void {
            if (opts.placeholder) |ph| writeAttr(c, " placeholder=\"", ph);
        }

        fn writeAttr(c: *W, comptime prefix: []const u8, value: []const u8) void {
            writeRaw(c, prefix);
            writeEscaped(c, value);
            writeRaw(c, "\"");
        }

        fn writeInputValue(c: *W, buffer: []u8) void {
            const n = std.mem.indexOfScalar(u8, buffer, 0) orelse buffer.len;
            if (n > 0) {
                writeRaw(c, " value=\"");
                writeEscaped(c, buffer[0..n]);
                writeRaw(c, "\"");
            }
        }

        fn writeRaw(c: anytype, s: []const u8) void {
            c.writeAll(s) catch {};
        }

        fn writeEscaped(c: *W, s: []const u8) void {
            for (s) |ch| {
                switch (ch) {
                    '<' => writeRaw(c, "&lt;"),
                    '>' => writeRaw(c, "&gt;"),
                    '&' => writeRaw(c, "&amp;"),
                    '"' => writeRaw(c, "&quot;"),
                    else => writeRaw(c, &[_]u8{ch}),
                }
            }
        }
    };
}

pub const TestWriter = struct {
    buf: [16384]u8 = undefined,
    len: usize = 0,

    pub fn writeAll(self: *@This(), s: []const u8) !void {
        if (self.len + s.len > self.buf.len) return error.NoSpace;
        @memcpy(self.buf[self.len..][0..s.len], s);
        self.len += s.len;
    }

    pub fn output(self: *@This()) []const u8 {
        return self.buf[0..self.len];
    }
};

test "html adapter: text escapes dangerous chars" {
    const A = Adapter(TestWriter);
    var c: TestWriter = .{};
    A.text(&c, "a<b>&c", .{});
    try std.testing.expect(std.mem.indexOf(u8, c.output(), "a&lt;b&gt;&amp;c") != null);
}

test "html adapter: button renders with closing tag" {
    const A = Adapter(TestWriter);
    var c: TestWriter = .{};
    _ = A.button(&c, "Save", .{});
    try std.testing.expect(std.mem.indexOf(u8, c.output(), "<button>Save</button>") != null);
}

test "html adapter: column wraps children in div" {
    const A = Adapter(TestWriter);
    var c: TestWriter = .{};
    const b = A.column(&c, .{});
    A.text(&c, "hi", .{});
    b.end();
    const out = c.output();
    try std.testing.expect(std.mem.indexOf(u8, out, "flex flex-col") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "<span>hi</span>") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "</div>") != null);
}

test "html adapter: WP 5.4 utilities emit CSS" {
    const A = Adapter(TestWriter);
    var c: TestWriter = .{};
    _ = A.button(&c, "Go", .{
        .margin = .{ .x = 8, .y = 4, .w = 8, .h = 4 },
        .opacity = 0.5,
        .border_width = 2,
        .border_color = .{ .r = 239, .g = 68, .b = 68 },
        .min_width = .{ .px = 96 },
        .overflow = .hidden,
    });
    const out = c.output();
    try std.testing.expect(std.mem.indexOf(u8, out, "margin:4px 8px;") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "opacity:0.5;") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "border:2px solid rgb(239,68,68);") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "min-width:96px;") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "overflow:hidden;") != null);
}

test "html adapter: variants emit hashed classes and CSS rules" {
    const A = Adapter(TestWriter);
    var c: TestWriter = .{};
    _ = A.button(&c, "Go", .{
        .color_fill = .{ .r = 59, .g = 130, .b = 246 },
        .variants = &.{
            .{ .kind = .hover, .background = .{ .r = 37, .g = 99, .b = 235 } },
            .{ .kind = .dark, .background = .{ .r = 15, .g = 23, .b = 42 } },
            .{ .kind = .sm, .opacity = 0.75 },
        },
    });
    const out = c.output();
    try std.testing.expect(std.mem.indexOf(u8, out, ":hover{background:rgb(37,99,235);}") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "@media (prefers-color-scheme: dark)") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "@media (min-width:640px)") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "zv-") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "<button class=\"zv-") != null);
}

test "html adapter: theme tokens emit CSS vars with dark overrides" {
    const A = Adapter(TestWriter);
    var c: TestWriter = .{};
    _ = A.button(&c, "Go", .{ .color_fill_token = .primary, .color_text_token = .foreground });
    const out = c.output();
    try std.testing.expect(std.mem.indexOf(u8, out, "background:var(--zsx-primary);") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "color:var(--zsx-foreground);") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "--zsx-primary:rgb(59,130,246);") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "@media (prefers-color-scheme: dark){:root{--zsx-primary:rgb(95,153,248);") != null);
}

test "html atomic: repeated styles dedupe into one stylesheet (WP 5.9)" {
    const Out = Output(TestWriter);
    const A = Adapter(Out);
    var w: TestWriter = .{};
    var css = Css.init(std.testing.allocator);
    defer css.deinit();
    var out = Out{ .w = &w, .css = &css };
    const opts = Options{
        .color_fill = .{ .r = 59, .g = 130, .b = 246 },
        .color_text = .{ .r = 255, .g = 255, .b = 255 },
        .padding = .{ .x = 16, .y = 8, .w = 16, .h = 8 },
        .radius = 6,
    };
    var i: usize = 0;
    while (i < 40) : (i += 1) _ = A.button(&out, "Go", opts);

    const html = w.output();
    try std.testing.expect(std.mem.indexOf(u8, html, "style=") == null);
    try std.testing.expect(std.mem.indexOf(u8, html, "class=\"za-") != null);
    // All forty buttons share the same class list.
    try std.testing.expectEqual(@as(usize, 40), std.mem.count(u8, html, "class=\""));

    const sheet = try css.stylesheet(std.testing.allocator);
    defer std.testing.allocator.free(sheet);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, sheet, "background:rgb(59,130,246)"));
    try std.testing.expect(std.mem.indexOf(u8, sheet, "padding:8px 16px") != null);

    const name1 = try css.filename(std.testing.allocator);
    defer std.testing.allocator.free(name1);
    try std.testing.expect(std.mem.startsWith(u8, name1, "zsx-"));
    try std.testing.expect(std.mem.endsWith(u8, name1, ".css"));
    try std.testing.expectEqual(@as(usize, 20), name1.len);

    // Determinism: same filename on a second identical render.
    var w2: TestWriter = .{};
    var css2 = Css.init(std.testing.allocator);
    defer css2.deinit();
    var out2 = Out{ .w = &w2, .css = &css2 };
    i = 0;
    while (i < 40) : (i += 1) _ = A.button(&out2, "Go", opts);
    const name2 = try css2.filename(std.testing.allocator);
    defer std.testing.allocator.free(name2);
    try std.testing.expectEqualStrings(name1, name2);
    try std.testing.expectEqualStrings(html, w2.output());

    // Size: atomic html + one stylesheet beats 10 inline style attributes.
    var legacy: TestWriter = .{};
    const L = Adapter(TestWriter);
    i = 0;
    while (i < 40) : (i += 1) _ = L.button(&legacy, "Go", opts);
    try std.testing.expect(html.len + sheet.len < legacy.output().len);
}

test "html adapter: attribute values cannot break out (XSS suite, WP 7.3)" {
    const A = Adapter(TestWriter);
    var c: TestWriter = .{};
    var buf: [64]u8 = undefined;
    @memset(&buf, 0);
    @memcpy(buf[0..5], "a\"b<c");
    A.textEntry(&c, &buf, .{ .placeholder = "\" onmouseover=\"alert(1)" });
    const out = c.output();
    try std.testing.expect(std.mem.indexOf(u8, out, "\" onmouseover=") == null);
    // Audit F2: font_family flows into style="..." / atomic CSS raw —
    // breakout characters must be stripped at the adapter boundary.
    var c2: TestWriter = .{};
    A.text(&c2, "Hi", .{ .font_family = "x\" onmouseover=\"alert(1);background:url(javascript:1)" });
    const out2 = c2.output();
    try std.testing.expect(std.mem.indexOf(u8, out2, "\" onmouseover=") == null);
    try std.testing.expect(std.mem.indexOf(u8, out2, "javascript:") == null);
    try std.testing.expect(std.mem.indexOf(u8, out2, "font-family:x") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "&quot;") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "<script") == null);
}

/// Extract `data-id` values in document order (WP 7.6 hydration anchors).
/// Used to verify SSR output hydrates against the expected ID set.
pub fn extractIds(a: std.mem.Allocator, html: []const u8) ![]usize {
    var out = std.array_list.Managed(usize).init(a);
    errdefer out.deinit();
    var rest = html;
    while (std.mem.indexOf(u8, rest, "data-id=\"")) |at| {
        rest = rest[at + "data-id=\"".len ..];
        const end = std.mem.indexOfScalar(u8, rest, '"') orelse break;
        const v = std.fmt.parseInt(usize, rest[0..end], 10) catch continue;
        try out.append(v);
        rest = rest[end..];
    }
    return out.toOwnedSlice();
}

/// True when `html` carries exactly `expected` data-ids, in order.
pub fn hydrateCheck(a: std.mem.Allocator, html: []const u8, expected: []const usize) bool {
    const got = extractIds(a, html) catch return false;
    defer a.free(got);
    if (got.len != expected.len) return false;
    for (got, expected) |g, e| {
        if (g != e) return false;
    }
    return true;
}

test "html hydration: data-id anchors round-trip and detect mismatch (WP 7.6)" {
    const A = Adapter(TestWriter);
    var c: TestWriter = .{};
    const col = A.column(&c, .{ .id_extra = 11 });
    _ = A.button(&c, "Go", .{ .id_extra = 42 });
    col.end();
    const out = c.output();
    try std.testing.expect(hydrateCheck(std.testing.allocator, out, &.{ 11, 42 }));
    try std.testing.expect(!hydrateCheck(std.testing.allocator, out, &.{ 11, 43 }));
    try std.testing.expect(!hydrateCheck(std.testing.allocator, out, &.{ 42, 11 }));
}
