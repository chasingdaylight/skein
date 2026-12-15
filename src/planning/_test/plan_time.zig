//! A plan's time as TaskJuggler's: calendar and working sizes and gaps,
//! the slot from `timingresolution` or the time zone, never the host's.

// req: planning.tj.time
// cspell:ignore Kolkata
const std = @import("std");
const testing = std.testing;

const Graph = @import("../../graph/Graph.zig");
const Project = @import("../../Project.zig");
const Report = @import("../../Report.zig");
const Work = @import("../Work.zig");
const check_command = @import("../../commands/check.zig");
const schedule_command = @import("../../commands/schedule.zig");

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

/// A project of the plan `text`; its stored schedule once scheduled
pub const Run = struct {
    arena: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,

    pub fn init(self: *Run, text: []const u8) !void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
        const dir = self.tmp.dir;
        try write(dir, ".skein/config.toml", "[schedule]\nfile = \"plan.tjp\"\n\n[[sources]]\npath = \"docs\"\n");
        try write(dir, ".skein/types/task.toml", "[planning]\n");
        try write(dir, "docs/work.md", "The work is in the plan.\n");
        try write(dir, "plan.tjp", text);
    }

    pub fn deinit(self: *Run) void {
        self.tmp.cleanup();
        self.arena.deinit();
    }

    pub fn schedule(self: *Run) ![]const u8 {
        const a = self.arena.allocator();
        const root = try self.tmp.dir.realPathFileAlloc(testing.io, ".", a);
        _ = try schedule_command.run(a, testing.io, .{ .common = .{ .root = root } });
        return self.tmp.dir.readFileAlloc(testing.io, ".skein/schedule.toml", a, .limited(1 << 20));
    }

    /// What `skein check` says, once scheduled
    pub fn check(self: *Run) ![]const u8 {
        const a = self.arena.allocator();
        const root = try self.tmp.dir.realPathFileAlloc(testing.io, ".", a);
        return (try check_command.run(a, testing.io, .{ .root = root })).text;
    }

    fn graph(self: *Run, report: *Report) !struct { project: *Project, graph: Graph } {
        const a = self.arena.allocator();
        const p = try a.create(Project);
        p.* = try Project.load(a, testing.io, self.tmp.dir, report);
        const g = try Graph.load(a, testing.io, self.tmp.dir, p, report);
        if (g.plan) |*plan| plan.settle(p);
        return .{ .project = p, .graph = g };
    }
};

const sizes =
    \\project farm "Farm" 2027-03-01 - 2027-06-30 {
    \\  workinghours thu 10:00 - 12:00
    \\  timingresolution 30min
    \\}
    \\task a "A" { duration 3d }
    \\task b "B" { length 1d depends a { gapduration 2d } }
    \\task c "C" { length 1d depends a { gaplength 4h } }
    \\task z "Z" { duration 20min }
    \\
;

test "duration and gapduration are calendar time, length and gaplength working time" {
    var r: Run = undefined;
    try r.init(sizes);
    defer r.deinit();
    const stored = try r.schedule();
    // three days of the calendar from Monday's midnight
    try expectContains(stored, "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-03\n");
    // two days of the calendar after Thursday's midnight, then the next working day
    try expectContains(stored, "[items.\"b\"]\nstart = 2027-03-08\nfinish = 2027-03-08\n");
    // four working hours after it: Thursday at 13:00, a day of eight hours,
    // as the slot set after `workinghours` gave the project its default week again
    try expectContains(stored, "[items.\"c\"]\nstart = 2027-03-04\nstart_time = \"13:00\"\nfinish = 2027-03-05\nend_time = \"13:00\"\n");
}

test "a duration that truncates to no slot is a milestone" {
    var r: Run = undefined;
    try r.init(sizes);
    defer r.deinit();
    var report: Report = .{ .arena = r.arena.allocator() };
    const loaded = try r.graph(&report);
    const works = try Work.collect(r.arena.allocator(), &loaded.project.schema, &loaded.graph);
    try testing.expect((Work.find(works, "z") orelse return error.TestUnexpectedNull).isMilestone());
    try testing.expectEqual(3 * 24 * 60, (Work.find(works, "a") orelse return error.TestUnexpectedNull).elapsed orelse return error.TestUnexpectedNull);
    try testing.expectEqual(2 * 24 * 60, (Work.find(works, "b") orelse return error.TestUnexpectedNull).link_gaps[0].gap.gap);
    try testing.expectEqual(30, loaded.project.schedule_slot);
}

