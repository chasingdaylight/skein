//! TaskJuggler's reports read (#482): each with what it inherits from the
//! report it is in; what Skein does not render listed.

// req: planning.tj.reports
// cspell:ignore niku nikureport
const std = @import("std");
const testing = std.testing;

const load = @import("../load.zig");

test "reports read with what they inherit, and what Skein does not render listed" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const loaded = try load.load(arena.allocator(), "plan.tjp",
        \\project p "P" 2027-03-01 - 2027-06-30
        \\task a "A" { effort 1d }
        \\textreport frame "" {
        \\  header "Head"
        \\  formats html
        \\  taskreport tasks "Tasks" {
        \\    columns name { title "Task" }, start, hourly, bogus
        \\    sorttasks tree, plan.start.down, name
        \\    period 2027-03-01 - 2027-04-01
        \\    loadunit hours
        \\    opennodes -
        \\  }
        \\}
        \\account cost "Cost"
        \\account income "Income"
        \\balance cost income
        \\accountreport money "Money" {
        \\  balance -
        \\  hideaccount 0
        \\  sortaccounts tree, turnover.down
        \\  accountroot cost
        \\}
        \\icalreport cal "Cal" { novevents }
        \\export exp "Exp"
        \\nikureport niku "Niku" {
        \\}
        \\
    , .{}, .{ .taken = .inherited });
    const reports = loaded.model.reports;
    try testing.expectEqual(5, reports.len);
    try testing.expect(reports[3].novevents);
    const tasks = reports[1];
    try testing.expectEqualStrings("frame.tasks", tasks.id);
    try testing.expectEqual(0, tasks.parent orelse return error.TestUnexpectedNull);
    // inherited from the frame
    try testing.expectEqualStrings("Head", tasks.header);
    try testing.expectEqual(1, tasks.formats.len);
    try testing.expectEqual(4, tasks.columns.len);
    try testing.expectEqualStrings("Task", tasks.columns[0].title orelse return error.TestUnexpectedNull);
    try testing.expectEqual(2, tasks.sorttasks.len);
    try testing.expect(tasks.sorttasks[0].tree);
    try testing.expectEqualStrings("start", tasks.sorttasks[1].by);
    try testing.expect(tasks.sorttasks[1].down);
    try testing.expectEqualStrings("hours", tasks.loadunit);
    try testing.expect((tasks.start orelse return error.TestUnexpectedNull) < (tasks.end orelse return error.TestUnexpectedNull));
    // the plan's balance, and the report's taken away
    try testing.expectEqualStrings("income", (loaded.model.balance orelse return error.TestUnexpectedNull).revenue);
    const money = reports[2];
    try testing.expectEqual(.account, money.kind);
    try testing.expect(money.no_balance);
    try testing.expect(money.hideaccount != null);
    try testing.expectEqual(2, money.sortaccounts.len);
    try testing.expectEqualStrings("cost", money.accountroot orelse return error.TestUnexpectedNull);
    var listed: [3]bool = @splat(false);
    for (loaded.model.skipped) |s| {
        if (std.mem.eql(u8, s.what, "the report column bogus")) listed[0] = true;
        if (std.mem.eql(u8, s.what, "report opennodes")) listed[1] = true;
        if (std.mem.eql(u8, s.what, "reports of the kind nikureport")) listed[2] = true;
        // hourly columns, account and iCalendar reports are rendered
        try testing.expect(!std.mem.eql(u8, s.what, "the report column hourly"));
        try testing.expect(!std.mem.eql(u8, s.what, "reports of the kind accountreport"));
        try testing.expect(!std.mem.eql(u8, s.what, "reports of the kind icalreport"));
        // a criterion with no direction is listed too
    }
    try testing.expectEqual([3]bool{ true, true, true }, listed);
}
