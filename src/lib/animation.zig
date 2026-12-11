//! Animation primitives (M8 WP 8.9, first slice).
//!
//! Deterministic under a fake clock: tweens/springs advance only when the
//! caller steps them with an explicit `dt_ms`, so tests and headless
//! snapshots are reproducible. Reduced-motion support is a clamp the
//! caller applies (`ReducedMotion` policy on the animator).

const std = @import("std");

pub const Easing = enum {
    linear,
    ease_in,
    ease_out,
    ease_in_out,

    pub fn apply(self: Easing, t: f32) f32 {
        const x = @max(0, @min(1, t));
        return switch (self) {
            .linear => x,
            .ease_in => x * x,
            .ease_out => 1 - (1 - x) * (1 - x),
            .ease_in_out => if (x < 0.5) 2 * x * x else 1 - std.math.pow(f32, -2 * x + 2, 2) / 2,
        };
    }
};

pub const Tween = struct {
    from: f32 = 0,
    to: f32 = 1,
    duration_ms: f32 = 300,
    easing: Easing = .ease_in_out,
    elapsed_ms: f32 = 0,

    pub fn value(self: *const Tween) f32 {
        if (self.duration_ms <= 0) return self.to;
        const t = @min(1, self.elapsed_ms / self.duration_ms);
        return self.from + (self.to - self.from) * self.easing.apply(t);
    }

    pub fn step(self: *Tween, dt_ms: f32) f32 {
        self.elapsed_ms += dt_ms;
        return self.value();
    }

    pub fn done(self: *const Tween) bool {
        return self.elapsed_ms >= self.duration_ms;
    }
};

/// Critical-damping-style spring toward a target, integrated with explicit
/// substeps for determinism. `stiffness`/`damping` are caller-tuned.
pub const Spring = struct {
    value: f32 = 0,
    velocity: f32 = 0,
    target: f32 = 0,
    stiffness: f32 = 120,
    damping: f32 = 18,

    pub fn step(self: *Spring, dt_ms: f32) f32 {
        const dt = dt_ms / 1000.0;
        const steps = 4;
        const h = dt / @as(f32, @floatFromInt(steps));
        var i: usize = 0;
        while (i < steps) : (i += 1) {
            const force = -self.stiffness * (self.value - self.target) - self.damping * self.velocity;
            self.velocity += force * h;
            self.value += self.velocity * h;
        }
        return self.value;
    }

    pub fn settled(self: *const Spring, eps: f32) bool {
        return @abs(self.value - self.target) < eps and @abs(self.velocity) < eps;
    }
};

/// Motion policy: `full` honours animations, `reduced` snaps instantly.
pub const MotionPolicy = enum { full, reduced };

pub const Animator = struct {
    policy: MotionPolicy = .full,
    now_ms: f64 = 0,

    pub fn advance(self: *Animator, dt_ms: f64) void {
        self.now_ms += dt_ms;
    }

    pub fn tweenValue(self: *const Animator, tw: *Tween, dt_ms: f32) f32 {
        if (self.policy == .reduced) {
            tw.elapsed_ms = tw.duration_ms;
            return tw.value();
        }
        return tw.step(dt_ms);
    }

    pub fn springStep(self: *const Animator, sp: *Spring, dt_ms: f32) f32 {
        if (self.policy == .reduced) {
            sp.value = sp.target;
            sp.velocity = 0;
            return sp.value;
        }
        return sp.step(dt_ms);
    }
};
