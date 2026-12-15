//! What a link waits after the work it depends on: a lag of working time
//! and a gap of calendar time, either negative for a lead (#461). None of
//! either waits nothing; both given, the later moment counts, as tj3's.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const amount = @import("amount.zig");
const day = @import("day.zig");

const Gap = @This();

lag: amount.Amount = .none,
/// calendar time, in minutes
gap: i32 = 0,

/// Whether it starts work before what it depends on lets it: a lead
pub fn isLead(self: Gap) bool {
    return self.lag.value < 0 or self.gap < 0;
}

/// The first moment work may start, or end, after `m`
pub fn after(self: Gap, c: Clock, calendar: *const Calendar, m: Clock.Moment) Clock.Moment {
    var out: ?Clock.Moment = null;
    if (!self.lag.isZero()) {
        const h = self.lag.hours(calendar);
        out = if (h < 0) c.beforeWorking(calendar, m, c.nearest(-h)) else c.afterWorking(calendar, m, c.nearest(h));
    }
    if (self.gap != 0) out = @max(out orelse m + self.gap, m + self.gap);
    return out orelse m;
}

/// The last moment what work depends on may reach for it to start, or
/// end, at `m`
pub fn before(self: Gap, c: Clock, calendar: *const Calendar, m: Clock.Moment) Clock.Moment {
    var out: ?Clock.Moment = null;
    if (!self.lag.isZero()) {
        const h = self.lag.hours(calendar);
        out = if (h < 0) c.afterWorking(calendar, m, c.nearest(-h)) else c.beforeWorking(calendar, m, c.nearest(h));
    }
    if (self.gap != 0) out = @min(out orelse m - self.gap, m - self.gap);
    return out orelse m;
}

/// The first day work may start, or end, by a link to the day `d`: whole
/// working days of the lag, a day begun counted whole, and calendar days
/// of the gap
pub fn onDay(self: Gap, calendar: *const Calendar, d: day.Day) day.Day {
    var out: ?day.Day = null;
    if (!self.lag.isZero()) {
        const n = self.lag.signedDays(calendar);
        out = if (n < 0) calendar.back(d, @intCast(-n)) else calendar.forward(d, @intCast(n));
    }
    if (self.gap != 0) {
        const shifted = d + self.days();
        out = @max(out orelse shifted, shifted);
    }
    return out orelse d;
}

/// The gap in calendar days, a day begun counted whole
pub fn days(self: Gap) day.Day {
    // zwanzig-disable-next-line swallowed-error -- the divisor is a constant above zero
    return std.math.divCeil(i32, self.gap, Clock.day_minutes) catch 0;
}

test {
    _ = @import("_test/gap.zig");
}
