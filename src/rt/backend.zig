//! Backend contract v1 (M4 WP 4.1, RFC-0002).
//!
//! Backends stay duck-typed at the call site — generated views already call
//! `ui.column(c, opts)` — but each backend now declares its capability set and
//! `verifyBackend` rejects missing primitives, wrong arities/types and
//! undeclared capabilities at comptime with one readable message. There is no
//! runtime dispatch and no allocation: the whole check disappears in release
//! builds.

const std = @import("std");

/// Capabilities a backend may advertise. Required primitives map to one
/// capability each (see `primitives`); optional primitives are gated by the
/// same set so a generated manifest can be checked against a backend.
pub const Capability = enum {
    layout_stack,
    layout_row,
    layout_grid,
    layout_scroll,
    layout_spacer,
    layout_portal,
    content_text,
    content_rich_text,
    content_image,
    content_icon,
    content_canvas,
    content_divider,
    input_button,
    input_text_entry,
    input_textarea,
    input_checkbox,
    input_radio,
    input_slider,
    input_select,
    input_toggle,
    feedback_progress,
    feedback_skeleton,
    feedback_spinner,
    overlay,
    focus,
    keyboard,
    ime,
    clipboard,
    a11y,
    animation,
};

/// Declarative capability record. Backends can use this type or an anonymous
/// struct with the same bool fields (the HTML template stays dependency-free).
pub const Capabilities = struct {
    layout_stack: bool = false,
    layout_row: bool = false,
    layout_grid: bool = false,
    layout_scroll: bool = false,
    layout_spacer: bool = false,
    layout_portal: bool = false,
    content_text: bool = false,
    content_rich_text: bool = false,
    content_image: bool = false,
    content_icon: bool = false,
    content_canvas: bool = false,
    content_divider: bool = false,
    input_button: bool = false,
    input_text_entry: bool = false,
    input_textarea: bool = false,
    input_checkbox: bool = false,
    input_radio: bool = false,
    input_slider: bool = false,
    input_select: bool = false,
    input_toggle: bool = false,
    feedback_progress: bool = false,
    feedback_skeleton: bool = false,
    feedback_spinner: bool = false,
    overlay: bool = false,
    focus: bool = false,
    keyboard: bool = false,
    ime: bool = false,
    clipboard: bool = false,
    a11y: bool = false,
    animation: bool = false,

    pub fn has(self: Capabilities, comptime cap: Capability) bool {
        return @field(self, @tagName(cap));
    }

    /// Runtime-name lookup for parsed manifests (`requires_caps`).
    pub fn hasName(self: Capabilities, name: []const u8) bool {
        inline for (@typeInfo(Capabilities).@"struct".field_names) |field| {
            if (std.mem.eql(u8, field, name)) return @field(self, field);
        }
        return false;
    }

    pub fn set(self: *Capabilities, name: []const u8) void {
        inline for (@typeInfo(Capabilities).@"struct".field_names) |field| {
            if (std.mem.eql(u8, field, name)) @field(self, field) = true;
        }
    }

    pub fn count(self: Capabilities) usize {
        var n: usize = 0;
        inline for (@typeInfo(Capabilities).@"struct".field_names) |name| {
            if (@field(self, name)) n += 1;
        }
        return n;
    }
};

