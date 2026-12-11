const std = @import("std");
const style_mod = @import("style.zig");
const virtual_mod = @import("virtual.zig");
pub const virtual = virtual_mod;
const callback_mod = @import("callback.zig");
pub const style = style_mod;
/// Generated style tables (WP 5.2), re-exported for tests/tooling.
pub const style_tables = @import("style_tables.zig");

/// Zero-allocation event callback (WP 2.6): `Callback(T).init(ctx, f).call(x)`.
pub const Callback = callback_mod.Callback;
pub const invokeVoid = callback_mod.invokeVoid;
pub const Slot = callback_mod.Slot;
pub const Handler = callback_mod.Handler;

pub const Color = style_mod.Color;
pub const Padding = style_mod.Spacing;
/// Canonical backend-primitive options (WP 4.9): the one concrete options
/// struct generated views, components and adapters all speak. Adapters reach
/// it as `@import("shadcn").UiOptions` (their compilations already link the
/// shadcn module for components).
pub const UiOptions = style_mod.Options;
pub const mergeOptions = style_mod.mergeOptions;

/// Component-internal option structs are the canonical `UiOptions` (WP 4.9):
/// one concrete shape everywhere instead of per-widget reflection targets.
pub const ButtonOptions = UiOptions;
pub const TextOptions = UiOptions;
pub const InputOptions = UiOptions;
pub const TextareaOptions = UiOptions;
pub const CheckboxOptions = UiOptions;

