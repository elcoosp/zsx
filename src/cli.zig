//! `zsx` CLI — fully native since M1/M2.
//!
//! `check` runs the structural checker (`src/rt/checker.zig`) over the
//! tolerant scanner (`src/rt/scan.zig`) and reports `diag.zig` diagnostics;
//! `fmt` reformats markup through `src/rt/fmt.zig`. Neither shells out to
//! Python any more — the scripts under `scripts/` are deprecated and unused
//! by the CLI.
//!
//! Exit codes (parity with the deprecated Python tools):
//! - `check`: 0 = clean or warnings only, 1 = at least one error,
//!   2 = a file could not be read or the arguments were invalid;
//! - `fmt`: 0 = everything formatted (or written), 1 = `--check` found files
//!   that need formatting, 2 = read/argument failure.

const std = @import("std");
const diag = @import("rt/diag.zig");
const checker = @import("rt/checker.zig");
const cost = @import("rt/cost.zig");
const migrate = @import("rt/migrate.zig");
const remap = @import("rt/remap.zig");
const doctor = @import("rt/doctor.zig");
const init_mod = @import("rt/init.zig");
const explain = @import("rt/explain.zig");
const lsp = @import("rt/lsp.zig");
const doc = @import("rt/doc.zig");
const watch = @import("rt/watch.zig");
const fmt = checker.fmt;
const hir = @import("rt/hir.zig");
const inspector = @import("rt/inspector.zig");
const web_mod = @import("rt/web.zig");

const max_file_bytes = 10 * 1024 * 1024;

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);
    const dir = std.Io.Dir.cwd();

    if (args.len < 2) {
        printHelp();
        return error.MissingCommand;
    }

    const cmd = args[1];
    if (std.mem.eql(u8, cmd, "--version") or std.mem.eql(u8, cmd, "version")) {
        const version = dir.readFileAlloc(io, "VERSION", a, .limited(64)) catch "unknown\n";
        try std.Io.File.stdout().writeStreamingAll(io, std.mem.trim(u8, version, " \t\r\n"));
        try std.Io.File.stdout().writeStreamingAll(io, "\n");
        return;
    }
    if (std.mem.eql(u8, cmd, "help") or std.mem.eql(u8, cmd, "--help") or std.mem.eql(u8, cmd, "-h")) {
        printHelp();
        return;
    }
    if (std.mem.eql(u8, cmd, "fmt")) {
        return runFmt(init, args[2..]);
    }
    if (std.mem.eql(u8, cmd, "check")) {
        return runCheck(init, args[2..]);
    }
    if (std.mem.eql(u8, cmd, "watch")) {
        return runWatch(init, args[2..], false);
    }
    if (std.mem.eql(u8, cmd, "migrate")) {
        return runMigrate(init, args[2..]);
    }
    if (std.mem.eql(u8, cmd, "dev")) {
        return runWatch(init, args[2..], true);
    }
    if (std.mem.eql(u8, cmd, "build")) {
        return runBuild(init, args[2..]);
    }
    if (std.mem.eql(u8, cmd, "doctor")) {
        return runDoctor(init, args[2..]);
    }
    if (std.mem.eql(u8, cmd, "init")) {
        return runInit(init, args[2..]);
    }
    if (std.mem.eql(u8, cmd, "explain")) {
        return runExplain(init, args[2..]);
    }
    if (std.mem.eql(u8, cmd, "lsp")) {
        return lsp.run(init);
    }
    if (std.mem.eql(u8, cmd, "inspect")) {
        return runInspect(init, args[2..]);
    }
    if (std.mem.eql(u8, cmd, "web")) {
        return runWeb(init, args[2..]);
    }
    if (std.mem.eql(u8, cmd, "doc")) {
        return runDoc(init, args[2..]);
    }
    std.debug.print("zsx: unknown command '{s}'\n", .{cmd});
    printHelp();
    return error.UnknownCommand;
}

pub const help_text =
    \\usage: zsx <command> [options]
    \\
    \\commands:
    \\  fmt [--check|--write] [paths...]   format .zsx markup (native; default = dry run)
    \\  check [paths...]                   validate .zsx structure (native)
    \\                                     --no-class-check skips unknown-class warnings
    \\                                     --no-prop-check skips unknown-prop errors
    \\                                     --no-lint skips lint warnings (unused binding, ...)
    \\                                     --no-zig-check skips Zig-side syntax checking
    \\                                     --explain-cost prints a compile-cost report
    \\                                     --cost-budget N fails when the score > N
    \\                                     --format json prints machine-readable
    \\                                     diagnostics (stdout) instead of code frames
    \\  dev [paths...]                     watch + rebuild (zig build) on change
    \\  watch [paths...]                   re-run check when .zsx files change
    \\                                     --interval MS poll period (default 500)
    \\                                     --once check once and exit
    \\  migrate [--check|--write] [paths...]  rewrite legacy markup (on_click=, {{endif}})
    \\  build [zig-build-args...]          run `zig build` and map cache diagnostics to .zsx
    \\  doctor                             check Zig, ZLS, SDL3 and editor setup
    \\  inspect [paths...]                dump HIR + a11y trees with source spans
    \\  web build [--report] [--max-gzip-kb N] build + size report (dist/)
    \\  web dev                            watch + rebuild on change
    \\  web serve [--port N] [dir]         static file server for dist/
    \\  doc [Component]                    list components or show one component's props/slots
    \\  init [dir] [--template app|lib|web|backend] create a project from the local checkout
    \\         [--force]
    \\  explain ZSX0xxx                    print the docs page for a diagnostic code
    \\  lsp                                run the language server over stdio
    \\  version                            print the ZSX version
    \\
;

fn printHelp() void {
    std.debug.print("{s}", .{help_text});
}

