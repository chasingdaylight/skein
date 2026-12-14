//! `skein import taskjuggler FILE` without `--to`: the file becomes the
//! project's plan, with Skein IDs where its tasks need them.

// req: planning.tj.adopt
const std = @import("std");
const testing = std.testing;

const check_command = @import("../check.zig");
const import_command = @import("../import_taskjuggler.zig");
const schedule_command = @import("../schedule.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

fn read(a: std.mem.Allocator, dir: std.Io.Dir, path: []const u8) ![]const u8 {
    return dir.readFileAlloc(testing.io, path, a, .limited(1 << 20));
}

test "a TaskJuggler project in the project becomes its plan, with Skein IDs where its tasks need them" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, ".skein/config.toml", "[[sources]]\npath = \"docs\"\n");
    try write(tmp.dir, "docs/work.md", "The work is in the plan.\n");
    try write(tmp.dir, "plan/main.tjp",
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  timezone "UTC"
        \\}
        \\# the release
        \\task release "Release" {
        \\  task Design "Design" { length 2d }
        \\  task build "Build" { depends !Design length 3d }
        \\}
        \\
    );
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const said = try import_command.run(testing.io, a, .{ .common = .{ .root = root }, .format = .taskjuggler, .paths = &.{"plan/main.tjp"} });
    try testing.expectEqualStrings(
        \\skein: plan/main.tjp is the plan ([schedule] file), with 3 tasks
        \\       made the type of work task
        \\       gave 1 task a Skein ID, its ID in lowercase
        \\       declared the attribute Skein (extend task)
        \\Run 'skein schedule', then 'skein check'.
        \\
    , said.text);
    try testing.expectEqualStrings(
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  timezone "UTC"
        \\  extend task { text Skein "Skein ID" }
        \\}
        \\# the release
        \\task release "Release" {
        \\  task Design "Design" { length 2d Skein "release.design" }
        \\  task build "Build" { depends !Design length 3d }
        \\}
        \\
    , try read(a, tmp.dir, "plan/main.tjp"));
    try testing.expectEqualStrings("[[sources]]\npath = \"docs\"\n\n[schedule]\nfile = \"plan/main.tjp\"\n", try read(a, tmp.dir, ".skein/config.toml"));
    try testing.expectEqualStrings("[planning]\n", try read(a, tmp.dir, ".skein/types/task.toml"));

    // the project schedules and checks clean
    try testing.expectEqual(.ok, (try schedule_command.run(testing.io, a, .{ .common = .{ .root = root } })).status);
    const checked = try check_command.run(testing.io, a, .{ .root = root });
    try testing.expectEqual(.ok, checked.status);
    try testing.expect(std.mem.find(u8, try read(a, tmp.dir, ".skein/schedule.toml"), "release.design") != null);

    // taken again, nothing changes
    _ = try import_command.run(testing.io, a, .{ .common = .{ .root = root }, .format = .taskjuggler, .paths = &.{"plan/main.tjp"} });
    try testing.expect(std.mem.find(u8, try read(a, tmp.dir, "plan/main.tjp"), "Skein \"release.design\" Skein") == null);
}

test "a file outside the project, or a second plan, is refused" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, "p/.skein/config.toml", "[schedule]\nfile = \"a.tjp\"\n\n[[sources]]\npath = \"docs\"\n");
    try write(tmp.dir, "p/b.tjp", "project p \"P\" 2027-03-01 - 2027-06-30\ntask t \"T\"\n");
    try write(tmp.dir, "outside.tjp", "project p \"P\" 2027-03-01 - 2027-06-30\ntask t \"T\"\n");
    const root = try tmp.dir.realPathFileAlloc(testing.io, "p", a);
    const outside = try import_command.run(testing.io, a, .{ .common = .{ .root = root }, .format = .taskjuggler, .paths = &.{"../outside.tjp"} });
    try testing.expectEqual(.misuse, outside.status);
    try testing.expect(std.mem.find(u8, outside.text, "is not in the project") != null);
    const second = try import_command.run(testing.io, a, .{ .common = .{ .root = root }, .format = .taskjuggler, .paths = &.{"b.tjp"} });
    try testing.expectEqualStrings("skein: the plan is a.tjp already ([schedule] file; --replace names b.tjp instead)\n", second.text);
}
