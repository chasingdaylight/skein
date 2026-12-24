//! The values of TaskJuggler's keywords in Skein's terms (#471): dates and
//! intervals as days, amounts of time, and working hours. TaskJuggler
//! counts time in moments: an interval's end is the first moment not in it,
//! so a date alone as an end is the day before it, for Skein, whose days
//! are whole.

const std = @import("std");

const Calendar = @import("../planning/Calendar.zig");
const day = @import("../planning/day.zig");
const Token = @import("Token.zig");
const Tree = @import("grammar/Tree.zig");

pub const Date = struct { day: day.Day, later: bool };

/// The day of a date, and whether it has a time after midnight; of a date
/// reckoned from another (`%{2027-03-01 + 5d}`), the day it comes to
pub fn dateOf(v: Tree.Value) ?Date {
    switch (v) {
        .token => |t| {
            const d = switch (t.value) {
                .date => |d| d,
                else => return null,
            };
            return .{ .day = day.fromCivil(d.year, d.month, d.day), .later = d.hour != 0 or d.minute != 0 or d.second != 0 };
        },
        .group => |g| {
            if (g.len != 4) return null;
            const from = dateOf(g[1]) orelse return null;
            const days = calendarDays(g[3]) orelse return null;
            return .{ .day = if (g[2].token.is(.literal, "-")) from.day - days else from.day + days, .later = from.later };
        },
        else => return null,
    }
}

/// The minute of the day of the date `v`, when it is later than midnight
pub fn minuteOf(v: Tree.Value) ?u16 {
    const t = switch (v) {
        .token => |t| t,
        .group => |g| if (g.len == 4 and g[1] == .token) g[1].token else return null,
        else => return null,
    };
    if (t.kind != .date) return null;
    const m: u16 = @as(u16, t.value.date.hour) * 60 + t.value.date.minute;
    return if (m == 0) null else m;
}

/// The last day of an interval that ends at `v`: the day before, unless the end is later in its day
pub fn lastDayOf(v: Tree.Value) ?day.Day {
    const d = dateOf(v) orelse return null;
    return if (d.later) d.day else d.day - 1;
}

/// Days from the first to the last
pub const Range = struct { first: day.Day, last: day.Day };

/// An interval: `DATE` (that day), `DATE - DATE`, or `DATE + AMOUNT` (in days of the calendar)
pub fn interval(v: Tree.Value) ?Range {
    const g = switch (v) {
        .group => |g| g,
        else => return null,
    };
    const first = (dateOf(g[0]) orelse return null).day;
    if (g.len < 3) return .{ .first = first, .last = first };
    if (g[1].token.is(.literal, "-")) return .{ .first = first, .last = @max(first, lastDayOf(g[2]) orelse return null) };
    const days = calendarDays(g[2]) orelse return null;
    return .{ .first = first, .last = first + @max(days, 1) - 1 };
}

/// An interval at times of day, in minutes from the epoch's midnight: from
/// the first to the one after the last
pub const Moments = struct { from: i64, to: i64 };

/// `2027-03-01-09:00 - 2027-03-01-13:00`, `2027-03-01-09:00 +4h`, or a date
/// alone for the 24 hours from it
pub fn momentsOf(v: Tree.Value) ?Moments {
    const g = switch (v) {
        .group => |g| g,
        else => return null,
    };
    const from = momentOf(g[0]) orelse return null;
    if (g.len < 3) return .{ .from = from, .to = from + 24 * 60 };
    if (g[1].token.is(.literal, "-")) return .{ .from = from, .to = momentOf(g[2]) orelse return null };
    const minutes = calendarMinutes(g[2]) orelse return null;
    return .{ .from = from, .to = from + @as(i64, @intCast(minutes)) };
}

/// A date and its time of day, in minutes from the epoch's midnight
pub fn momentOf(v: Tree.Value) ?i64 {
    const d = dateOf(v) orelse return null;
    return @as(i64, d.day) * 24 * 60 + (minuteOf(v) orelse 0);
}

pub const Amount = struct { number: f64, unit: []const u8 };

/// A duration, `5 d`, or a lead, `- 5 d` (#461), as a number and its unit
pub fn amount(v: Tree.Value) ?Amount {
    const g = switch (v) {
        .group => |g| g,
        else => return null,
    };
    if (g.len == 3 and g[0].token.is(.literal, "-")) return .{ .number = -(number(g[1]) orelse return null), .unit = g[2].token.text };
    if (g.len != 2) return null;
    return .{ .number = number(g[0]) orelse return null, .unit = g[1].token.text };
}

/// An amount in days of the calendar, up, with its sign: `3d`, `2w`, `6m`
/// (30 days), `1y`, `5h` (one), `-5h` (minus one)
pub fn calendarDays(v: Tree.Value) ?day.Day {
    const a = amount(v) orelse return null;
    const per: f64 = if (eql(a.unit, "d")) 1 else if (eql(a.unit, "w")) 7 else if (eql(a.unit, "m")) 30 else if (eql(a.unit, "y")) 365 else if (eql(a.unit, "h")) 1.0 / 24.0 else if (eql(a.unit, "min")) 1.0 / 1440.0 else return null;
    const up: day.Day = @intFromFloat(@ceil(@abs(a.number) * per));
    return if (a.number < 0) -up else up;
}