/// `zsx doc [Component]`: component reference generated from the same registry
/// the checker uses, so docs and validation cannot drift.
/// `zsx inspect [paths...]`: devtools-lite tree dump (WP 9.3 first slice):
/// per file, the HIR dump (spans/ids/deps) followed by the a11y tree.
fn runInspect(init: std.process.Init, rest: []const []const u8) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const dir = std.Io.Dir.cwd();
    // Socket mode (WP 9.3): `zsx inspect --socket <port> <file>` serves
    // line-delimited JSON commands ({"cmd":"tree"|"a11y"|"profile"}).
    for (rest, 0..) |arg, ai| {
        if (std.mem.eql(u8, arg, "--socket")) {
            if (ai + 1 >= rest.len) {
                try stderr(io, "zsx inspect: --socket needs a port\n");
                std.process.exit(2);
            }
            const port = std.fmt.parseInt(u16, rest[ai + 1], 10) catch {
                try stderr(io, "zsx inspect: invalid --socket port\n");
                std.process.exit(2);
            };
            const file = if (ai + 2 < rest.len) rest[ai + 2] else "src/views/playground.zsx";
            const src = dir.readFileAlloc(io, file, a, .limited(max_file_bytes)) catch {
                try stderr(io, try std.fmt.allocPrint(a, "zsx inspect: cannot read {s}\n", .{file}));
                std.process.exit(2);
            };
            const blocks = checker.preprocess.findBlocks(a, src) catch &.{};
            const markup = if (blocks.len > 0 and blocks[0].closed) src[blocks[0].start + 5 .. blocks[0].end - 1] else "";
            var addr = try std.Io.net.IpAddress.parse("127.0.0.1", port);
            var server = try addr.listen(io, .{ .reuse_address = true });
            defer server.deinit(io);
            try stdout(io, try std.fmt.allocPrint(a, "zsx inspect: socket on 127.0.0.1:{d} serving {s}\n", .{ port, file }));
            while (true) {
                var stream = server.accept(io) catch continue;
                defer stream.close(io);
                var rbuf: [8192]u8 = undefined;
                var reader = stream.reader(io, &rbuf);
                var wbuf: [16384]u8 = undefined;
                var writer = stream.writer(io, &wbuf);
                while (true) {
                    const maybe_line = reader.interface.takeDelimiter('\n') catch break;
                    const line = maybe_line orelse break;
                    const resp = inspector.handle(a, markup, file, line) catch {
                        try writer.interface.writeAll("{\"ok\":false,\"body\":\"internal error\"}\n");
                        try writer.interface.flush();
                        continue;
                    };
                    var body = std.array_list.Managed(u8).init(a);
                    for (resp.body) |ch| {
                        // Full JSON string escaping (audit F5): raw markup
                        // expressions in dumps must not corrupt framing.
                        switch (ch) {
                            '"' => try body.appendSlice("\\\""),
                            '\\' => try body.appendSlice("\\\\"),
                            '\n' => try body.appendSlice("\\n"),
                            '\r' => try body.appendSlice("\\r"),
                            '\t' => try body.appendSlice("\\t"),
                            else => if (ch < 0x20) {
                                try body.appendSlice(try std.fmt.allocPrint(a, "\\u{d:0>4}", .{ch}));
                            } else try body.append(ch),
                        }
                    }
                    try writer.interface.writeAll(try std.fmt.allocPrint(a, "{{\"ok\":{s},\"body\":\"{s}\"}}\n", .{ if (resp.ok) "true" else "false", body.items }));
                    try writer.interface.flush();
                }
            }
            return;
        }
    }
    var paths = std.array_list.Managed([]const u8).init(a);
    if (rest.len == 0) {
        try collectZsxFiles(a, io, dir, &paths);
    } else {
        try paths.appendSlice(rest);
    }
    std.mem.sort([]const u8, paths.items, {}, lessThanStr);
    for (paths.items) |path| {
        const src = dir.readFileAlloc(io, path, a, .limited(max_file_bytes)) catch |e| {
            try stderr(io, try std.fmt.allocPrint(a, "zsx inspect: cannot read {s}: {s}\n", .{ path, @errorName(e) }));
            continue;
        };
        const blocks = checker.preprocess.findBlocks(a, src) catch continue;
        for (blocks, 0..) |blk, bi| {
            if (!blk.closed) continue;
            const markup = src[blk.start + 5 .. blk.end - 1];
            const view = hir.buildMarkup(a, markup, path, bi) catch continue;
            try stdout(io, try hir.dump(a, view));
            const tree = checker.a11y.build(a, view) catch continue;
            try stdout(io, "a11y:\n");
            try stdout(io, try tree.dump(a));
        }
    }
}

