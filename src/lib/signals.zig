//! `zsx.state` signals (M7 WP 7.1, first slice; RFC-0004).
//!
//! `Signal(T)` is a plain cell on immediate backends (`get` is a field load,
//! no tracking — comptime `tracked = false` paths are compiled out by the
//! backend, and headless/TUI/dvui all run without subscriptions firing).
//! Subscriptions exist so retained bindings (WP 7.4) and effects can react
//! to writes. Batching collapses notifications to the outermost batch end;
//! equal-value writes are no-ops. Single-threaded by contract (RFC-0004).

const std = @import("std");

pub const Sub = struct {
    notify: *const fn (*anyopaque) void,
    ctx: *anyopaque,
};

pub const SignalBase = struct {
    subs: std.array_list.Managed(Sub),
    /// Pending notification deferred by batching.
    pending: bool = false,

    pub fn init(a: std.mem.Allocator) SignalBase {
        return .{ .subs = std.array_list.Managed(Sub).init(a) };
    }

    pub fn deinit(self: *SignalBase) void {
        self.subs.deinit();
    }

    pub fn subscribe(self: *SignalBase, sub: Sub) !void {
        try self.subs.append(sub);
    }

    pub fn notify(self: *SignalBase) void {
        if (batch_depth > 0) {
            self.pending = true;
            var already = false;
            for (batch_pending.items) |pending| {
                if (pending == self) already = true;
            }
            if (!already) batch_pending.append(self) catch {};
            return;
        }
        for (self.subs.items) |sub| sub.notify(sub.ctx);
    }
};

threadlocal var batch_depth: usize = 0;
threadlocal var batch_pending: std.array_list.Managed(*SignalBase) = undefined;
threadlocal var batch_initialized: bool = false;

fn ensureBatch(a: std.mem.Allocator) void {
    if (!batch_initialized) {
        batch_pending = std.array_list.Managed(*SignalBase).init(a);
        batch_initialized = true;
    }
}

/// Run `f` with notifications deferred until the outermost batch ends.
pub fn batch(a: std.mem.Allocator, f: *const fn () void) void {
    ensureBatch(a);
    batch_depth += 1;
    defer {
        batch_depth -= 1;
        if (batch_depth == 0) {
            const pending = batch_pending.toOwnedSlice() catch &.{};
            defer batch_pending.allocator.free(pending);
            for (pending) |sig| {
                sig.pending = false;
                for (sig.subs.items) |sub| sub.notify(sub.ctx);
            }
        }
    }
    f();
}

pub fn Signal(comptime T: type) type {
    return struct {
        value: T,
        base: SignalBase,

        const Self = @This();

        pub fn init(a: std.mem.Allocator, initial: T) Self {
            return .{ .value = initial, .base = SignalBase.init(a) };
        }

        pub fn deinit(self: *Self) void {
            self.base.deinit();
        }

        pub fn get(self: *const Self) T {
            return self.value;
        }

        pub fn set(self: *Self, v: T) void {
            const equal = switch (@typeInfo(T)) {
                .pointer => |ptr| blk: {
                    if (ptr.size == .slice) {
                        break :blk self.value.ptr == v.ptr and self.value.len == v.len;
                    }
                    break :blk self.value == v;
                },
                else => blk: {
                    if (comptime std.meta.hasMethod(T, "eql")) {
                        break :blk self.value.eql(v);
                    }
                    break :blk self.value == v;
                },
            };
            if (equal) return;
            self.value = v;
            self.base.notify();
        }

        pub fn update(self: *Self, f: *const fn (T) T) void {
            self.set(f(self.value));
        }
    };
}

pub fn Memo(comptime T: type, comptime S: type, comptime compute: *const fn (*S) T) type {
    return struct {
        source: *S,
        dirty: bool = true,
        cached: ?T = null,

        const Self = @This();

        pub fn init(source: *S) Self {
            return .{ .source = source };
        }

        pub fn get(self: *Self) T {
            if (self.dirty) {
                self.cached = compute(self.source);
                self.dirty = false;
            }
            return self.cached.?;
        }

        fn onInvalidate(ctx_ptr: *anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(ctx_ptr));
            self.dirty = true;
        }

        /// Subscribe this memo to its source signal (call once after init).
        pub fn attach(self: *Self) !void {
            try self.source.base.subscribe(.{ .notify = onInvalidate, .ctx = self });
        }
    };
}

pub const Effect = struct {
    run_fn: *const fn (*anyopaque) void,
    ctx: *anyopaque,
    disposed: bool = false,

    pub fn init(run_fn: *const fn (*anyopaque) void, ctx: *anyopaque) Effect {
        const e = Effect{ .run_fn = run_fn, .ctx = ctx };
        run_fn(ctx);
        return e;
    }

    pub fn dispose(self: *Effect) void {
        self.disposed = true;
    }

    fn notifyThunk(ctx_ptr: *anyopaque) void {
        const self: *Effect = @ptrCast(@alignCast(ctx_ptr));
        self.notify();
    }

    pub fn attach(self: *Effect, base: *SignalBase) !void {
        try base.subscribe(.{ .notify = notifyThunk, .ctx = self });
    }

    pub fn notify(self: *Effect) void {
        if (!self.disposed) self.run_fn(self.ctx);
    }
};
