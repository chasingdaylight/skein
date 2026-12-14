//! Time at times of day (#472): moments in minutes from the first day,
//! slots of the plan's resolution (`timingresolution`, an hour by default),
//! and working time. A working day runs in the spans the plan gives (#554),
//! else from 9:00 for the calendar's hours, as Skein's export writes it, so
//! that tj3 agrees. Counts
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

/// A day's working slots, by their place in the day: ranges of them, in order
pub const Window = struct {
    ranges: [max_ranges]Range = undefined,
    len: u8 = 0,

    /// slots from `first` to the one before `end`
    pub const Range = struct { first: u32, end: u32 };

    /// spans of a day beyond these are not worked
    pub const max_ranges = 24;

    pub fn items(self: *const Window) []const Range {
        return self.ranges[0..self.len];
    }

    pub fn count(self: *const Window) u32 {
        var n: u32 = 0;
        for (self.items()) |r| n += r.end - r.first;
        return n;
    }

    pub fn contains(self: *const Window, i: u32) bool {
        for (self.items()) |r| if (i >= r.first and i < r.end) return true;
        return false;
    }

    /// The first slot; the window has one
    pub fn first(self: *const Window) u32 {
        return self.ranges[0].first;
    }

    /// The slot after the last; the window has one
    pub fn end(self: *const Window) u32 {
        return self.ranges[self.len - 1].end;
    }

    /// Adds the slots from `a` to before `b`, after those it has
    pub fn add(self: *Window, a: u32, b: u32) void {
        if (b <= a) return;
        if (self.len > 0 and self.ranges[self.len - 1].end >= a) {
            self.ranges[self.len - 1].end = @max(self.ranges[self.len - 1].end, b);
            return;
        }
        if (self.len == max_ranges) return;
        self.ranges[self.len] = .{ .first = a, .end = b };
        self.len += 1;
    }
};

/// The working slots of the calendar's day `d`: those whose start is in
/// one of its spans (#554), else from 9:00, as many as its hours hold, at
/// least one; none on a day off
pub fn working(self: Clock, cal: *const Calendar, d: Day) Window {
    var w: Window = .{};
    if (cal.works() and !cal.isWorking(d)) return w;
    if (Calendar.shiftOver(cal.shifts, d)) return self.shifted(cal, d);
    if (cal.spans) |spans| if (cal.works()) {
        for (spans[day.weekday(d)]) |s| w.add(self.slotAtOrAfter(s.from), self.slotAtOrAfter(s.to));
        return w;
    };
    const first = day_start / self.slot;
    w.add(first, first + self.workingDay(cal));
    return w;
}

/// A day a shift is on some part of: each slot in a shift by the shift's
/// spans, the others by the calendar's
fn shifted(self: Clock, cal: *const Calendar, d: Day) Window {
    var plain = cal.*;
    plain.shifts = &.{};
    const base = self.working(&plain, d);
    var w: Window = .{};
    for (0..self.perDay()) |n| {
        const i: u32 = @intCast(n);
        const in = if (Calendar.shiftAt(cal.shifts, at(d, i * self.slot))) |s| self.inSpans(s.spans[day.weekday(d)], i) else base.contains(i);
        if (in) w.add(i, i + 1);
    }
    return w;
}

/// Whether the slot `i` is a working one of `spans`
fn inSpans(self: Clock, spans: []const Calendar.Span, i: u32) bool {
    for (spans) |s| if (i >= self.slotAtOrAfter(s.from) and i < self.slotAtOrAfter(s.to)) return true;
    return false;
}

/// Whether the slot `i` of `d` is one `shifts` let work be booked in:
/// outside their intervals every slot is, inside them their working ones
pub fn allows(self: Clock, shifts: []const Calendar.Shift, d: Day, i: u32) bool {
    const s = Calendar.shiftAt(shifts, at(d, i * self.slot)) orelse return true;
    return self.inSpans(s.spans[day.weekday(d)], i);
}

/// The first slot that starts at or after `minute` of the day
fn slotAtOrAfter(self: Clock, minute: u32) u32 {
    return @min((minute + self.slot - 1) / self.slot, self.perDay());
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
        for (w.items()) |r| {
            const start = at(d, r.first * self.slot);
            if (from < at(d, r.end * self.slot)) return @max(start, self.alignUp(from));
        }
    }
}

/// The end of the working range that `m`, a working slot's start, is in
fn rangeEnd(self: Clock, cal: *const Calendar, m: Moment) Moment {
    const d = dayOf(m);
    const i = minuteOf(m) / self.slot;
    const w = self.working(cal, d);
    for (w.items()) |r| if (i >= r.first and i < r.end) return at(d, r.end * self.slot);
    return m + self.slot;
}

/// The start of the working range that the slot ending at `m` is in
fn rangeStart(self: Clock, cal: *const Calendar, m: Moment) Moment {
    const d = dayOf(m - 1);
    const i = minuteOf(m - 1) / self.slot;
    const w = self.working(cal, d);
    for (w.items()) |r| if (i >= r.first and i < r.end) return at(d, r.first * self.slot);
    return m - self.slot;
}

/// The end of `n` slots of working time from `from`; `from` for none
pub fn afterWorking(self: Clock, cal: *const Calendar, from: Moment, n: u32) Moment {
    if (n == 0) return from;
    var m = self.nextWorking(cal, from);
    var left = n;
    while (true) {
        const end = self.rangeEnd(cal, m);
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
        var k = w.len;
        while (k > 0) {
            k -= 1;
            const r = w.ranges[k];
            if (to > at(d, r.first * self.slot)) return @min(at(d, r.end * self.slot), @divFloor(to, self.slot) * self.slot);
        }
    }
}

/// The start of `n` slots of working time that end by `to`; `to` for none
pub fn beforeWorking(self: Clock, cal: *const Calendar, to: Moment, n: u32) Moment {
    if (n == 0) return to;
    var m = self.prevWorking(cal, to);
    var left = n;
    while (true) {
        const start = self.rangeStart(cal, m);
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
        for (w.items()) |r| {
            const start = self.alignUp(@max(a, at(d, r.first * self.slot)));
            const end = @min(b, at(d, r.end * self.slot));
            if (end > start) n += @intCast(@divFloor(end - start, self.slot));
        }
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
