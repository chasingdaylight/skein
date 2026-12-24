//! TaskJuggler's journal read (#482): entries of the project, a task and a
//! resource, and the statuses of time sheets and status sheets, by date.

// req: planning.tj.journal
const std = @import("std");
const testing = std.testing;

const day = @import("../../planning/day.zig");
const load = @import("../load.zig");

const plan =
    \\project p "P" 2027-03-01 - 2027-06-30 {
    \\  alertlevels green "Good" "#00C000", amber "Watch" "#C0C000", red "Bad" "#C00000"
    \\  journalentry 2027-03-01 "Kickoff" { alert blue }
    \\}
    \\resource ann "Ann"
    \\resource bob "Bob" {
    \\  journalentry 2027-03-02 "Bob is away next week"
    \\}
    \\task rel "Release" {
    \\  task design "Design" { effort 5d allocate ann }
    \\  journalentry 2027-03-03-14:00 "Started" {
    \\    alert amber
    \\    author ann
    \\    summary "Later than planned."
    \\    details "The design waits for the review."
    \\    flags late
    \\  }
    \\}
    \\supplement task rel.design {
    \\  journalentry 2027-03-04 "Draft out"
    \\}
    \\timesheet ann 2027-03-01 - 2027-03-06 {
    \\  task rel.design { work 100% status green "On track" { summary "All well." } }
    \\  status amber "Tired"
    \\}
    \\statussheet bob 2027-03-01 - 2027-03-08 {
    \\  task rel {
    \\    status red "Slipping"
    \\    task design { status amber "Waiting" { author ann } }
    \\  }
    \\  task gone { status red "Gone" }
    \\}
    \\
;

test "the journal: entries of the project, tasks and resources, and the sheets' statuses, by date" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const loaded = try load.load(arena.allocator(), "plan.tjp", plan, .{}, .{ .taken = .inherited });
    // an alert level the plan does not have, and a task the status sheet names that is not there
    try testing.expectEqual(2, loaded.messages.len);
    try testing.expectEqualStrings("skein_alert_level", loaded.messages[0].id);
    try testing.expectEqualStrings("skein_sheet_task", loaded.messages[1].id);
    const m = loaded.model;
    try testing.expectEqual(3, m.alert_levels.len);
    try testing.expectEqualStrings("amber", m.alert_levels[1]);
    const j = m.journal;
    try testing.expectEqual(8, j.len);
    // the project's, the least alert where none is given
    try testing.expectEqualStrings("Kickoff", j[0].headline);
    try testing.expect(j[0].task == null and j[0].resource == null);
    try testing.expectEqualStrings("Bob is away next week", j[1].headline);
    try testing.expectEqualStrings("bob", j[1].resource orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("green", j[1].alert);
    const started = j[2];
    try testing.expectEqualStrings("Started", started.headline);
    try testing.expectEqualStrings("rel", started.task orelse return error.TestUnexpectedNull);
    try testing.expectEqual(14 * 60, started.minute);
    try testing.expectEqualStrings("amber", started.alert);
    try testing.expectEqualStrings("ann", started.author orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("Later than planned.", started.summary);
    try testing.expectEqualStrings("The design waits for the review.", started.details);
    try testing.expectEqualStrings("late", started.flags[0]);
    try testing.expectEqualStrings("rel.design", j[3].task orelse return error.TestUnexpectedNull);
    // the time sheet's statuses, dated its last day: of the task, and its own of ann
    try testing.expectEqual(day.fromCivil(2027, 3, 5), j[4].day);
    try testing.expectEqualStrings("On track", j[4].headline);
    try testing.expectEqualStrings("rel.design", j[4].task orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("ann", j[4].author orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("All well.", j[4].summary);
    try testing.expectEqual(.timesheet, j[4].source);
    try testing.expectEqualStrings("Tired", j[5].headline);
    try testing.expectEqualStrings("ann", j[5].resource orelse return error.TestUnexpectedNull);
    // the status sheet's: by the reporter, or the author given; a task inside another is under it
    try testing.expectEqual(day.fromCivil(2027, 3, 7), j[6].day);
    try testing.expectEqualStrings("Slipping", j[6].headline);
    try testing.expectEqualStrings("rel", j[6].task orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("bob", j[6].author orelse return error.TestUnexpectedNull);
    try testing.expectEqual(.statussheet, j[6].source);
    try testing.expectEqualStrings("rel.design", j[7].task orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("ann", j[7].author orelse return error.TestUnexpectedNull);
    // the time sheet's work is booked still
    try testing.expectEqual(5, m.tasks[1].bookings.len);
}

test "the import lists the journal and the status sheets as not taken" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const loaded = try load.load(arena.allocator(), "plan.tjp", plan, .{}, .{});
    try testing.expectEqual(0, loaded.model.journal.len);
    var seen: [3]bool = @splat(false);
    for (loaded.model.skipped) |s| {
        if (std.mem.eql(u8, s.what, "the journal (journalentry)")) seen[0] = s.count == 4;
        if (std.mem.eql(u8, s.what, "status sheets")) seen[1] = true;
        if (std.mem.eql(u8, s.what, "a time sheet's status")) seen[2] = s.count == 2;
    }
    try testing.expect(seen[0] and seen[1] and seen[2]);
}
