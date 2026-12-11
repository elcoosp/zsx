pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
    {
        var b_0 = ui.column(c, .{ .id_extra = @as(usize, @truncate(@as(u64, 8673640560065951159))), .padding = .{ .x = 8, .y = 8, .w = 8, .h = 8 }, .gap = 16 });
        defer b_0.end();
        ctx.Heading(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 14606541913456760445))), .size = 1, .text = "Component Library" });
        ctx.Caption(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 1274738675959753082))), .text = "Heading, Caption, Link, Section" });
        {
            var b_3 = ui.row(c, blk: {
                var o = ZsxStyleTable(ui).table[0];
                o.id_extra = @as(usize, @truncate(@as(u64, 11180265999613501987)));
                break :blk o;
            });
            defer b_3.end();
            ctx.Link(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 16626814109577703559))), .text = "documentation" });
            ctx.Caption(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 13190348524908100870))), .text = "\xc2\xb7" });
            ctx.Link(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 11318379452022855324))), .text = "examples" });
            ctx.Caption(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 17867387408142202356))), .text = "\xc2\xb7" });
            ctx.Link(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 16417355258402651120))), .text = "changelog" });
        }

        const zsx_slot_state_1 = ZsxSlotFactory_1(@TypeOf(ui) == type, if (@TypeOf(ui) == type) ui else @TypeOf(ui), @TypeOf(c) == type, if (@TypeOf(c) == type) c else @TypeOf(c), @TypeOf(ctx) == type, if (@TypeOf(ctx) == type) ctx else @TypeOf(ctx)){};
        ctx.Section(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 6000053502037939891))), .title = "Getting Started", .content = .{ .context = @as(?*const anyopaque, @ptrCast(&zsx_slot_state_1)), .invoke_fn = @TypeOf(zsx_slot_state_1).invoke } });

        const zsx_slot_state_2 = ZsxSlotFactory_2(@TypeOf(ui) == type, if (@TypeOf(ui) == type) ui else @TypeOf(ui), @TypeOf(c) == type, if (@TypeOf(c) == type) c else @TypeOf(c), @TypeOf(ctx) == type, if (@TypeOf(ctx) == type) ctx else @TypeOf(ctx)){};
        ctx.Section(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 15351504013854558986))), .title = "What is Included", .content = .{ .context = @as(?*const anyopaque, @ptrCast(&zsx_slot_state_2)), .invoke_fn = @TypeOf(zsx_slot_state_2).invoke } });
    }
}
fn ZsxSlotFactory_1(comptime ui_is_type: bool, comptime Ui: type, comptime c_is_type: bool, comptime C: type, comptime ctx_is_type: bool, comptime Ctx: type) type {
    return struct {
        fn invoke(raw: ?*const anyopaque, ui_raw: *anyopaque, c_raw: *anyopaque, ctx_raw: *anyopaque) void {
            const self: *const @This() = @ptrCast(@alignCast(raw.?));
            const ui = if (comptime ui_is_type) Ui else @as(*const Ui, @ptrCast(@alignCast(ui_raw))).*;
            const c = if (comptime c_is_type) C else @as(*const C, @ptrCast(@alignCast(c_raw))).*;
            const ctx = if (comptime ctx_is_type) Ctx else @as(*const Ctx, @ptrCast(@alignCast(ctx_raw))).*;
            _ = self;
            ctx.Caption(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 18296479662750983951))), .text = "Four components, zero adapter changes." });
            {
                var b_11 = ui.row(c, blk: {
                    var o = ZsxStyleTable(ui).table[0];
                    o.id_extra = @as(usize, @truncate(@as(u64, 14289473090928435037)));
                    break :blk o;
                });
                defer b_11.end();
                _ = ui.button(c, "Install", .{ .id_extra = @as(usize, @truncate(@as(u64, 2115585467221582406))), .color_fill = .{ .r = 59, .g = 130, .b = 246, .a = 255 }, .color_text = .{ .r = 255, .g = 255, .b = 255, .a = 255 }, .padding = .{ .x = 16, .y = 8, .w = 16, .h = 8 } });
                _ = ui.button(c, "Docs", .{ .id_extra = @as(usize, @truncate(@as(u64, 4556930783374472218))), .color_fill = .{ .r = 243, .g = 244, .b = 246, .a = 255 }, .color_text = .{ .r = 0, .g = 0, .b = 0, .a = 255 }, .padding = .{ .x = 16, .y = 8, .w = 16, .h = 8 } });
            }
        }
    };
}

fn ZsxSlotFactory_2(comptime ui_is_type: bool, comptime Ui: type, comptime c_is_type: bool, comptime C: type, comptime ctx_is_type: bool, comptime Ctx: type) type {
    return struct {
        fn invoke(raw: ?*const anyopaque, ui_raw: *anyopaque, c_raw: *anyopaque, ctx_raw: *anyopaque) void {
            const self: *const @This() = @ptrCast(@alignCast(raw.?));
            const ui = if (comptime ui_is_type) Ui else @as(*const Ui, @ptrCast(@alignCast(ui_raw))).*;
            const c = if (comptime c_is_type) C else @as(*const C, @ptrCast(@alignCast(c_raw))).*;
            const ctx = if (comptime ctx_is_type) Ctx else @as(*const Ctx, @ptrCast(@alignCast(ctx_raw))).*;
            _ = self;
            ctx.Link(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 6870282707898058))), .text = "Heading" });
            ctx.Link(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 12869183412229374501))), .text = "Caption" });
            ctx.Link(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 17308232512572248285))), .text = "Link" });
            ctx.Link(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 1691917998525458675))), .text = "Section" });
        }
    };
}

fn ZsxStyleTable(comptime U: type) type {
    return struct {
        pub const table = [_]U.UiOptions{
            .{ .gap = 8 },
        };
    };
}

// generated by zsx from src/views/component_lib_demo.zsx
// do not edit by hand
