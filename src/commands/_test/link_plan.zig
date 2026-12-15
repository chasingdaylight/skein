//! `skein link` from a task of the plan: its attribute of the link type,
//! added to or written anew, the rest of the plan as it was.

// req: planning.tj.links-written
const std = @import("std");
const testing = std.testing;

const link_command = @import("../link.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

const plan_text =
    \\project p "P" 2027-03-01 - 2027-06-30 {
    \\  extend task {
    \\    text Delivers "Delivers"
    \\  }
    \\}
    \\# the work
    \\task t "The farm" {
    \\  task fence "Fence" { Delivers "REQ-001" }
    \\  task gate "Gate" {
    \\    length 2d # about
    \\  }
    \\}
    \\
;

test "a link of a task is its attribute, added to or written anew" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, ".skein/config.toml", "[schedule]\nfile = \"plan.tjp\"\n\n[[sources]]\npath = \"docs\"\n");
    try write(tmp.dir, ".skein/types/req.toml", "id = \"numbered\"\nprefix = \"REQ\"\n");
    try write(tmp.dir, ".skein/types/task.toml", "[planning]\n");
    try write(tmp.dir, ".skein/links/delivers.toml", "from = [\"task\"]\nto = [\"req\"]\n");
    try write(tmp.dir, ".skein/links/derives-from.toml", "");
    try write(tmp.dir, "docs/reqs.md", "%req[REQ-001]\nOne.\n\n%req[REQ-002]\nTwo.\n");
    try write(tmp.dir, "plan.tjp", plan_text);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);

    const one = try link_command.run(a, testing.io, .{ .common = .{ .root = root }, .from = "t.fence", .type_name = "delivers", .to = "REQ-002" });
    try testing.expectEqualStrings("skein: t.fence delivers REQ-002\n", one.text);
    _ = try link_command.run(a, testing.io, .{ .common = .{ .root = root }, .from = "t.gate", .type_name = "delivers", .to = "REQ-002" });
    const plan = try tmp.dir.readFileAlloc(testing.io, "plan.tjp", a, .limited(1 << 20));
    var want = try std.mem.replaceOwned(u8, a, plan_text, "Delivers \"REQ-001\"", "Delivers \"REQ-001, REQ-002\"");
    want = try std.mem.replaceOwned(u8, a, want, "length 2d # about\n", "length 2d # about\n    Delivers \"REQ-002\"\n");
    try testing.expectEqualStrings(want, plan);

    // an attribute the plan does not declare is refused, with the declaration to add
    const refused = try link_command.run(a, testing.io, .{ .common = .{ .root = root }, .from = "t.gate", .type_name = "derives-from", .to = "REQ-001" });
    try testing.expect(std.mem.find(u8, refused.text, "extend task { text Derives_from \"Derives_from\" }") != null);
}