/// `zsx web build [--report] [--max-gzip-kb N]`: run the project's default
/// `zig build`, then report `dist/` sizes (WP 7.10 budgets; WP 7.7 dev is
/// `zsx web dev` = the watch/rebuild loop in the project dir).
fn runWeb(init: std.process.Init, rest: []const []const u8) !void {
    const a = init.arena.allocator();
    const io = init.io;
    var report = false;
    var max_kb: ?usize = null;
    var i: usize = 0;
    var sub: []const u8 = "";
    while (i < rest.len) : (i += 1) {
        const arg = rest[i];
        if (std.mem.eql(u8, arg, "build") or std.mem.eql(u8, arg, "dev") or std.mem.eql(u8, arg, "serve")) {
            sub = arg;
        } else if (std.mem.eql(u8, arg, "--report")) {
            report = true;
        } else if (std.mem.eql(u8, arg, "--port")) {
            i += 1; // value consumed by the serve branch below
            if (i >= rest.len) {
                try stderr(io, "zsx web: --port needs a value\n");
                std.process.exit(2);
            }
        } else if (std.mem.eql(u8, arg, "--max-gzip-kb")) {
            i += 1;
            if (i >= rest.len) {
                try stderr(io, "zsx web: --max-gzip-kb needs a value\n");
                std.process.exit(2);
            }
            max_kb = std.fmt.parseInt(usize, rest[i], 10) catch {
                try stderr(io, "zsx web: invalid --max-gzip-kb value\n");
                std.process.exit(2);
            };
        } else if (std.mem.eql(u8, sub, "serve")) {
            // positional serve root, consumed by the serve branch below
        } else {
            try stderr(io, try std.fmt.allocPrint(a, "zsx web: unknown arg '{s}'\n", .{arg}));
            std.process.exit(2);
        }
    }
    if (sub.len == 0) sub = "build";
    if (std.mem.eql(u8, sub, "dev")) {
        return runWatch(init, rest, true);
    }
    if (std.mem.eql(u8, sub, "serve")) {
        var port: u16 = 8137;
        var serve_root: []const u8 = "dist";
        var j: usize = 0;
        while (j < rest.len) : (j += 1) {
            const arg = rest[j];
            if (std.mem.eql(u8, arg, "--port")) {
                j += 1;
                if (j >= rest.len) {
                    try stderr(io, "zsx web: --port needs a value\n");
                    std.process.exit(2);
                }
                port = std.fmt.parseInt(u16, rest[j], 10) catch {
                    try stderr(io, "zsx web: invalid --port value\n");
                    std.process.exit(2);
                };
            } else if (!std.mem.startsWith(u8, arg, "-") and !std.mem.eql(u8, arg, "serve")) {
                serve_root = arg;
            }
        }
        try stdout(io, try std.fmt.allocPrint(a, "zsx web: serving {s} on http://127.0.0.1:{d}\n", .{ serve_root, port }));
        try web_mod.serve(io, a, serve_root, port);
        return;
    }
    const code = try runZigBuildOnce(init, &.{});
    if (code != 0) std.process.exit(code);
    if (!report and max_kb == null) return;
    // Size report over dist/ (stored-deflate estimate ≈ gzip for text assets).
    const dist = std.Io.Dir.cwd().openDir(io, "dist", .{ .iterate = true }) catch {
        try stdout(io, "zsx web: no dist/ directory to report on\n");
        return;
    };
    var walker = dist.iterate();
    var total: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        const data = dist.readFileAlloc(io, entry.name, a, .limited(64 * 1024 * 1024)) catch continue;
        total += data.len;
        try stdout(io, try std.fmt.allocPrint(a, "zsx web: dist/{s} {d} bytes\n", .{ entry.name, data.len }));
    }
    try stdout(io, try std.fmt.allocPrint(a, "zsx web: dist total {d} bytes ({d:.1} KiB)\n", .{ total, @as(f64, @floatFromInt(total)) / 1024.0 }));
    if (max_kb) |kb| {
        if (total > kb * 1024) {
            try stderr(io, try std.fmt.allocPrint(a, "zsx web: budget exceeded: {d} KiB > {d} KiB\n", .{ total / 1024, kb }));
            std.process.exit(1);
        }
    }
}

fn runDoc(init: std.process.Init, rest: []const []const u8) !void {
    const a = init.arena.allocator();
    const io = init.io;
    if (rest.len > 1 or (rest.len == 1 and std.mem.startsWith(u8, rest[0], "-") and !std.mem.eql(u8, rest[0], "--"))) {
        try stderr(io, "zsx doc: expected zero or one component name\n");
        std.process.exit(2);
    }
    if (rest.len == 0) {
        try stdout(io, try doc.renderIndex(a));
        return;
    }
    const comp = doc.lookup(rest[0]) orelse {
        const line = try std.fmt.allocPrint(a, "zsx doc: unknown component '{s}' (see `zsx doc`)\n", .{rest[0]});
        try stderr(io, line);
        std.process.exit(2);
    };
    try stdout(io, try doc.renderComponent(a, comp));
}

/// Native `zsx fmt`: reformat markup inside `zsx!{ }` blocks. Default is a
/// dry run listing files that would change; `--write` applies; `--check`
/// exits 1 when anything needs formatting (CI-friendly).
fn runFmt(init: std.process.Init, rest: []const []const u8) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const dir = std.Io.Dir.cwd();

    var check_mode = false;
    var write_mode = false;
    var paths = std.array_list.Managed([]const u8).init(a);
    for (rest) |arg| {
        if (std.mem.eql(u8, arg, "--check")) {
            check_mode = true;
        } else if (std.mem.eql(u8, arg, "--write")) {
            write_mode = true;
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            std.debug.print("zsx fmt: unknown flag '{s}'\n", .{arg});
            std.process.exit(2);
        } else {
            try paths.append(arg);
        }
    }

    if (paths.items.len == 0) {
        try collectZsxFiles(a, io, dir, &paths);
        std.mem.sort([]const u8, paths.items, {}, lessThanStr);
    }
    if (paths.items.len == 0) {
        try stdout(io, "zsx fmt: no .zsx files found\n");
        return;
    }

    var needs_format = std.array_list.Managed([]const u8).init(a);
    var io_errors: usize = 0;
    for (paths.items) |path| {
        const src = dir.readFileAlloc(io, path, a, .limited(max_file_bytes)) catch |e| {
            const line = try std.fmt.allocPrint(a, "zsx fmt: {s}: {s}\n", .{ path, @errorName(e) });
            try stderr(io, line);
            io_errors += 1;
            continue;
        };
        const formatted = fmt.formatSource(a, src, .{}) catch |e| {
            const line = try std.fmt.allocPrint(a, "zsx fmt: {s}: {s}\n", .{ path, @errorName(e) });
            try stderr(io, line);
            io_errors += 1;
            continue;
        };
        if (std.mem.eql(u8, formatted, src)) continue;
        try needs_format.append(path);
        if (write_mode) {
            const f = dir.createFile(io, path, .{ .truncate = true }) catch |e| {
                const line = try std.fmt.allocPrint(a, "zsx fmt: {s}: {s}\n", .{ path, @errorName(e) });
                try stderr(io, line);
                io_errors += 1;
                continue;
            };
            defer f.close(io);
            try f.writeStreamingAll(io, formatted);
        }
    }

    if (io_errors != 0) {
        const line = try std.fmt.allocPrint(a, "zsx fmt: {d} file(s) failed\n", .{io_errors});
        try stderr(io, line);
        std.process.exit(2);
    }

    if (check_mode) {
        for (needs_format.items) |p| {
            const line = try std.fmt.allocPrint(a, "would format: {s}\n", .{p});
            try stdout(io, line);
        }
        if (needs_format.items.len != 0) std.process.exit(1);
        try stdout(io, "all formatted\n");
        return;
    }

    if (write_mode) {
        for (needs_format.items) |p| {
            const line = try std.fmt.allocPrint(a, "formatted: {s}\n", .{p});
            try stdout(io, line);
        }
        if (needs_format.items.len == 0) try stdout(io, "all formatted\n");
        return;
    }

    // Dry run (default).
    for (needs_format.items) |p| {
        const line = try std.fmt.allocPrint(a, "would format: {s}\n", .{p});
        try stdout(io, line);
    }
    if (needs_format.items.len != 0) {
        const line = try std.fmt.allocPrint(a, "\n{d} file(s) need formatting. Run with --write to apply.\n", .{needs_format.items.len});
        try stdout(io, line);
        return;
    }
    try stdout(io, "all formatted\n");
}

