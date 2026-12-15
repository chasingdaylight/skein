//! `zig build codestyle -- PATH...`: checks the Zig files under each PATH
//! (a directory or a file) against the rules of Skein's coding standard
//! that the compiler, `zig fmt` and the outside linters leave to it. Prints
//! `FILE:LINE:COLUMN: SEVERITY CODE: MESSAGE` for each finding; exits 1 when
//! one is an error.
//!
//! `zig build codestyle -- --coverage REPORT.xml [--github] PATH...`: the
//! files and functions under each PATH that the Cobertura report REPORT.xml
//! has no line of, so that were never compiled into the tests (#466).
//! Warnings only; `--github` writes them as GitHub Actions annotations.

const std = @import("std");
const Io = std.Io;
const skein = @import("skein");

pub const check = @import("check.zig");
pub const coverage = @import("coverage.zig");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var buf: [16 * 1024]u8 = undefined;
    var writer = skein.stdio.stdout().writerStreaming(io, &buf);
    const out = &writer.interface;
    const failed = if (args.len >= 3 and std.mem.eql(u8, args[1], "--coverage"))
        try gaps(arena, io, out, args[2], args[3..])
    else if (args.len >= 2)
        try style(arena, io, out, args[1..])
    else {
        try Io.File.stderr().writeStreamingAll(io, "usage: codestyle PATH... | codestyle --coverage REPORT.xml [--github] PATH...\n");
        std.process.exit(2);
    };
    try out.flush();
    if (failed) std.process.exit(1);
}

/// The Zig files `arg` names: itself, or those under it
fn zigFiles(arena: std.mem.Allocator, io: Io, arg: []const u8) ![]const []const u8 {
    if (std.mem.endsWith(u8, arg, ".zig")) return try arena.dupe([]const u8, &.{arg});
    return skein.files.list(arena, io, Io.Dir.cwd(), arg, &.{".zig"});
}

/// The coding standard's checks; whether one found an error
fn style(arena: std.mem.Allocator, io: Io, out: *Io.Writer, args: []const [:0]const u8) !bool {
    var errors: usize = 0;
    var total: usize = 0;
    for (args) |arg| for (try zigFiles(arena, io, arg)) |path| {
        const source = try Io.Dir.cwd().readFileAllocOptions(io, path, arena, .limited(1 << 26), .of(u8), 0);
        const base = Io.Dir.path.basename(path);
        for (try check.file(arena, base[0 .. base.len - ".zig".len], source)) |f| {
            total += 1;
            if (f.rule.severity() == .@"error") errors += 1;
            try out.print("{s}:{d}:{d}: {t} {s}: {s}\n", .{ path, f.line, f.column, f.rule.severity(), f.rule.code(), f.message });
        }
    };
    try out.print("codestyle: {d} findings, {d} errors\n", .{ total, errors });
    return errors > 0;
}

/// What the coverage report at `report_path` leaves out; never a failure
fn gaps(arena: std.mem.Allocator, io: Io, out: *Io.Writer, report_path: []const u8, rest: []const [:0]const u8) !bool {
    const github = rest.len > 0 and std.mem.eql(u8, rest[0], "--github");
    const args = if (github) rest[1..] else rest;
    const text = try Io.Dir.cwd().readFileAlloc(io, report_path, arena, .limited(1 << 28));
    const report = try coverage.read(arena, text);
    var files: usize = 0;
    var functions: usize = 0;
    for (args) |arg| for (try zigFiles(arena, io, arg)) |path| {
        const source = try Io.Dir.cwd().readFileAllocOptions(io, path, arena, .limited(1 << 26), .of(u8), 0);
        for (try coverage.gaps(arena, source, report.find(path))) |g| {
            const message = switch (g.kind) {
                .file => "no line of this file is in the coverage report: no test compiles it",
                .function => try arena.print("{s}: no line of it is in the coverage report: no test compiles it", .{g.name}),
            };
            switch (g.kind) {
                .file => files += 1,
                .function => functions += 1,
            }
            if (github) {
                try out.print("::warning file={s},line={d},title={s}::{s}\n", .{ path, g.line, g.kind.code(), message });
            } else {
                try out.print("{s}:{d}:1: warning {s}: {s}\n", .{ path, g.line, g.kind.code(), message });
            }
        }
    };
    try out.print("codestyle --coverage: {d} files and {d} functions never compiled into the tests\n", .{ files, functions });
    return false;
}

test {
    _ = @import("_test/check.zig");
    _ = @import("_test/coverage.zig");
}
