//! TaskJuggler's `booking`: work done, booked to its people before the
//! rest is scheduled, and what is wrong with a booking.

// req: planning.tj.bookings
// req: planning.tj.progress
const std = @import("std");

const availability = @import("availability.zig");
const plan_time = @import("plan_time.zig");

const Run = plan_time.Run;
const expectContains = availability.expectContains;

test "bookings count toward the effort; the rest follows in free time" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\resource ann "Ann"
        \\resource ben "Ben" { booking a 2027-03-01-09:00 +4h }
        \\task a "A" {
        \\  effort 2d allocate ann
        \\  booking ann 2027-03-01-09:00 +8h
        \\}
        \\task b "B" { effort 1d allocate ann }
        \\
    );
    const stored = try r.schedule();
    // 12 of 16 hours booked on Monday; Ann's 4 left on Tuesday morning
    try expectContains(stored, "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-02\n");
    try expectContains(stored, "logged = 12.0\n");
    // b takes what Ann has left: Tuesday afternoon and Wednesday morning
    try expectContains(stored, "[items.\"b\"]\nstart = 2027-03-02\nstart_time = \"13:00\"\nfinish = 2027-03-03\n");
    const said = try r.check();
    try std.testing.expect(std.mem.find(u8, said, "booking_") == null);
}

test "bookings at times taken, off duty, on leave or on late work are reported" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\resource ann "Ann" { vacation 2027-03-10 }
        \\task a "A" {
        \\  effort 3d allocate ann
        \\  booking ann 2027-03-01-09:00 +8h
        \\  booking ann 2027-03-01-12:00 +2h
        \\  booking ann 2027-03-06-10:00 +2h
        \\  booking ann 2027-03-06-13:00 +2h { sloppy 1 }
        \\  booking ann 2027-03-07-10:00 +2h { overtime 1 }
        \\  booking ann 2027-03-10-10:00 +2h { overtime 1 }
        \\  booking ann 2027-03-10-13:00 +2h { sloppy 2 }
        \\}
        \\task b "B" { end 2027-04-01 length 1d scheduling alap booking ann 2027-03-15-09:00 +1h }
        \\task c "C" { effort 4h allocate ann booking ann 2027-03-02-09:00 +12h }
        \\
    );
    const stored = try r.schedule();
    // 8 hours on Monday and 2 on Sunday
    try expectContains(stored, "logged = 10.0\n");
    const said = try r.check();
    try std.testing.expectEqualStrings(
        \\plan.tjp:6:1: error: a: ann is booked on 2027-03-01 at a time already booked (booking_conflict)
        \\plan.tjp:7:1: error: a: ann is booked on 2027-03-06 at a time off duty: give the booking overtime 1, or sloppy 1 to leave such times out (booking_no_duty)
        \\plan.tjp:10:1: error: a: ann is booked on 2027-03-10, a day of leave: give the booking overtime 2, or sloppy 2 to leave such days out (booking_on_vacation)
        \\plan.tjp:13:1: error: b: only work scheduled forward, not late (alap), may have bookings (booking_forward_only)
        \\plan.tjp:14:1: warning: c: 8.0 hours are booked to it, beyond its effort of 4.0 (overbooked_effort)
        \\plan.tjp:14:1: error: c: ann is booked on 2027-03-02 at a time off duty: give the booking overtime 1, or sloppy 1 to leave such times out (booking_no_duty)
        \\
    , said[0..(std.mem.findLast(u8, said, "skein:") orelse return error.TestUnexpectedNull)]);
}

test "work begun goes on from now; all work does with a tracking scenario" {
    const tasks =
        \\resource ann "Ann"
        \\resource ben "Ben"
        \\task a "A" { effort 2d allocate ann booking ann 2027-03-01-09:00 +4h }
        \\task b "B" { effort 1d allocate ben }
        \\task c "C" { start 2027-03-01 effort 2d effortdone 1d allocate ben }
        \\task d "D" { start 2027-03-01 effort 2d effortleft 0.5d allocate ann }
        \\
    ;
    var r: Run = undefined;
    defer r.deinit();
    try r.init("project p \"P\" 2027-03-01 - 2027-06-30 { now 2027-03-03-12:00 }\n" ++ tasks);
    const stored = try r.schedule();
    // 12 hours left from Wednesday at 12:00, after d, which is fixed and
    // placed first: 1 that day, 8 on Thursday, 3 on Friday
    try expectContains(stored, "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-05\nend_time = \"12:00\"\n");
    // not begun: from the start of the plan
    try expectContains(stored, "[items.\"b\"]\nstart = 2027-03-01\nfinish = 2027-03-01\n");
    // a day left from now: 5 hours on Wednesday, 3 on Thursday
    try expectContains(stored, "[items.\"c\"]\nstart = 2027-03-01\nfinish = 2027-03-04\nend_time = \"12:00\"\n");
    try expectContains(stored, "logged = 8.0\n");
    // 12 hours done, 4 left on Wednesday after 12:00, Ann being free then
    try expectContains(stored, "[items.\"d\"]\nstart = 2027-03-01\nfinish = 2027-03-03\nend_time = \"16:00\"\n");
    try expectContains(stored, "logged = 12.0\n");

    var tracked: Run = undefined;
    defer tracked.deinit();
    try tracked.init("project p \"P\" 2027-03-01 - 2027-06-30 { now 2027-03-03-12:00 trackingscenario plan }\n" ++ tasks);
    const projected = try tracked.schedule();
    // nothing before now: Ben is free once c is done, on Thursday at 12:00
    try expectContains(projected, "[items.\"b\"]\nstart = 2027-03-04\nstart_time = \"12:00\"\nfinish = 2027-03-05\nend_time = \"12:00\"\n");
}

test "effortdone and effortleft need a start and an effort, and no bookings" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\resource ann "Ann"
        \\task a "A" { effort 2d effortdone 1d allocate ann }
        \\task b "B" { start 2027-03-01 effort 2d effortleft 1d allocate ann booking ann 2027-03-01-09:00 +4h }
        \\
    );
    _ = try r.schedule();
    const said = try r.check();
    try std.testing.expectEqualStrings(
        \\plan.tjp:3:1: error: a: 'effortdone' needs a start and an effort
        \\plan.tjp:4:1: error: b: 'effortleft' does not go with bookings: they say what is done
        \\
    , said[0..(std.mem.findLast(u8, said, "skein:") orelse return error.TestUnexpectedNull)]);
}