/// `zsx explain ZSX0xxx`: print the matching `docs/errors/` page. Accepts
/// `ZSX0001`, `zsx1`, `0001` and `1`.
fn runExplain(init: std.process.Init, rest: []const []const u8) !void {
    const a = init.arena.allocator();
    const io = init.io;
    if (rest.len != 1) {
        try stdout(io, "zsx explain: expected one code, e.g. ZSX0001\n");
        std.process.exit(2);
    }
    const code = explain.parse(rest[0]) orelse {
        try stdout(io, "zsx explain: unknown code (see docs/errors/README.md)\n");
        std.process.exit(2);
    };
    const page = try explain.read(a, io, code) orelse {
        try stdout(io, "zsx explain: docs page missing (installed without docs?)\n");
        std.process.exit(2);
    };
    try stdout(io, page);
    if (page.len == 0 or page[page.len - 1] != '\n') try stdout(io, "\n");
}

/// `zsx init`: create an app/lib/web project that depends on this checkout by
/// relative path, so the first build is offline. The tui template and
/// published-package dependency are deferred.
fn runInit(init: std.process.Init, rest: []const []const u8) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const dir = std.Io.Dir.cwd();

    var kind: init_mod.Kind = .app;
    var force = false;
    var target: []const u8 = ".";
    var seen_dir = false;
    var i: usize = 0;
    while (i < rest.len) : (i += 1) {
        const arg = rest[i];
        if (std.mem.eql(u8, arg, "--force")) {
            force = true;
        } else if (std.mem.eql(u8, arg, "--template")) {
            if (i + 1 >= rest.len) {
                try stdout(io, "zsx init: --template needs a value\n");
                std.process.exit(2);
            }
            i += 1;
            kind = init_mod.parseKind(rest[i]) orelse {
                try stdout(io, "zsx init: unknown template (expected app, lib or web)\n");
                std.process.exit(2);
            };
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            const msg = try std.fmt.allocPrint(a, "zsx init: unknown flag '{s}'\n", .{arg});
            try stdout(io, msg);
            std.process.exit(2);
        } else if (seen_dir) {
            try stdout(io, "zsx init: expected one target directory\n");
            std.process.exit(2);
        } else {
            target = arg;
            seen_dir = true;
        }
    }

    _ = dir.readFileAlloc(io, "VERSION", a, .limited(64)) catch {
        try stdout(io, "zsx init: run this from a ZSX checkout (VERSION not found)\n");
        std.process.exit(2);
    };

    dir.createDirPath(io, target) catch |e| {
        const msg = try std.fmt.allocPrint(a, "zsx init: cannot create '{s}': {s}\n", .{ target, @errorName(e) });
        try stdout(io, msg);
        std.process.exit(2);
    };
    // Canonicalize both ends: `/var` is a symlink to `/private/var` on macOS,
    // and Zig requires dependency paths that are relative to the project root.
    const cwd_real = dir.realPathFileAlloc(io, ".", a) catch try std.process.currentPathAlloc(io, a);
    const target_real = dir.realPathFileAlloc(io, target, a) catch cwd_real;
    const zsx_path = try std.fs.path.relativeAlloc(a, cwd_real, null, target_real, cwd_real);

    var non_empty = false;
    if (dir.openDir(io, target, .{ .iterate = true })) |d| {
        var dd = d;
        defer dd.close(io);
        var it = dd.iterate();
        if (try it.next(io)) |_| non_empty = true;
    } else |_| {}
    if (non_empty and !force) {
        try stdout(io, "zsx init: target is not empty (use --force to overwrite)\n");
        std.process.exit(2);
    }

    const files = try init_mod.plan(a, kind, zsx_path);
    for (files) |f| {
        const full = try std.fs.path.join(a, &.{ target, f.path });
        if (std.fs.path.dirname(full)) |parent| try dir.createDirPath(io, parent);
        const file = dir.createFile(io, full, .{ .truncate = true }) catch |e| {
            const msg = try std.fmt.allocPrint(a, "zsx init: cannot write '{s}': {s}\n", .{ full, @errorName(e) });
            try stdout(io, msg);
            std.process.exit(2);
        };
        defer file.close(io);
        try file.writeStreamingAll(io, f.contents);
    }

    const msg = try std.fmt.allocPrint(a, "zsx init: created {s} project in {s}\nnext: cd {s} && zig build run\n", .{
        @tagName(kind),
        target,
        target,
    });
    try stdout(io, msg);
}

