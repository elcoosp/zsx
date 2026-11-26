//! Zero-allocation event callback (master-plan WP 2.6).
//!
//! `Callback(T)` is two pointers by value: a context pointer and a
//! monomorphised trampoline. There is no closure allocation, no vtable lookup
//! and no hidden state; passing a callback never touches the heap.
//!
//! Components take typed callbacks in their `Props`:
//!
//!     pub const Props = struct {
//!         on_toggle: zsx.Callback(u32) = .{},
//!     };
//!
//! and invoke them with `props.on_toggle.call(item.id)`. The default value
//! (`.{}`) is a safe no-op, so optional callbacks need no `?` and callers do
//! not have to fabricate a dummy function.
//!
//!     var ctx: *App = ...;
//!     const cb = zsx.Callback(u32).init(ctx, App.toggle);
//!     cb.call(7);
//!
//! Generated markup handlers (`on:click={…}`) are a different, compiler-emitted
//! representation; both protocols are accepted by `shadcn.invokeHandler`.

const std = @import("std");

pub fn Callback(comptime T: type) type {
    return struct {
        const Self = @This();

        /// Opaque pointer to the receiver. `null` selects the no-op trampoline.
        context: ?*anyopaque = null,
        /// Type-erased trampoline `fn(context, arg)`.
        call_fn: *const fn (?*const anyopaque, T) void = noopThunk,

        /// Bind `ctx` (any pointer) and `f` (a function taking that pointer and
        /// a `T`) into a callback value. `f` must be comptime-known so the
        /// trampoline can be monomorphised; this is the zero-allocation seam.
        pub fn init(ctx: anytype, comptime f: fn (@TypeOf(ctx), T) void) Self {
            const P = @TypeOf(ctx);
            const Thunk = struct {
                fn invoke(raw: ?*const anyopaque, arg: T) void {
                    const ptr: P = @ptrCast(@alignCast(@constCast(raw.?)));
                    f(ptr, arg);
                }
            };
            return .{ .context = @ptrCast(@constCast(ctx)), .call_fn = Thunk.invoke };
        }

        /// Invoke the callback. A default-constructed value does nothing.
        pub fn call(self: Self, arg: T) void {
            self.call_fn(self.context, arg);
        }

        /// True when this value points at a real receiver/trampoline.
        pub fn isSet(self: Self) bool {
            return self.context != null;
        }

        fn noopThunk(_: ?*const anyopaque, _: T) void {}
    };
}

/// `Callback(void)` sugar: `cb.invoke()` is `cb.call({})`.
pub fn invokeVoid(self: Callback(void)) void {
    self.call({});
}

/// Type-erased event handler (WP 2.6). Generated handlers capture their
/// surrounding `ctx` and any loop locals in a local state struct; `invoke`
/// takes no arguments because the capture happens when the element is emitted.
pub const Handler = struct {
    context: ?*const anyopaque = null,
    invoke_fn: *const fn (?*const anyopaque) void = noop,

    pub fn invoke(self: Handler) void {
        self.invoke_fn(self.context);
    }

    pub fn isSet(self: Handler) bool {
        return self.context != null;
    }

    fn noop(_: ?*const anyopaque) void {}
};

/// Type-erased slot/content callable (WP 2.5). Generated markup bodies are
/// emitted as a local state struct plus this trampoline, so component `Props`
/// can name a concrete slot type instead of `anytype`. Invocation is
/// synchronous: the component renders the slot before `invoke` returns.
pub const Slot = struct {
    context: ?*const anyopaque = null,
    invoke_fn: *const fn (?*const anyopaque, *anyopaque, *anyopaque, *anyopaque) void = noop,

    pub fn invoke(self: Slot, ui: anytype, c: anytype, self_ctx: anytype) void {
        // `ui` is often a type (backend namespace), not a value; pass a
        // placeholder and let the generated trampoline read the type parameter.
        var u = if (@TypeOf(ui) == type) @as(u8, 0) else ui;
        var cc = if (@TypeOf(c) == type) @as(u8, 0) else c;
        var sc = if (@TypeOf(self_ctx) == type) @as(u8, 0) else self_ctx;
        self.invoke_fn(self.context, @ptrCast(&u), @ptrCast(&cc), @ptrCast(&sc));
    }

    pub fn isSet(self: Slot) bool {
        return self.context != null;
    }

    fn noop(_: ?*const anyopaque, _: *anyopaque, _: *anyopaque, _: *anyopaque) void {}
};

test "slot: default value is a no-op and set values dispatch" {
    const cb = Slot{};
    try std.testing.expect(!cb.isSet());
    cb.invoke({}, {}, {});

    const Receiver = struct { hits: usize = 0 };
    const State = struct {
        r: *Receiver,
        fn invoke(raw: ?*const anyopaque, _: *anyopaque, _: *anyopaque, _: *anyopaque) void {
            const self: *const @This() = @ptrCast(@alignCast(raw.?));
            self.r.hits += 1;
        }
    };
    var r = Receiver{};
    const state = State{ .r = &r };
    const s = Slot{ .context = @ptrCast(&state), .invoke_fn = State.invoke };
    try std.testing.expect(s.isSet());
    s.invoke({}, {}, {});
    try std.testing.expectEqual(@as(usize, 1), r.hits);
}

test "handler: default value is a no-op and set values dispatch" {
    const cb = Handler{};
    try std.testing.expect(!cb.isSet());
    cb.invoke();

    const Receiver = struct { hits: usize = 0 };
    const State = struct {
        r: *Receiver,
        fn invoke(raw: ?*const anyopaque) void {
            const self: *const @This() = @ptrCast(@alignCast(raw.?));
            self.r.hits += 1;
        }
    };
    var r = Receiver{};
    const state = State{ .r = &r };
    const h = Handler{ .context = @ptrCast(&state), .invoke_fn = State.invoke };
    try std.testing.expect(h.isSet());
    h.invoke();
    try std.testing.expectEqual(@as(usize, 1), r.hits);
}

test "callback: init binds receiver and forwards the argument" {
    const Receiver = struct {
        seen: u32 = 0,
        fn onValue(self: *@This(), v: u32) void {
            self.seen = v;
        }
    };
    var r = Receiver{};
    const cb = Callback(u32).init(&r, Receiver.onValue);
    try std.testing.expect(cb.isSet());
    cb.call(41);
    try std.testing.expectEqual(@as(u32, 41), r.seen);
}

test "callback: default value is a safe no-op" {
    const cb = Callback(u32){};
    try std.testing.expect(!cb.isSet());
    cb.call(1);
}

test "callback: void payload accepts a no-argument invoker" {
    const Receiver = struct {
        hits: usize = 0,
    };
    var r = Receiver{};
    const cb = Callback(void).init(&r, struct {
        fn ignore(self: *Receiver, _: void) void {
            self.hits += 1;
        }
    }.ignore);
    invokeVoid(cb);
    try std.testing.expectEqual(@as(usize, 1), r.hits);
}
