//! TaskJuggler's time sheets read as bookings (#482): in the resource's
//! working hours of the period, the tasks by priority; none where the
//! resource has bookings there; in the tracking scenario only.

// req: planning.tj.sheets
const std = @import("std");
const testing = std.testing;

const day = @import("../../planning/day.zig");
const load = @import("../load.zig");

fn at(y: i32, m: u32, d: u32, hour: i64) i64 {
    return @as(i64, day.fromCivil(y, m, d)) * 24 * 60 + hour * 60;
}

test "a time sheet's work is booked in the resource's hours, the greater priority first" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const loaded = try load.load(arena.allocator(), "plan.tjp",
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  now 2027-03-08
        \\  trackingscenario plan
        \\}
        \\resource ann "Ann"
        \\resource bob "Bob"
        \\task a "A" { effort 5d allocate ann }
        \\task b "B" { effort 5d allocate ann }
        \\task c "C" { effort 5d allocate bob }
        \\supplement resource bob { booking c 2027-03-02-09:00 +4h }
        \\timesheet ann 2027-03-01 - 2027-03-06 {
        \\  task a { work 60% }
        \\  task b { work 16h priority 900 remaining 2d }
        \\}
        \\timesheet bob 2027-03-01 - 2027-03-06 {
        \\  task c { work 3d }
        \\}
        \\
    , .{}, .{ .taken = .inherited });
    // bob has a booking in his sheet's period: the sheet books nothing
    try testing.expectEqual(1, loaded.messages.len);
    try testing.expectEqualStrings("skein_timesheet_booked", loaded.messages[0].id);
    try testing.expectEqual(15, loaded.messages[0].at.line);
    const tasks = loaded.model.tasks;
    // b first, Monday and Tuesday; then a, the rest of the week
    try testing.expectEqual(2, tasks[1].bookings.len);
    try testing.expectEqual(at(2027, 3, 1, 9), tasks[1].bookings[0].from);
    try testing.expectEqual(at(2027, 3, 2, 17), tasks[1].bookings[1].to);
    try testing.expectEqualStrings("ann", tasks[1].bookings[0].resource);
    try testing.expectEqual(3, tasks[0].bookings.len);
    try testing.expectEqual(at(2027, 3, 3, 9), tasks[0].bookings[0].from);
    try testing.expectEqual(at(2027, 3, 5, 17), tasks[0].bookings[2].to);
    try testing.expectEqual(1, tasks[2].bookings.len);
    var skipped: std.ArrayList(u8) = .empty;
    for (loaded.model.skipped) |s| try skipped.print(arena.allocator(), "{s}; ", .{s.what});
    try testing.expectEqualStrings("a time sheet's remaining; ", skipped.items);
}

test "a sheet of more or less than the period's hours is warned of, and books what fits" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const loaded = try load.load(arena.allocator(), "plan.tjp",
        \\project p "P" 2027-03-01 - 2027-06-30
        \\leaves holiday 2027-03-03
        \\resource ann "Ann"
        \\task a "A" { effort 10d allocate ann }
        \\timesheet ann 2027-03-01 - 2027-03-06 {
        \\  task a { work 5d }
        \\}
        \\
    , .{}, .{ .taken = .inherited });
    try testing.expectEqual(1, loaded.messages.len);
    try testing.expectEqualStrings("skein_timesheet_total", loaded.messages[0].id);
    try testing.expectEqualStrings("the time sheet of ann gives 40.0 hours of work, and ann has 32.0 working hours in its period", loaded.messages[0].text);
    // four days, the holiday left out
    try testing.expectEqual(4, loaded.model.tasks[0].bookings.len);
    try testing.expectEqual(at(2027, 3, 4, 9), loaded.model.tasks[0].bookings[2].from);
}

test "the work is the tracking scenario's, and of those under it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const text =
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  scenario plan "Plan" { scenario actual "Actual" }
        \\  trackingscenario actual
        \\}
        \\resource ann "Ann"
        \\task a "A" { effort 10d allocate ann }
        \\timesheet ann 2027-03-01 - 2027-03-06 {
        \\  task a { work 40h }
        \\}
        \\
    ;
    const plan = try load.load(arena.allocator(), "plan.tjp", text, .{}, .{ .taken = .inherited });
    try testing.expectEqual(0, plan.model.tasks[0].bookings.len);
    const actual = try load.load(arena.allocator(), "plan.tjp", text, .{}, .{ .taken = .inherited, .scenario = "actual" });
    try testing.expectEqual(5, actual.model.tasks[0].bookings.len);
}
