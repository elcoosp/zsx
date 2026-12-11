//! M4 WP 4.8: a11y tree in the IR + build-time lints (ZSX0025–ZSX0027).

const std = @import("std");
const a11y = @import("../rt/a11y.zig");
const hir = @import("../rt/hir.zig");
const checker = @import("../rt/checker.zig");
const diag = @import("../rt/diag.zig");
const style = @import("../rt/style.zig");

fn countCodes(list: diag.List, code: diag.Code) usize {
    var n: usize = 0;
    for (list.items.items) |d| if (d.code == code) {
        n += 1;
    };
    return n;
}

fn check(a: std.mem.Allocator, src: []const u8) !diag.List {
    var list = diag.List.init(a);
    try checker.checkSource(a, src, "t.zsx", .{}, &list);
    return list;
}

test "a11y: builds roles, names and states from HIR" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const view = try hir.buildMarkup(a,
        \\<column>
        \\  <label>Title</label>
        \\  <button>Save</button>
        \\  <Checkbox text="Remember" checked={true} />
        \\  <Slider label="Volume" value="0.5" />
        \\</column>
    , "t.zsx", 0);
    const tree = try a11y.build(a, view);
    const dump = try tree.dump(a);
    try std.testing.expect(std.mem.indexOf(u8, dump, "button name=static \"Save\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, dump, "checkbox name=static \"Remember\" checked=true") != null);
    try std.testing.expect(std.mem.indexOf(u8, dump, "slider name=static \"Volume\"") != null);
    var slider_value: ?f32 = null;
    for (tree.children[0].children) |c| if (c.role == .slider) {
        slider_value = c.value;
    };
    try std.testing.expectEqual(@as(?f32, 0.5), slider_value);
}

test "a11y: static missing name flagged, dynamic name suppressed" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    var list = try check(a, "pub fn v() void { zsx!{ <column><Input buffer={&ctx.buf} placeholder=\"Name\" /></column> } }");
    try std.testing.expectEqual(@as(usize, 1), countCodes(list, .a11y_missing_name));

    // Dynamic (expression) name: never flagged — tracked in stats instead.
    list = try check(a, "pub fn v() void { zsx!{ <column><Button>{ctx.title}</Button></column> } }");
    try std.testing.expectEqual(@as(usize, 0), countCodes(list, .a11y_missing_name));

    const view = try hir.buildMarkup(a, "<column><Button>{ctx.title}</Button></column>", "t.zsx", 0);
    const idx = try diag.LineIndex.build(a, "<column><Button>{ctx.title}</Button></column>");
    var list2 = diag.List.init(a);
    const stats = try a11y.lint(a, view, 0, idx, "t.zsx", &list2);
    try std.testing.expectEqual(@as(usize, 1), stats.dynamic_names_suppressed);
    try std.testing.expectEqual(@as(usize, 0), stats.missing_names);
}

test "a11y: preceding Label names the following input" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const list = try check(a, "pub fn v() void { zsx!{ <column><Label text=\"Email\" /><Input buffer={&ctx.buf} placeholder=\"you@x\" /></column> } }");
    try std.testing.expectEqual(@as(usize, 0), countCodes(list, .a11y_missing_name));
}

test "a11y: nested focusable and positive tabindex are focus traps" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var list = try check(a, "pub fn v() void { zsx!{ <column><button>Outer<button>Inner</button></button></column> } }");
    try std.testing.expectEqual(@as(usize, 1), countCodes(list, .a11y_focus_trap));

    list = try check(a, "pub fn v() void { zsx!{ <column><button tabindex=\"3\">Jump</button></column> } }");
    try std.testing.expectEqual(@as(usize, 1), countCodes(list, .a11y_focus_trap));

    list = try check(a, "pub fn v() void { zsx!{ <column><button tabindex=\"0\">Fine</button></column> } }");
    try std.testing.expectEqual(@as(usize, 0), countCodes(list, .a11y_focus_trap));
}

test "a11y: contrast ratio math and low-contrast lint" {
    try std.testing.expectApproxEqAbs(@as(f32, 21.0), a11y.contrastRatio(.{ .r = 0, .g = 0, .b = 0 }, .{ .r = 255, .g = 255, .b = 255 }), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), a11y.contrastRatio(.{ .r = 12, .g = 34, .b = 56 }, .{ .r = 12, .g = 34, .b = 56 }), 0.001);

    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // White on yellow-500 (~2.1:1) fails even the 3:1 control threshold.
    var list = try check(a, "pub fn v() void { zsx!{ <column><button class=\"bg-yellow-500 text-white\">Go</button></column> } }");
    try std.testing.expectEqual(@as(usize, 1), countCodes(list, .a11y_low_contrast));
    // White on blue-500 (3.68:1) passes the 3:1 threshold for controls.
    list = try check(a, "pub fn v() void { zsx!{ <column><button class=\"bg-blue-500 text-white\">Go</button></column> } }");
    try std.testing.expectEqual(@as(usize, 0), countCodes(list, .a11y_low_contrast));
    _ = style.parseClasses;
}

test "a11y: zsx-ignore suppresses the warning for one block" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const list = try check(a, "// zsx-ignore ZSX0025\npub fn v() void { zsx!{ <column><Input buffer={&ctx.buf} /></column> } }");
    try std.testing.expectEqual(@as(usize, 0), countCodes(list, .a11y_missing_name));
}
