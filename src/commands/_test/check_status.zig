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

test "the summary counts what was read; a root that is not there is misuse" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n\n[[citations]]\nname = \"test\"\npath = \"tests\"\nfiles = [\".c\"]\nmarker = \"// spec:\"\nto = [\"rule\"]\n");
    try write(tmp.dir, ".skein/types/rule.toml", "");
    try write(tmp.dir, ".skein/links/see.toml", "");
    try write(tmp.dir, ".skein/profiles/all.toml", "types = [\"rule\"]\n");
    try write(tmp.dir, "spec/lex.md", "%rule[lex.a] Fine.\n\n%rule[lex.b see=lex.a] Also.\n");
    try write(tmp.dir, "tests/a.c", "// spec: lex.a\n");
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems (2 items of 1 types, 1 link types, 1 profiles, 1 citations)");

    const nowhere = try check_command.run(testing.io, a, .{ .root = try std.Io.Dir.path.join(a, &.{ root, "nowhere" }) });
    try testing.expectEqual(.misuse, nowhere.status);
    try testing.expect(!nowhere.to_stdout);
}

// req: check.schema-first
test "with problems in the schema, the items are not read" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n");
    try write(tmp.dir, ".skein/types/rule.toml", "categories = 3\n");
    try write(tmp.dir, "spec/lex.md", "%rule[lex.a] Refers to %[lex.none].\n");
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const out = try check_command.run(testing.io, a, .{ .root = root });
    try testing.expectEqual(.problems, out.status);
    try expectContains(out.text, ".skein/types/rule.toml");
    try testing.expect(std.mem.find(u8, out.text, "lex.none") == null);
    try testing.expect(std.mem.find(u8, out.text, "spec/lex.md") == null);
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}
