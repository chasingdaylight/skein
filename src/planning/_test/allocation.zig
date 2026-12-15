//! Who does the work, as TaskJuggler allocates it: one of alternatives for
//! each slot, `persistent`, `mandatory`, and `select random` by a seed.

// req: planning.alternatives, planning.tj.allocation
const std = @import("std");
const testing = std.testing;

const availability = @import("availability.zig");
const plan_time = @import("plan_time.zig");

const Run = plan_time.Run;
const expectContains = availability.expectContains;
const write = availability.write;

const head =
    \\project p "P" 2027-03-01 - 2027-06-30
    \\resource ann "Ann" ANN
    \\resource ben "Ben"
    \\resource cy "Cy"
    \\task w "Busy" { start 2027-03-03 effort 1d allocate ann }
    \\
;

/// The stored schedule of `head`, Ann's leaves `ann` in its place, then `more` and `tasks`
fn scheduled(r: *Run, ann: []const u8, more: []const u8, tasks: []const u8) ![]const u8 {
    const text = try std.mem.concat(testing.allocator, u8, &.{ head, more, tasks });
    defer testing.allocator.free(text);
    const plan = try std.mem.replaceOwned(u8, testing.allocator, text, "ANN", ann);
    defer testing.allocator.free(plan);
    try r.init(plan);
    return r.schedule();
}

test "persistent keeps the one picked first, waiting while they are busy; with no time left, another" {
    // each slot to the first written who is free: Ben where Ann is busy
    var free: Run = undefined;
    defer free.deinit();
    const each = try scheduled(&free, "", "", "task t \"T\" { effort 4d allocate ann { alternative ben select order } }\n");
    try expectContains(each, "[items.\"t\"]\nstart = 2027-03-01\nfinish = 2027-03-04\n");
    try expectContains(each, "booked = { \"ann\" = 24.0, \"ben\" = 8.0 }\n");

    // kept: Ann, who is busy on Wednesday, and free after it
    var kept: Run = undefined;
    defer kept.deinit();
    const one = try scheduled(&kept, "", "", "task t \"T\" { effort 4d allocate ann { alternative ben persistent select order } }\n");
    try expectContains(one, "[items.\"t\"]\nstart = 2027-03-01\nfinish = 2027-03-05\n");
    try expectContains(one, "booked = { \"ann\" = 32.0 }\n");

    // Ann is away from Wednesday on, for longer than Skein looks: Ben takes over
    var broken: Run = undefined;
    defer broken.deinit();
    const other = try scheduled(&broken, "{ leaves annual 2027-03-03 - 2034-01-01 }", "", "task t \"T\" { effort 4d allocate ann { alternative ben persistent select order } }\n");
    try expectContains(other, "[items.\"t\"]\nstart = 2027-03-01\nfinish = 2027-03-04\n");
    try expectContains(other, "booked = { \"ann\" = 16.0, \"ben\" = 16.0 }\n");
    try expectContains(try broken.check(), "t: ann, kept for it (persistent), has no time left for it, so others do the rest (broken_persistence)");
}

test "mandatory: no slot is booked unless the allocation has one free, a group all its members" {
    const group = "resource staff \"Staff\" { resource dee \"Dee\" resource eve \"Eve\" }\ntask v \"Eve busy\" { start 2027-03-01 effort 1d allocate eve }\n";
    var plain: Run = undefined;
    defer plain.deinit();
    const without = try scheduled(&plain, "", group, "task t \"T\" { effort 2d allocate cy, staff }\n");
    // Cy and Dee on Monday, while Eve is busy
    try expectContains(without, "[items.\"t\"]\nstart = 2027-03-01\nfinish = 2027-03-01\n");

    var must: Run = undefined;
    defer must.deinit();
    const with = try scheduled(&must, "", group, "task t \"T\" { effort 2d allocate cy, staff { mandatory } }\n");
    // nothing until Tuesday, when the three of them are free
    try expectContains(with, "[items.\"t\"]\nstart = 2027-03-02\nfinish = 2027-03-02\nend_time = \"15:00\"\n");
    try expectContains(with, "booked = { \"cy\" = 6.0, \"dee\" = 5.0, \"eve\" = 5.0 }\n");
}

test "a group among alternatives, picked, books each of its members who is free" {
    var r: Run = undefined;
    defer r.deinit();
    const group = "resource staff \"Staff\" { resource dee \"Dee\" resource eve \"Eve\" }\ntask v \"Cy busy\" { start 2027-03-01 effort 1d allocate cy }\n";
    const out = try scheduled(&r, "", group, "task t \"T\" { effort 2d allocate cy { alternative staff select order } }\n");
    // Cy is busy on Monday: the staff, both of them, do it that day
    try expectContains(out, "[items.\"t\"]\nstart = 2027-03-01\nfinish = 2027-03-01\n");
    try expectContains(out, "booked = { \"dee\" = 8.0, \"eve\" = 8.0 }\n");
}

/// Who did `t`, picked at random with the seed `seed`
fn atRandom(seed: []const u8) ![]const u8 {
    var r: Run = undefined;
    defer r.deinit();
    _ = try scheduled(&r, "", "", "task t \"T\" { effort 3d allocate ann { alternative ben, cy select random } }\n");
    try write(r.tmp.dir, ".skein/config.toml", try std.mem.concat(r.arena.allocator(), u8, &.{ "[schedule]\nfile = \"plan.tjp\"\nseed = ", seed, "\n\n[[sources]]\npath = \"docs\"\n" }));
    const out = try r.schedule();
    const at = std.mem.find(u8, out, "[items.\"t\"]") orelse return error.TestUnexpectedNull;
    const from = std.mem.findPos(u8, out, at, "booked = ") orelse return error.TestUnexpectedNull;
    const to = std.mem.findScalarPos(u8, out, from, '\n') orelse return error.TestUnexpectedNull;
    return testing.allocator.dupe(u8, out[from..to]);
}

test "select random: the same plan from the same seed, another from another" {
    const one = try atRandom("1");
    defer testing.allocator.free(one);
    const again = try atRandom("1");
    defer testing.allocator.free(again);
    const two = try atRandom("2");
    defer testing.allocator.free(two);
    try testing.expectEqualStrings(one, again);
    try testing.expect(!std.mem.eql(u8, one, two));
}
