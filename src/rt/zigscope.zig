//! Lexical-scope tracker for the Zig side of a `.zsx` file (M2 WP 2.7).
//!
//! Expression-position `zsx!{…}` needs to capture locals from the surrounding
//! Zig function so the generated view value can be rendered later. Rather than
//! guessing from identifiers, we tokenize the (block-masked) Zig source and
//! follow brace scopes, function parameters, `const`/`var` declarations and
//! `for`/`if`/`while`/`switch` payloads. At a byte offset this yields the set
//! of *local* names in scope; container-level declarations are excluded
//! because they are visible at the use site anyway.
//!
//! This is a lexical approximation of Zig's scope rules, not a type checker:
//! it is used only to decide which locals to store in the generated capture
//! struct, and a wrong extra capture is rejected by the Zig compiler.

const std = @import("std");

const Scope = struct {
    names: std.array_list.Managed([]const u8),
};

pub const Tracker = struct {
    a: std.mem.Allocator,
    src: [:0]const u8,
    tok: std.zig.Tokenizer,
    scopes: std.array_list.Managed(Scope),
    /// Names to install in the next `{` scope (function params / payloads).
    next: std.array_list.Managed([]const u8),
    peek: ?std.zig.Token = null,

    // Declarations.
    decl: enum { none, first, next, skip } = .none,
    decl_depth: usize = 0,

    // Function header.
    in_fn_header: bool = false,
    fn_depth: usize = 0,
    fn_expect_param: bool = false,

    // Loop/if payload.
    await_payload: bool = false,
    in_payload: bool = false,

    pub fn init(a: std.mem.Allocator, masked: [:0]const u8) !Tracker {
        var scopes = std.array_list.Managed(Scope).init(a);
        try scopes.append(.{ .names = std.array_list.Managed([]const u8).init(a) });
        return .{
            .a = a,
            .src = masked,
            .tok = std.zig.Tokenizer.init(masked),
            .scopes = scopes,
            .next = std.array_list.Managed([]const u8).init(a),
        };
    }

    fn addName(self: *Tracker, list: *std.array_list.Managed([]const u8), name: []const u8) !void {
        for (list.items) |n| if (std.mem.eql(u8, n, name)) return;
        try list.append(try self.a.dupe(u8, name));
    }

    fn pushScope(self: *Tracker) !void {
        var s = Scope{ .names = std.array_list.Managed([]const u8).init(self.a) };
        for (self.next.items) |n| try self.addName(&s.names, n);
        self.next.clearRetainingCapacity();
        try self.scopes.append(s);
    }

    fn popScope(self: *Tracker) void {
        if (self.scopes.items.len > 1) _ = self.scopes.pop();
    }

    fn text(self: *Tracker, t: std.zig.Token) []const u8 {
        return self.src[t.loc.start..t.loc.end];
    }

    fn process(self: *Tracker, t: std.zig.Token) !void {
        const top = &self.scopes.items[self.scopes.items.len - 1];
        switch (t.tag) {
            .keyword_fn => {
                self.in_fn_header = true;
                self.fn_depth = 0;
                self.fn_expect_param = false;
            },
            .keyword_const, .keyword_var => {
                // `*const T` in a parameter/type is not a declaration, and a
                // nested `const` inside an initializer's struct body is already
                // tracked by its own pushed scope.
                if (!self.in_fn_header and self.decl == .none) {
                    self.decl = .first;
                    self.decl_depth = 0;
                }
            },
            .keyword_for, .keyword_while, .keyword_if, .keyword_switch, .keyword_catch => {
                self.await_payload = true;
            },
            .l_paren => {
                if (self.in_fn_header) {
                    self.fn_depth += 1;
                    if (self.fn_depth == 1) self.fn_expect_param = true;
                }
                if (self.decl != .none) self.decl_depth += 1;
            },
            .r_paren => {
                if (self.in_fn_header and self.fn_depth > 0) {
                    self.fn_depth -= 1;
                    if (self.fn_depth == 0) self.fn_expect_param = false;
                }
                if (self.decl != .none and self.decl_depth > 0) self.decl_depth -= 1;
            },
            .l_bracket, .l_brace => {
                if (t.tag == .l_brace) {
                    if (self.in_fn_header and self.fn_depth == 0) self.in_fn_header = false;
                    try self.pushScope();
                    self.await_payload = false;
                    self.in_payload = false;
                }
                if (self.decl != .none) self.decl_depth += 1;
            },
            .r_bracket, .r_brace => {
                if (t.tag == .r_brace) {
                    self.popScope();
                    self.await_payload = false;
                    self.in_payload = false;
                }
                if (self.decl != .none and self.decl_depth > 0) self.decl_depth -= 1;
            },
            .comma => {
                if (self.in_fn_header and self.fn_depth == 1) self.fn_expect_param = true;
                if (self.decl == .first or self.decl == .skip) {
                    if (self.decl_depth == 0) self.decl = .next;
                }
            },
            .colon => {
                if (self.decl != .none and self.decl_depth == 0) self.decl = .skip;
            },
            .equal, .semicolon => {
                if (self.decl != .none and self.decl_depth == 0) self.decl = .none;
                if (t.tag == .semicolon) self.await_payload = false;
            },
            .pipe => {
                if (self.await_payload and !self.in_payload) {
                    self.in_payload = true;
                } else if (self.in_payload) {
                    self.in_payload = false;
                    self.await_payload = false;
                }
            },
            .identifier => {
                const name = self.text(t);
                if (self.in_payload) {
                    try self.addName(&self.next, name);
                } else if (self.in_fn_header and self.fn_expect_param) {
                    if (!std.mem.eql(u8, name, "comptime") and !std.mem.eql(u8, name, "noalias")) {
                        try self.addName(&self.next, name);
                        self.fn_expect_param = false;
                    }
                } else if (self.decl == .first or self.decl == .next) {
                    if (self.decl_depth == 0) {
                        try self.addName(&top.names, name);
                        self.decl = .skip;
                    }
                }
            },
            else => {},
        }
    }

    /// Advance the tokenizer so the tracker reflects all tokens that start
    /// before `off`.
    fn advanceTo(self: *Tracker, off: usize) !void {
        if (self.peek) |p| {
            if (p.loc.start < off) {
                self.peek = null;
                try self.process(p);
            } else return;
        }
        while (true) {
            const t = self.tok.next();
            if (t.tag == .eof) return;
            if (t.loc.start >= off) {
                self.peek = t;
                return;
            }
            try self.process(t);
        }
    }

    /// Append the names of locals/parameters in scope at `off` (container
    /// scope excluded) to `out`. Duplicates are dropped.
    pub fn collectAt(self: *Tracker, off: usize, out: *std.array_list.Managed([]const u8)) !void {
        try self.advanceTo(off);
        // Skip the file/container scope: globals do not need capturing.
        for (self.scopes.items[1..]) |s| {
            for (s.names.items) |n| {
                var dup = false;
                for (out.items) |seen| if (std.mem.eql(u8, seen, n)) {
                    dup = true;
                };
                if (!dup) try out.append(n);
            }
        }
    }
};