test "the slot of a zone off the hour; the same plan there as in UTC" {
    var r: Run = undefined;
    try r.init(
        \\project farm "Farm" 2027-03-01 - 2027-06-30 { timezone "Asia/Kolkata" }
        \\task a "A" { length 4h }
        \\task b "B" { length 1d depends a }
        \\
    );
    defer r.deinit();
    var report: Report = .{ .arena = r.arena.allocator() };
    const loaded = try r.graph(&report);
    try testing.expectEqual(30, loaded.project.schedule_slot);
    const india = try r.schedule();

    var utc: Run = undefined;
    try utc.init(
        \\project farm "Farm" 2027-03-01 - 2027-06-30 { timingresolution 30min }
        \\task a "A" { length 4h }
        \\task b "B" { length 1d depends a }
        \\
    );
    defer utc.deinit();
    try testing.expectEqualStrings(try utc.schedule(), india);
    try expectContains(india, "[items.\"b\"]\nstart = 2027-03-01\nstart_time = \"13:00\"\nfinish = 2027-03-02\nend_time = \"13:00\"\n");

    // an hour is too long a slot there
    var hour: Run = undefined;
    try hour.init("project farm \"Farm\" 2027-03-01 - 2027-06-30 { timezone \"Asia/Kolkata\" timingresolution 60min }\n");
    defer hour.deinit();
    var said: Report = .{ .arena = hour.arena.allocator() };
    _ = try hour.graph(&said);
    try expectContains(try said.render(hour.arena.allocator()), "plan.tjp:1:88: error: the timing resolution is at most 30 minutes in the time zone Asia/Kolkata (too_large_timing_res)");
}

test "working hours as spans of the day: a slot works when its start is in one (#554)" {
    var r: Run = undefined;
    try r.init(
        \\project farm "Farm" 2027-03-01 - 2027-06-30 {
        \\  timingresolution 30min
        \\  workinghours mon - fri 8:00 - 12:00, 13:30 - 17:30
        \\}
        \\resource ann "Ann"
        \\resource ben "Ben" { workinghours mon 13:15 - 14:15 }
        \\task a "A" { effort 4h allocate ann }
        \\task b "B" { depends !a effort 2h allocate ann }
        \\task c "C" { effort 2h allocate ben }
        \\
    );
    defer r.deinit();
    const stored = try r.schedule();
    // the morning span, then the afternoon's from 13:30
    try expectContains(stored, "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-01\nend_time = \"12:00\"\n");
    try expectContains(stored, "[items.\"b\"]\nstart = 2027-03-01\nstart_time = \"13:30\"\nfinish = 2027-03-01\nend_time = \"15:30\"\n");
    // 13:15 to 14:15 holds the slots that start at 13:30 and 14:00; on
    // Tuesday, Ben has the project's spans, as they were where he is declared
    try expectContains(stored, "[items.\"c\"]\nstart = 2027-03-01\nstart_time = \"13:30\"\nfinish = 2027-03-02\nend_time = \"09:00\"\n");
}

test "times of day in fixed starts and ends (#554)" {
    var r: Run = undefined;
    try r.init(
        \\project farm "Farm" 2027-03-01 - 2027-06-30
        \\resource ann "Ann"
        \\task a "A" { start 2027-03-01-10:00 length 1d }
        \\task b "B" { start 2027-03-01-13:00 end 2027-03-02-12:00 allocate ann }
        \\task c "C" { start 2027-03-03-14:00 effort 4h allocate ann }
        \\
    );
    defer r.deinit();
    const stored = try r.schedule();
    // a length of a day from 10:00: eight working hours, to Tuesday's 10:00
    try expectContains(stored, "[items.\"a\"]\nstart = 2027-03-01\nstart_time = \"10:00\"\nfinish = 2027-03-02\nend_time = \"10:00\"\n");
    // from Monday's 13:00 to Tuesday's 12:00: seven of Ann's hours, all she has then
    try expectContains(stored, "[items.\"b\"]\nstart = 2027-03-01\nstart_time = \"13:00\"\nfinish = 2027-03-02\nend_time = \"12:00\"\n");
    try expectContains(stored, "booked = { \"ann\" = 7.0 }\n");
    try std.testing.expect(std.mem.find(u8, stored, "wanted") == null);
    // effort from Wednesday's 14:00: three hours, then one on Thursday
    try expectContains(stored, "[items.\"c\"]\nstart = 2027-03-03\nstart_time = \"14:00\"\nfinish = 2027-03-04\nend_time = \"10:00\"\n");
}
