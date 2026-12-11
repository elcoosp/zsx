pub fn view(ui: anytype, c: anytype, ctx: anytype) void {
    {
        var b_0 = ui.column(c, .{ .id_extra = @as(usize, @truncate(@as(u64, 7639376207582633036))), .padding = .{ .x = 16, .y = 16, .w = 16, .h = 16 }, .gap = 8 });
        defer b_0.end();
        ctx.Heading(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 5926580652364607609))), .size = 1, .text = "ZSX Playground" });
        ctx.Caption(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 5167105967448926734))), .text = "Twenty components, one source, two frameworks." });

        {
            var b_3 = ui.row(c, blk: {
                var o = ZsxStyleTable(ui).table[0];
                o.id_extra = @as(usize, @truncate(@as(u64, 18323628786944020343)));
                break :blk o;
            });
            defer b_3.end();
            ctx.Badge(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 9934910740124904118))), .color = "blue", .text = "new" });
            ctx.Badge(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 16774922983388870938))), .color = "green", .text = "stable" });
            ctx.Badge(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 16881653162227498386))), .color = "red", .text = "deprecated" });
        }

        const zsx_slot_state_1 = ZsxSlotFactory_1(@TypeOf(ui) == type, if (@TypeOf(ui) == type) ui else @TypeOf(ui), @TypeOf(c) == type, if (@TypeOf(c) == type) c else @TypeOf(c), @TypeOf(ctx) == type, if (@TypeOf(ctx) == type) ctx else @TypeOf(ctx)){};
        ctx.Section(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 2875652844477708197))), .title = "Forms", .content = .{ .context = @as(?*const anyopaque, @ptrCast(&zsx_slot_state_1)), .invoke_fn = @TypeOf(zsx_slot_state_1).invoke } });

        const zsx_slot_state_2 = ZsxSlotFactory_2(@TypeOf(ui) == type, if (@TypeOf(ui) == type) ui else @TypeOf(ui), @TypeOf(c) == type, if (@TypeOf(c) == type) c else @TypeOf(c), @TypeOf(ctx) == type, if (@TypeOf(ctx) == type) ctx else @TypeOf(ctx)){};
        ctx.Section(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 9516720708520363426))), .title = "Progress", .content = .{ .context = @as(?*const anyopaque, @ptrCast(&zsx_slot_state_2)), .invoke_fn = @TypeOf(zsx_slot_state_2).invoke } });

        ctx.Divider(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 16147670763579208375))) });

        const zsx_slot_state_3 = ZsxSlotFactory_3(@TypeOf(ui) == type, if (@TypeOf(ui) == type) ui else @TypeOf(ui), @TypeOf(c) == type, if (@TypeOf(c) == type) c else @TypeOf(c), @TypeOf(ctx) == type, if (@TypeOf(ctx) == type) ctx else @TypeOf(ctx)){};
        ctx.Section(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 4905593449239676867))), .title = "Settings", .content = .{ .context = @as(?*const anyopaque, @ptrCast(&zsx_slot_state_3)), .invoke_fn = @TypeOf(zsx_slot_state_3).invoke } });

        const zsx_slot_state_4 = ZsxSlotFactory_4(@TypeOf(ui) == type, if (@TypeOf(ui) == type) ui else @TypeOf(ui), @TypeOf(c) == type, if (@TypeOf(c) == type) c else @TypeOf(c), @TypeOf(ctx) == type, if (@TypeOf(ctx) == type) ctx else @TypeOf(ctx)){};
        ctx.Section(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 17498865839957423718))), .title = "Loading", .content = .{ .context = @as(?*const anyopaque, @ptrCast(&zsx_slot_state_4)), .invoke_fn = @TypeOf(zsx_slot_state_4).invoke } });

        const zsx_slot_state_5 = ZsxSlotFactory_5(@TypeOf(ui) == type, if (@TypeOf(ui) == type) ui else @TypeOf(ui), @TypeOf(c) == type, if (@TypeOf(c) == type) c else @TypeOf(c), @TypeOf(ctx) == type, if (@TypeOf(ctx) == type) ctx else @TypeOf(ctx)){};
        ctx.Section(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 3304723772435386396))), .title = "Actions", .content = .{ .context = @as(?*const anyopaque, @ptrCast(&zsx_slot_state_5)), .invoke_fn = @TypeOf(zsx_slot_state_5).invoke } });

        const zsx_slot_state_6 = ZsxSlotFactory_6(@TypeOf(ui) == type, if (@TypeOf(ui) == type) ui else @TypeOf(ui), @TypeOf(c) == type, if (@TypeOf(c) == type) c else @TypeOf(c), @TypeOf(ctx) == type, if (@TypeOf(ctx) == type) ctx else @TypeOf(ctx)){};
        ctx.Card(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 17462639109978853242))), .content = .{ .context = @as(?*const anyopaque, @ptrCast(&zsx_slot_state_6)), .invoke_fn = @TypeOf(zsx_slot_state_6).invoke } });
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
            ctx.Label(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 514384834856918853))), .text = "Name" });
            ctx.Input(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 15127211063882864323))), .buffer = &ctx.name, .placeholder = "Your name" });
            ctx.Label(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 12441689610853042002))), .text = "Email" });
            ctx.Input(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 881980616527644779))), .buffer = &ctx.email, .placeholder = "you@example.com" });
            ctx.Label(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 2033502342470462589))), .text = "Notes" });
            ctx.Textarea(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 9827759307140854946))), .buffer = &ctx.notes, .placeholder = "Notes..." });
            ctx.Checkbox(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 5818368369261804679))), .checked = &ctx.remember, .text = "Remember me" });
            ctx.Switch(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 12710216603922113043))), .checked = &ctx.notifications, .text = "Notifications" });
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
            ctx.Progress(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 14805846315092575207))), .value = ctx.completion });
            ctx.Caption(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 1180847795333590570))), .text = "Completion progress" });
        }
    };
}

