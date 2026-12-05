//! Who does the work: alternatives, of which the schedule picks one, and
//! teams, which stand for their members.

// req: planning.alternatives
const std = @import("std");

const availability = @import("availability.zig");

const Run = availability.Run;
const expectContains = availability.expectContains;
const write = availability.write;
const start = availability.start;

const two = "[calendar]\nworkdays = [\"mon\", \"tue\", \"wed\", \"thu\", \"fri\"]\n\n[people.ann]\n\n[people.ben]\n";
const plan = "%task[t.a effort=5 owner=ann] Hers.\n\n%task[t.b effort=2 owner=ann|ben] Either.\n";

/// When t.b is done, with `select` as the way alternatives are picked
fn either(comptime select: []const u8, expected: []const u8) !void {
    var r: Run = undefined;
    try r.init(plan, "rank", start ++ "\n" ++ select);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/resources.toml", two);
    const out = try r.stored();
    try expectContains(out, expected);
    try expectContains(try r.check(), "no problems");
}

test "alternatives: the one least asked for by default, else the least or most booked, or the first written" {
    // ann is asked for t.a; t.a is the more contended, and is booked first
    const ben = "[items.\"t.b\"]\nstart = 2027-03-01\nfinish = 2027-03-02\n";
    const ann = "[items.\"t.b\"]\nstart = 2027-03-08\nfinish = 2027-03-09\n";
    inline for (.{ .{ "", ben }, .{ "select = \"least-asked\"", ben }, .{ "select = \"least-booked\"", ben }, .{ "select = \"most-booked\"", ann }, .{ "select = \"first\"", ann } }) |c| {
        try either(c[0], c[1]);
    }
}

test "teams stand for their members; two alternatives of the same people pick both" {
    var r: Run = undefined;
    try r.init("%task[t.c effort=2 owner=web] Both of them.\n\n%task[t.d effort=2 owner=ann|ben,ben|ann] One and the other.\n", "rank", start);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/resources.toml", two ++ "\n[teams.web]\nmembers = [\"ann\", \"ben\"]\n");
    const out = try r.stored();
    try expectContains(out, "[items.\"t.c\"]\nstart = 2027-03-01\nfinish = 2027-03-01\n");
    try expectContains(out, "[items.\"t.d\"]\nstart = 2027-03-02\nfinish = 2027-03-02\n");
    try expectContains(out, "booked = { \"ann\" = 8.0, \"ben\" = 8.0 }\n");
    try expectContains(try r.check(), "no problems");
}

test "a team or an alternative that names nobody listed, and a way of picking that is none" {
    var r: Run = undefined;
    try r.init("%task[t.x effort=1 owner=ann|nobody] Who?\n", "rank", start);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/resources.toml", two ++ "\n[teams.ann]\nmembers = [\"zed\"]\n");
    const said = try r.check();
    try expectContains(said, "'ann' is both a person and a team");
    try expectContains(said, "'zed' is not among the people");
    try expectContains(said, "t.x: 'nobody' is not among the people of .skein/resources.toml");

    var bad: Run = undefined;
    try bad.init("%task[t.x effort=1 owner=ann] Hers.\n", "rank", start ++ "\nselect = \"random\"");
    defer bad.deinit();
    try expectContains(try bad.check(), "schedule.select: how one of alternatives is picked: \"least-asked\", \"least-booked\", \"most-booked\" or \"first\"");
}
