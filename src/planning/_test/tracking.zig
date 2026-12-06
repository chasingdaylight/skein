//! The plan as of a day: hours logged before it are bookings, and what is
//! left of unfinished work is booked from it on.

// req: planning.as-of
const std = @import("std");
const testing = std.testing;

const availability = @import("availability.zig");
const cli = @import("../../cli.zig");
const schedule_command = @import("../../commands/schedule.zig");

const Run = availability.Run;
const expectContains = availability.expectContains;
const write = availability.write;
const start = availability.start;

const tracked_type =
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
    \\%task[t.d effort=1 owner=ben rank=1] Not begun.
    \\
;

const log =
    \\"t.a"."ann"."2027-03-01" = { hours = 8 }
    \\"t.a"."ann"."2027-03-02" = { hours = 8 }
    \\"t.a"."ann"."2027-03-03" = { hours = 8 }
    \\"t.b"."ben"."2027-03-02" = { hours = 4 }
    \\"t.c"."ben"."2027-03-04" = { hours = 8 }
    \\"t.c"."ben"."2027-03-09" = { hours = 8 }
    \\
;

const people = "[calendar]\nworkdays = [\"mon\", \"tue\", \"wed\", \"thu\", \"fri\"]\n\n[people.ann]\n\n[people.ben]\n";

fn setUp(r: *Run, text: []const u8, schedule: []const u8) !void {
    try r.init(text, "rank", schedule);
    try write(r.tmp.dir, ".skein/types/task.toml", tracked_type);
    try write(r.tmp.dir, ".skein/resources.toml", people);
    try write(r.tmp.dir, ".skein/time/plan/plan.md.toml", log);
}

test "as of a day: what was logged stays, and what is left is booked from that day on" {
    var r: Run = undefined;
    try setUp(&r, plan, start ++ "\nas_of = 2027-03-08");
    defer r.deinit();
    const out = try r.stored();
    // 24 of 40 hours logged; the other 16 on the Monday and Tuesday of the plan's week
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-09\n");
    try expectContains(out, "hours = 40.0\nlogged = 24.0\ncriticalness");
    try expectContains(out, "booked = { \"ann\" = 40.0 }\n");
    // finished: its dates are those logged, and it books nothing more
    try expectContains(out, "[items.\"t.b\"]\nstart = 2027-03-02\nfinish = 2027-03-02\n");
    try expectContains(out, "hours = 4.0\nlogged = 4.0\n");
    // its remaining day, not its estimate less the log; the hours logged on
    // the plan's day or after are not counted
    try expectContains(out, "[items.\"t.c\"]\nstart = 2027-03-04\nfinish = 2027-03-08\n");
    try expectContains(out, "hours = 16.0\nlogged = 8.0\n");
    // nothing new before the plan's day
    try expectContains(out, "[items.\"t.d\"]\nstart = 2027-03-09\nfinish = 2027-03-09\n");
    try expectContains(try r.check(), "no problems");
}

test "without a day, the log is not read" {
    var r: Run = undefined;
    try setUp(&r, plan, start);
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-05\n");
    try testing.expect(std.mem.find(u8, out, "logged") == null);
}

test "check: unfinished work that ends before the plan's day, and hours beyond the estimate" {
    var r: Run = undefined;
    try setUp(&r, "%task[t.e effort=1 owner=ann] Ten hours of eight.\n", start ++ "\nas_of = 2027-03-08");
    defer r.deinit();
    try write(r.tmp.dir, ".skein/time/plan/plan.md.toml", "\"t.e\".\"ann\".\"2027-03-05\" = { hours = 10 }\n");
    _ = try r.stored();
    const said = try r.check();
    try expectContains(said, "t.e: 10.0 hours are logged on it, beyond its estimate of 8.0");
    try expectContains(said, "t.e: it is not done, and its dates end on 2027-03-05, before the plan's day (2027-03-08): give what remains of it, or finish it");
}

test "skein schedule --as-of sets the day in the configuration" {
    var r: Run = undefined;
    try setUp(&r, plan, start);
    defer r.deinit();
    const a = r.arena.allocator();
    const said = try schedule_command.run(testing.io, a, .{ .common = .{ .root = r.root }, .as_of = "2027-03-08" });
    try testing.expectEqual(.ok, said.status);
    try expectContains(said.text, "skein: the plan is as of 2027-03-08 ([schedule] as_of in .skein/config.toml)");
    try expectContains(try r.tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 20)), "[schedule]\nstart = 2027-03-01\nas_of = 2027-03-08\n");
    try expectContains(try r.tmp.dir.readFileAlloc(testing.io, ".skein/schedule.toml", a, .limited(1 << 20)), "logged = 24.0");
    const bad = try schedule_command.run(testing.io, a, .{ .common = .{ .root = r.root }, .as_of = "soon" });
    try expectContains(bad.text, "'soon' is no date; write it like 2027-03-01");
    try expectContains((try cli.parse(a, &.{ "schedule", "--as-of", "2027-03-08", "--today" })).misuse, "give --as-of DATE or --today, not both");
}