// Typed props (WP 2.5, third slice). Components without slots or events take a
// concrete struct; codegen still emits `.{...}` and Zig infers the type from
// the parameter. Unknown fields are now compile errors at the call site.
pub const BadgeProps = struct {
    text: []const u8 = "",
    color: []const u8 = "",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const BreadcrumbProps = struct {
    path: []const u8,
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const CaptionProps = struct {
    text: []const u8 = "",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const DividerProps = struct {
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const HeadingProps = struct {
    text: []const u8 = "",
    size: u32 = 2,
    color: Color = Color.black,
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const InputProps = struct {
    buffer: []u8,
    placeholder: ?[]const u8 = null,
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const LabelProps = struct {
    text: []const u8 = "",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const LinkProps = struct {
    text: []const u8 = "",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const PaginationProps = struct {
    total: usize,
    selected: *usize,
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const ProgressProps = struct {
    value: f32,
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const SkeletonProps = struct {
    width: f32 = 200,
    height: f32 = 16,
    radius: f32 = 4,
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const TextareaProps = struct {
    buffer: []u8,
    placeholder: ?[]const u8 = null,
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const CheckboxProps = struct {
    text: []const u8 = "",
    checked: *bool,
    id_extra: ?usize = null,
    on_change: Handler = .{},
};

pub const SliderProps = struct {
    value: *f32,
    id_extra: ?usize = null,
    on_change: Handler = .{},
};

pub const SwitchProps = struct {
    text: []const u8 = "",
    checked: *bool,
    id_extra: ?usize = null,
    on_change: Handler = .{},
};

pub const CardProps = struct {
    content: Slot = .{},
    header: Slot = .{},
    body: Slot = .{},
    footer: Slot = .{},
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const SectionProps = struct {
    title: []const u8 = "",
    content: Slot = .{},
    header: Slot = .{},
    body: Slot = .{},
    footer: Slot = .{},
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const TabsProps = struct {
    labels: []const u8 = "",
    selected: *usize,
    content: Slot = .{},
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub const AlertProps = struct {
    variant: []const u8 = "info",
    title: []const u8 = "",
    text: []const u8 = "",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

const VariantStyle = struct {
    fill: Color,
    text: Color,
};

fn variantStyle(name: []const u8) VariantStyle {
    if (std.mem.eql(u8, name, "primary")) {
        return .{ .fill = .{ .r = 59, .g = 130, .b = 246 }, .text = .{ .r = 255, .g = 255, .b = 255 } };
    }
    if (std.mem.eql(u8, name, "secondary")) {
        return .{ .fill = .{ .r = 243, .g = 244, .b = 246 }, .text = .{ .r = 17, .g = 24, .b = 39 } };
    }
    if (std.mem.eql(u8, name, "ghost")) {
        return .{ .fill = .{ .r = 0, .g = 0, .b = 0, .a = 0 }, .text = .{ .r = 17, .g = 24, .b = 39 } };
    }
    if (std.mem.eql(u8, name, "danger")) {
        return .{ .fill = .{ .r = 239, .g = 68, .b = 68 }, .text = .{ .r = 255, .g = 255, .b = 255 } };
    }
    return .{ .fill = .{ .r = 59, .g = 130, .b = 246 }, .text = .{ .r = 255, .g = 255, .b = 255 } };
}

pub inline fn Button(self: anytype, ui: anytype, c: anytype, props: anytype) void {
    const variant: []const u8 = if (@hasField(@TypeOf(props), "variant")) props.variant else "primary";
    const btn_style = variantStyle(variant);
    var opts = ButtonOptions{
        .color_fill = btn_style.fill,
        .color_text = btn_style.text,
        .padding = .{ .x = 16, .y = 8, .w = 16, .h = 8 },
        .radius = 8,
    };
    if (@hasField(@TypeOf(props), "id_extra")) opts.id_extra = props.id_extra;
    if (@hasField(@TypeOf(props), "class")) {
        const overrides = comptime (style_mod.parseClasses(props.class) catch @compileError("zsx: unknown class"));
        if (overrides.padding) |p| opts.padding = p;
        if (overrides.radius) |r| opts.radius = r;
        if (overrides.background) |bg| opts.color_fill = bg;
        if (overrides.foreground) |fg| opts.color_text = fg;
    }
    const text: []const u8 = if (@hasField(@TypeOf(props), "text")) props.text else "";
    const clicked = ui.button(c, text, opts);
    if (clicked) {
        if (@hasField(@TypeOf(props), "on_click")) invokeHandler(props.on_click, self);
    }
}

pub inline fn Badge(self: anytype, ui: anytype, c: anytype, props: BadgeProps) void {
    _ = self;
    const color = props.color;
    const text_color: Color = if (std.mem.eql(u8, color, "red"))
        .{ .r = 239, .g = 68, .b = 68 }
    else if (std.mem.eql(u8, color, "green"))
        .{ .r = 34, .g = 197, .b = 94 }
    else if (std.mem.eql(u8, color, "blue"))
        .{ .r = 59, .g = 130, .b = 246 }
    else
        .{ .r = 17, .g = 24, .b = 39 };
    var opts = TextOptions{
        .color_text = text_color,
        .font_size = 14,
        .padding = .{ .x = 8, .y = 4, .w = 8, .h = 4 },
    };
    opts.id_extra = props.id_extra;
    ui.text(c, props.text, opts);
}

pub inline fn Card(self: anytype, ui: anytype, c: anytype, props: CardProps) void {
    const card_id = props.id_extra;
    var b = ui.column(c, .{
        .padding = .{ .x = 12, .y = 12, .w = 12, .h = 12 },
        .radius = 8,
        .id_extra = card_id,
    });
    defer b.end();
    callComponentFns(self, ui, c, props);
}

pub inline fn Heading(self: anytype, ui: anytype, c: anytype, props: HeadingProps) void {
    _ = self;
    const size_u32 = props.size;
    const font_size: f32 = switch (size_u32) {
        1 => 24,
        2 => 20,
        3 => 18,
        4 => 16,
        5 => 14,
        else => 12,
    };
    var opts = TextOptions{
        .color_text = props.color,
        .font_size = font_size,
        .font_weight = 700,
        .padding = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    };
    opts.id_extra = props.id_extra;
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.foreground) |fg| opts.color_text = fg;
        if (overrides.font_size) |fs| opts.font_size = fs;
        if (overrides.font_weight) |fw| opts.font_weight = switch (fw) {
            .regular => 400,
            .semibold => 600,
            .bold => 700,
        };
    }
    ui.text(c, props.text, opts);
}

pub inline fn Caption(self: anytype, ui: anytype, c: anytype, props: CaptionProps) void {
    _ = self;
    var opts = TextOptions{
        .color_text = .{ .r = 107, .g = 114, .b = 128 },
        .font_size = 12,
        .padding = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    };
    opts.id_extra = props.id_extra;
    ui.text(c, props.text, opts);
}

pub inline fn Link(self: anytype, ui: anytype, c: anytype, props: LinkProps) void {
    _ = self;
    var opts = TextOptions{
        .color_text = .{ .r = 59, .g = 130, .b = 246 },
        .font_size = 14,
        .padding = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    };
    opts.id_extra = props.id_extra;
    ui.text(c, props.text, opts);
}

pub inline fn Section(self: anytype, ui: anytype, c: anytype, props: SectionProps) void {
    const section_id = props.id_extra;
    var box = ui.column(c, .{
        .padding = .{ .x = 12, .y = 12, .w = 12, .h = 12 },
        .gap = 8,
        .id_extra = section_id,
    });
    defer box.end();
    const title = props.title;
    if (title.len > 0) {
        // Inline Heading call — passing self to Heading makes Zig unify
        // self's type across two anytype calls, which can infer **Ctx.
        var h_opts = TextOptions{
            .color_text = Color.black,
            .font_size = 18,
            .font_weight = 700,
            .padding = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
        };
        h_opts.id_extra = props.id_extra;
        ui.text(c, title, h_opts);
    }
    callComponentFns(self, ui, c, props);
}

pub inline fn Input(self: anytype, ui: anytype, c: anytype, props: InputProps) void {
    _ = self;
    const opts = InputOptions{ .placeholder = props.placeholder, .id_extra = props.id_extra };
    const buf: []u8 = props.buffer;
    ui.textEntry(c, buf, opts);
}

pub inline fn Textarea(self: anytype, ui: anytype, c: anytype, props: TextareaProps) void {
    _ = self;
    const opts = TextareaOptions{ .placeholder = props.placeholder, .id_extra = props.id_extra };
    const buf: []u8 = props.buffer;
    ui.textArea(c, buf, opts);
}

/// Checkbox + label. Value is `*bool` on the context. `on:change={…}` fires
/// when the adapter reports a state change (WP 2.6: events beyond click).
pub inline fn Checkbox(self: anytype, ui: anytype, c: anytype, props: CheckboxProps) void {
    const opts = CheckboxOptions{ .id_extra = props.id_extra };
    const changed = ui.checkbox(c, props.text, props.checked, opts);
    if (changed) invokeHandler(props.on_change, self);
}

pub inline fn Progress(self: anytype, ui: anytype, c: anytype, props: ProgressProps) void {
    _ = self;
    ui.progress(c, props.value, .{});
}

pub inline fn Divider(self: anytype, ui: anytype, c: anytype, props: DividerProps) void {
    _ = self;
    _ = props;
    ui.divider(c, .{});
}

pub inline fn Slider(self: anytype, ui: anytype, c: anytype, props: SliderProps) void {
    const changed = ui.slider(c, props.value, .{});
    if (changed) invokeHandler(props.on_change, self);
}

pub const SwitchOptions = UiOptions;
pub const SkeletonOptions = UiOptions;

pub inline fn Switch(self: anytype, ui: anytype, c: anytype, props: SwitchProps) void {
    const opts = SwitchOptions{ .id_extra = props.id_extra };
    const changed = ui.toggle(c, props.text, props.checked, opts);
    if (changed) invokeHandler(props.on_change, self);
}

pub const SpacerProps = struct {
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn Spacer(self: anytype, ui: anytype, c: anytype, props: SpacerProps) void {
    _ = self;
    var opts = UiOptions{ .id_extra = props.id_extra, .flex_grow = 1 };
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.flex_grow) |g| opts.flex_grow = g;
    }
    var b = ui.column(c, opts);
    b.end();
}

pub const KbdProps = struct {
    text: []const u8 = "",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn Kbd(self: anytype, ui: anytype, c: anytype, props: KbdProps) void {
    _ = self;
    var opts = TextOptions{
        .color_text = .{ .r = 55, .g = 65, .b = 81 },
        .font_size = 12,
        .padding = .{ .x = 6, .y = 2, .w = 6, .h = 2 },
        .border_width = 1,
        .border_color = .{ .r = 209, .g = 213, .b = 219 },
        .radius = 4,
    };
    opts.id_extra = props.id_extra;
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.foreground) |fg| opts.color_text = fg;
        if (overrides.font_size) |fs| opts.font_size = fs;
    }
    ui.text(c, props.text, opts);
}

pub const CodeProps = struct {
    text: []const u8 = "",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn Code(self: anytype, ui: anytype, c: anytype, props: CodeProps) void {
    _ = self;
    var opts = TextOptions{
        .color_text = .{ .r = 190, .g = 24, .b = 93 },
        .font_size = 14,
        .font_family = "monospace",
    };
    opts.id_extra = props.id_extra;
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.foreground) |fg| opts.color_text = fg;
        if (overrides.font_size) |fs| opts.font_size = fs;
    }
    ui.text(c, props.text, opts);
}

pub const AspectRatioProps = struct {
    ratio: f32 = 1.77778,
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn AspectRatio(self: anytype, ui: anytype, c: anytype, props: AspectRatioProps) void {
    _ = self;
    var opts = UiOptions{ .id_extra = props.id_extra, .aspect_ratio = props.ratio, .direction = .column };
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.aspect_ratio) |ar| opts.aspect_ratio = ar;
    }
    var b = ui.column(c, opts);
    b.end();
}

pub const StackProps = struct {
    direction: []const u8 = "vertical",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn Stack(self: anytype, ui: anytype, c: anytype, props: StackProps) void {
    _ = self;
    // Direction is decided by the caller choosing Stack vs RowStack-style
    // markup; this primitive keeps a vertical stack by default.
    var opts = UiOptions{ .id_extra = props.id_extra, .direction = .column };
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.direction) |d| opts.direction = d;
        if (overrides.gap) |g| opts.gap = g;
        if (overrides.padding) |pad| opts.padding = pad;
    }
    var b = ui.column(c, opts);
    b.end();
}

pub inline fn Skeleton(self: anytype, ui: anytype, c: anytype, props: SkeletonProps) void {
    _ = self;
    const opts = SkeletonOptions{
        .width = .{ .px = props.width },
        .height = .{ .px = props.height },
        .radius = props.radius,
        .id_extra = props.id_extra,
    };
    ui.skeleton(c, opts);
}

/// Invoke a slot/content callable. Generated bodies are plain functions when
/// no surrounding loop locals are captured, and local capture structs with a
/// `call` method when they are (see master-plan WP 2.3). Both protocols are
/// accepted here so components and user code do not need to know which one the
/// generator picked.
/// Invoke a generated event handler. Expressions without captured loop
/// locals are plain `fn(ctx)` values; expressions that capture a loop binding
/// are structs with a `call(ctx)` method (WP 2.6).
pub const IconProps = struct {
    glyph: []const u8 = "",
    label: []const u8 = "",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn Icon(self: anytype, ui: anytype, c: anytype, props: IconProps) void {
    _ = self;
    var opts = TextOptions{ .id_extra = props.id_extra };
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.foreground) |fg| opts.color_text = fg;
        if (overrides.font_size) |fs| opts.font_size = fs;
    }
    const text = if (props.glyph.len != 0) props.glyph else props.label;
    ui.text(c, text, opts);
}

pub const GridProps = struct {
    cols: u32 = 2,
    rows: u32 = 0,
    content: Slot = .{},
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn Grid(self: anytype, ui: anytype, c: anytype, props: GridProps) void {
    var opts = UiOptions{ .id_extra = props.id_extra, .grid_cols = props.cols, .direction = .row };
    if (props.rows != 0) opts.grid_rows = props.rows;
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.gap) |g| opts.gap = g;
        if (overrides.padding) |pad| opts.padding = pad;
    }
    var b = ui.row(c, opts);
    defer b.end();
    callComponentFns(self, ui, c, props);
}

pub const ScrollProps = struct {
    content: Slot = .{},
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn Scroll(self: anytype, ui: anytype, c: anytype, props: ScrollProps) void {
    var opts = UiOptions{ .id_extra = props.id_extra, .overflow = .auto, .expand = .both };
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.overflow) |o| opts.overflow = o;
    }
    var b = ui.column(c, opts);
    defer b.end();
    callComponentFns(self, ui, c, props);
}

pub const PasswordInputProps = struct {
    buffer: []u8,
    placeholder: ?[]const u8 = null,
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn PasswordInput(self: anytype, ui: anytype, c: anytype, props: PasswordInputProps) void {
    _ = self;
    // Echo masking is a backend concern (textEntry echo mode); the field
    // semantics here are identical to Input.
    ui.textEntry(c, props.buffer, .{ .placeholder = props.placeholder, .id_extra = props.id_extra });
}

pub const NumberInputProps = struct {
    buffer: []u8,
    value: *f32,
    placeholder: ?[]const u8 = null,
    id_extra: ?usize = null,
    on_change: Handler = .{},
};

pub inline fn NumberInput(self: anytype, ui: anytype, c: anytype, props: NumberInputProps) void {
    ui.textEntry(c, props.buffer, .{ .placeholder = props.placeholder, .id_extra = props.id_extra });
    const n = std.mem.indexOfScalar(u8, props.buffer, 0) orelse props.buffer.len;
    if (std.fmt.parseFloat(f32, props.buffer[0..n])) |v| {
        if (v != props.value.*) {
            props.value.* = v;
            invokeHandler(props.on_change, self);
        }
    } else |_| {}
}

pub const RadioGroupProps = struct {
    options: []const []const u8 = &.{},
    selected: *usize,
    id_extra: ?usize = null,
    on_change: Handler = .{},
};

pub inline fn RadioGroup(self: anytype, ui: anytype, c: anytype, props: RadioGroupProps) void {
    var b = ui.column(c, .{ .id_extra = props.id_extra });
    defer b.end();
    for (props.options, 0..) |label, i| {
        const is_sel = i == props.selected.*;
        const clicked = ui.button(c, label, .{
            .color_fill = if (is_sel) .{ .r = 59, .g = 130, .b = 246 } else .{ .r = 243, .g = 244, .b = 246 },
            .color_text = if (is_sel) .{ .r = 255, .g = 255, .b = 255 } else .{ .r = 17, .g = 24, .b = 39 },
        });
        if (clicked and !is_sel) {
            props.selected.* = i;
            invokeHandler(props.on_change, self);
        }
    }
}

pub const SpinnerProps = struct {
    frame: u64 = 0,
    label: []const u8 = "",
    id_extra: ?usize = null,
};

pub inline fn Spinner(self: anytype, ui: anytype, c: anytype, props: SpinnerProps) void {
    _ = self;
    const glyphs = "-\\|/";
    const g = glyphs[@intCast(props.frame % 4)];
    var buf: [2]u8 = .{ g, 0 };
    ui.text(c, if (props.label.len != 0) props.label else buf[0..1], .{ .id_extra = props.id_extra });
}

pub const EmptyStateProps = struct {
    title: []const u8 = "",
    description: []const u8 = "",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn EmptyState(self: anytype, ui: anytype, c: anytype, props: EmptyStateProps) void {
    _ = self;
    var b = ui.column(c, .{ .id_extra = props.id_extra, .padding = .{ .x = 16, .y = 16, .w = 16, .h = 16 }, .gap = 4 });
    defer b.end();
    if (props.title.len != 0) ui.text(c, props.title, .{ .font_size = 16, .font_weight = 600 });
    if (props.description.len != 0) ui.text(c, props.description, .{ .font_size = 14, .color_text = .{ .r = 107, .g = 114, .b = 128 } });
}

pub const BannerProps = struct {
    text: []const u8 = "",
    tone: []const u8 = "info",
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn Banner(self: anytype, ui: anytype, c: anytype, props: BannerProps) void {
    _ = self;
    const fill: Color = if (std.mem.eql(u8, props.tone, "success"))
        .{ .r = 220, .g = 252, .b = 231 }
    else if (std.mem.eql(u8, props.tone, "warning"))
        .{ .r = 254, .g = 249, .b = 195 }
    else if (std.mem.eql(u8, props.tone, "error"))
        .{ .r = 254, .g = 226, .b = 226 }
    else
        .{ .r = 219, .g = 234, .b = 254 };
    var b = ui.column(c, .{ .id_extra = props.id_extra, .color_fill = fill, .padding = .{ .x = 12, .y = 8, .w = 12, .h = 8 }, .radius = 6 });
    defer b.end();
    ui.text(c, props.text, .{});
}

pub const SelectProps = struct {
    options: []const []const u8 = &.{},
    selected: *usize,
    id_extra: ?usize = null,
    on_change: Handler = .{},
};

pub inline fn Select(self: anytype, ui: anytype, c: anytype, props: SelectProps) void {
    var b = ui.column(c, .{ .id_extra = props.id_extra });
    defer b.end();
    if (props.selected.* < props.options.len) {
        const cur = if (ui.button(c, props.options[props.selected.*], .{
            .color_fill = .{ .r = 59, .g = 130, .b = 246 },
            .color_text = .{ .r = 255, .g = 255, .b = 255 },
        })) {
            props.selected.* = (props.selected.* + 1) % @max(1, props.options.len);
            invokeHandler(props.on_change, self);
        };
        _ = cur;
    }
}

pub const DialogProps = struct {
    title: []const u8 = "",
    content: Slot = .{},
    class: ?[]const u8 = null,
    id_extra: ?usize = null,
};

pub inline fn Dialog(self: anytype, ui: anytype, c: anytype, props: DialogProps) void {
    var opts = UiOptions{ .id_extra = props.id_extra, .padding = .{ .x = 16, .y = 16, .w = 16, .h = 16 }, .radius = 12, .color_fill = .{ .r = 255, .g = 255, .b = 255 }, .flex_grow = 0 };
    if (props.class) |cls| {
        const overrides = comptime (style_mod.parseClasses(cls) catch @compileError("zsx: unknown class"));
        if (overrides.background) |bg| opts.color_fill = bg;
        if (overrides.padding) |pad| opts.padding = pad;
    }
    var b = ui.column(c, opts);
    defer b.end();
    if (props.title.len != 0) ui.text(c, props.title, .{ .font_size = 18, .font_weight = 700 });
    callComponentFns(self, ui, c, props);
}

pub const TableProps = struct {
    headers: []const []const u8 = &.{},
    rows: []const []const []const u8 = &.{},
    id_extra: ?usize = null,
};

pub inline fn Table(self: anytype, ui: anytype, c: anytype, props: TableProps) void {
    _ = self;
    var b = ui.column(c, .{ .id_extra = props.id_extra, .gap = 2 });
    defer b.end();
    if (props.headers.len != 0) {
        var hr = ui.row(c, .{ .gap = 8 });
        defer hr.end();
        for (props.headers) |h| ui.text(c, h, .{ .font_weight = 700, .font_size = 14 });
    }
    for (props.rows) |row| {
        var rr = ui.row(c, .{ .gap = 8 });
        defer rr.end();
        for (row) |cell| ui.text(c, cell, .{ .font_size = 14 });
    }
}

pub const VirtualListProps = struct {
    count: usize = 0,
    item_height: f32 = 24,
    scroll: *f32,
    viewport_height: f32 = 240,
    id_extra: ?usize = null,
};

pub inline fn VirtualList(self: anytype, ui: anytype, c: anytype, props: VirtualListProps) void {
    _ = self;
    const win = virtual_mod.windowFixed(props.count, props.item_height, props.scroll.*, props.viewport_height, 2);
    var b = ui.column(c, .{ .id_extra = props.id_extra, .gap = 0, .height = .{ .px = props.viewport_height } });
    defer b.end();
    var spacer = ui.column(c, .{ .height = .{ .px = win.top_spacer } });
    spacer.end();
    var i = win.start;
    while (i < win.end) : (i += 1) {
        var buf: [32]u8 = undefined;
        const label = std.fmt.bufPrint(&buf, "Row {d}", .{i}) catch "";
        ui.text(c, label, .{ .height = .{ .px = props.item_height } });
    }
    var tail = ui.column(c, .{ .height = .{ .px = win.bottom_spacer } });
    tail.end();
}

pub const MarkdownProps = struct {
    text: []const u8 = "",
    id_extra: ?usize = null,
};

pub inline fn Markdown(self: anytype, ui: anytype, c: anytype, props: MarkdownProps) void {
    _ = self;
    var b = ui.column(c, .{ .id_extra = props.id_extra, .gap = 2 });
    defer b.end();
    var lines = std.mem.splitScalar(u8, props.text, '\n');
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t\r");
        if (trimmed.len == 0) continue;
        if (std.mem.startsWith(u8, trimmed, "### ")) {
            ui.text(c, trimmed[4..], .{ .font_size = 16, .font_weight = 600 });
        } else if (std.mem.startsWith(u8, trimmed, "## ")) {
            ui.text(c, trimmed[3..], .{ .font_size = 18, .font_weight = 700 });
        } else if (std.mem.startsWith(u8, trimmed, "# ")) {
            ui.text(c, trimmed[2..], .{ .font_size = 22, .font_weight = 700 });
        } else if (std.mem.startsWith(u8, trimmed, "- ")) {
            ui.text(c, trimmed, .{ .font_size = 14 });
        } else {
            ui.text(c, trimmed, .{ .font_size = 14 });
        }
    }
}

pub inline fn invokeHandler(f: anytype, self: anytype) void {
    const T = @TypeOf(f);
    if (comptime T == Handler) {
        f.invoke();
    } else if (comptime @typeInfo(T) == .@"struct") {
        if (comptime @hasField(T, "invoke_fn")) {
            const h = Handler{ .context = f.context, .invoke_fn = f.invoke_fn };
            h.invoke();
        } else {
            f.call(self);
        }
    } else {
        f(self);
    }
}

pub inline fn invokeSlot(f: anytype, ui: anytype, c: anytype, self: anytype) void {
    const T = @TypeOf(f);
    if (comptime T == Slot) {
        f.invoke(ui, c, self);
    } else if (comptime @typeInfo(T) == .@"struct") {
        if (comptime @hasField(T, "invoke_fn")) {
            const s = Slot{ .context = f.context, .invoke_fn = f.invoke_fn };
            s.invoke(ui, c, self);
        } else {
            f.call(ui, c, self);
        }
    } else {
        f(ui, c, self);
    }
}

inline fn callComponentFns(self: anytype, ui: anytype, c: anytype, props: anytype) void {
    const SelfT = @TypeOf(self);
    const is_double_ptr = @typeInfo(SelfT) == .pointer and @typeInfo(@typeInfo(SelfT).pointer.child) == .pointer;
    inline for ([_][]const u8{ "content", "header", "body", "footer" }) |slot_name| {
        if (comptime @hasField(@TypeOf(props), slot_name)) {
            const f = @field(props, slot_name);
            if (comptime is_double_ptr) {
                invokeSlot(f, ui, c, self.*);
            } else {
                invokeSlot(f, ui, c, self);
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────
// v0.2.0 additions: Label, Alert, Breadcrumb, Tabs, Pagination
// ─────────────────────────────────────────────────────────────

/// Form label — bold small-caps text styled for field headings.
pub inline fn Label(self: anytype, ui: anytype, c: anytype, props: LabelProps) void {
    _ = self;
    var opts = TextOptions{
        .color_text = Color{ .r = 17, .g = 24, .b = 39 },
        .font_size = 14,
        .font_weight = 600,
        .padding = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    };
    opts.id_extra = props.id_extra;
    ui.text(c, props.text, opts);
}

/// Alert block — colored border + title + text. Variants: info, success, warning, error.
pub inline fn Alert(self: anytype, ui: anytype, c: anytype, props: AlertProps) void {
    _ = self;
    const variant = props.variant;
    const border: Color = if (std.mem.eql(u8, variant, "error"))
        Color{ .r = 239, .g = 68, .b = 68 }
    else if (std.mem.eql(u8, variant, "warning"))
        Color{ .r = 234, .g = 179, .b = 8 }
    else if (std.mem.eql(u8, variant, "success"))
        Color{ .r = 34, .g = 197, .b = 94 }
    else
        Color{ .r = 59, .g = 130, .b = 246 };

    const alert_id = props.id_extra;
    var box = ui.column(c, .{
        .padding = .{ .x = 12, .y = 8, .w = 12, .h = 8 },
        .radius = 6,
        .id_extra = alert_id,
    });
    defer box.end();

    if (props.title.len != 0) {
        ui.text(c, props.title, .{
            .color_text = border,
            .font_size = 14,
            .font_weight = 700,
            .padding = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
            .id_extra = if (alert_id) |id| id + 1 else null,
        });
    }
    if (props.text.len > 0) {
        ui.text(c, props.text, .{
            .color_text = Color{ .r = 17, .g = 24, .b = 39 },
            .font_size = 14,
            .padding = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
            .id_extra = if (alert_id) |id| id + 2 else null,
        });
    }
}

/// Breadcrumb navigation — "Home / Users / Alice" rendered as path.
/// Takes a slash-separated string in `path`.
pub inline fn Breadcrumb(self: anytype, ui: anytype, c: anytype, props: BreadcrumbProps) void {
    _ = self;
    const path: []const u8 = props.path;
    const base_id: usize = props.id_extra orelse 0;

    var b = ui.row(c, .{
        .gap = 4,
        .id_extra = base_id,
    });
    defer b.end();

    var it = std.mem.splitScalar(u8, path, '/');
    var first = true;
    var seg_idx: usize = 0;
    while (it.next()) |seg| : (seg_idx += 1) {
        const trimmed = std.mem.trim(u8, seg, " \t");
        if (trimmed.len == 0) continue;
        if (!first) {
            ui.text(c, " / ", .{
                .color_text = Color{ .r = 107, .g = 114, .b = 128 },
                .font_size = 14,
                .padding = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
            });
        }
        first = false;
        ui.text(c, trimmed, .{
            .color_text = Color{ .r = 59, .g = 130, .b = 246 },
            .font_size = 14,
            .padding = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
        });
    }
}

/// Tabs — labels is a comma-separated string, selected is a `*usize`.
/// Content is the `.content` fn field (emitted by the generator when the tag has children).
pub inline fn Tabs(self: anytype, ui: anytype, c: anytype, props: TabsProps) void {
    const labels_str: []const u8 = props.labels;
    const selected: *usize = props.selected;
    const base_id: usize = props.id_extra orelse 0;

    var b = ui.row(c, .{
        .gap = 2,
        .id_extra = base_id,
    });
    defer b.end();

    var it = std.mem.splitScalar(u8, labels_str, ',');
    var idx: usize = 0;
    while (it.next()) |raw| : (idx += 1) {
        const label = std.mem.trim(u8, raw, " \t");
        if (label.len == 0) continue;
        const is_active = idx == selected.*;
        const fill: Color = if (is_active)
            Color{ .r = 59, .g = 130, .b = 246 }
        else
            Color{ .r = 243, .g = 244, .b = 246 };
        const text_col: Color = if (is_active)
            Color{ .r = 255, .g = 255, .b = 255 }
        else
            Color{ .r = 17, .g = 24, .b = 39 };
        const clicked = ui.button(c, label, .{
            .color_fill = fill,
            .color_text = text_col,
            .padding = .{ .x = 12, .y = 6, .w = 12, .h = 6 },
            .radius = 4,
            .id_extra = base_id + 1000 + idx,
        });
        if (clicked) selected.* = idx;
    }

    invokeSlot(props.content, ui, c, self);
}

/// Pagination — "‹ 1 2 3 4 5 ›". total is count, selected is a `*usize` (0-indexed).
pub inline fn Pagination(self: anytype, ui: anytype, c: anytype, props: PaginationProps) void {
    _ = self;
    const total: usize = props.total;
    const selected: *usize = props.selected;
    const base_id: usize = props.id_extra orelse 0;

    var b = ui.row(c, .{
        .gap = 4,
        .id_extra = base_id,
    });
    defer b.end();

    const prev_clicked = ui.button(c, "<", .{
        .color_fill = Color{ .r = 243, .g = 244, .b = 246 },
        .color_text = Color{ .r = 17, .g = 24, .b = 39 },
        .padding = .{ .x = 8, .y = 4, .w = 8, .h = 4 },
        .radius = 4,
        .id_extra = base_id + 2000,
    });
    if (prev_clicked and selected.* > 0) selected.* -= 1;

    // Comptime string literals for page labels. A stack buffer from
    // bufPrint goes out of scope at end of each loop iteration, and Nanoui
    // holds the label pointer for rendering after the fn returns — the
    // stack slot gets overwritten and renders as "?" (invalid UTF-8).
    const page_labels = [_][]const u8{
        "1",  "2",  "3",  "4",  "5",  "6",  "7",  "8",  "9",  "10",
        "11", "12", "13", "14", "15", "16", "17", "18", "19", "20",
    };
    var i: usize = 0;
    while (i < total) : (i += 1) {
        const is_active = i == selected.*;
        const fill: Color = if (is_active)
            Color{ .r = 59, .g = 130, .b = 246 }
        else
            Color{ .r = 243, .g = 244, .b = 246 };
        const text_col: Color = if (is_active)
            Color{ .r = 255, .g = 255, .b = 255 }
        else
            Color{ .r = 17, .g = 24, .b = 39 };
        const label: []const u8 = if (i < page_labels.len) page_labels[i] else "?";
        const clicked = ui.button(c, label, .{
            .color_fill = fill,
            .color_text = text_col,
            .padding = .{ .x = 8, .y = 4, .w = 8, .h = 4 },
            .radius = 4,
            .id_extra = base_id + 2100 + i,
        });
        if (clicked) selected.* = i;
    }

    const next_clicked = ui.button(c, ">", .{
        .color_fill = Color{ .r = 243, .g = 244, .b = 246 },
        .color_text = Color{ .r = 17, .g = 24, .b = 39 },
        .padding = .{ .x = 8, .y = 4, .w = 8, .h = 4 },
        .radius = 4,
        .id_extra = base_id + 2200,
    });
    if (next_clicked and selected.* + 1 < total) selected.* += 1;
}