/// Collect the names `code` declares itself (generated `for` payloads and
/// `const`/`var` locals). Those must not be captured from an outer scope.
pub fn collectBodyDeclared(a: std.mem.Allocator, code: []const u8) !std.StringHashMap(void) {
    var out = std.StringHashMap(void).init(a);
    const z = try a.dupeSentinel(u8, code, 0);
    var tok = std.zig.Tokenizer.init(z);
    var await_payload = false;
    var in_payload = false;
    var expect_decl = false;
    while (true) {
        const t = tok.next();
        if (t.tag == .eof) return out;
        switch (t.tag) {
            .keyword_for, .keyword_while, .keyword_if, .keyword_switch, .keyword_catch => await_payload = true,
            .pipe => {
                if (await_payload and !in_payload) {
                    in_payload = true;
                } else if (in_payload) {
                    in_payload = false;
                    await_payload = false;
                }
            },
            .keyword_const, .keyword_var => expect_decl = true,
            .semicolon, .l_brace, .r_brace => {
                await_payload = false;
                in_payload = false;
                expect_decl = false;
            },
            .identifier => {
                const text = z[t.loc.start..t.loc.end];
                if (in_payload or expect_decl) try out.put(text, {});
                expect_decl = false;
            },
            else => {},
        }
    }
}

test "zigscope: collects params and locals, drops nested scopes" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\const global = 1;
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    const outer: usize = 3;
        \\    for (ctx.items) |item| {
        \\        var local = item;
        \\        _ = local;
        \\    }
        \\    {
        \\        var sibling = 1;
        \\        _ = sibling;
        \\    }
        \\    const n = outer;
        \\    _ = n;
        \\}
    ;
    var tracker = try Tracker.init(a, src);
    var names = std.array_list.Managed([]const u8).init(a);
    try tracker.collectAt(std.mem.indexOf(u8, src, "const n =").?, &names);
    try std.testing.expect(contains(names.items, "outer"));
    try std.testing.expect(contains(names.items, "ui"));
    try std.testing.expect(contains(names.items, "ctx"));
    try std.testing.expect(!contains(names.items, "global"));
    try std.testing.expect(!contains(names.items, "item"));
    try std.testing.expect(!contains(names.items, "sibling"));
}

test "zigscope: for/if payloads are visible inside the body" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\fn f(items: []const u8) void {
        \\    for (items) |item| {
        \\        if (item.len > 0) |x| {
        \\            _ = x;
        \\        }
        \\    }
        \\}
    ;
    var tracker = try Tracker.init(a, src);
    var names = std.array_list.Managed([]const u8).init(a);
    try tracker.collectAt(std.mem.indexOf(u8, src, "_ = x;").?, &names);
    try std.testing.expect(contains(names.items, "item"));
    try std.testing.expect(contains(names.items, "x"));
    try std.testing.expect(contains(names.items, "items"));
}

test "zigscope: collectBodyDeclared finds generated locals" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var d = try collectBodyDeclared(a, "for (ctx.items, 0..) |item, idx_0| { var b_0 = ui.column(c, .{}); }");
    try std.testing.expect(d.contains("item"));
    try std.testing.expect(d.contains("idx_0"));
    try std.testing.expect(d.contains("b_0"));
    var none = try collectBodyDeclared(a, "ui.text(c, item, .{});");
    try std.testing.expect(!none.contains("item"));
}

fn contains(list: []const []const u8, needle: []const u8) bool {
    for (list) |s| if (std.mem.eql(u8, s, needle)) return true;
    return false;
}