/// `zsx doctor`: probe the local toolchain and report what is required for
/// builds versus optional for editor/real-backend work. Exits 1 when a required
/// check fails (currently: Zig missing or older than `doctor.min_zig`).
fn runDoctor(init: std.process.Init, rest: []const []const u8) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const dir = std.Io.Dir.cwd();

    const raw = dir.readFileAlloc(io, "VERSION", a, .limited(64)) catch "unknown";
    const version = std.mem.trim(u8, raw, " \t\r\n");
    var paths = std.array_list.Managed([]const u8).init(a);
    collectZsxFiles(a, io, dir, &paths) catch {};

    const report = try doctor.probe(a, io, version, paths.items.len);
    try stdout(io, try doctor.render(a, report));
    if (!report.ok()) std.process.exit(1);

    for (rest) |arg| {
        if (std.mem.eql(u8, arg, "--contributor")) {
            try stdout(io, "zsx doctor: contributor checklist\n");
            try stdout(io, "  zig build test && zig build check-meta && zig build golden && zig build bench-smoke\n");
            try stdout(io, "  read AGENTS.md (work loop) + docs/STATE.md (current milestone)\n");
            try stdout(io, "  small PRs, tests first, docs + CHANGELOG updated\n");
        }
    }
}

/// `zsx build`: thin wrapper around `zig build`. I1 keeps generated statements
/// on their `.zsx` lines, so only the cache path needs swapping; a sibling
/// `.zsxmap` supplies columns for hoisted/expression bodies.
fn runBuild(init: std.process.Init, rest: []const []const u8) !void {
    const code = try runZigBuildOnce(init, rest);
    if (code != 0) std.process.exit(code);
}

/// Run `zig build [rest]` once with remapped diagnostics; returns exit code
/// instead of exiting (shared by `zsx build` and the `zsx dev` loop, WP 9.2).
fn runZigBuildOnce(init: std.process.Init, rest: []const []const u8) !u8 {
    const a = init.arena.allocator();
    const io = init.io;

    var argv = std.array_list.Managed([]const u8).init(a);
    try argv.append("zig");
    try argv.append("build");
    for (rest) |arg| try argv.append(arg);

    const res = std.process.run(a, io, .{ .argv = argv.items }) catch |e| {
        const msg = try std.fmt.allocPrint(a, "zsx build: cannot run zig: {s}\n", .{@errorName(e)});
        try stderr(io, msg);
        return 2;
    };
    try stdout(io, res.stdout);
    const mapped = remap.rewriteDiagnostics(a, io, res.stderr) catch res.stderr;
    try stderr(io, mapped);

    return switch (res.term) {
        .exited => |code| code,
        else => 1,
    };
}

/// Native `zsx migrate`: rewrite legacy markup to current syntax. Default is a
/// dry run listing files that would change; `--write` applies; `--check` exits
/// 1 when anything would change (CI-friendly), mirroring `zsx fmt`.
fn runMigrate(init: std.process.Init, rest: []const []const u8) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const dir = std.Io.Dir.cwd();

    var check_mode = false;
    var write_mode = false;
    var paths = std.array_list.Managed([]const u8).init(a);
    for (rest) |arg| {
        if (std.mem.eql(u8, arg, "--check")) {
            check_mode = true;
        } else if (std.mem.eql(u8, arg, "--write")) {
            write_mode = true;
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            std.debug.print("zsx migrate: unknown flag '{s}'\n", .{arg});
            std.process.exit(2);
        } else {
            try paths.append(arg);
        }
    }

    if (paths.items.len == 0) {
        try collectZsxFiles(a, io, dir, &paths);
        std.mem.sort([]const u8, paths.items, {}, lessThanStr);
    }
    if (paths.items.len == 0) {
        try stdout(io, "zsx migrate: no .zsx files found\n");
        return;
    }

    var changed = std.array_list.Managed([]const u8).init(a);
    var io_errors: usize = 0;
    for (paths.items) |path| {
        const src = dir.readFileAlloc(io, path, a, .limited(max_file_bytes)) catch |e| {
            const line = try std.fmt.allocPrint(a, "zsx migrate: {s}: {s}\n", .{ path, @errorName(e) });
            try stderr(io, line);
            io_errors += 1;
            continue;
        };
        const out = migrate.migrate(a, src) catch |e| {
            const line = try std.fmt.allocPrint(a, "zsx migrate: {s}: {s}\n", .{ path, @errorName(e) });
            try stderr(io, line);
            io_errors += 1;
            continue;
        };
        if (std.mem.eql(u8, out, src)) continue;
        try changed.append(path);
        if (write_mode) {
            const f = dir.createFile(io, path, .{ .truncate = true }) catch |e| {
                const line = try std.fmt.allocPrint(a, "zsx migrate: {s}: {s}\n", .{ path, @errorName(e) });
                try stderr(io, line);
                io_errors += 1;
                continue;
            };
            defer f.close(io);
            try f.writeStreamingAll(io, out);
        }
    }

    if (io_errors != 0) {
        const line = try std.fmt.allocPrint(a, "zsx migrate: {d} file(s) failed\n", .{io_errors});
        try stderr(io, line);
        std.process.exit(2);
    }

    if (check_mode) {
        for (changed.items) |p| {
            const line = try std.fmt.allocPrint(a, "would migrate: {s}\n", .{p});
            try stdout(io, line);
        }
        if (changed.items.len != 0) std.process.exit(1);
        try stdout(io, "all up to date\n");
        return;
    }

    if (write_mode) {
        for (changed.items) |p| {
            const line = try std.fmt.allocPrint(a, "migrated: {s}\n", .{p});
            try stdout(io, line);
        }
        if (changed.items.len == 0) try stdout(io, "all up to date\n");
        return;
    }

    for (changed.items) |p| {
        const line = try std.fmt.allocPrint(a, "would migrate: {s}\n", .{p});
        try stdout(io, line);
    }
    if (changed.items.len != 0) {
        const line = try std.fmt.allocPrint(a, "\n{d} file(s) need migration. Run with --write to apply.\n", .{changed.items.len});
        try stdout(io, line);
        return;
    }
    try stdout(io, "all up to date\n");
}

