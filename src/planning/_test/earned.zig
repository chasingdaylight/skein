//! Earned value (#462): planned value by the baseline's working days,
//! earned value by the share done, actual cost at the rates of those who
//! logged, the indices and forecasts, and the sums.

// req: planning.earned-value
const std = @import("std");
const testing = std.testing;

const Clock = @import("../Clock.zig");
const Item = @import("../../graph/Item.zig");
const Resources = @import("../Resources.zig");
const Time = @import("../Time.zig");
const Work = @import("../Work.zig");
const amount = @import("../amount.zig");
const baseline_schedule = @import("../baseline_schedule.zig");
const day = @import("../day.zig");
const earned = @import("../earned.zig");
const earned_curve = @import("../earned_curve.zig");
const earned_report = @import("../earned_report.zig");

const week: [7]bool = .{ true, true, true, true, true, false, false };
const monday = day.parse("2027-03-01") orelse @compileError("not a date");
const item: Item = .{ .id = "t", .type_name = "task", .file = "plan.md", .line = 1 };

const resources: Resources = .{
    .calendar = .{ .workdays = week, .hours = 8 },
    .people = &.{
        .{ .handle = "ann", .calendar = .{ .workdays = week }, .rate = 100 },
        .{ .handle = "ben", .calendar = .{ .workdays = week } },
    },
    .currency = "EUR",
};

fn hours(comptime h: f64) amount.Amount {
    return .{ .value = h, .unit = .h };
}

const works = [_]Work{
    // done
    .{ .item = &item, .id = "a", .estimate = hours(16), .done = true, .milestone = "m", .account = "dev" },
    // half its hours logged, half left
    .{ .item = &item, .id = "b", .estimate = hours(40), .remaining = hours(8), .milestone = "m", .account = "dev" },
    // effort done and left, as a plan gives them
    .{ .item = &item, .id = "c", .estimate = hours(16), .effort_done = hours(4), .effort_left = hours(12) },
    // added since the baseline
    .{ .item = &item, .id = "d", .estimate = hours(8) },
};

const base = [_]earned.Base{
    .{ .id = "a", .start = monday, .finish = monday + 1, .hours = 16, .cost = 1600 },
    .{ .id = "b", .start = monday + 2, .finish = monday + 8, .hours = 40, .cost = 4000 },
    .{ .id = "c", .start = monday + 7, .finish = monday + 8, .hours = 16, .cost = 1600 },
};

const spent = [_]earned.Spent{
    .{ .item = "a", .by = "ann", .on = monday, .hours = 20 },
    .{ .item = "b", .by = "ann", .on = monday + 2, .hours = 4 },
    .{ .item = "b", .by = "ben", .on = monday + 3, .hours = 4 },
    .{ .item = "d", .by = "ann", .on = monday + 3, .hours = 2 },
    // on the plan's day, not before it
    .{ .item = "b", .by = "ann", .on = monday + 7, .hours = 8 },
};

fn rowOf(r: earned.Result, kind: earned.Kind, id: []const u8) earned.Figures {
    for (r.rows) |row| if (row.kind == kind and std.mem.eql(u8, row.id, id)) return row.figures;
    unreachable;
}

test "earned value: planned, earned and actual, per task, milestone, account and plan" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    // as of the second Monday: a's two days and three of b's five working days are past
    const r = try earned.compute(arena.allocator(), .{ .works = &works, .base = &base, .spent = &spent, .people = resources.people, .calendar = &resources.calendar, .as_of = monday + 7 });
    try testing.expect(r.money);
    const a = rowOf(r, .task, "a");
    try testing.expectEqual(1600, a.pv);
    try testing.expectEqual(1600, a.ev);
    try testing.expectEqual(2000, a.ac);
    const b = rowOf(r, .task, "b");
    try testing.expectApproxEqAbs(2400, b.pv, 1e-9);
    // 8 hours logged before the plan's day, 8 remaining: half
    try testing.expectApproxEqAbs(2000, b.ev, 1e-9);
    // ben has no rate
    try testing.expectEqual(400, b.ac);
    const c = rowOf(r, .task, "c");
    try testing.expectEqual(0, c.pv);
    try testing.expectEqual(400, c.ev);
    const d = rowOf(r, .task, "d");
    try testing.expectEqual(0, d.bac);
    try testing.expectEqual(200, d.ac);
    const m = rowOf(r, .milestone, "m");
    try testing.expectApproxEqAbs(4000, m.pv, 1e-9);
    try testing.expectApproxEqAbs(3600, rowOf(r, .account, "dev").ev, 1e-9);
    const p = r.plan();
    try testing.expectEqual(7200, p.bac);
    try testing.expectApproxEqAbs(4000, p.pv, 1e-9);
    try testing.expectApproxEqAbs(4000, p.ev, 1e-9);
    try testing.expectEqual(2600, p.ac);
    try testing.expectApproxEqAbs(1, p.spi() orelse return error.TestUnexpectedNull, 1e-9);
    try testing.expectApproxEqAbs(4000.0 / 2600.0, p.cpi() orelse return error.TestUnexpectedNull, 1e-9);
    try testing.expectApproxEqAbs(7200 * 2600.0 / 4000.0, p.eac() orelse return error.TestUnexpectedNull, 1e-9);
    try testing.expectApproxEqAbs(4680 - 2600, p.etc() orelse return error.TestUnexpectedNull, 1e-9);
    try testing.expectApproxEqAbs(7200 - 4680, p.vac() orelse return error.TestUnexpectedNull, 1e-9);
}

