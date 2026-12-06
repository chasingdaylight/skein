//! `zig build codestyle -- PATH...`: checks the Zig files under each PATH
//! (a directory or a file) against the rules of Skein's coding standard
//! that the compiler, `zig fmt` and the outside linters leave to it. Prints
//! `FILE:LINE:COLUMN: SEVERITY CODE: MESSAGE` for each finding; exits 1 when
//! one is an error.

const std = @import("std");
const Io = std.Io;
const skein = @import("skein");

pub const check = @import("check.zig");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2) {
        try Io.File.stderr().writeStreamingAll(io, "usage: codestyle PATH...\n");
        std.process.exit(2);
    }
    var buf: [16 * 1024]u8 = undefined;
    var writer = skein.stdio.stdout().writerStreaming(io, &buf);
    const out = &writer.interface;
    var errors: usize = 0;
    var total: usize = 0;
    const cwd = Io.Dir.cwd();
    for (args[1..]) |arg| {
        const paths: []const []const u8 = if (std.mem.endsWith(u8, arg, ".zig")) &.{arg} else try skein.files.list(io, arena, cwd, arg, &.{".zig"});
        for (paths) |path| {
            const source = try cwd.readFileAllocOptions(io, path, arena, .limited(1 << 26), .of(u8), 0);
            const base = Io.Dir.path.basename(path);
            for (try check.file(arena, base[0 .. base.len - ".zig".len], source)) |f| {
                total += 1;
                if (f.rule.severity() == .@"error") errors += 1;
                try out.print("{s}:{d}:{d}: {t} {s}: {s}\n", .{ path, f.line, f.column, f.rule.severity(), f.rule.code(), f.message });
            }
        }
    }
    try out.print("codestyle: {d} findings, {d} errors\n", .{ total, errors });
    try out.flush();
    if (errors > 0) std.process.exit(1);
}

test {
    _ = @import("_test/check.zig");
}