/// Canonical primitive-options shape (contract v1, WP 4.9). This mirrors
/// `zsx.style.Options` field-for-field; `audit` checks that a backend's
/// options parameter is a struct with exactly these fields (nominal type may
/// be the style module's struct, which this rt module cannot import).
pub const Color = struct { r: u8 = 0, g: u8 = 0, b: u8 = 0, a: u8 = 255 };
pub const Spacing = struct { x: f32 = 0, y: f32 = 0, w: f32 = 0, h: f32 = 0 };
pub const Expand = enum { none, horizontal, vertical, both };
pub const Align = enum { start, center, end, stretch };
pub const Justify = enum { start, center, end, space_between, space_around };
pub const Direction = enum { row, column };
pub const Overflow = enum { visible, hidden, auto, scroll };
pub const Position = enum { static, relative, absolute };
pub const Size = union(enum) { auto, px: f32, percent: f32 };
pub const Shadow = struct { offset_y: f32 = 0, blur: f32 = 0, spread: f32 = 0, alpha: u8 = 0 };
pub const VariantKind = enum { hover, focus, active, disabled, focus_within, group_hover, dark, sm, md, lg, xl, first, last, odd, even };
pub const ColorToken = enum { primary, surface, background, foreground, muted, accent, danger, success, warning, line };
pub const VariantLayer = struct {
    kind: VariantKind,
    background: ?Color = null,
    foreground: ?Color = null,
    border_color: ?Color = null,
    border_width: ?f32 = null,
    opacity: ?f32 = null,
    shadow: ?Shadow = null,
    radius: ?f32 = null,
    font_size: ?f32 = null,
    font_weight: ?u32 = null,
    background_token: ?ColorToken = null,
    foreground_token: ?ColorToken = null,
    border_color_token: ?ColorToken = null,
    font_family: ?[]const u8 = null,
};
pub const Options = struct {
    id_extra: ?usize = null,
    color_fill: ?Color = null,
    color_text: ?Color = null,
    padding: ?Spacing = null,
    margin: ?Spacing = null,
    radius: ?f32 = null,
    gap: ?f32 = null,
    expand: ?Expand = null,
    font_size: ?f32 = null,
    font_weight: ?u32 = null,
    width: ?Size = null,
    height: ?Size = null,
    min_width: ?Size = null,
    max_width: ?Size = null,
    min_height: ?Size = null,
    max_height: ?Size = null,
    placeholder: ?[]const u8 = null,
    align_items: ?Align = null,
    justify_content: ?Justify = null,
    flex_grow: ?f32 = null,
    direction: ?Direction = null,
    position: ?Position = null,
    top: ?f32 = null,
    right: ?f32 = null,
    bottom: ?f32 = null,
    left: ?f32 = null,
    z_index: ?i32 = null,
    opacity: ?f32 = null,
    border_width: ?f32 = null,
    border_color: ?Color = null,
    overflow: ?Overflow = null,
    overflow_x: ?Overflow = null,
    overflow_y: ?Overflow = null,
    shadow: ?Shadow = null,
    grid_cols: ?u32 = null,
    grid_rows: ?u32 = null,
    aspect_ratio: ?f32 = null,
    variants: []const VariantLayer = &.{},
    group: bool = false,
    color_fill_token: ?ColorToken = null,
    color_text_token: ?ColorToken = null,
    border_color_token: ?ColorToken = null,
    font_family: ?[]const u8 = null,
};

fn optsShapeOk(comptime T: type) bool {
    if (@typeInfo(T) != .@"struct") return false;
    const fields = @typeInfo(T).@"struct".field_names;
    const wanted = @typeInfo(Options).@"struct".field_names;
    if (fields.len != wanted.len) return false;
    inline for (wanted) |w| {
        var found = false;
        inline for (fields) |f| if (std.mem.eql(u8, f, w)) {
            found = true;
        };
        if (!found) return false;
    }
    return true;
}

/// Capability needed by a markup tag. Intrinsics and shipped shadcn
/// components map to the primitive they lower to; user components return
/// `null` because the generator cannot inspect their bodies.
pub fn tagCapability(tag: []const u8) ?Capability {
    var name = tag;
    if (std.mem.lastIndexOfScalar(u8, tag, '.')) |dot| name = tag[dot + 1 ..];
    // Intrinsics.
    if (std.mem.eql(u8, name, "column")) return .layout_stack;
    if (std.mem.eql(u8, name, "row")) return .layout_row;
    if (std.mem.eql(u8, name, "label")) return .content_text;
    if (std.mem.eql(u8, name, "button")) return .input_button;
    // Shipped components (registry names, with or without a namespace).
    if (std.mem.eql(u8, name, "Button")) return .input_button;
    if (std.mem.eql(u8, name, "Checkbox")) return .input_checkbox;
    if (std.mem.eql(u8, name, "Divider")) return .content_divider;
    if (std.mem.eql(u8, name, "Input")) return .input_text_entry;
    if (std.mem.eql(u8, name, "Textarea")) return .input_textarea;
    if (std.mem.eql(u8, name, "Progress")) return .feedback_progress;
    if (std.mem.eql(u8, name, "Skeleton")) return .feedback_skeleton;
    if (std.mem.eql(u8, name, "Slider")) return .input_slider;
    if (std.mem.eql(u8, name, "Switch")) return .input_toggle;
    if (std.mem.eql(u8, name, "Badge") or std.mem.eql(u8, name, "Caption") or
        std.mem.eql(u8, name, "Heading") or std.mem.eql(u8, name, "Label") or
        std.mem.eql(u8, name, "Link") or std.mem.eql(u8, name, "Breadcrumb") or
        std.mem.eql(u8, name, "Pagination"))
    {
        return .content_text;
    }
    if (std.mem.eql(u8, name, "Card") or std.mem.eql(u8, name, "Section") or
        std.mem.eql(u8, name, "Tabs") or std.mem.eql(u8, name, "Alert"))
    {
        return .layout_stack;
    }
    return null;
}