test "earned value: in hours where the baseline has no costs; nothing spent, no cost index" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const hourly = [_]earned.Base{.{ .id = "b", .start = monday + 2, .finish = monday + 8, .hours = 40 }};
    const r = try earned.compute(a, .{ .works = &works, .base = &hourly, .spent = &spent, .people = resources.people, .calendar = &resources.calendar, .as_of = monday + 7 });
    try testing.expect(!r.money);
    try testing.expectEqual(24, r.plan().pv);
    // the hours of work not in the baseline count too
    try testing.expectEqual(20 + 8 + 2, r.plan().ac);
    try testing.expectEqualStrings("hours", earned_report.unitOf(r, "EUR"));
    const early = try earned.compute(a, .{ .works = &works, .base = &hourly, .spent = &.{}, .people = resources.people, .calendar = &resources.calendar, .as_of = monday });
    try testing.expect(early.plan().spi() == null);
    try testing.expect(early.plan().cpi() == null and early.plan().eac() == null);
    const cells = try earned_report.cells(a, early.plan());
    try testing.expectEqualStrings("40.00", cells[0]);
    try testing.expectEqualStrings("-", cells[6]);
}

test "earned value: what is spent, logged and booked by the plan" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const booked = [_]Work{.{ .item = &item, .id = "a", .bookings = &.{.{ .handle = "ann", .from = Clock.at(monday, 9 * 60), .to = Clock.at(monday + 1, 13 * 60), .file = "plan.tjp", .line = 3 }} }};
    const logged = [_]Time.Entry{.{ .item = "b", .by = "ben", .on = "2027-03-02", .hours = 3, .file = "t" }};
    const got = try earned.spentOf(arena.allocator(), &booked, &logged, .{}, &resources.calendar);
    try testing.expectEqual(2, got.len);
    try testing.expectEqual(monday + 1, got[0].on);
    try testing.expectEqual(3, got[0].hours);
    // a day and a half of working time
    try testing.expectEqual(12, got[1].hours);
    try testing.expectEqual(monday, got[1].on);
}

test "earned value over time: in step with the hours spent, to the plan's day" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const in: earned.Input = .{ .works = &works, .base = &base, .spent = &spent, .people = resources.people, .calendar = &resources.calendar, .as_of = monday + 7 };
    const on = try earned_curve.days(a, &base, in.as_of);
    try testing.expectEqual(7, on.len);
    try testing.expectEqual(monday + 7, on[6]);
    const points = try earned_curve.curve(a, in, &.{}, on);
    // the last is the plan's
    const p = (try earned.compute(a, in)).plan();
    try testing.expectApproxEqAbs(p.pv, points[6].pv, 1e-9);
    try testing.expectApproxEqAbs(p.ev, points[6].ev, 1e-9);
    try testing.expectApproxEqAbs(p.ac, points[6].ac, 1e-9);
    // before the 2nd: a's first day and its 20 hours, all of its share
    try testing.expectEqual(800, points[0].pv);
    try testing.expectEqual(1600, points[0].ev);
    try testing.expectEqual(2000, points[0].ac);
    // over a month, each week
    try testing.expectEqual(2, (try earned_curve.days(a, &base, monday + 40)).len - 4);
    try testing.expectEqual(0, (try earned_curve.days(a, &base, monday)).len);
}

test "earned value: the baseline's planned share is by its working days" {
    const cal = &resources.calendar;
    const b: earned.Base = .{ .id = "x", .start = monday, .finish = monday + 4 };
    try testing.expectEqual(0, earned.planned(cal, b, monday));
    try testing.expectEqual(0.4, earned.planned(cal, b, monday + 2));
    try testing.expectEqual(1, earned.planned(cal, b, monday + 5));
}

test "earned value: a stored schedule's tasks, with their hours and cost" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const text = "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-02\nhours = 16.0\ncost = 1600.00\n\n[items.\"b\"]\nstart = 2027-03-03\nfinish = 2027-03-03\n\n[items.\"u\"]\nsource = \"unscheduled\"\n";
    const got = (try baseline_schedule.ofStored(arena.allocator(), text)) orelse return error.TestUnexpectedNull;
    try testing.expectEqual(2, got.len);
    try testing.expectEqual(1600, got[0].cost orelse return error.TestUnexpectedNull);
    try testing.expectEqual(16, got[0].hours);
    try testing.expect(got[1].cost == null);
    try testing.expect(try baseline_schedule.ofStored(arena.allocator(), "not toml [") == null);
}
