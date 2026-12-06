//! WP 2.8 slice: block-level `.zsxmap` + structural manifest.

const std = @import("std");
const preprocess = @import("../rt/preprocess.zig");
const sourcemap = @import("../rt/sourcemap.zig");

fn contains(list: []const []const u8, needle: []const u8) bool {
    for (list) |s| if (std.mem.eql(u8, s, needle)) return true;
    return false;
}

test "sourcemap: block lines and manifest lists components and events" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    zsx!{
        \\        <Card>
        \\            <Button on:click={ctx.save}>go</Button>
        \\        </Card>
        \\    }
        \\}
    ;
    const r = try preprocess.preprocessWithMap(a, src, "src/views/map_demo.zsx", 0);
    try std.testing.expectEqual(@as(usize, 1), r.map.blocks.len);
    const b = r.map.blocks[0];
    try std.testing.expectEqual(@as(usize, 2), b.source_start);
    try std.testing.expectEqual(@as(usize, 6), b.source_end);
    // I1: the emitted body starts on the source line and helpers move to EOF.
    try std.testing.expectEqual(b.source_start, b.generated_start);
    try std.testing.expect(b.generated_end >= b.generated_start);
    try std.testing.expect(contains(r.map.components, "Card"));
    try std.testing.expect(contains(r.map.components, "Button"));
    try std.testing.expect(contains(r.map.events, "click"));
    try std.testing.expectEqual(@as(usize, 2), r.map.elements.len);
    const card = r.map.elements[0];
    try std.testing.expectEqualStrings("Card", card.tag);
    try std.testing.expect(card.component);
    try std.testing.expectEqual(@as(usize, 1), card.slots.len);
    try std.testing.expectEqualStrings("content", card.slots[0]);
    const button = r.map.elements[1];
    try std.testing.expectEqualStrings("Button", button.tag);
    try std.testing.expectEqual(@as(usize, 1), button.props.len);
    try std.testing.expectEqualStrings("on:click", button.props[0].name);
    try std.testing.expectEqual(sourcemap.PropKind.expression, button.props[0].kind);
    try std.testing.expectEqualStrings("ctx.save", button.props[0].value);
    try std.testing.expect(button.props[0].source_off > card.source_off);
    try std.testing.expect(std.mem.indexOf(u8, r.code, "ctx.Card") != null);
}

test "I1: element statements start on their source lines" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    zsx!{
        \\        <column>
        \\            {if ctx.ok}
        \\                <label>A</label>
        \\            {:else}
        \\                <label>B</label>
        \\            {/if}
        \\        </column>
        \\    }
        \\}
    ;
    const r = try preprocess.preprocessWithMap(a, src, "src/views/i1.zsx", 0);
    var lines = std.mem.splitScalar(u8, r.code, '\n');
    var at: usize = 1;
    var label_a: ?usize = null;
    var label_b: ?usize = null;
    var column_line: ?usize = null;
    var if_line: ?usize = null;
    while (lines.next()) |l| : (at += 1) {
        if (std.mem.indexOf(u8, l, "ui.column") != null) column_line = at;
        if (std.mem.indexOf(u8, l, "if (ctx.ok)") != null) if_line = at;
        if (std.mem.indexOf(u8, l, "\"A\"") != null) label_a = at;
        if (std.mem.indexOf(u8, l, "\"B\"") != null) label_b = at;
    }
    try std.testing.expectEqual(@as(?usize, 3), column_line);
    try std.testing.expectEqual(@as(?usize, 4), if_line);
    try std.testing.expectEqual(@as(?usize, 5), label_a);
    try std.testing.expectEqual(@as(?usize, 7), label_b);
    try std.testing.expectEqual(@as(usize, 1), r.map.blocks.len);
    try std.testing.expectEqual(r.map.blocks[0].source_start, r.map.blocks[0].generated_start);
}

test "sourcemap: expression-position block is wrapped and mapped" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    const v = zsx!{
        \\        <label>expression</label>
        \\    };
        \\    v.render(ui, c);
        \\}
    ;
    const r = try preprocess.preprocessWithMap(a, src, "src/views/expr.zsx", 0);
    try std.testing.expect(std.mem.indexOf(u8, r.code, "ZsxView_0(@TypeOf(ui), @TypeOf(c), @TypeOf(ctx)){ .ctx = ctx }") != null);
    try std.testing.expect(std.mem.indexOf(u8, r.code, "v.render(ui, c);") != null);
    try std.testing.expectEqual(@as(usize, 1), r.map.blocks.len);
    try std.testing.expectEqual(@as(usize, 2), r.map.blocks[0].source_start);
}

test "sourcemap: toJson is stable for a real preprocess result" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    zsx!{ <label>x</label> }
        \\}
    ;
    const r = try preprocess.preprocessWithMap(a, src, "src/views/one.zsx", 0);
    const json = try r.map.toJson(a);
    try std.testing.expect(std.mem.startsWith(u8, json, "{\"schema\":4,\"source\":\"src/views/one.zsx\""));
    try std.testing.expect(std.mem.indexOf(u8, json, "\"elements\":[{\"tag\":\"label\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"blocks\":[{\"index\":0") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"mappings\":\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, r.code, "//@zsxmap:") == null);
    _ = sourcemap;
}

