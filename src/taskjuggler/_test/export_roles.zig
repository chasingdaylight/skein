//! `skein export tjp` of the roles #479 maps: the slot, the select mode,
//! a forge login, effort left, a milestone, work with no size, an issue.

// req: planning.taskjuggler
const std = @import("std");
const testing = std.testing;

const Parser = @import("../grammar/Parser.zig");
const export_command = @import("../../commands/export.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.log.err("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

const task_type =
    \\[attributes.effort]
    \\[attributes.left]
    \\[attributes.ms]
    \\[attributes.issue]
    \\[attributes.owner]
    \\list = true
    \\
    \\[planning]
    \\estimate = "effort"
    \\remaining = "left"
    \\milestone = "ms"
    \\issue = "issue"
    \\assignees = "owner"
    \\
;

test "the slot, the select mode, a login, effort left, a milestone's work, work with no size and an issue" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, ".skein/config.toml", "[[sources]]\npath = \"plan\"\n\n[schedule]\nstart = 2027-03-01\nslot = 30\nselect = \"first\"\n");
    try write(tmp.dir, ".skein/types/task.toml", task_type);
    try write(tmp.dir, ".skein/resources.toml", "[people.\"ann.lee\"]\n\n[people.ben]\n");
    try write(tmp.dir, "plan/plan.md",
        \\%task[t.m] The release.
        \\
        \\%task[t.a effort=2 left=1 owner=ann.lee|ben ms=t.m issue=#12] The work.
        \\
    );
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const out = (try export_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .tjp })).text;
    try expectContains(out, "  timingresolution 30min\n");
    try expectContains(out, "  extend task {\n    text Skein \"Skein ID\"\n    text Issue \"Issue\"\n  }\n  extend resource {\n    text Login \"Login\"\n  }\n}\n");
    try expectContains(out, "resource ann_lee \"ann.lee\" {\n  Login \"ann.lee\"\n");
    try expectContains(out, "task t_m \"The release.\" {\n  Skein \"t.m\"\n  length 1d\n  depends t_a\n}\n");
    try expectContains(out, "  Issue \"#12\"\n  effort 16h\n  effortleft 8h\n");
    try expectContains(out, "  allocate ann_lee { alternative ben select order }\n");

    // and tj3's language, as Skein reads it
    const parsed = try Parser.parse(a, "plan.tjp", out, .{});
    for (parsed.messages) |m| if (m.severity == .@"error") {
        std.log.err("{d}: {s}", .{ m.at.line, m.text });
        return error.TestUnexpectedResult;
    };
}
