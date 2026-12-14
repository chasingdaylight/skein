//! `skein move` of tasks of the plan: the Skein ID renamed in its
//! attribute or added, links to it in other tasks renamed, the
//! TaskJuggler IDs kept.

// req: planning.tj.moves-written
const std = @import("std");
const testing = std.testing;

const move_command = @import("../move.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

const plan_text =
    \\project p "P" 2027-03-01 - 2027-06-30 {
    \\  extend task {
    \\    text Skein "Skein ID"
    \\    text Follows "Follows"
    \\  }
    \\}
    \\task t "The farm" {
    \\  task radio "Radio" { Skein "t.radio" length 2d }
    \\  task fence "Fence" {
    \\    length 1d
    \\  }
    \\  task gate "Gate" {
    \\    depends !fence
    \\    Follows "t.radio, t.fence"
    \\  }
    \\}
    \\
;

test "a task's Skein ID is renamed where written, or added; links to it follow" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, ".skein/config.toml", "[schedule]\nfile = \"plan.tjp\"\n\n[[sources]]\npath = \"docs\"\n");
    try write(tmp.dir, ".skein/types/task.toml", "[planning]\n");
    try write(tmp.dir, ".skein/links/follows.toml", "from = [\"task\"]\nto = [\"task\"]\n");
    try write(tmp.dir, "docs/work.md", "The work is in the plan.\n");
    try write(tmp.dir, "plan.tjp", plan_text);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);

    _ = try move_command.run(testing.io, a, .{ .common = .{ .root = root }, .old = "t.radio", .new = "t.wireless" });
    const moved = try move_command.run(testing.io, a, .{ .common = .{ .root = root }, .old = "t.fence", .new = "t.wall" });
    try testing.expectEqualStrings("skein: t.fence is now t.wall: 2 places in 1 file\n", moved.text);
    var want = try std.mem.replaceOwned(u8, a, plan_text, "Skein \"t.radio\"", "Skein \"t.wireless\"");
    want = try std.mem.replaceOwned(u8, a, want, "Follows \"t.radio, t.fence\"", "Follows \"t.wireless, t.wall\"");
    want = try std.mem.replaceOwned(u8, a, want, "    length 1d\n", "    length 1d\n    Skein \"t.wall\"\n");
    try testing.expectEqualStrings(want, try tmp.dir.readFileAlloc(testing.io, "plan.tjp", a, .limited(1 << 20)));

    // a plan that does not declare Skein is refused, and nothing written
    const bare = "project p \"P\" 2027-03-01 - 2027-06-30 {}\ntask t \"The farm\" {\n  task fence \"Fence\" { length 1d }\n}\n";
    try write(tmp.dir, "plan.tjp", bare);
    const refused = try move_command.run(testing.io, a, .{ .common = .{ .root = root }, .old = "t.fence", .new = "t.wall" });
    try testing.expect(std.mem.find(u8, refused.text, "extend task { text Skein \"Skein ID\" }") != null);
    try testing.expectEqualStrings(bare, try tmp.dir.readFileAlloc(testing.io, "plan.tjp", a, .limited(1 << 20)));
}
