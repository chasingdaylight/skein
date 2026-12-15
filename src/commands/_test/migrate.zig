//! `skein migrate plan`: a project planned with its items' attributes and
//! `.skein/resources.toml` moved to TaskJuggler files, scheduled the same.

// req: planning.tj.migrate
const std = @import("std");
const testing = std.testing;

const migrate = @import("../migrate.zig");
const schedule_command = @import("../schedule.zig");
const check_command = @import("../check.zig");

const task_type =
    \\statuses = ["open", "done"]
    \\[attributes.effort]
    \\[attributes.left]
    \\[attributes.rank]
    \\type = "integer"
    \\[attributes.owner]
    \\list = true
    \\
    \\[planning]
    \\estimate = "effort"
    \\remaining = "left"
    \\assignees = "owner"
    \\priority = "rank"
    \\
;

const plan =
    \\%task[t.a effort=5 owner=ann] Begun: three days of five logged.
    \\
    \\%task[t.b effort=2 owner=ben done] Finished in half a day.
    \\
    \\%task[t.c effort=3 left=1d owner=ben] Begun, with a day left.
    \\
    \\%task[t.d effort=1 owner=ben rank=1 follows=t.c] Not begun.
    \\
;

const log =
    \\"t.a"."ann"."2027-03-01" = { hours = 8 }
    \\"t.a"."ann"."2027-03-02" = { hours = 8 }
    \\"t.a"."ann"."2027-03-03" = { hours = 8, note = "first pass" }
    \\"t.b"."ben"."2027-03-02" = { hours = 4 }
    \\"t.c"."ben"."2027-03-04" = { hours = 8 }
    \\"t.c"."ben"."2027-03-09" = { hours = 8 }
    \\
;

