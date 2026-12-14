//! Work scheduled as late as possible, and the dependencies other than
//! finish to start.

// req: planning.late
const std = @import("std");

const availability = @import("availability.zig");

const Run = availability.Run;
const expectContains = availability.expectContains;
const write = availability.write;
const start = availability.start;

const late_type =
    \\[attributes.begin]
    \\type = "date"
    \\[attributes.end]
    \\type = "date"
    \\[attributes.days]
    \\type = "integer"
    \\[attributes.effort]
    \\[attributes.rank]
    \\type = "integer"
    \\[attributes.mode]
    \\[attributes.owner]
    \\list = true
    \\
    \\[planning]
    \\start = "begin"
    \\finish = "end"
    \\duration = "days"
    \\estimate = "effort"
    \\priority = "rank"
    \\mode = "mode"
    \\assignees = "owner"
    \\
;

const people = "[calendar]\nworkdays = [\"mon\", \"tue\", \"wed\", \"thu\", \"fri\"]\n\n[people.ann]\n\n[people.ben]\n\n[people.cy]\n";

fn setUp(r: *Run, plan: []const u8) !void {
    try r.init(plan, "rank", start);
    try write(r.tmp.dir, ".skein/types/task.toml", late_type);
    try write(r.tmp.dir, ".skein/resources.toml", people);
    for ([_][2][]const u8{ .{ "ss", "start-to-start" }, .{ "ff", "finish-to-finish" }, .{ "sf", "start-to-finish" } }) |l| {
        var buf: [96]u8 = undefined;
        try write(r.tmp.dir, try std.fmt.bufPrint(&buf, ".skein/links/{s}.toml", .{l[0]}), try std.fmt.bufPrint(buf[48..], "[planning]\nrole = \"{s}\"\n", .{l[1]}));
    }
}

test "late work: backward from what follows it, from its finish, or from the end of the plan" {
    var r: Run = undefined;
    try setUp(&r,
        \\%task[t.a effort=2 owner=ann] First.
        \\
        \\%task[t.b effort=1 owner=ben mode=late] Just before t.c needs it.
        \\
        \\%task[t.c begin=2027-03-03 effort=1 owner=ann follows=t.a,t.b] Fixed; t.b fits in before.
        \\
        \\%task[t.d days=2 mode=late rank=1] At the end of the plan.
        \\
        \\%task[t.f effort=1 owner=ann mode=late end=2027-03-12] By its finish.
        \\
    );
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-02\n");
    try expectContains(out, "[items.\"t.c\"]\nstart = 2027-03-03\nfinish = 2027-03-03\n");
    try expectContains(out, "[items.\"t.b\"]\nstart = 2027-03-02\nfinish = 2027-03-02\nmode = \"late\"\nsource = \"computed\"\n");
    try expectContains(out, "[items.\"t.f\"]\nstart = 2027-03-12\nfinish = 2027-03-12\nmode = \"late\"\n");
    // the last of the late work, so the plan ends with t.f
    try expectContains(out, "[items.\"t.d\"]\nstart = 2027-03-11\nfinish = 2027-03-12\nmode = \"late\"\n");
    try expectContains(try r.check(), "no problems");
}

test "late work that finds no room, after late work of lower priority took its people's time" {
    var r: Run = undefined;
    try setUp(&r,
        \\%task[t.x begin=2027-03-01 days=1] Fixed.
        \\
        \\%task[t.g effort=1 owner=cy mode=late rank=900 ss=t.x] Must start with t.x, and end before t.h.
        \\
        \\%task[t.h effort=1 owner=cy mode=late rank=100 follows=t.g end=2027-03-01] Placed first, as it follows t.g.
        \\
    );
    defer r.deinit();
    _ = try r.stored();
    try expectContains(try r.check(), "t.g: it cannot be scheduled late: its people have no room for its 8.0 hours before what follows it; work of lower priority placed before it took their time: t.h");
}

test "start to start, finish to finish and start to finish" {
    var r: Run = undefined;
    try setUp(&r,
        \\%task[t.a days=3] Three days.
        \\
        \\%task[t.b days=2 follows=t.a] Two after.
        \\
        \\%task[t.ss days=1 ss=t.b] Starts with t.b.
        \\
        \\%task[t.ff days=1 ff=t.b] Finishes with t.b: the span moves.
        \\
        \\%task[t.sf effort=1 owner=ann sf=t.b] Done on Monday, finished once t.b starts.
        \\
        \\%task[t.fx begin=2027-03-01 days=1 ss=t.b] Fixed, too early.
        \\
        \\%task[t.fy begin=2027-03-01 days=1 ff=t.b] Fixed, finishes too early.
        \\
    );
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.b\"]\nstart = 2027-03-04\nfinish = 2027-03-05\n");
    try expectContains(out, "[items.\"t.ss\"]\nstart = 2027-03-04\nfinish = 2027-03-04\n");
    try expectContains(out, "[items.\"t.ff\"]\nstart = 2027-03-05\nfinish = 2027-03-05\n");
    try expectContains(out, "[items.\"t.sf\"]\nstart = 2027-03-01\nfinish = 2027-03-04\n");
    const said = try r.check();
    try expectContains(said, "t.fx: it starts on 2027-03-01, before what it starts with, on 2027-03-04");
    try expectContains(said, "t.fy: it finishes on 2027-03-01, and what it finishes with lets it finish on 2027-03-05 at the earliest");
}

test "a float parent spans its late children too" {
    var r: Run = undefined;
    try setUp(&r,
        \\%task[t.p] The parent.
        \\
        \\%task[t.a effort=2 owner=ann part_of=t.p] First.
        \\
        \\%task[t.z days=1 mode=late follows=t.a part_of=t.p] Last, placed late.
        \\
    );
    defer r.deinit();
    try write(r.tmp.dir, ".skein/links/part_of.toml", "[planning]\nrole = \"parent\"\n");
    const out = try r.stored();
    try expectContains(out, "[items.\"t.p\"]\nstart = 2027-03-01\nfinish = 2027-03-03\nmode = \"float\"\nsource = \"computed\"\n");
}