/// `zsx watch`: poll `.zsx` files and re-run `check` after every change.
/// Portable content-hash polling avoids platform watcher APIs; `--once` makes
/// the loop testable and CI-friendly.
fn runWatch(init: std.process.Init, rest: []const []const u8, dev_mode: bool) !void {
    const watch_name = if (dev_mode) "zsx dev" else "zsx watch";
    const a = init.arena.allocator();
    const io = init.io;
    const dir = std.Io.Dir.cwd();

    var explicit = std.array_list.Managed([]const u8).init(a);
    var interval_ms: u64 = 500;
    var once = false;
    var i: usize = 0;
    while (i < rest.len) : (i += 1) {
        const arg = rest[i];
        if (std.mem.eql(u8, arg, "--once")) {
            once = true;
        } else if (std.mem.eql(u8, arg, "--interval")) {
            i += 1;
            if (i >= rest.len) {
                try stdout(io, try std.fmt.allocPrint(a, "{s}: --interval needs a value in milliseconds\n", .{watch_name}));
                return;
            }
            interval_ms = std.fmt.parseInt(u64, rest[i], 10) catch {
                const line = try std.fmt.allocPrint(a, "{s}: invalid --interval '{s}'\n", .{ watch_name, rest[i] });
                try stdout(io, line);
                return;
            };
            if (interval_ms == 0) {
                try stdout(io, try std.fmt.allocPrint(a, "{s}: --interval must be > 0\n", .{watch_name}));
                return;
            }
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            const line = try std.fmt.allocPrint(a, "{s}: unknown flag '{s}'\n", .{ watch_name, arg });
            try stdout(io, line);
            return;
        } else {
            try explicit.append(arg);
        }
    }

    var old: []watch.Entry = &.{};
    defer freeEntries(init.gpa, old);
    var first = true;
    while (true) {
        var arena = std.heap.ArenaAllocator.init(init.gpa);
        defer arena.deinit();
        const ta = arena.allocator();

        var paths = std.array_list.Managed([]const u8).init(ta);
        if (explicit.items.len != 0) {
            try paths.appendSlice(explicit.items);
            std.mem.sort([]const u8, paths.items, {}, lessThanStr);
        } else {
            try collectZsxFiles(ta, io, dir, &paths);
            std.mem.sort([]const u8, paths.items, {}, lessThanStr);
        }

        if (paths.items.len == 0) {
            if (first) try stdout(io, try std.fmt.allocPrint(a, "{s}: no .zsx files found\n", .{watch_name}));
            first = false;
            if (once) return;
            try io.sleep(std.Io.Duration.fromMilliseconds(@intCast(interval_ms)), .awake);
            continue;
        }

        const current = try snapshot(ta, io, dir, paths.items, old);
        const changes = try watch.diff(ta, old, current);
        if (first) {
            const line = try std.fmt.allocPrint(a, "{s}: watching {d} file(s), interval {d}ms\n", .{ watch_name, current.len, interval_ms });
            try stdout(io, line);
        } else if (changes.len != 0) {
            for (changes) |change| {
                const line = try std.fmt.allocPrint(a, "{s}: {s} {s}\n", .{ watch_name, @tagName(change.kind), change.path });
                try stdout(io, line);
            }
        }

        if (first or changes.len != 0) {
            var check_arena = std.heap.ArenaAllocator.init(init.gpa);
            defer check_arena.deinit();
            var shadow = init;
            shadow.arena = &check_arena;
            if (dev_mode) {
                // ADR-0014 fallback (a): rebuild + restart; app state
                // preservation across restarts is app-level (Persist files).
                const code = try runZigBuildOnce(shadow, &.{});
                const line = try std.fmt.allocPrint(a, "{s}: build {s} (exit {d})\n", .{ watch_name, if (code == 0) "ok" else "FAILED", code });
                try stdout(io, line);
            } else {
                try runCheckMode(shadow, &.{}, false);
            }
            try stdout(io, try std.fmt.allocPrint(a, "{s}: waiting for changes\n", .{watch_name}));
        }

        freeEntries(init.gpa, old);
        old = try cloneEntries(init.gpa, current);
        first = false;

        if (once) return;
        try io.sleep(std.Io.Duration.fromMilliseconds(@intCast(interval_ms)), .awake);
    }
}

fn snapshot(a: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, paths: []const []const u8, old: []const watch.Entry) ![]watch.Entry {
    var entries = std.array_list.Managed(watch.Entry).init(a);
    for (paths) |path| {
        // Stat-first (audit): reuse the previous hash when mtime+size are
        // unchanged instead of re-reading every file on every poll.
        const st = dir.statFile(io, path, .{}) catch continue;
        const mtime_ns: i64 = @intCast(st.mtime.toNanoseconds());
        var hash: ?u64 = null;
        // `old` is sorted by path (sortEntries); binary search it.
        var lo: usize = 0;
        var hi: usize = old.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            switch (std.mem.order(u8, old[mid].path, path)) {
                .lt => lo = mid + 1,
                .gt => hi = mid,
                .eq => {
                    if (old[mid].mtime_ns == mtime_ns and old[mid].size == st.size) hash = old[mid].hash;
                    break;
                },
            }
        }
        const h = hash orelse blk: {
            const src = dir.readFileAlloc(io, path, a, .limited(max_file_bytes)) catch continue;
            break :blk watch.fingerprint(src);
        };
        try entries.append(.{ .path = path, .hash = h, .mtime_ns = mtime_ns, .size = st.size });
    }
    watch.sortEntries(entries.items);
    return entries.toOwnedSlice();
}

