//! M7 WP 7.1/7.4: signal semantics + retained binding runtime.

const std = @import("std");
const signals = @import("../lib/signals.zig");
const retained = @import("../lib/retained.zig");
const headless = @import("../lib/headless.zig");

const Counter = struct {
    n: usize = 0,
    fn bump(ctx: *anyopaque) void {
        const self: *Counter = @ptrCast(@alignCast(ctx));
        self.n += 1;
    }
};

var batch_target: ?*signals.Signal(i32) = null;
fn batchSets() void {
    const sig = batch_target.?;
    sig.set(3);
    sig.set(4);
}

test "signals: set notifies, equal values do not, batching collapses" {
    var sig = signals.Signal(i32).init(std.testing.allocator, 1);
    defer sig.deinit();
    var counter = Counter{};
    try sig.base.subscribe(.{ .notify = Counter.bump, .ctx = &counter });

    sig.set(1); // equal: no-op
    try std.testing.expectEqual(@as(usize, 0), counter.n);
    sig.set(2);
    try std.testing.expectEqual(@as(usize, 1), counter.n);

    batch_target = &sig;
    defer batch_target = null;
    signals.batch(std.testing.allocator, batchSets);
    // Two sets inside one batch produced exactly one more notification.
    try std.testing.expectEqual(@as(usize, 2), counter.n);
    try std.testing.expectEqual(@as(i32, 4), sig.get());
}

test "signals: memo is lazy and invalidates on source change" {
    var src = signals.Signal(i32).init(std.testing.allocator, 2);
    defer src.deinit();
    const Double = struct {
        fn compute(s: *signals.Signal(i32)) i32 {
            return s.get() * 2;
        }
    };
    var memo = signals.Memo(i32, signals.Signal(i32), Double.compute).init(&src);
    try memo.attach();
    try std.testing.expectEqual(@as(i32, 4), memo.get());
    src.set(10);
    try std.testing.expectEqual(@as(i32, 20), memo.get());
}

test "signals: effect runs, re-runs, and stops after dispose" {
    var sig = signals.Signal(i32).init(std.testing.allocator, 0);
    defer sig.deinit();
    var counter = Counter{};
    var eff = signals.Effect.init(Counter.bump, &counter);
    try eff.attach(&sig.base);
    try std.testing.expectEqual(@as(usize, 1), counter.n); // initial run
    sig.set(1);
    try std.testing.expectEqual(@as(usize, 2), counter.n);
    eff.dispose();
    sig.set(2);
    try std.testing.expectEqual(@as(usize, 2), counter.n);
}

test "retained: signal write updates only the bound node (WP 7.4)" {
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const ui = headless.Adapter(headless.Scene);
    const col = ui.column(&scene, .{});
    ui.text(&scene, "static", .{});
    ui.text(&scene, "dynamic", .{});
    col.end();

    var view = retained.View.init(std.testing.allocator, &scene);
    defer view.deinit();
    var sig = signals.Signal([]const u8).init(std.testing.allocator, "hello");
    defer sig.deinit();
    // Scene nodes: 0 root, 1 group, 2 static text, 3 dynamic text.
    try view.bindText(3, &sig);
    try std.testing.expectEqualStrings("hello", scene.nodes.items[3].label);

    sig.set("world");
    try std.testing.expectEqualStrings("world", scene.nodes.items[3].label);
    try std.testing.expectEqualStrings("static", scene.nodes.items[2].label);
    try std.testing.expectEqual(@as(usize, 1), view.bindingAt(0).updates);
}

test "retained codegen: .get() holes emit bindText registrations (WP 7.4)" {
    const preprocess = @import("../rt/preprocess.zig");
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    zsx!{
        \\        <column>
        \\            <label>{ctx.title.get()}</label>
        \\            <label>static</label>
        \\        </column>
        \\    }
        \\}
    ;
    const out = try preprocess.preprocessRetained(a, src, "ret.zsx", 0, true);
    try std.testing.expect(std.mem.indexOf(u8, out, "bindText") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "&(ctx.title)") != null);
    // Immediate strategy emits no binding registration.
    const imm = try preprocess.preprocess(a, src, "ret.zsx", 0);
    try std.testing.expect(std.mem.indexOf(u8, imm, "bindText") == null);
}

test "retained adapter: generated-shape view updates via signal (WP 7.4)" {
    const ui = retained.Adapter(retained.View);
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    var view = retained.View.init(std.testing.allocator, &scene);
    defer view.deinit();
    var sig = signals.Signal([]const u8).init(std.testing.allocator, "one");
    defer sig.deinit();
    const col = ui.column(&view, .{});
    ui.text(&view, sig.get(), .{});
    ui.bindText(&view, 2, &sig);
    col.end();
    try std.testing.expectEqualStrings("one", scene.nodes.items[2].label);
    sig.set("two");
    try std.testing.expectEqualStrings("two", scene.nodes.items[2].label);
}

test "retained: bindTextById + hydration check by stable id (WP 7.4/7.6)" {
    const html_adapter = @import("../adapters/html.zig");
    var scene = try headless.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const ui = headless.Adapter(headless.Scene);
    const col = ui.column(&scene, .{ .id_extra = 11 });
    ui.text(&scene, "dyn", .{ .id_extra = 42 });
    col.end();

    var view = retained.View.init(std.testing.allocator, &scene);
    defer view.deinit();
    var sig = signals.Signal([]const u8).init(std.testing.allocator, "one");
    defer sig.deinit();
    try view.bindTextById(42, &sig);
    try std.testing.expectEqualStrings("one", scene.nodes.items[2].label);
    sig.set("two");
    try std.testing.expectEqualStrings("two", scene.nodes.items[2].label);

    const Out = html_adapter.Output(html_adapter.TestWriter);
    const HA = html_adapter.Adapter(Out);
    var w: html_adapter.TestWriter = .{};
    var css = html_adapter.Css.init(std.testing.allocator);
    defer css.deinit();
    var out = Out{ .w = &w, .css = &css };
    const hcol = HA.column(&out, .{ .id_extra = 11 });
    HA.text(&out, "two", .{ .id_extra = 42 });
    hcol.end();
    try std.testing.expect(try view.hydrateCheck(std.testing.allocator, w.output()));
}
