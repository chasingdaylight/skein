//! Any text read as a TaskJuggler plan is a model or messages that say
//! what is wrong: never a panic or a leak (#494).

// req: principle.any-input, planning.taskjuggler
const std = @import("std");
const testing = std.testing;

const fuzz = @import("../../_test/fuzz.zig");
const load = @import("../load.zig");
const read = @import("read.zig");

const corpus = [_][]const u8{
    read.project,
    "macro m [${1} ${1}]\nproject p \"P\" 2027-01-01 +1m { }\ntask t \"T\" { effort ${m} }\n",
    "project p \"P\" 2027-01-01 - 2026-01-01 {\n  timezone \"Nowhere/X\"\n}\nresource r \"R\" { limits { dailymax 25h } }\ntask a \"A\" { depends !!b }\n",
    "include \"other.tji\"\n",
    "project",
};

test "fuzz: TaskJuggler plans" {
    try testing.fuzz({}, one, .{ .corpus = &corpus });
}

fn one(_: void, smith: *testing.Smith) !void {
    var buf: [fuzz.most]u8 = undefined;
    const text = fuzz.input(smith, &buf);
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    _ = try load.load(arena.allocator(), "fuzz.tjp", text, .{}, .{});
}