fn cloneEntries(a: std.mem.Allocator, entries: []const watch.Entry) ![]watch.Entry {
    const out = try a.alloc(watch.Entry, entries.len);
    for (entries, 0..) |entry, i| {
        out[i] = .{ .path = try a.dupe(u8, entry.path), .hash = entry.hash, .mtime_ns = entry.mtime_ns, .size = entry.size };
    }
    return out;
}

fn freeEntries(a: std.mem.Allocator, entries: []watch.Entry) void {
    for (entries) |entry| a.free(entry.path);
    if (entries.len != 0) a.free(entries);
}

/// Native `zsx check`: validate `.zsx` files without compiling.
///
/// `--format json` switches the presentation from human code frames (stderr)
/// to one compact JSON document on stdout (`diag.List.toJson`): stable
/// `ZSX0xxx` codes, names, severities, line/col and byte spans per diagnostic.
/// Exit codes are presentation-independent: 0 = clean or warnings only,
/// 1 = at least one error, 2 = a file could not be read or arguments were
/// invalid — the same contract in both modes, so CI wrappers can keep their
/// existing handling.
fn runCheck(init: std.process.Init, rest: []const []const u8) !void {
    return runCheckMode(init, rest, true);
}

fn runCheckMode(init: std.process.Init, rest: []const []const u8, exit_on_failure: bool) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const dir = std.Io.Dir.cwd();

    var opts: checker.Options = .{ .check_zig_syntax = true };
    var json_format = false;
    var explain_cost = false;
    var cost_budget: ?usize = null;
    var paths = std.array_list.Managed([]const u8).init(a);
    var i: usize = 0;
    while (i < rest.len) : (i += 1) {
        const arg = rest[i];
        if (std.mem.eql(u8, arg, "--no-class-check")) {
            opts.check_classes = false;
        } else if (std.mem.eql(u8, arg, "--no-prop-check")) {
            opts.check_props = false;
        } else if (std.mem.eql(u8, arg, "--no-lint")) {
            opts.check_lints = false;
        } else if (std.mem.eql(u8, arg, "--no-zig-check")) {
            opts.check_zig_syntax = false;
        } else if (std.mem.eql(u8, arg, "--explain-cost")) {
            explain_cost = true;
        } else if (std.mem.eql(u8, arg, "--cost-budget")) {
            i += 1;
            if (i >= rest.len) {
                std.debug.print("zsx check: --cost-budget requires a number\n", .{});
                if (exit_on_failure) std.process.exit(2);
                return;
            }
            cost_budget = std.fmt.parseInt(usize, rest[i], 10) catch {
                std.debug.print("zsx check: invalid --cost-budget '{s}'\n", .{rest[i]});
                if (exit_on_failure) std.process.exit(2);
                return;
            };
        } else if (std.mem.eql(u8, arg, "--format")) {
            // Value form: `--format json`. A missing or unknown format is an
            // argument error (exit 2), matching the unreadable-file contract.
            i += 1;
            if (i >= rest.len) {
                std.debug.print("zsx check: --format requires a value (json)\n", .{});
                if (exit_on_failure) std.process.exit(2);
                return;
            }
            if (!std.mem.eql(u8, rest[i], "json")) {
                std.debug.print("zsx check: unknown format '{s}' (only 'json' is supported)\n", .{rest[i]});
                if (exit_on_failure) std.process.exit(2);
                return;
            }
            json_format = true;
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            std.debug.print("zsx check: unknown flag '{s}'\n", .{arg});
            if (exit_on_failure) std.process.exit(2);
            return;
        } else {
            try paths.append(arg);
        }
    }

    // No paths given: walk the current directory like the Python tool did,
    // skipping caches, build output and VCS internals.
    if (paths.items.len == 0) {
        try collectZsxFiles(a, io, dir, &paths);
        std.mem.sort([]const u8, paths.items, {}, lessThanStr);
    }

    if (paths.items.len == 0) {
        try stderr(io, "zsx check: no .zsx files found\n");
        return;
    }

    if (explain_cost and json_format) {
        std.debug.print("zsx check: --explain-cost cannot be combined with --format json\n", .{});
        if (exit_on_failure) std.process.exit(2);
        return;
    }

    var error_total: usize = 0;
    var warning_total: usize = 0;
    var io_errors: usize = 0;
    var cost_total: cost.Report = .{};
    // One list across all files: diagnostics carry their own `.file`, so the
    // JSON document is a single, self-contained report; text mode still
    // renders per file, slicing the list at the boundaries below.
    var combined = diag.List.init(a);
    for (paths.items) |path| {
        const src = dir.readFileAlloc(io, path, a, .limited(max_file_bytes)) catch |e| {
            const line = try std.fmt.allocPrint(a, "zsx check: cannot read {s}: {s}\n", .{ path, @errorName(e) });
            try stderr(io, line);
            io_errors += 1;
            continue;
        };
        const first = combined.count();
        try checker.checkSource(a, src, path, opts, &combined);
        // Render with code frames: one Renderer per file reuses the O(n)
        // line index for every diagnostic of that file (see render.zig).
        if (!json_format) {
            if (combined.count() != first) {
                const r = try checker.render.Renderer.init(a, src);
                for (combined.items.items[first..]) |d| {
                    try stderr(io, try r.render(d, .{}));
                    try stderr(io, "\n");
                }
            }
        }
        var file_errors: usize = 0;
        var file_warnings: usize = 0;
        for (combined.items.items[first..]) |d| {
            if (d.severity == .err) file_errors += 1 else file_warnings += 1;
        }
        error_total += file_errors;
        warning_total += file_warnings;

        if (explain_cost or cost_budget != null) {
            const rep = cost.analyze(a, src) catch |e| {
                const line = try std.fmt.allocPrint(a, "zsx check: cannot analyze cost of {s}: {s}\n", .{ path, @errorName(e) });
                try stderr(io, line);
                io_errors += 1;
                continue;
            };
            cost_total.merge(rep);
            if (explain_cost) {
                const line = try std.fmt.allocPrint(a, "cost: {s} score={d} elements={d} components={d} attrs={d} expressions={d} events={d} depth={d} loops/ifs={d} control_depth={d} setEvalBranchQuota={d} static_ratio={d:.2} ({d}/{d} hir nodes static)\n", .{
                    path, rep.score(), rep.elements, rep.components, rep.attrs, rep.expressions, rep.events, rep.max_depth, rep.control_flow, rep.max_control_depth, rep.set_eval_branch_quota, rep.staticRatio(), rep.hir_static, rep.hir_nodes,
                });
                try stderr(io, line);
            }
        }
    }

    if (explain_cost) {
        const line = try std.fmt.allocPrint(a, "cost: total score={d} elements={d} components={d} attrs={d} expressions={d} events={d} depth={d} loops/ifs={d} control_depth={d} setEvalBranchQuota={d} static_ratio={d:.2} ({d}/{d} hir nodes static)\n", .{
            cost_total.score(), cost_total.elements, cost_total.components, cost_total.attrs, cost_total.expressions, cost_total.events, cost_total.max_depth, cost_total.control_flow, cost_total.max_control_depth, cost_total.set_eval_branch_quota, cost_total.staticRatio(), cost_total.hir_static, cost_total.hir_nodes,
        });
        try stderr(io, line);
    }

    if (json_format) {
        // Machine-readable mode prints the report even when files failed to
        // read (the JSON covers what was checked; the I/O note goes to
        // stderr and still drives exit code 2).
        try stdout(io, try combined.toJson(a));
        try stdout(io, "\n");
    }

    if (io_errors != 0) {
        const line = try std.fmt.allocPrint(a, "zsx check: {d} file(s) unreadable\n", .{io_errors});
        try stderr(io, line);
        if (exit_on_failure) std.process.exit(2);
        return;
    }

    if (error_total != 0) {
        const line = try std.fmt.allocPrint(a, "zsx check: {d} error(s), {d} warning(s) in {d} file(s)\n", .{ error_total, warning_total, paths.items.len });
        try stderr(io, line);
        if (exit_on_failure) std.process.exit(1);
        return;
    }

    if (cost_budget) |budget| {
        if (cost_total.score() > budget) {
            const line = try std.fmt.allocPrint(a, "zsx check: cost score {d} exceeds budget {d}\n", .{ cost_total.score(), budget });
            try stderr(io, line);
            if (exit_on_failure) std.process.exit(1);
            return;
        }
    }

    const line = try std.fmt.allocPrint(a, "zsx check: {d} file(s) clean, {d} warning(s)\n", .{ paths.items.len, warning_total });
    try stderr(io, line);
}

