//! A plan's dates as TaskJuggler checks them after scheduling: `minstart`,
//! `maxstart`, `minend` and `maxend` warn, and move nothing; and the
//! milestones it makes of tasks with no size.

// req: planning.tj.checks, planning.tj.unsized, planning.tj.runaway, planning.tj.schedule-checks
const std = @import("std");

const availability = @import("availability.zig");
const plan_time = @import("plan_time.zig");

const Run = plan_time.Run;
const expectContains = availability.expectContains;

test "minstart, maxstart, minend and maxend: warned of after scheduling, moving nothing" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\task a "A" { length 2d minstart 2027-03-02 maxend 2027-03-03 }
        \\task b "B" { length 2d maxstart 2027-02-26 minend 2027-03-05 }
        \\task c "C" { length 2d minstart 2027-03-01 maxstart 2027-03-01 minend 2027-03-02 maxend 2027-03-03 }
        \\
    );
    const out = try r.schedule();
    try expectContains(out, "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-02\n");
    const said = try r.check();
    try expectContains(said, "a: it starts on 2027-03-01, before its minstart, 2027-03-02 (minstart)");
    try expectContains(said, "b: it starts on 2027-03-01, after its maxstart, 2027-02-26 (maxstart)");
    try expectContains(said, "b: it ends on 2027-03-02, before its minend, 2027-03-04 (minend)");
    try std.testing.expect(std.mem.find(u8, said, "a: it ends") == null);
    try std.testing.expect(std.mem.find(u8, said, "c: it") == null);
}

test "a task with no size and no allocation, placed at one end only: a milestone, as tj3 makes one" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\resource ann "Ann"
        \\task a "A" { length 2d }
        \\task m "M" { depends !a }
        \\task s "S" { start 2027-03-05 }
        \\task l "L" { scheduling alap end 2027-03-10 }
        \\task b "B" { allocate ann }
        \\
    );
    const out = try r.schedule();
    try expectContains(out, "[items.\"m\"]\nstart = 2027-03-02\nfinish = 2027-03-02\n");
    try expectContains(out, "[items.\"s\"]\nstart = 2027-03-05\nfinish = 2027-03-05\nmode = \"fixed\"");
    try expectContains(out, "[items.\"l\"]\nstart = 2027-03-09\nfinish = 2027-03-09\nmode = \"late\"");
    // an allocation makes it no milestone
    try expectContains(out, "booked = { \"ann\" = 8.0 }");
}

test "effort that does not fit before the plan's end: TaskJuggler's runaway, naming what took the time" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-03-05
        \\resource ann "Ann"
        \\task a "A" { effort 3d allocate ann }
        \\task b "B" { effort 3d allocate ann }
        \\
    );
    const out = try r.schedule();
    try expectContains(out, "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-03\n");
    try expectContains(try r.check(), "plan.tjp:4:1: error: b: its 24.0 hours of effort do not fit in the plan's time, whose last day is 2027-03-04; work placed before it took their time: a (runaway)\n");
}

test "fixed dates before a predecessor or outside the plan: reported under TaskJuggler's IDs" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-03-31
        \\task a "A" { length 3d }
        \\task f "F" { start 2027-03-02 length 1d depends !a }
        \\task e "E" { start 2027-02-25 length 1d }
        \\task l "L" { start 2027-03-30 length 3d }
        \\
    );
    _ = try r.schedule();
    const said = try r.check();
    try expectContains(said, "plan.tjp:3:1: error: f: it starts on 2027-03-02, and its predecessors let it start on 2027-03-04 at the earliest (task_pred_before)\n");
    try expectContains(said, "plan.tjp:4:1: error: e: it starts on 2027-02-25, before the plan's first day, 2027-03-01 (task_start_range)\n");
    try expectContains(said, "plan.tjp:5:1: error: l: it finishes on 2027-04-01, after the plan's last day, 2027-03-30 (task_end_range)\n");
}

test "a loop of dependencies: reported under TaskJuggler's ID" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-03-31
        \\task a "A" { length 1d depends !b }
        \\task b "B" { length 1d depends !a }
        \\
    );
    try expectContains(try r.check(), "plan.tjp:2:1: error: a: a loop of predecessors: a -> b -> a (loop_end)\n");
}
