//! Which days are working days: the days of the week that are, less the
//! holidays and, for a person, their absences. A project without a
//! calendar counts every day.

const std = @import("std");

const day = @import("day.zig");
const Day = day.Day;

const Calendar = @This();

/// Monday to Sunday
workdays: [7]bool = @splat(true),
holidays: []const Day = &.{},
/// a person's days away, each from its first to its last day
absences: []const Range = &.{},
/// the hours of a working day
hours: f64 = 8,
/// the working hours of each day of the week, Monday first, where the plan
/// gives them as spans of the day (TaskJuggler's `workinghours`, #554);
/// else a working day runs from 9:00 for its hours (Clock.zig)
spans: ?[7][]const Span = null,

pub const Range = struct { first: Day, last: Day };

/// Minutes of the day, from the first to the one after the last
pub const Span = struct { from: u16, to: u16 };

/// The hours of `spans`
pub fn hoursIn(spans: []const Span) f64 {
    var minutes: u32 = 0;
    for (spans) |s| minutes += s.to - s.from;
    return @as(f64, @floatFromInt(minutes)) / 60;
}

/// The hours of the day `d` when it is a working day: its spans', else the calendar's
pub fn hoursOn(self: *const Calendar, d: Day) f64 {
    if (!self.isWorking(d)) return 0;
    const s = self.spans orelse return self.hours;
    return hoursIn(s[day.weekday(d)]);
}

/// Every day a working day of 8 hours
pub const every_day: Calendar = .{};

/// Monday to Friday of 8 hours: for amounts of time where no calendar is at hand
pub const nominal: Calendar = .{ .workdays = .{ true, true, true, true, true, false, false } };

/// The working days of a week; seven for a calendar that counts every day
pub fn weekDays(self: *const Calendar) u32 {
    var n: u32 = 0;
    for (self.workdays) |w| if (w) {
        n += 1;
    };
    return if (n == 0) 7 else n;
}

pub fn isWorking(self: *const Calendar, d: Day) bool {
    if (!self.workdays[day.weekday(d)]) return false;
    for (self.holidays) |h| if (h == d) return false;
    for (self.absences) |r| if (d >= r.first and d <= r.last) return false;
    return true;
}

/// Whether some day of the week is a working day
pub fn works(self: *const Calendar) bool {
    for (self.workdays) |w| if (w) return true;
    return false;
}

/// The last day of work that starts on `start` and takes `duration`
/// working days; a duration of 0 (a milestone) ends on its start. A
/// calendar with no working day counts every day.
pub fn finishOf(self: *const Calendar, start: Day, duration: u32) Day {
    if (duration == 0) return start;
    if (!self.works()) return start + @as(Day, @intCast(duration)) - 1;
    var d = start;
    var left = duration;
    while (true) : (d += 1) {
        if (!self.isWorking(d)) continue;
        left -= 1;
        if (left == 0) return d;
    }
}

/// The first working day after `d`
pub fn next(self: *const Calendar, d: Day) Day {
    if (!self.works()) return d + 1;
    var n = d + 1;
    while (!self.isWorking(n)) n += 1;
    return n;
}

/// The last working day before `d`
pub fn previous(self: *const Calendar, d: Day) Day {
    if (!self.works()) return d - 1;
    var n = d - 1;
    while (!self.isWorking(n)) n -= 1;
    return n;
}

/// `d` when it is a working day, else the first after it
pub fn atOrAfter(self: *const Calendar, d: Day) Day {
    return if (!self.works() or self.isWorking(d)) d else self.next(d);
}

/// `count` working days after `d`
pub fn forward(self: *const Calendar, d: Day, count: u32) Day {
    var n = d;
    for (0..count) |_| n = self.next(n);
    return n;
}

/// `count` working days before `d`
pub fn back(self: *const Calendar, d: Day, count: u32) Day {
    var n = d;
    for (0..count) |_| n = self.previous(n);
    return n;
}

/// The working days from `first` to `last`, both counted
pub fn workingDays(self: *const Calendar, first: Day, last: Day) u32 {
    var n: u32 = 0;
    var d = first;
    while (d <= last) : (d += 1) {
        if (self.isWorking(d)) n += 1;
    }
    return n;
}

const testing = std.testing;

test "working days: weekends, holidays and absences" {
    const week: Calendar = .{ .workdays = .{ true, true, true, true, true, false, false }, .holidays = &.{day.parse("2027-03-03").?} };
    const monday = day.parse("2027-03-01").?;
    try testing.expect(week.isWorking(monday));
    try testing.expect(!week.isWorking(monday + 2));
    try testing.expect(!week.isWorking(monday + 5));
    // five working days from Monday: past the holiday and the weekend
    try testing.expectEqualStrings("2027-03-08", &day.format(week.finishOf(monday, 5)));
    try testing.expectEqual(4, week.workingDays(monday, monday + 6));
    try testing.expectEqual(monday, week.finishOf(monday, 0));
    try testing.expectEqualStrings("2027-03-05", &day.format(every_day.finishOf(monday, 5)));
    const away: Calendar = .{ .absences = &.{.{ .first = monday, .last = monday + 1 }} };
    try testing.expectEqual(5, away.workingDays(monday, monday + 6));
}