test "sourcemap: generated statement lines map to source columns (schema 2)" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    zsx!{ <label>x</label> }
        \\}
    ;
    const r = try preprocess.preprocessWithMap(a, src, "src/views/one.zsx", 0);
    // Locate the generated `ui.text` line and assert a mapping points at the
    // `<label>` on source line 2 (1-based), column of the tag.
    var line: usize = 1;
    var it = std.mem.splitScalar(u8, r.code, '\n');
    var found_line: ?usize = null;
    while (it.next()) |l| : (line += 1) {
        if (std.mem.indexOf(u8, l, "ui.text") != null) {
            found_line = line;
            break;
        }
    }
    try std.testing.expect(found_line != null);
    try std.testing.expectEqual(@as(usize, 2), found_line.?);
    const want_col = std.mem.indexOf(u8, src, "<label>").? - std.mem.lastIndexOfScalar(u8, src[0..std.mem.indexOf(u8, src, "<label>").?], '\n').? - 1;
    var hit = false;
    for (r.map.mappings) |m| {
        if (m.generated_line == found_line.?) {
            hit = true;
            try std.testing.expectEqual(@as(usize, 2), m.source_line);
            try std.testing.expectEqual(want_col, m.source_col);
            try std.testing.expectEqual(@as(usize, 0), m.block_index);
        }
    }
    try std.testing.expect(hit);
}

test "sourcemap: schema 4 records slots, props and source offsets" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    zsx!{
        \\        <column>
        \\            <Card title="Hi">
        \\                <Slot name="header"><label>H</label></Slot>
        \\            </Card>
        \\            <Button on:click={ctx.save}>body</Button>
        \\        </column>
        \\    }
        \\}
    ;
    const r = try preprocess.preprocessWithMap(a, src, "src/views/slots.zsx", 0);
    try std.testing.expectEqual(@as(usize, 4), r.map.elements.len);
    try std.testing.expectEqualStrings("column", r.map.elements[0].tag);
    try std.testing.expectEqual(@as(usize, 0), r.map.elements[0].props.len);
    const card = r.map.elements[1];
    try std.testing.expectEqualStrings("Card", card.tag);
    try std.testing.expectEqual(@as(usize, 1), card.props.len);
    try std.testing.expectEqualStrings("title", card.props[0].name);
    try std.testing.expectEqual(sourcemap.PropKind.string, card.props[0].kind);
    try std.testing.expectEqualStrings("Hi", card.props[0].value);
    try std.testing.expectEqual(@as(usize, 1), card.slots.len);
    try std.testing.expectEqualStrings("header", card.slots[0]);
    try std.testing.expectEqualStrings("label", r.map.elements[2].tag);
    const button = r.map.elements[3];
    try std.testing.expectEqualStrings("Button", button.tag);
    try std.testing.expectEqual(@as(usize, 1), button.props.len);
    try std.testing.expectEqualStrings("on:click", button.props[0].name);
    try std.testing.expectEqual(sourcemap.PropKind.expression, button.props[0].kind);
    try std.testing.expectEqualStrings("ctx.save", button.props[0].value);
    try std.testing.expectEqual(@as(usize, 1), button.slots.len);
    try std.testing.expectEqualStrings("content", button.slots[0]);
    try std.testing.expect(r.map.elements[2].source_off < button.source_off);
    const json = try r.map.toJson(a);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"elements\":[{\"tag\":\"column\",\"source\":") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"props\":[{\"name\":\"title\",\"kind\":\"string\",\"value\":\"Hi\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"slots\":[\"header\"]") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"slots\":[\"content\"]") != null);
    const parsed = try std.json.parseFromSlice(std.json.Value, a, json, .{});
    defer parsed.deinit();
    try std.testing.expect(parsed.value.object.get("elements").?.array.items.len == 4);
}

test "sourcemap: hoisted handler lines map to the event attribute" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    zsx!{
        \\        <Button on:click={ctx.save}>go</Button>
        \\    }
        \\}
    ;
    const r = try preprocess.preprocessWithMap(a, src, "src/views/handler.zsx", 0);
    var line: usize = 1;
    var it = std.mem.splitScalar(u8, r.code, '\n');
    var handler_line: ?usize = null;
    while (it.next()) |l| : (line += 1) {
        if (std.mem.indexOf(u8, l, "fn ZsxHandlerFactory_") != null) {
            handler_line = line;
            break;
        }
    }
    try std.testing.expect(handler_line != null);
    var saw_body = false;
    for (r.map.mappings) |m| {
        if (m.generated_line == handler_line.?) {
            try std.testing.expectEqual(@as(usize, 3), m.source_line);
            try std.testing.expectEqual(@as(usize, 0), m.block_index);
        }
        if (m.generated_line == handler_line.? + 1) {
            try std.testing.expectEqual(@as(usize, 3), m.source_line);
            saw_body = true;
        }
    }
    try std.testing.expect(saw_body);
    try std.testing.expect(std.mem.indexOf(u8, r.code, "//@zsxmap:") == null);
}