pub const ReturnKind = enum { void, boolean, widget };

const PrimitiveSpec = struct {
    name: []const u8,
    arity: usize,
    ret: ReturnKind,
    cap: Capability,
};

/// Required core set for contract v1. Optional primitives from RFC-0002 may be
/// added later; their capability must be declared before a backend implements
/// them.
pub const primitives = [_]PrimitiveSpec{
    .{ .name = "column", .arity = 2, .ret = .widget, .cap = .layout_stack },
    .{ .name = "row", .arity = 2, .ret = .widget, .cap = .layout_row },
    .{ .name = "text", .arity = 3, .ret = .void, .cap = .content_text },
    .{ .name = "button", .arity = 3, .ret = .boolean, .cap = .input_button },
    .{ .name = "textEntry", .arity = 3, .ret = .void, .cap = .input_text_entry },
    .{ .name = "textArea", .arity = 3, .ret = .void, .cap = .input_textarea },
    .{ .name = "checkbox", .arity = 4, .ret = .boolean, .cap = .input_checkbox },
    .{ .name = "progress", .arity = 3, .ret = .void, .cap = .feedback_progress },
    .{ .name = "divider", .arity = 2, .ret = .void, .cap = .content_divider },
    .{ .name = "slider", .arity = 3, .ret = .boolean, .cap = .input_slider },
    .{ .name = "toggle", .arity = 4, .ret = .boolean, .cap = .input_toggle },
    .{ .name = "skeleton", .arity = 2, .ret = .void, .cap = .feedback_skeleton },
};

pub const Issue = enum {
    none,
    missing_caps,
    missing_primitive,
    not_function,
    wrong_arity,
    wrong_param,
    wrong_return,
    missing_capability,
    widget_without_end,
};

pub const Audit = struct {
    issue: Issue = .none,
    primitive: []const u8 = "",
};

/// Check `B` against contract v1. The first failure is returned; `none` means
/// the backend is conformant. Kept separate from `verifyBackend` so tests can
/// exercise negative cases without a compile error.
pub fn audit(comptime B: type) Audit {
    @setEvalBranchQuota(100_000);
    if (!@hasDecl(B, "caps")) return .{ .issue = .missing_caps };
    const Caps = @TypeOf(B.caps);
    if (@typeInfo(Caps) != .@"struct") return .{ .issue = .missing_caps };
    inline for (primitives) |spec| {
        if (!@hasDecl(B, spec.name)) return .{ .issue = .missing_primitive, .primitive = spec.name };
        if (!capDeclared(Caps, B.caps, spec.cap)) return .{ .issue = .missing_capability, .primitive = spec.name };

        const F = @TypeOf(@field(B, spec.name));
        const info = switch (@typeInfo(F)) {
            .@"fn" => |f| f,
            else => return .{ .issue = .not_function, .primitive = spec.name },
        };
        if (info.param_types.len != spec.arity) return .{ .issue = .wrong_arity, .primitive = spec.name };
        inline for (info.param_types, 0..) |actual, i| {
            if (i == info.param_types.len - 1) {
                // Every primitive's last parameter is the canonical Options.
                const got = actual orelse return .{ .issue = .wrong_param, .primitive = spec.name };
                if (!optsShapeOk(got)) return .{ .issue = .wrong_param, .primitive = spec.name };
            } else if (expectedParam(spec.name, i)) |expected| {
                if (actual) |got| {
                    if (got != expected) return .{ .issue = .wrong_param, .primitive = spec.name };
                }
            }
        }
        const ret = info.return_type orelse return .{ .issue = .wrong_return, .primitive = spec.name };
        switch (spec.ret) {
            .void => if (ret != void) return .{ .issue = .wrong_return, .primitive = spec.name },
            .boolean => if (ret != bool) return .{ .issue = .wrong_return, .primitive = spec.name },
            .widget => {
                if (@typeInfo(ret) != .@"struct") return .{ .issue = .wrong_return, .primitive = spec.name };
                if (!@hasDecl(ret, "end")) return .{ .issue = .widget_without_end, .primitive = spec.name };
            },
        }
    }
    return .{};
}

