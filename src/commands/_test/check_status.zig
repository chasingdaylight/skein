//! `skein check`'s end: the status of the command, and what it says.

// req: check.exit-status
const std = @import("std");
const testing = std.testing;

const check_command = @import("../check.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

test "0 when the project is sound, 1 when it has problems" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n");
    try write(tmp.dir, ".skein/types/rule.toml", "");
    try write(tmp.dir, "spec/lex.md", "%rule[lex.a] Fine.\n");
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);

    // sound: one line says what was read
    const clean = try check_command.run(testing.io, a, .{ .root = root });
    try testing.expectEqual(.ok, clean.status);
    try testing.expect(std.mem.startsWith(u8, clean.text, "skein: "));
    try testing.expect(std.mem.find(u8, clean.text, "no problems (1 items of 1 types") != null);
    try testing.expectEqual(1, std.mem.count(u8, clean.text, "\n"));

    // a problem: status 1, the problem and a summary
    try write(tmp.dir, "spec/lex.md", "%rule[lex.a] Refers to %[lex.none].\n");
    const bad = try check_command.run(testing.io, a, .{ .root = root });
    try testing.expectEqual(.problems, bad.status);
    try testing.expect(std.mem.find(u8, bad.text, "there is no such item") != null);
    try testing.expect(!bad.to_stdout);
    // status 2, for no project: `Workspace.open` says "no project here" and
    // ends so. A test directory is below the repository, which is a project,
    // so it cannot be tried here.
}