test "sourcemap: schema 4 records requires_caps and fallback overrides" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    zsx!{
        \\        <column>
        \\            <Input/>
        \\            <Button fallback="label">ok</Button>
        \\        </column>
        \\    }
        \\}
    ;
    const r = try preprocess.preprocessWithMap(a, src, "src/views/caps.zsx", 0);
    try std.testing.expect(contains(r.map.requires_caps, "layout_stack"));
    try std.testing.expect(contains(r.map.requires_caps, "input_text_entry"));
    try std.testing.expect(!contains(r.map.requires_caps, "input_button"));
    try std.testing.expectEqualStrings("input_text_entry", r.map.elements[1].caps[0]);
    try std.testing.expectEqualStrings("content_text", r.map.elements[2].caps[0]);
    const json = try r.map.toJson(a);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"requires_caps\":[\"content_text\",\"input_text_entry\",\"layout_stack\"]") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"caps\":[\"input_text_entry\"]") != null);
}

test "sourcemap: firstMissingCapability reports the first unsupported element" {
    const map = sourcemap.Map{
        .source = "x.zsx",
        .generated_lines = 1,
        .blocks = &.{},
        .elements = &.{
            .{ .tag = "column", .source_off = 10, .component = false, .caps = &.{"layout_stack"} },
            .{ .tag = "Input", .source_off = 42, .component = true, .caps = &.{"input_text_entry"} },
        },
    };
    var caps: @import("../rt/backend.zig").Capabilities = .{ .layout_stack = true };
    const missing = sourcemap.firstMissingCapability(map, caps).?;
    try std.testing.expectEqualStrings("input_text_entry", missing.cap);
    try std.testing.expectEqualStrings("Input", missing.tag);
    try std.testing.expectEqual(@as(usize, 42), missing.source_off);
    caps.input_text_entry = true;
    try std.testing.expect(sourcemap.firstMissingCapability(map, caps) == null);
}

test "sourcemap: 30 capability lint negative cases" {
    const backend = @import("../rt/backend.zig");
    const Case = struct { tag: []const u8, cap: []const u8 };
    const cases = [_]Case{
        .{ .tag = "column", .cap = "layout_stack" },
        .{ .tag = "row", .cap = "layout_row" },
        .{ .tag = "label", .cap = "content_text" },
        .{ .tag = "button", .cap = "input_button" },
        .{ .tag = "Button", .cap = "input_button" },
        .{ .tag = "Checkbox", .cap = "input_checkbox" },
        .{ .tag = "Divider", .cap = "content_divider" },
        .{ .tag = "Input", .cap = "input_text_entry" },
        .{ .tag = "Textarea", .cap = "input_textarea" },
        .{ .tag = "Progress", .cap = "feedback_progress" },
        .{ .tag = "Skeleton", .cap = "feedback_skeleton" },
        .{ .tag = "Slider", .cap = "input_slider" },
        .{ .tag = "Switch", .cap = "input_toggle" },
        .{ .tag = "Badge", .cap = "content_text" },
        .{ .tag = "Caption", .cap = "content_text" },
        .{ .tag = "Heading", .cap = "content_text" },
        .{ .tag = "Label", .cap = "content_text" },
        .{ .tag = "Link", .cap = "content_text" },
        .{ .tag = "Breadcrumb", .cap = "content_text" },
        .{ .tag = "Pagination", .cap = "content_text" },
        .{ .tag = "Card", .cap = "layout_stack" },
        .{ .tag = "Section", .cap = "layout_stack" },
        .{ .tag = "Tabs", .cap = "layout_stack" },
        .{ .tag = "Alert", .cap = "layout_stack" },
        .{ .tag = "ui.column", .cap = "layout_stack" },
        .{ .tag = "ui.Button", .cap = "input_button" },
        .{ .tag = "shadcn.Input", .cap = "input_text_entry" },
        .{ .tag = "components.Textarea", .cap = "input_textarea" },
        .{ .tag = "widgets.Progress", .cap = "feedback_progress" },
        .{ .tag = "app.Switch", .cap = "input_toggle" },
    };
    const empty: backend.Capabilities = .{};
    for (cases) |case| {
        const map = sourcemap.Map{
            .source = "neg.zsx",
            .generated_lines = 1,
            .blocks = &.{},
            .elements = &.{.{
                .tag = case.tag,
                .source_off = 7,
                .component = false,
                .caps = &.{case.cap},
            }},
        };
        const missing = sourcemap.firstMissingCapability(map, empty).?;
        try std.testing.expectEqualStrings(case.cap, missing.cap);
        try std.testing.expectEqualStrings(case.tag, missing.tag);
        try std.testing.expectEqualStrings(case.cap, @tagName(backend.tagCapability(case.tag).?));
    }
}