fn ZsxSlotFactory_3(comptime ui_is_type: bool, comptime Ui: type, comptime c_is_type: bool, comptime C: type, comptime ctx_is_type: bool, comptime Ctx: type) type {
    return struct {
        fn invoke(raw: ?*const anyopaque, ui_raw: *anyopaque, c_raw: *anyopaque, ctx_raw: *anyopaque) void {
            const self: *const @This() = @ptrCast(@alignCast(raw.?));
            const ui = if (comptime ui_is_type) Ui else @as(*const Ui, @ptrCast(@alignCast(ui_raw))).*;
            const c = if (comptime c_is_type) C else @as(*const C, @ptrCast(@alignCast(c_raw))).*;
            const ctx = if (comptime ctx_is_type) Ctx else @as(*const Ctx, @ptrCast(@alignCast(ctx_raw))).*;
            _ = self;
            {
                var b_23 = ui.row(c, blk: {
                    var o = ZsxStyleTable(ui).table[0];
                    o.id_extra = @as(usize, @truncate(@as(u64, 5638011451884366783)));
                    break :blk o;
                });
                defer b_23.end();
                ctx.Label(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 1863029924368684168))), .text = "Volume:" });
                ctx.Slider(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 12889380022863438488))), .value = &ctx.volume });
            }
        }
    };
}

fn ZsxSlotFactory_4(comptime ui_is_type: bool, comptime Ui: type, comptime c_is_type: bool, comptime C: type, comptime ctx_is_type: bool, comptime Ctx: type) type {
    return struct {
        fn invoke(raw: ?*const anyopaque, ui_raw: *anyopaque, c_raw: *anyopaque, ctx_raw: *anyopaque) void {
            const self: *const @This() = @ptrCast(@alignCast(raw.?));
            const ui = if (comptime ui_is_type) Ui else @as(*const Ui, @ptrCast(@alignCast(ui_raw))).*;
            const c = if (comptime c_is_type) C else @as(*const C, @ptrCast(@alignCast(c_raw))).*;
            const ctx = if (comptime ctx_is_type) Ctx else @as(*const Ctx, @ptrCast(@alignCast(ctx_raw))).*;
            _ = self;
            ctx.Skeleton(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 17077680955948803138))), .width = 320, .height = 24 });
            ctx.Skeleton(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 18005326855536637060))), .width = 220, .height = 16 });
            ctx.Skeleton(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 14336015111421647585))), .width = 280, .height = 16 });
        }
    };
}

fn ZsxSlotFactory_5(comptime ui_is_type: bool, comptime Ui: type, comptime c_is_type: bool, comptime C: type, comptime ctx_is_type: bool, comptime Ctx: type) type {
    return struct {
        fn invoke(raw: ?*const anyopaque, ui_raw: *anyopaque, c_raw: *anyopaque, ctx_raw: *anyopaque) void {
            const self: *const @This() = @ptrCast(@alignCast(raw.?));
            const ui = if (comptime ui_is_type) Ui else @as(*const Ui, @ptrCast(@alignCast(ui_raw))).*;
            const c = if (comptime c_is_type) C else @as(*const C, @ptrCast(@alignCast(c_raw))).*;
            const ctx = if (comptime ctx_is_type) Ctx else @as(*const Ctx, @ptrCast(@alignCast(ctx_raw))).*;
            _ = self;
            {
                var b_33 = ui.row(c, blk: {
                    var o = ZsxStyleTable(ui).table[0];
                    o.id_extra = @as(usize, @truncate(@as(u64, 17648181588267203535)));
                    break :blk o;
                });
                defer b_33.end();
                ctx.Button(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 6058396742659530442))), .variant = "primary", .text = "Install" });
                ctx.Button(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 16816477708494708078))), .variant = "secondary", .text = "Docs" });
                ctx.Button(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 7046067702229565891))), .variant = "danger", .text = "Remove" });
            }
        }
    };
}

fn ZsxSlotFactory_6(comptime ui_is_type: bool, comptime Ui: type, comptime c_is_type: bool, comptime C: type, comptime ctx_is_type: bool, comptime Ctx: type) type {
    return struct {
        fn invoke(raw: ?*const anyopaque, ui_raw: *anyopaque, c_raw: *anyopaque, ctx_raw: *anyopaque) void {
            const self: *const @This() = @ptrCast(@alignCast(raw.?));
            const ui = if (comptime ui_is_type) Ui else @as(*const Ui, @ptrCast(@alignCast(ui_raw))).*;
            const c = if (comptime c_is_type) C else @as(*const C, @ptrCast(@alignCast(c_raw))).*;
            const ctx = if (comptime ctx_is_type) Ctx else @as(*const Ctx, @ptrCast(@alignCast(ctx_raw))).*;
            _ = self;
            ctx.Caption(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 18385586056944500455))), .text = "Card content goes here." });
            ctx.Link(ui, c, .{ .id_extra = @as(usize, @truncate(@as(u64, 4521057377833860896))), .text = "Learn more" });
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

// generated by zsx from src/views/playground.zsx
// do not edit by hand