const Run = struct {
    arena: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    root: []const u8,

    fn init(self: *Run, config: []const u8) !void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
        try self.write(".skein/config.toml", config);
        try self.write(".skein/types/task.toml", task_type);
        try self.write(".skein/links/follows.toml", "[planning]\nrole = \"follows\"\n");
        try self.write(".skein/resources.toml", "[calendar]\nworkdays = [\"mon\", \"tue\", \"wed\", \"thu\", \"fri\"]\n\n[people.ann]\n\n[people.ben]\n");
        try self.write("plan/plan.md", plan);
        try self.write(".skein/time/plan/plan.md.toml", log);
        self.root = try self.tmp.dir.realPathFileAlloc(testing.io, ".", self.arena.allocator());
    }

    fn deinit(self: *Run) void {
        self.tmp.cleanup();
        self.arena.deinit();
    }

    fn write(self: *Run, path: []const u8, data: []const u8) !void {
        if (std.Io.Dir.path.dirname(path)) |parent| try self.tmp.dir.createDirPath(testing.io, parent);
        try self.tmp.dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
    }

    fn read(self: *Run, path: []const u8) ![]const u8 {
        return self.tmp.dir.readFileAlloc(testing.io, path, self.arena.allocator(), .limited(1 << 20));
    }

    fn migrated(self: *Run, write_it: bool, single_file: bool) ![]const u8 {
        const said = try migrate.run(self.arena.allocator(), testing.io, .{ .common = .{ .root = self.root }, .write = write_it, .single_file = single_file });
        try testing.expectEqual(.ok, said.status);
        return said.text;
    }

    /// The stored schedule, without criticalness, which a plan's tasks have as TaskJuggler gives it
    fn scheduled(self: *Run) ![]const u8 {
        const a = self.arena.allocator();
        _ = try schedule_command.run(a, testing.io, .{ .common = .{ .root = self.root } });
        var out: std.ArrayList(u8) = .empty;
        var lines = std.mem.splitScalar(u8, try self.read(".skein/schedule.toml"), '\n');
        while (lines.next()) |line| if (!std.mem.startsWith(u8, line, "criticalness") and !std.mem.startsWith(u8, line, "critical =") and !std.mem.startsWith(u8, line, "slack")) {
            try out.print(a, "{s}\n", .{line});
        };
        return out.items;
    }
};

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.log.err("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

const as_of = "[[sources]]\npath = \"plan\"\n\n[schedule]\nstart = 2027-03-01\nas_of = 2027-03-08\n";

test "a plan migrated is scheduled as it was, and the project is clean" {
    var r: Run = undefined;
    try r.init(as_of);
    defer r.deinit();
    const before = try r.scheduled();
    const said = try r.migrated(true, false);
    try expectContains(said, "write  plan.tjp (4 tasks)");
    try expectContains(said, "write  .skein/bookings.tji (5 bookings)");
    try expectContains(said, "remove .skein/resources.toml");
    // the hours on the plan's day or after, which it did not count, are kept
    try expectContains(said, "1 entries of hours logged on or after the day the plan is as of");
    try testing.expectEqualStrings(before, try r.scheduled());

    const tjp = try r.read("plan.tjp");
    try expectContains(tjp, "  now 2027-03-08\n  trackingscenario plan\n");
    try expectContains(tjp, "include \".skein/resources.tji\"\n");
    try expectContains(tjp, "include \".skein/bookings.tji\"\n");
    // the effort left is what was logged and what is left; finished work, what was logged
    try expectContains(tjp, "  Skein \"t.c\"\n  effort 16h\n");
    try expectContains(tjp, "  Skein \"t.b\"\n  effort 4h\n");
    try expectContains(try r.read(".skein/bookings.tji"), "# first pass\nsupplement task t_a { booking ann 2027-03-03-9:00 +8h }\n");
    try expectContains(try r.read(".skein/resources.tji"), "resource ann");
    try testing.expectEqualStrings("%task[t.a] Begun: three days of five logged.\n\n%task[t.b done] Finished in half a day.\n\n%task[t.c] Begun, with a day left.\n\n%task[t.d follows=t.c] Not begun.\n", try r.read("plan/plan.md"));
    try testing.expectEqualStrings("[[sources]]\npath = \"plan\"\n\n[schedule]\nfile = \"plan.tjp\"\n", try r.read(".skein/config.toml"));
    try expectContains(try r.read(".skein/types/task.toml"), "[planning]\n");
    try testing.expect(std.mem.find(u8, try r.read(".skein/types/task.toml"), "estimate") == null);
    try testing.expectError(error.FileNotFound, r.tmp.dir.access(testing.io, ".skein/resources.toml", .{}));
    try expectContains((try check_command.run(r.arena.allocator(), testing.io, .{ .root = r.root })).text, "no problems");
}

test "without --write it says what it would do, and writes nothing" {
    var r: Run = undefined;
    try r.init(as_of);
    defer r.deinit();
    const said = try r.migrated(false, false);
    try expectContains(said, "run it with --write to do it");
    try expectContains(said, "change plan/plan.md (schedule attributes)");
    try testing.expectError(error.FileNotFound, r.tmp.dir.access(testing.io, "plan.tjp", .{}));
    try testing.expectEqualStrings(plan, try r.read("plan/plan.md"));
}

test "--single-file writes the whole plan in plan.tjp" {
    var r: Run = undefined;
    try r.init(as_of);
    defer r.deinit();
    const before = try r.scheduled();
    _ = try r.migrated(true, true);
    const tjp = try r.read("plan.tjp");
    try testing.expect(std.mem.find(u8, tjp, "include") == null);
    try expectContains(tjp, "resource ann");
    try expectContains(tjp, "supplement task t_c { booking ben 2027-03-04-9:00 +8h }\n");
    try testing.expectError(error.FileNotFound, r.tmp.dir.access(testing.io, ".skein/resources.tji", .{}));
    try testing.expectEqualStrings(before, try r.scheduled());
}

test "without a day the plan is as of, the hours logged stay, as the plan did not count them" {
    var r: Run = undefined;
    try r.init("[[sources]]\npath = \"plan\"\n\n[schedule]\nstart = 2027-03-01\n");
    defer r.deinit();
    const before = try r.scheduled();
    const said = try r.migrated(true, false);
    try expectContains(said, "6 entries of hours logged stay in .skein/time/");
    try expectContains(said, "t.c: its effort left");
    try testing.expectError(error.FileNotFound, r.tmp.dir.access(testing.io, ".skein/bookings.tji", .{}));
    try testing.expectEqualStrings(before, try r.scheduled());
}

test "a project with a plan already is refused" {
    var r: Run = undefined;
    try r.init(as_of ++ "file = \"plan.tjp\"\n");
    defer r.deinit();
    try r.write("plan.tjp", "project p \"P\" 2027-03-01 - 2027-06-01\n");
    const said = try migrate.run(r.arena.allocator(), testing.io, .{ .common = .{ .root = r.root }, .write = true });
    try testing.expectEqual(.misuse, said.status);
    try expectContains(said.text, "the plan is plan.tjp already");
}
