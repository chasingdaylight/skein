//! Time at times of day (#472): moments in minutes from the first day,
//! slots of the plan's resolution (`timingresolution`, an hour by default),
//! and working time. A working day of the calendar's hours runs from 9:00
//! for those hours, as Skein's export writes it, so that tj3 agrees. Counts
//! in the plan's wall-clock time: the host's time zone changes nothing.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const day = @import("day.zig");
const Day = day.Day;

const Clock = @This();

/// the minutes of a slot: 5, 10, 15, 20, 30 or 60
slot: u16 = 60,

/// Minutes from the start of day 0 (1970-01-01)
pub const Moment = i64;

pub const day_minutes = 24 * 60;
/// where a working day starts
pub const day_start = 9 * 60;

/// The resolutions tj3 takes
pub const resolutions = [_]u16{ 5, 10, 15, 20, 30, 60 };

pub fn at(d: Day, minute: u32) Moment {
    return @as(Moment, d) * day_minutes + minute;
}

pub fn dayOf(m: Moment) Day {
    return @intCast(@divFloor(m, day_minutes));
}

pub fn minuteOf(m: Moment) u32 {
    return @intCast(@mod(m, day_minutes));
}

/// The last day of what ends at `end`, the first moment after it
pub fn lastDayOf(end: Moment) Day {
    return dayOf(end - 1);
}

pub fn perDay(self: Clock) u32 {
    return day_minutes / self.slot;
}

/// The start of the slot `m` is in, or of the next when `m` is inside one
pub fn alignUp(self: Clock, m: Moment) Moment {
    return @divFloor(m + self.slot - 1, self.slot) * self.slot;
}

/// The slots of `hours`, to the nearest, as tj3 rounds effort and length;
/// at least one when there are any hours
pub fn nearest(self: Clock, hours: f64) u32 {
    if (hours <= 0) return 0;
    return @max(1, @as(u32, @intFromFloat(@round(hours * 60 / @as(f64, @floatFromInt(self.slot))))));
}

/// The whole slots of `hours`, as tj3 truncates a duration of calendar time
pub fn truncated(self: Clock, hours: f64) u32 {
    if (hours <= 0) return 0;
    return @intFromFloat(@floor(hours * 60 / @as(f64, @floatFromInt(self.slot)) + 1e-9));
}

pub fn hoursOf(self: Clock, slots: u32) f64 {
    return @as(f64, @floatFromInt(slots)) * @as(f64, @floatFromInt(self.slot)) / 60;
}

/// The working slots of the calendar's day `d`, by their place in the day: from
/// 9:00, as many as its hours hold, at least one; none on a day off
pub fn working(self: Clock, cal: *const Calendar, d: Day) struct { first: u32, count: u32 } {
    const first = day_start / self.slot;
    if (cal.works() and !cal.isWorking(d)) return .{ .first = first, .count = 0 };
    return .{ .first = first, .count = self.workingDay(cal) };
}

/// The slots of the calendar's working day
pub fn workingDay(self: Clock, cal: *const Calendar) u32 {
    const held: u32 = @intFromFloat(@floor(cal.hours * 60 / @as(f64, @floatFromInt(self.slot)) + 1e-9));
    return @min(@max(held, 1), self.perDay() - day_start / self.slot);
}

/// The start of the first working slot at or after `from`
pub fn nextWorking(self: Clock, cal: *const Calendar, from: Moment) Moment {
    var d = dayOf(from);
    while (true) : (d += 1) {
        const w = self.working(cal, d);
        if (w.count == 0) continue;
        const start = at(d, w.first * self.slot);
        const end = start + @as(Moment, w.count) * self.slot;
        if (from < end) return @max(start, self.alignUp(from));
    }
}

/// The end of `n` slots of working time from `from`; `from` for none
pub fn afterWorking(self: Clock, cal: *const Calendar, from: Moment, n: u32) Moment {
    if (n == 0) return from;
    var m = self.nextWorking(cal, from);
    var left = n;
    while (true) {
        const d = dayOf(m);
        const w = self.working(cal, d);
        const end = at(d, (w.first + w.count) * self.slot);
        const here: u32 = @intCast(@divExact(end - m, self.slot));
        if (left <= here) return m + @as(Moment, left) * self.slot;
        left -= here;
        m = self.nextWorking(cal, end);
    }
}

/// The end of the last working slot at or before `to`
pub fn prevWorking(self: Clock, cal: *const Calendar, to: Moment) Moment {
    var d = dayOf(to);
    while (true) : (d -= 1) {
        const w = self.working(cal, d);
        if (w.count == 0) continue;
        const start = at(d, w.first * self.slot);
        const end = start + @as(Moment, w.count) * self.slot;
        if (to > start) return @min(end, @divFloor(to, self.slot) * self.slot);
    }
}

/// The start of `n` slots of working time that end by `to`; `to` for none
pub fn beforeWorking(self: Clock, cal: *const Calendar, to: Moment, n: u32) Moment {
    if (n == 0) return to;
    var m = self.prevWorking(cal, to);
    var left = n;
    while (true) {
        const d = dayOf(m - 1);
        const start = at(d, self.working(cal, d).first * self.slot);
        const here: u32 = @intCast(@divExact(m - start, self.slot));
        if (left <= here) return m - @as(Moment, left) * self.slot;
        left -= here;
        m = self.prevWorking(cal, start);
    }
}

/// The working slots from `a` to `b`
pub fn workingBetween(self: Clock, cal: *const Calendar, a: Moment, b: Moment) u32 {
    var n: u32 = 0;
    var d = dayOf(a);
    while (d <= dayOf(b)) : (d += 1) {
        const w = self.working(cal, d);
        if (w.count == 0) continue;
        const start = self.alignUp(@max(a, at(d, w.first * self.slot)));
        const end = @min(b, at(d, (w.first + w.count) * self.slot));
        if (end > start) n += @intCast(@divFloor(end - start, self.slot));
    }
    return n;
}

/// The end of `n` slots of calendar time from `from`, from the slot it is in
pub fn afterCalendar(self: Clock, from: Moment, n: u32) Moment {
    return self.alignUp(from) + @as(Moment, n) * self.slot;
}

test {
    _ = @import("_test/clock.zig");
}
