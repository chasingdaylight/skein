//! What more the resources file says of a person (limits, periods, an
//! efficiency), and what a task takes of each of its people at most.

const std = @import("std");
const testing = std.testing;

const availability = @import("availability.zig");
const load_command = @import("../../commands/load.zig");

const Run = availability.Run;
const expectContains = availability.expectContains;
const write = availability.write;
const start = availability.start;

const week = "[calendar]\nworkdays = [\"mon\", \"tue\", \"wed\", \"thu\", \"fri\"]\n\n";

// req: planning.limits
test "a person's limits: hours a day, a week and a month" {
    var r: Run = undefined;
    try r.init("%task[t.a effort=5 owner=ben] Forty hours.\n\n%task[t.b effort=3 owner=cy] Twenty-four.\n", "rank", start);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/resources.toml", week ++ "[people.ben]\nlimits = { day = 6, week = 20 }\n\n[people.cy]\nlimits = { month = 16 }\n");
    const out = try r.stored();
    // 6 hours on three days and 2 on the fourth make a week of 20; two such weeks
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-11\n");
    // 16 hours in March, and the rest on the first of April
    try expectContains(out, "[items.\"t.b\"]\nstart = 2027-03-01\nfinish = 2027-04-01\n");
    try expectContains(try r.check(), "no problems");

    try write(r.tmp.dir, ".skein/resources.toml", week ++ "[people.ben]\nlimits = { day = -1, year = 2 }\nefficiency = \"high\"\n");
    const said = try r.check();
    try expectContains(said, "expected a number that is not negative");
    try expectContains(said, "year");
    try expectContains(said, "expected a number");
}

// req: planning.limits
test "a period gives a person another week from a day to a day" {
    var r: Run = undefined;
    try r.init("%task[t.a effort=10 owner=ben] Eighty hours.\n", "rank", start);
    defer r.deinit();
    const ben = week ++ "[people.ben]\n\n[[people.ben.periods]]\nfrom = 2027-03-08\nto = 2027-03-14\nshare = 0.5\n\n[[people.ben.periods]]\nfrom = 2027-03-15\nto = 2027-03-21\nworkdays = [\"mon\", \"tue\"]\n";
    try write(r.tmp.dir, ".skein/resources.toml", ben);
    const out = try r.stored();
    // 40 hours, then 20 at half time, then 16 on two days, and the last 4
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-22\n");
    const load = (try load_command.run(testing.io, r.arena.allocator(), .{ .common = .{ .root = r.root } })).text;
    try expectContains(load, "  2027-W10  2027-03-08    20.0 h of  20.0 h\n  2027-W11  2027-03-15    16.0 h of  16.0 h\n  2027-W12  2027-03-22     4.0 h of  40.0 h\n");

    try write(r.tmp.dir, ".skein/resources.toml", ben ++ "\n[[people.ben.periods]]\nfrom = 2027-05-01\n\n[[people.ben.periods]]\nfrom = 2027-06-01\nto = 2027-06-30\n");
    const said = try r.check();
    try expectContains(said, "a period needs its first and last day: from = 2027-04-01, to = 2027-06-30");
    try expectContains(said, "a period needs what is other in it: share, hours or workdays");
}

// req: planning.limits
test "efficiency: more work in an hour booked, and none for what must only be free" {
    var r: Run = undefined;
    try r.init(
        \\%task[t.a effort=2 owner=ben] Sixteen hours of work in eight of his.
        \\
        \\%task[t.c effort=1 owner=cy,room rank=400] Cy, in the room on Monday.
        \\
        \\%task[t.b effort=1 owner=ben,room rank=300] Ben, in the room on Tuesday.
        \\
        \\%task[t.d effort=1 owner=dee,room rank=200] Dee waits for the room.
        \\
        \\%task[t.e effort=1 owner=room rank=100] Nobody to do it.
        \\
    , "rank", start);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/resources.toml", week ++ "[people.ben]\nefficiency = 2\n\n[people.cy]\n\n[people.dee]\n\n[people.room]\nefficiency = 0\n");
    const out = try r.stored();
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-01\nmode = \"float\"\nsource = \"computed\"\nslack = 2\ncritical = false\nhours = 16.0\n");
    try expectContains(out, "booked = { \"ben\" = 8.0 }\n");
    try expectContains(out, "booked = { \"cy\" = 8.0, \"room\" = 8.0 }\n");
    try expectContains(out, "[items.\"t.b\"]\nstart = 2027-03-02\nfinish = 2027-03-02\n");
    try expectContains(out, "booked = { \"ben\" = 4.0, \"room\" = 4.0 }\n");
    // the room is taken on Monday, and has four hours left on Tuesday
    try expectContains(out, "[items.\"t.d\"]\nstart = 2027-03-02\nstart_time = \"13:00\"\nfinish = 2027-03-03\nend_time = \"13:00\"\n");
    try expectContains(out, "booked = { \"dee\" = 8.0, \"room\" = 8.0 }\n");
    try expectContains(try r.check(), "t.e: it cannot be scheduled: none of its people does work (an efficiency of 0)");
}

const limited_type =
    \\[attributes.effort]
    \\type = "integer"
    \\[attributes.days]
    \\type = "integer"
    \\[attributes.rank]
    \\type = "integer"
    \\[attributes.most]
    \\[attributes.weekmost]
    \\[attributes.owner]
    \\list = true
    \\
    \\[planning]
    \\duration = "days"
    \\estimate = "effort"
    \\assignees = "owner"
    \\priority = "rank"
    \\daily = "most"
    \\weekly = "weekmost"
    \\
;

// req: planning.limits
test "a task's limits: the most it takes of each of its people a day and a week" {
    var r: Run = undefined;
    try r.init(
        \\%task[t.a effort=3 most=4h owner=ben] Half of each of his days.
        \\
        \\%task[t.b effort=2 owner=ben rank=1] The other half.
        \\
        \\%task[t.c effort=3 weekmost=1d owner=cy] A day a week.
        \\
        \\%task[t.d effort=1 most=90min owner=dee] An hour a day.
        \\
        \\%task[t.e days=5 most=2h owner=eve] Two hours on each day of a week.
        \\
    , "rank", start);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/types/task.toml", limited_type);
    try write(r.tmp.dir, ".skein/resources.toml", week ++ "[people.ben]\n\n[people.cy]\n\n[people.dee]\n\n[people.eve]\n");
    const out = try r.stored();
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-08\n");
    try expectContains(out, "[items.\"t.b\"]\nstart = 2027-03-01\nstart_time = \"13:00\"\nfinish = 2027-03-04\n");
    try expectContains(out, "[items.\"t.c\"]\nstart = 2027-03-01\nfinish = 2027-03-15\n");
    try expectContains(out, "[items.\"t.d\"]\nstart = 2027-03-01\nfinish = 2027-03-10\n");
    try expectContains(out, "booked = { \"eve\" = 10.0 }\n");
    const said = try r.check();
    try expectContains(said, "t.d: its daily of 90min is counted as 1 slots of 60 minutes ([schedule] slot)");
    try expectContains(said, "no problems, 1 warning");
}
