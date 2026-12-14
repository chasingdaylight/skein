//! TaskJuggler's shifts: of resources, tasks and allocations.

// req: planning.tj.shifts
const std = @import("std");

const availability = @import("availability.zig");
const plan_time = @import("plan_time.zig");

const Run = plan_time.Run;
const expectContains = availability.expectContains;

test "a resource's shift replaces its hours in its interval; a task's and an allocation's narrow them" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\shift night "Night" { workinghours mon - fri 18:00 - 22:00 }
        \\shift morning "Morning" {
        \\  workinghours mon - fri 9:00 - 12:00
        \\  shift late "Late" { }
        \\}
        \\resource ann "Ann" { shifts night 2027-03-01 - 2027-03-08 }
        \\resource ben "Ben"
        \\resource cy "Cy"
        \\resource dee "Dee" { shifts late 2027-03-01 - 2027-04-01 }
        \\task a "A" { effort 8h allocate ann }
        \\task b "B" { start 2027-03-08 effort 4h allocate ann }
        \\task c "C" { effort 6h allocate ben shifts morning 2027-03-01 - 2027-04-01 }
        \\task d "D" { effort 6h allocate cy { shifts morning 2027-03-01 - 2027-04-01 } }
        \\task e "E" { effort 6h allocate dee }
        \\
    );
    const stored = try r.schedule();
    // Ann works 18:00 to 22:00 in the first week: four hours a day (times
    // outside the project's working day are not stored)
    try expectContains(stored, "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-02\nmode");
    // and her own hours after it
    try expectContains(stored, "[items.\"b\"]\nstart = 2027-03-08\nfinish = 2027-03-08\nend_time = \"13:00\"\n");
    // 9:00 to 12:00 only, for the task, the allocation, and the nested shift
    try expectContains(stored, "[items.\"c\"]\nstart = 2027-03-01\nfinish = 2027-03-02\nend_time = \"12:00\"\n");
    try expectContains(stored, "[items.\"d\"]\nstart = 2027-03-01\nfinish = 2027-03-02\nend_time = \"12:00\"\n");
    try expectContains(stored, "[items.\"e\"]\nstart = 2027-03-01\nfinish = 2027-03-02\nend_time = \"12:00\"\n");
}

test "what Skein does not act on in a shift is warned of" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\shift away "Away" { vacation 2027-03-03 }
        \\resource ann "Ann" { shifts away }
        \\task a "A" { effort 8h allocate ann }
        \\
    );
    _ = try r.schedule();
    try expectContains(try r.check(), "plan.tjp:2:1: warning: Skein does not act on this yet: shift vacation");
}
