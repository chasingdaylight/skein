//! `zig build bench -- SKEIN DIR [SECONDS]`: times the program SKEIN's
//! `check` and `coverage --results results.toml` in DIR, a project that
//! `tools/bench/large-project.sh` wrote, and fails when either takes longer
//! than SECONDS, 3 unless given (`check.performance`, #449). CI's job
//! "Compile" runs it on the released Linux program (TST-009).

// req: check.performance
const std = @import("std");
const Io = std.Io;

const usage = "usage: bench SKEIN DIR [SECONDS]\n";

/// What is timed, in the project's folder, and what the line of its output
/// that says what it read holds
const Command = struct { args: []const []const u8, says: []const u8 };
const commands = [_]Command{
    .{ .args = &.{"check"}, .says = "items of" },
    .{ .args = &.{ "coverage", "--results", "results.toml" }, .says = "citations of" },
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const limit = if (args.len == 3) 3 else if (args.len == 4) limitOf(args[3]) else null;
    const seconds = limit orelse {
        try Io.File.stderr().writeStreamingAll(io, usage);
        std.process.exit(2);
    };
    var dir = try Io.Dir.cwd().openDir(io, args[2], .{});
    defer dir.close(io);
    var out: std.ArrayList(u8) = .empty;
    var over = false;
    for (commands) |command| {
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.append(arena, args[1]);
        try argv.appendSlice(arena, command.args);
        const name = try std.mem.join(arena, " ", argv.items[1..]);
        const from = Io.Clock.awake.now(io);
        const result = try std.process.run(arena, io, .{ .argv = argv.items, .cwd = .{ .dir = dir }, .stdout_limit = .limited(1 << 28), .stderr_limit = .limited(1 << 28) });
        const took = @as(f64, @floatFromInt(from.durationTo(Io.Clock.awake.now(io)).toMilliseconds())) / 1000;
        if (!result.term.success()) {
            try out.print(arena, "skein {s}: it failed\n{s}", .{ name, result.stderr });
            over = true;
            continue;
        }
        const verdict = if (took > seconds) "over the limit" else "within the limit";
        try out.print(arena, "skein {s}: {d:.2} s, {s} of {d} s\n  {s}\n", .{ name, took, verdict, seconds, lineWith(result.stdout, command.says) });
        over = over or took > seconds;
    }
    try Io.File.stdout().writeStreamingAll(io, out.items);
    if (over) std.process.exit(1);
}

/// The first line of `text` that holds `part`, else nothing
fn lineWith(text: []const u8, part: []const u8) []const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| if (std.mem.find(u8, line, part) != null) return std.mem.trimEnd(u8, line, "\r");
    return "";
}

/// The limit in seconds that `text` gives: a number above 0
fn limitOf(text: []const u8) ?f64 {
    const n = std.fmt.parseFloat(f64, text) catch return null;
    return if (n > 0 and std.math.isFinite(n)) n else null;
}

test "the limit" {
    try std.testing.expectEqual(@as(?f64, 3), limitOf("3"));
    try std.testing.expectEqual(@as(?f64, 0.5), limitOf("0.5"));
    try std.testing.expectEqual(@as(?f64, null), limitOf("0"));
    try std.testing.expectEqual(@as(?f64, null), limitOf("-1"));
    try std.testing.expectEqual(@as(?f64, null), limitOf("soon"));
    try std.testing.expectEqualStrings("test citations of req items: 4 of 4", lineWith("Coverage\r\n\r\ntest citations of req items: 4 of 4\r\n", "citations of"));
    try std.testing.expectEqualStrings("", lineWith("", "items of"));
    // the program itself compiles with the tests
    _ = &main;
}