/// Comptime gate: call once per backend (usually from a test) so contract drift
/// fails the build with a readable message instead of a confusing call-site
/// error.
pub fn verifyBackend(comptime B: type) void {
    const result = comptime audit(B);
    switch (result.issue) {
        .none => {},
        .missing_caps => @compileError("zsx backend contract v1: backend must declare `pub const caps`"),
        .missing_primitive => @compileError("zsx backend contract v1: missing primitive `" ++ result.primitive ++ "`"),
        .not_function => @compileError("zsx backend contract v1: `" ++ result.primitive ++ "` must be a function"),
        .wrong_arity => @compileError("zsx backend contract v1: `" ++ result.primitive ++ "` has the wrong parameter count"),
        .wrong_param => @compileError("zsx backend contract v1: `" ++ result.primitive ++ "` has a parameter with the wrong type"),
        .wrong_return => @compileError("zsx backend contract v1: `" ++ result.primitive ++ "` has the wrong return type"),
        .missing_capability => @compileError("zsx backend contract v1: `" ++ result.primitive ++ "` needs a declared capability in `caps`"),
        .widget_without_end => @compileError("zsx backend contract v1: `" ++ result.primitive ++ "` must return a widget with an `end` method"),
    }
}

fn capDeclared(comptime Caps: type, caps: Caps, comptime cap: Capability) bool {
    const name = @tagName(cap);
    if (!@hasField(Caps, name)) return false;
    return @field(caps, name);
}

fn expectedParam(comptime name: []const u8, comptime index: usize) ?type {
    if (index == 0) return null;
    if (std.mem.eql(u8, name, "text")) {
        return if (index == 1) []const u8 else null;
    }
    if (std.mem.eql(u8, name, "button")) {
        return if (index == 1) []const u8 else null;
    }
    if (std.mem.eql(u8, name, "toggle") or std.mem.eql(u8, name, "checkbox")) {
        return if (index == 1) []const u8 else if (index == 2) *bool else null;
    }
    if (std.mem.eql(u8, name, "textEntry") or std.mem.eql(u8, name, "textArea")) {
        return if (index == 1) []u8 else null;
    }
    if (std.mem.eql(u8, name, "progress")) {
        return if (index == 1) f32 else null;
    }
    if (std.mem.eql(u8, name, "slider")) {
        return if (index == 1) *f32 else null;
    }
    return null;
}

const FakeCaps = struct {
    layout_stack: bool = true,
    layout_row: bool = true,
    content_text: bool = true,
    content_divider: bool = true,
    input_button: bool = true,
    input_text_entry: bool = true,
    input_textarea: bool = true,
    input_checkbox: bool = true,
    input_slider: bool = true,
    input_toggle: bool = true,
    feedback_progress: bool = true,
    feedback_skeleton: bool = true,
};

const GoodBackend = struct {
    pub const caps = FakeCaps{};
    const Widget = struct {
        pub fn end(self: Widget) void {
            _ = self;
        }
    };
    pub fn column(_: *u8, _: Options) Widget {
        return .{};
    }
    pub fn row(_: *u8, _: Options) Widget {
        return .{};
    }
    pub fn text(_: *u8, _: []const u8, _: Options) void {}
    pub fn button(_: *u8, _: []const u8, _: Options) bool {
        return false;
    }
    pub fn textEntry(_: *u8, _: []u8, _: Options) void {}
    pub fn textArea(_: *u8, _: []u8, _: Options) void {}
    pub fn checkbox(_: *u8, _: []const u8, _: *bool, _: Options) bool {
        return false;
    }
    pub fn progress(_: *u8, _: f32, _: Options) void {}
    pub fn divider(_: *u8, _: Options) void {}
    pub fn slider(_: *u8, _: *f32, _: Options) bool {
        return false;
    }
    pub fn toggle(_: *u8, _: []const u8, _: *bool, _: Options) bool {
        return false;
    }
    pub fn skeleton(_: *u8, _: Options) void {}
};

test "backend: contract accepts a complete fake backend" {
    try std.testing.expectEqual(Issue.none, audit(GoodBackend).issue);
}

test "backend: contract reports missing caps and primitives" {
    const NoCaps = struct {};
    try std.testing.expectEqual(Issue.missing_caps, audit(NoCaps).issue);
    const Missing = struct {
        pub const caps = FakeCaps{};
    };
    const result = audit(Missing);
    try std.testing.expectEqual(Issue.missing_primitive, result.issue);
    try std.testing.expectEqualStrings("column", result.primitive);
}

