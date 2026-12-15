//! Time at times of day: moments, slots and working time.

// req: planning.slots, planning.amounts
const std = @import("std");
const testing = std.testing;

const Calendar = @import("../Calendar.zig");
const Clock = @import("../Clock.zig");
const day = @import("../day.zig");

const week: Calendar = .{ .workdays = .{ true, true, true, true, true, false, false } };
const monday = day.parse("2027-03-01") orelse @compileError("not a date");

fn hm(d: day.Day, h: u32, m: u32) Clock.Moment {
    return Clock.at(d, h * 60 + m);
}

test "moments: days, minutes, and the last day of what ends at midnight" {
    const m = hm(monday, 13, 30);
    try testing.expectEqual(monday, Clock.dayOf(m));
    try testing.expectEqual(@as(u32, 810), Clock.minuteOf(m));
    try testing.expectEqual(monday, Clock.lastDayOf(Clock.at(monday + 1, 0)));
    try testing.expectEqual(monday + 1, Clock.lastDayOf(hm(monday + 1, 10, 0)));
    // before 1970 too
    try testing.expectEqual(@as(day.Day, -1), Clock.dayOf(-1));
    try testing.expectEqual(@as(u32, 1439), Clock.minuteOf(-1));
}

test "amounts in slots: effort and length to the nearest, a duration truncated" {
    const hour: Clock = .{};
    const quarter: Clock = .{ .slot = 15 };
    try testing.expectEqual(@as(u32, 2), hour.nearest(1.5));
    try testing.expectEqual(@as(u32, 1), hour.nearest(1.4));
    try testing.expectEqual(@as(u32, 1), hour.nearest(0.1));
    try testing.expectEqual(@as(u32, 0), hour.nearest(0));
    try testing.expectEqual(@as(u32, 6), quarter.nearest(1.4));
    try testing.expectEqual(@as(u32, 1), hour.truncated(1.9));
    try testing.expectEqual(@as(u32, 7), quarter.truncated(1.9));
    try testing.expectEqual(@as(f64, 1.75), quarter.hoursOf(7));
}

test "working time: from 9:00 for the calendar's hours, on its working days" {
    const hour: Clock = .{};
    const w = hour.working(&week, monday);
    try testing.expectEqual(@as(u32, 9), w.first());
    try testing.expectEqual(@as(u32, 8), w.count());
    try testing.expectEqual(@as(u32, 0), hour.working(&week, monday + 5).count());
    // before the day, in it, after it
    try testing.expectEqual(hm(monday, 9, 0), hour.nextWorking(&week, Clock.at(monday, 0)));
    try testing.expectEqual(hm(monday, 11, 0), hour.nextWorking(&week, hm(monday, 10, 20)));
    try testing.expectEqual(hm(monday + 1, 9, 0), hour.nextWorking(&week, hm(monday, 17, 0)));
    // Friday afternoon to Monday
    try testing.expectEqual(hm(monday + 7, 9, 0), hour.nextWorking(&week, hm(monday + 4, 17, 30)));
}

test "working time: the end of so many slots, and the slots between" {
    const hour: Clock = .{};
    // 4 hours from 15:00 on Friday: 2 on Friday, 2 on Monday
    try testing.expectEqual(hm(monday + 7, 11, 0), hour.afterWorking(&week, hm(monday + 4, 15, 0), 4));
    // a whole day from the start of one ends at its end
    try testing.expectEqual(hm(monday, 17, 0), hour.afterWorking(&week, Clock.at(monday, 0), 8));
    try testing.expectEqual(hm(monday, 10, 0), hour.afterWorking(&week, hm(monday, 10, 0), 0));
    try testing.expectEqual(@as(u32, 4), hour.workingBetween(&week, hm(monday + 4, 15, 0), hm(monday + 7, 11, 0)));
    try testing.expectEqual(@as(u32, 40), hour.workingBetween(&week, Clock.at(monday, 0), Clock.at(monday + 7, 0)));
    // a holiday is no working time
    const holiday: Calendar = .{ .workdays = week.workdays, .holidays = &.{monday + 1} };
    try testing.expectEqual(hm(monday + 2, 17, 0), hour.afterWorking(&holiday, Clock.at(monday, 0), 16));
    // a calendar that counts every day
    try testing.expectEqual(hm(monday + 5, 17, 0), hour.afterWorking(&Calendar.every_day, Clock.at(monday + 5, 0), 8));
}

test "calendar time: every slot, from the slot begun" {
    const quarter: Clock = .{ .slot = 15 };
    try testing.expectEqual(hm(monday, 10, 0), quarter.afterCalendar(hm(monday, 9, 10), 3));
    try testing.expectEqual(hm(monday + 1, 9, 0), (Clock{}).afterCalendar(hm(monday, 9, 0), 24));
}

test "working time backward: the last working moment, and the start of so many slots before" {
    const c: Clock = .{};
    try testing.expectEqual(hm(monday, 17, 0), c.prevWorking(&week, hm(monday, 20, 0)));
    try testing.expectEqual(hm(monday, 13, 0), c.prevWorking(&week, hm(monday, 13, 30)));
    // before 9:00 on Monday: Friday's end
    try testing.expectEqual(hm(monday - 3, 17, 0), c.prevWorking(&week, hm(monday, 8, 0)));
    try testing.expectEqual(hm(monday, 15, 0), c.beforeWorking(&week, hm(monday + 1, 11, 0), 4));
    try testing.expectEqual(hm(monday, 9, 0), c.beforeWorking(&week, hm(monday, 17, 0), 8));
    try testing.expectEqual(hm(monday - 3, 16, 0), c.beforeWorking(&week, hm(monday, 10, 0), 2));
    try testing.expectEqual(hm(monday, 12, 30), c.beforeWorking(&week, hm(monday, 12, 30), 0));
}

test "working time in spans of the day: a slot works when its start is in one (#554)" {
    const split = [_]Calendar.Span{ .{ .from = 8 * 60, .to = 12 * 60 }, .{ .from = 13 * 60 + 15, .to = 17 * 60 + 30 } };
    const none = [_]Calendar.Span{};
    var cal = week;
    cal.spans = .{ &split, &split, &split, &split, &split, &none, &none };
    const half: Clock = .{ .slot = 30 };
    const w = half.working(&cal, monday);
    // 8:00 to 12:00, and from the slot at 13:30 to the one at 17:00
    try testing.expectEqual(@as(usize, 2), w.items().len);
    try testing.expectEqual(@as(u32, 16), w.first());
    try testing.expectEqual(@as(u32, 35), w.end());
    try testing.expectEqual(@as(u32, 8 + 8), w.count());
    try testing.expect(!w.contains(26));
    try testing.expect(w.contains(27));
    // across the break, and back across it
    try testing.expectEqual(hm(monday, 14, 30), half.afterWorking(&cal, hm(monday, 11, 0), 4));
    try testing.expectEqual(hm(monday, 11, 0), half.beforeWorking(&cal, hm(monday, 14, 30), 4));
    try testing.expectEqual(hm(monday, 13, 30), half.nextWorking(&cal, hm(monday, 12, 10)));
    try testing.expectEqual(hm(monday, 12, 0), half.prevWorking(&cal, hm(monday, 13, 10)));
    try testing.expectEqual(@as(u32, 4), half.workingBetween(&cal, hm(monday, 11, 0), hm(monday, 14, 30)));
    // Friday's end to Monday's start
    try testing.expectEqual(hm(monday + 7, 8, 30), half.afterWorking(&cal, hm(monday + 4, 17, 30), 1));
    try testing.expectEqual(@as(f64, 8.25), cal.hoursOn(monday));
}
