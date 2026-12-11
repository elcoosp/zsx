//! Aggregates the cost analyzer's unit tests into the root test run.
const std = @import("std");
const cost = @import("../rt/cost.zig");

test {
    _ = @import("../rt/cost.zig");
}

test "cost: HIR static ratio classifies static vs dynamic nodes (WP 7.2)" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
        \\    zsx!{
        \\        <column>
        \\            <label>Static</label>
        \\            <label>{ctx.dynamic}</label>
        \\        </column>
        \\    }
        \\}
        \\
    ;
    const r = try cost.analyze(a, src);
    try std.testing.expect(r.hir_nodes > 0);
    try std.testing.expect(r.hir_static > 0);
    try std.testing.expect(r.hir_static < r.hir_nodes);
    try std.testing.expect(r.staticRatio() > 0 and r.staticRatio() < 1);
}