test "backend: contract reports wrong arity, type and capability" {
    const Arity = struct {
        pub const caps = FakeCaps{};
        pub fn column() void {}
        pub fn row(_: *u8, _: Options) void {}
        pub fn text(_: *u8, _: []const u8, _: Options) void {}
        pub fn button(_: *u8, _: []const u8, _: Options) bool {
            return false;
        }
        pub fn textEntry(_: *u8, _: []u8, _: Options) void {}
        pub fn textArea(_: *u8, _: []u8, _: Options) void {}
        pub fn checkbox(_: *u8, _: []const u8, _: *bool, _: Options) bool {
            return false;
        }
        pub fn progress(_: *u8, _: f32, _: Options) void {}
        pub fn divider(_: *u8, _: Options) void {}
        pub fn slider(_: *u8, _: *f32, _: Options) bool {
            return false;
        }
        pub fn toggle(_: *u8, _: []const u8, _: *bool, _: Options) bool {
            return false;
        }
        pub fn skeleton(_: *u8, _: Options) void {}
    };
    try std.testing.expectEqual(Issue.wrong_arity, audit(Arity).issue);

    const NoCap = struct {
        pub const caps = FakeCaps{ .layout_stack = false };
        pub fn column(_: *u8, _: Options) void {}
        pub fn row(_: *u8, _: Options) void {}
        pub fn text(_: *u8, _: []const u8, _: Options) void {}
        pub fn button(_: *u8, _: []const u8, _: Options) bool {
            return false;
        }
        pub fn textEntry(_: *u8, _: []u8, _: Options) void {}
        pub fn textArea(_: *u8, _: []u8, _: Options) void {}
        pub fn checkbox(_: *u8, _: []const u8, _: *bool, _: Options) bool {
            return false;
        }
        pub fn progress(_: *u8, _: f32, _: Options) void {}
        pub fn divider(_: *u8, _: Options) void {}
        pub fn slider(_: *u8, _: *f32, _: Options) bool {
            return false;
        }
        pub fn toggle(_: *u8, _: []const u8, _: *bool, _: Options) bool {
            return false;
        }
        pub fn skeleton(_: *u8, _: Options) void {}
    };
    try std.testing.expectEqual(Issue.missing_capability, audit(NoCap).issue);
}

test "backend: tag capability mapping covers intrinsics and components" {
    const cases = [_]struct { tag: []const u8, cap: ?Capability }{
        .{ .tag = "column", .cap = .layout_stack },
        .{ .tag = "row", .cap = .layout_row },
        .{ .tag = "label", .cap = .content_text },
        .{ .tag = "button", .cap = .input_button },
        .{ .tag = "Button", .cap = .input_button },
        .{ .tag = "shadcn.Button", .cap = .input_button },
        .{ .tag = "Checkbox", .cap = .input_checkbox },
        .{ .tag = "Divider", .cap = .content_divider },
        .{ .tag = "Input", .cap = .input_text_entry },
        .{ .tag = "Textarea", .cap = .input_textarea },
        .{ .tag = "Progress", .cap = .feedback_progress },
        .{ .tag = "Skeleton", .cap = .feedback_skeleton },
        .{ .tag = "Slider", .cap = .input_slider },
        .{ .tag = "Switch", .cap = .input_toggle },
        .{ .tag = "Badge", .cap = .content_text },
        .{ .tag = "Caption", .cap = .content_text },
        .{ .tag = "Heading", .cap = .content_text },
        .{ .tag = "Label", .cap = .content_text },
        .{ .tag = "Link", .cap = .content_text },
        .{ .tag = "Breadcrumb", .cap = .content_text },
        .{ .tag = "Pagination", .cap = .content_text },
        .{ .tag = "Card", .cap = .layout_stack },
        .{ .tag = "Section", .cap = .layout_stack },
        .{ .tag = "Tabs", .cap = .layout_stack },
        .{ .tag = "Alert", .cap = .layout_stack },
        .{ .tag = "ui.Button", .cap = .input_button },
        .{ .tag = "MyWidget", .cap = null },
        .{ .tag = "fragment", .cap = null },
        .{ .tag = "", .cap = null },
        .{ .tag = "Slot", .cap = null },
    };
    for (cases) |c| {
        try std.testing.expectEqual(c.cap, tagCapability(c.tag));
    }
}
