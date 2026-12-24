//! The order work is placed in, as TaskJuggler's: priority, then how
//! contended the path from the work on is, then the order of the plan;
//! late work in the same order as the rest.

// req: planning.order, planning.late, planning.tj.order
const std = @import("std");

const availability = @import("availability.zig");

const Run = availability.Run;
const expectContains = availability.expectContains;
const write = availability.write;
const start = availability.start;

fn criticalness(out: []const u8, id: []const u8, value: []const u8) !void {
    var buf: [64]u8 = undefined;
    const head = try std.mem.print(&buf, "[items.\"{s}\"]", .{id});
    const at = std.mem.find(u8, out, head) orelse return error.TestExpectedContains;
    const end = std.mem.findPos(u8, out, at + head.len, "[items.") orelse out.len;
    try expectContains(out[at..end], value);
}

test "a path is what follows the work, and what follows its parents; a milestone weighs its priority" {
    var r: Run = undefined;
    try r.init(
        \\%task[t.pre effort=5 owner=ben] Heavy, before t.x.
        \\
        \\%task[t.x effort=1 owner=ann follows=t.pre] What came before it does not count.
        \\
        \\%task[t.y effort=1 owner=ann] What follows it counts.
        \\
        \\%task[t.post effort=5 owner=ben follows=t.y] Heavy, after t.y.
        \\
        \\%task[t.p] A parent.
        \\
        \\%task[t.c effort=1 owner=ann part_of=t.p] What follows its parent counts.
        \\
        \\%task[t.next effort=5 owner=ben follows=t.p] After the parent.
        \\
        \\%task[t.z effort=1 owner=ann] Before a milestone.
        \\
        \\%task[t.m days=0 rank=1000 follows=t.z] A milestone of the greatest priority.
        \\
    , "rank", start);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/links/part_of.toml", "[planning]\nrole = \"parent\"\n");
    const out = try r.stored();
    try criticalness(out, "t.x", "criticalness = 0.20\n");
    try criticalness(out, "t.y", "criticalness = 2.08\n");
    try criticalness(out, "t.c", "criticalness = 2.08\n");
    // a parent's is the largest of its children's
    try criticalness(out, "t.p", "criticalness = 2.08\n");
    try criticalness(out, "t.z", "criticalness = 2.20\n");
}

const late_type =
    \\[attributes.begin]
    \\type = "date"
    \\[attributes.end]
    \\type = "date"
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
    \\estimate = "effort"
    \\priority = "rank"
    \\mode = "mode"
    \\assignees = "owner"
    \\
;

const people = "[calendar]\nworkdays = [\"mon\", \"tue\", \"wed\", \"thu\", \"fri\"]\n\n[people.ann]\n\n[people.ben]\n";

fn setUp(r: *Run, plan: []const u8) !void {
    try r.init(plan, "rank", start);
    try write(r.tmp.dir, ".skein/types/task.toml", late_type);
    try write(r.tmp.dir, ".skein/resources.toml", people);
}

test "late work of greater priority is placed before work of less, and takes its people's time" {
    var r: Run = undefined;
    try setUp(&r,
        \\%task[t.q effort=5 owner=ann rank=100] As soon as it can, but of less priority.
        \\
        \\%task[t.l effort=1 owner=ann mode=late rank=900 end=2027-03-05] Late, by Friday.
        \\
    );
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.l\"]\nstart = 2027-03-05\nfinish = 2027-03-05\nmode = \"late\"\n");
    try expectContains(out, "[items.\"t.q\"]\nstart = 2027-03-01\nfinish = 2027-03-08\n");
}

test "late work and the work that follows it, each waiting for the other: a deadlock" {
    var r: Run = undefined;
    try setUp(&r,
        \\%task[t.b effort=1 owner=ben mode=late] Ends when t.c starts.
        \\
        \\%task[t.c effort=1 owner=ann follows=t.b] Starts when t.b ends.
        \\
    );
    defer r.deinit();
    _ = try r.stored();
    const said = try r.check();
    try expectContains(said, "t.b: it cannot be scheduled: it waits for the dates of t.c, which wait in turn (a deadlock): give one of them a start or an end");
    try expectContains(said, "t.c: it cannot be scheduled: it waits for the dates of t.b, which wait in turn (a deadlock)");
}