/// An amount of calendar time in minutes: a day is 24 hours, a week 7
/// days, a month 30.4167 days and a year 365, as tj3 counts them
pub fn calendarMinutes(v: Tree.Value) ?u64 {
    const a = amount(v) orelse return null;
    if (a.number < 0) return null;
    const per: f64 = if (eql(a.unit, "min")) 1 else if (eql(a.unit, "h")) 60 else if (eql(a.unit, "d")) 1440 else if (eql(a.unit, "w")) 7 * 1440 else if (eql(a.unit, "m")) 30.4167 * 1440 else if (eql(a.unit, "y")) 365 * 1440 else return null;
    return @intFromFloat(@floor(a.number * per));
}

/// An amount of calendar time in minutes, with its sign: a lead's negative
pub fn signedMinutes(v: Tree.Value) ?i64 {
    const a = amount(v) orelse return null;
    if (a.number >= 0) return @intCast(calendarMinutes(v) orelse return null);
    const g = v.group;
    const m = calendarMinutes(.{ .group = g[1..] }) orelse return null;
    return -@as(i64, @intCast(m));
}

/// An amount as Skein writes one (`2.5d`, `6h`, `30min`, `1w`); null for
/// one in months or years, which Skein has no unit for
pub fn amountText(arena: std.mem.Allocator, v: Tree.Value) std.mem.Allocator.Error!?[]const u8 {
    const a = amount(v) orelse return null;
    if (eql(a.unit, "m") or eql(a.unit, "y")) return null;
    return try arena.print("{d}{s}", .{ a.number, a.unit });
}

/// An amount in hours, a day being `hours_a_day`; null for months or years
pub fn hoursOf(v: Tree.Value, hours_a_day: f64) ?f64 {
    const a = amount(v) orelse return null;
    if (eql(a.unit, "min")) return a.number / 60;
    if (eql(a.unit, "h")) return a.number;
    if (eql(a.unit, "d")) return a.number * hours_a_day;
    if (eql(a.unit, "w")) return a.number * hours_a_day * 5;
    return null;
}

/// A number's value
pub fn number(v: Tree.Value) ?f64 {
    const t = switch (v) {
        .token => |t| t,
        else => return null,
    };
    return switch (t.value) {
        .integer => |x| @floatFromInt(x),
        .float => |x| x,
        else => null,
    };
}

pub const day_names = [_][]const u8{ "mon", "tue", "wed", "thu", "fri", "sat", "sun" };

pub const Span = Calendar.Span;
/// A shift's working hours for an interval (#559)
pub const Shift = Calendar.Shift;

/// The working hours of each day of the week, Monday first, as spans of the day (#554)
pub const Week = struct {
    days: [7][]const Span,

    /// The hours of the day `d` of the week
    pub fn hours(self: *const Week, d: usize) f64 {
        return Calendar.hoursIn(self.days[d]);
    }
};

const nine_to_five = [_]Span{.{ .from = 9 * 60, .to = 17 * 60 }};

/// tj3's week when nothing says otherwise: Monday to Friday, 9:00 to 17:00 in
/// one span (the sixth reading on #457; its manual says 9 to 12 and 13 to 18)
pub const default_week: Week = .{ .days = .{ &nine_to_five, &nine_to_five, &nine_to_five, &nine_to_five, &nine_to_five, &.{}, &.{} } };

/// Sets the spans of the days a `workinghours` node names: `mon - fri 9:00 -
/// 12:00, 13:00 - 18:00`, or `sat, sun off`
pub fn workingHours(arena: std.mem.Allocator, n: *const Tree.Node, week: *Week) std.mem.Allocator.Error!void {
    var spans: std.ArrayList(Span) = .empty;
    const given = n.values[1].group;
    if (given[0] == .list) for (given[0].list) |span| {
        const g = span.group;
        const from: u16 = @intCast(g[0].token.value.time / 60);
        const to: u16 = @intCast(g[2].token.value.time / 60);
        if (to > from) try spans.append(arena, .{ .from = from, .to = to });
    };
    for (n.values[0].list) |item| {
        const from = dayIndex(item.group[0].token);
        const to = if (item.group[1] == .group) dayIndex(item.group[1].group[1].token) else from;
        var d = from;
        while (true) : (d = (d + 1) % 7) {
            week.days[d] = spans.items;
            if (d == to) break;
        }
    }
}

/// The grammar takes only the days' names
fn dayIndex(t: Token) usize {
    for (day_names, 0..) |name, i| if (eql(t.text, name)) return i;
    unreachable;
}

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

test {
    _ = @import("_test/values.zig");
}
