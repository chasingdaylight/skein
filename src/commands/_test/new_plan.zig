//! `skein new` of work in a project with a plan: a task added to the plan,
//! the rest of it as it was.

// req: planning.tj.new-task
const std = @import("std");
const testing = std.testing;

const new_command = @import("../new.zig");
const cli = @import("../../cli.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

fn read(a: std.mem.Allocator, dir: std.Io.Dir, path: []const u8) ![]const u8 {
    return dir.readFileAlloc(testing.io, path, a, .limited(1 << 20));
}

const plan_text =
    \\project p "P" 2027-03-01 - 2027-06-30 {
    \\  extend task {
    \\    text Skein "Skein ID"
    \\  }
    \\}
    \\# the farm
    \\task t "The farm" {
    \\  task radio "Radio" { length 2d }
    \\  task gate "Gate" {
    \\    depends !radio
    \\  }
    \\}
    \\
;

test "a new work item is a task of the plan: in its parent, after the last, with Skein where its ID needs it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, ".skein/config.toml", "[schedule]\nfile = \"plan.tjp\"\n\n[[sources]]\npath = \"docs\"\n");
    try write(tmp.dir, ".skein/types/task.toml", "[planning]\n");
    try write(tmp.dir, "docs/work.md", "The work is in the plan.\n");
    try write(tmp.dir, "plan.tjp", plan_text);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const common: cli.Common = .{ .root = root };

    const wire = try new_command.run(testing.io, a, .{ .common = common, .type_name = "task", .id = "t.wire" });
    const barn = try new_command.run(testing.io, a, .{ .common = common, .type_name = "task", .id = "barn" });
    const shed = try new_command.run(testing.io, a, .{ .common = common, .type_name = "task", .id = "shed.roof-2" });
    try testing.expectEqualStrings(plan_text[0 .. plan_text.len - 2] ++
        \\  task wire "t.wire"
        \\}
        \\task barn "barn"
        \\task shed_roof_2 "shed.roof-2" { Skein "shed.roof-2" }
        \\
    , try read(a, tmp.dir, "plan.tjp"));
    try testing.expectEqualStrings("plan.tjp:12\n", wire.text);
    try testing.expectEqualStrings("plan.tjp:14\n", barn.text);
    try testing.expectEqualStrings("plan.tjp:15\n", shed.text);

    // the task is read back as the item
    const again = try new_command.run(testing.io, a, .{ .common = common, .type_name = "task", .id = "shed.roof-2" });
    try testing.expectEqualStrings("skein: the ID 'shed.roof-2' is taken\n", again.text);

    // an ID that needs Skein, in a plan that does not declare it, is refused, and nothing written
    const bare = "project p \"P\" 2027-03-01 - 2027-06-30 {}\ntask t \"T\"\n";
    try write(tmp.dir, "plan.tjp", bare);
    const refused = try new_command.run(testing.io, a, .{ .common = common, .type_name = "task", .id = "a-b" });
    try testing.expect(std.mem.find(u8, refused.text, "extend task { text Skein \"Skein ID\" }") != null);
    try testing.expectEqualStrings(bare, try read(a, tmp.dir, "plan.tjp"));
}

test "with several types of work the task says its Type; a source of item files still gets the item's file" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, ".skein/config.toml", "[schedule]\nfile = \"plan.tjp\"\n\n[[sources]]\npath = \"work\"\nkind = \"items\"\ntype = \"wp\"\n");
    try write(tmp.dir, ".skein/types/task.toml", "[planning]\n");
    try write(tmp.dir, ".skein/types/wp.toml", "id = \"numbered\"\nprefix = \"WP\"\n\n[planning]\n");
    const plan =
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  extend task {
        \\    text Skein "Skein ID"
        \\    text Type "Type"
        \\  }
        \\}
        \\task a "A" { Type "task" }
        \\
    ;
    try write(tmp.dir, "plan.tjp", plan);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);

    const made = try new_command.run(testing.io, a, .{ .common = .{ .root = root }, .type_name = "wp" });
    try testing.expectEqualStrings("plan.tjp:8\nwork/WP-001.md\n", made.text);
    try testing.expectEqualStrings(plan ++ "task WP_001 \"WP-001\" { Skein \"WP-001\" Type \"wp\" }\n", try read(a, tmp.dir, "plan.tjp"));
    try testing.expectEqualStrings("+++\nid = \"WP-001\"\n+++\n\n", try read(a, tmp.dir, "work/WP-001.md"));
}