fn stderr(io: std.Io, bytes: []const u8) !void {
    try std.Io.File.stderr().writeStreamingAll(io, bytes);
}

fn stdout(io: std.Io, bytes: []const u8) !void {
    try std.Io.File.stdout().writeStreamingAll(io, bytes);
}

fn lessThanStr(_: void, lhs: []const u8, rhs: []const u8) bool {
    return std.mem.order(u8, lhs, rhs) == .lt;
}

fn excludedDirName(name: []const u8) bool {
    const excluded = [_][]const u8{ ".git", ".zig-cache", "zig-out", "zig-pkg", "node_modules", ".venv" };
    for (excluded) |e| {
        if (std.mem.eql(u8, name, e)) return true;
    }
    return false;
}

/// Collect every `*.zsx` under `dir`, pruning cache/build/VCS directories.
///
/// Implemented as a flat work-queue walk — each directory is opened, iterated
/// to exhaustion, and closed before the next one is touched. `std.Io.Dir.walk`
/// resumes parent iterators after closing child handles, which currently
/// panics on Linux 0.17.1 (`BADF` in `dirReadLinux`); interleaving handles
/// through a queue sidesteps that entirely.
fn collectZsxFiles(a: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, paths: *std.array_list.Managed([]const u8)) !void {
    var queue = std.array_list.Managed([]const u8).init(a);
    try queue.append("."); // "." = the starting directory itself

    while (queue.pop()) |rel| {
        // Open every directory explicitly (including the root): `cwd()` has no
        // real fd, so neither `iterate()`'s rewind-seek nor getdents itself
        // work on it. An opened `.` has real fd-backed iteration rights.
        var d = try dir.openDir(io, rel, .{ .iterate = true });
        defer d.close(io);

        var it = d.iterate();
        while (try it.next(io)) |entry| {
            if (entry.kind == .directory) {
                if (excludedDirName(entry.name)) continue;
                const joined = try std.fs.path.join(a, &.{ rel, entry.name });
                // Fixture corpora are markup-only or deliberately broken;
                // their dedicated tests consume them, `zsx check` must not.
                const fixtures = [_][]const u8{
                    "./spec/grammar/invalid",
                    "./spec/ast",
                    "./spec/hir",
                    "./spec/fuzz",
                };
                var skip = false;
                for (fixtures) |f| {
                    if (std.mem.eql(u8, joined, f)) {
                        skip = true;
                        break;
                    }
                }
                if (skip) continue;
                try queue.append(joined);
                continue;
            }
            if (entry.kind != .file) continue;
            if (!std.mem.endsWith(u8, entry.name, ".zsx")) continue;
            try paths.append(try std.fs.path.join(a, &.{ rel, entry.name }));
        }
    }
}
