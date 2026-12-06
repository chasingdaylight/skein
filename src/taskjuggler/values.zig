//! The values of TaskJuggler's statements: dates and intervals, amounts of
//! time, lists of IDs, and working hours. TaskJuggler counts time in
//! moments: an interval's end is the first moment not in it, so a date
//! alone as an end is the day before it, for Skein, whose days are whole.

const std = @import("std");

const day = @import("../planning/day.zig");
const lex = @import("lex.zig");

const Token = lex.Token;

/// The day of a date token, `2027-03-01` with a time or not; and whether
/// it has a time after midnight
pub fn dateOf(t: Token) ?struct { day: day.Day, later: bool } {
    if (t.kind != .date) return null;
    const d = day.parse(t.text[0..10]) orelse return null;
    var later = false;
    if (t.text.len > 11) {
        const time = t.text[11..];
        for (time) |c| if (c != '0' and c != ':' and c != '-') {
            later = true;
        };
    }
    return .{ .day = d, .later = later };
}

/// The last day of an interval that ends at `t`: the day before, unless
/// the end is later in its day
pub fn lastDayOf(t: Token) ?day.Day {
    const d = dateOf(t) orelse return null;
    return if (d.later) d.day else d.day - 1;
}

/// Days from the first to the last
pub const Range = struct { first: day.Day, last: day.Day };

/// An interval: `DATE` (that day), `DATE - DATE`, or `DATE +AMOUNT` (in
/// days of the calendar); and the tokens it took
pub fn interval(args: []const Token) ?struct { range: Range, used: usize } {
    if (args.len == 0) return null;
    const first = (dateOf(args[0]) orelse return null).day;
    if (args.len >= 3 and args[1].is(.symbol, "-")) {
        const last = lastDayOf(args[2]) orelse return null;
        return .{ .range = .{ .first = first, .last = @max(first, last) }, .used = 3 };
    }
    if (args.len >= 3 and args[1].is(.symbol, "+")) {
        const days = calendarDays(args[2]) orelse return null;
        return .{ .range = .{ .first = first, .last = first + @max(days, 1) - 1 }, .used = 3 };
    }
    return .{ .range = .{ .first = first, .last = first }, .used = 1 };
}

/// An amount in days of the calendar: `3d`, `2w`, `6m` (30 days), `1y`
pub fn calendarDays(t: Token) ?day.Day {
    const a = split(t) orelse return null;
    const per: f64 = if (eql(a.unit, "d")) 1 else if (eql(a.unit, "w")) 7 else if (eql(a.unit, "m")) 30 else if (eql(a.unit, "y")) 365 else if (eql(a.unit, "h")) 1.0 / 24.0 else return null;
    return @intFromFloat(@ceil(a.number * per));
}

pub const Split = struct { number: f64, unit: []const u8 };

/// A number and its unit: `2.5d`
pub fn split(t: Token) ?Split {
    if (t.kind != .amount) return null;
    var i: usize = 0;
    while (i < t.text.len and (std.ascii.isDigit(t.text[i]) or t.text[i] == '.')) i += 1;
    const n = std.fmt.parseFloat(f64, t.text[0..i]) catch return null;
    return .{ .number = n, .unit = t.text[i..] };
}

/// An amount as Skein writes one (`2.5d`, `6h`, `30min`, `1w`); null for
/// one in months or years, which Skein has no unit for
pub fn amountText(arena: std.mem.Allocator, t: Token) std.mem.Allocator.Error!?[]const u8 {
    const a = split(t) orelse return null;
    const unit: []const u8 = if (eql(a.unit, "min")) "min" else if (eql(a.unit, "h")) "h" else if (eql(a.unit, "d")) "d" else if (eql(a.unit, "w")) "w" else return null;
    return try arena.print("{d}{s}", .{ a.number, unit });
}

/// An amount in hours, a day being `hours_a_day`; null for months, years
/// or what is no amount
pub fn hoursOf(t: Token, hours_a_day: f64) ?f64 {
    const a = split(t) orelse return null;
    if (eql(a.unit, "min")) return a.number / 60;
    if (eql(a.unit, "h")) return a.number;
    if (eql(a.unit, "d")) return a.number * hours_a_day;
    if (eql(a.unit, "w")) return a.number * hours_a_day * 5;
    return null;
}

/// The IDs of a list, `a, b, !c`, from the start of `args`, and the tokens
/// it took
pub fn ids(arena: std.mem.Allocator, args: []const Token) std.mem.Allocator.Error!struct { list: []const []const u8, used: usize } {
    var out: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    while (i < args.len and args[i].kind == .word) {
        try out.append(arena, args[i].text);
        i += 1;
        if (i < args.len and args[i].is(.symbol, ",")) i += 1 else break;
    }
    return .{ .list = out.items, .used = i };
}

pub const day_names = [_][]const u8{ "mon", "tue", "wed", "thu", "fri", "sat", "sun" };

/// TaskJuggler's week when nothing says otherwise: Monday to Friday, 9 to
/// 12 and 13 to 18
pub const default_week: [7]f64 = .{ 8, 8, 8, 8, 8, 0, 0 };

/// Sets the hours of the days `workinghours` names: `mon - fri 9:00 -
/// 12:00, 13:00 - 18:00`, or `sat, sun off`; false when it is not that
pub fn workingHours(args: []const Token, week: *[7]f64) bool {
    var days: [7]bool = @splat(false);
    var i: usize = 0;
    var any = false;
    while (i < args.len) {
        const from = dayIndex(args[i]) orelse break;
        var to = from;
        i += 1;
        if (i + 1 < args.len and args[i].is(.symbol, "-")) if (dayIndex(args[i + 1])) |t| {
            to = t;
            i += 2;
        };
        var d = from;
        while (true) : (d = (d + 1) % 7) {
            days[d] = true;
            if (d == to) break;
        }
        any = true;
        if (i < args.len and args[i].is(.symbol, ",")) i += 1;
    }
    if (!any or i >= args.len) return false;
    var hours: f64 = 0;
    if (!args[i].is(.word, "off")) {
        while (i + 2 < args.len) {
            const a = minutesOf(args[i]) orelse return false;
            if (!args[i + 1].is(.symbol, "-")) return false;
            const b = minutesOf(args[i + 2]) orelse return false;
            hours += @as(f64, @floatFromInt(@max(b, a) - a)) / 60;
            i += 3;
            if (i < args.len and args[i].is(.symbol, ",")) i += 1 else break;
        }
    }
    for (days, 0..) |on, d| if (on) {
        week[d] = hours;
    };
    return true;
}

fn dayIndex(t: Token) ?usize {
    if (t.kind != .word) return null;
    for (day_names, 0..) |name, i| if (eql(t.text, name)) return i;
    return null;
}

fn minutesOf(t: Token) ?u32 {
    if (t.kind != .time) return null;
    const colon = std.mem.findScalar(u8, t.text, ':') orelse return null;
    const h = std.fmt.parseInt(u32, t.text[0..colon], 10) catch return null;
    const m = std.fmt.parseInt(u32, t.text[colon + 1 ..][0..@min(2, t.text.len - colon - 1)], 10) catch return null;
    return h * 60 + m;
}

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

const testing = std.testing;

fn tok(kind: lex.Kind, text: []const u8) Token {
    return .{ .kind = kind, .text = text, .line = 1 };
}

test "an interval's end is the first moment after it" {
    const march = day.parse("2027-03-01").?;
    const r = interval(&.{ tok(.date, "2027-03-01"), tok(.symbol, "-"), tok(.date, "2027-03-06") }).?;
    try testing.expectEqual(march, r.range.first);
    try testing.expectEqual(march + 4, r.range.last);
    try testing.expectEqual(march + 5, interval(&.{ tok(.date, "2027-03-01"), tok(.symbol, "-"), tok(.date, "2027-03-06-17:00") }).?.range.last);
    try testing.expectEqual(march + 2, interval(&.{ tok(.date, "2027-03-01"), tok(.symbol, "+"), tok(.amount, "3d") }).?.range.last);
    try testing.expectEqual(march, interval(&.{tok(.date, "2027-03-01")}).?.range.last);
}

test "working hours: days and ranges of days, hours or off" {
    var week = default_week;
    try testing.expect(workingHours(&.{ tok(.word, "mon"), tok(.symbol, "-"), tok(.word, "thu"), tok(.time, "9:00"), tok(.symbol, "-"), tok(.time, "12:00"), tok(.symbol, ","), tok(.time, "13:00"), tok(.symbol, "-"), tok(.time, "16:30") }, &week));
    try testing.expectEqual(@as(f64, 6.5), week[0]);
    try testing.expectEqual(@as(f64, 8), week[4]);
    try testing.expect(workingHours(&.{ tok(.word, "fri"), tok(.symbol, ","), tok(.word, "sat"), tok(.word, "off") }, &week));
    try testing.expectEqual(@as(f64, 0), week[4]);
    try testing.expect(!workingHours(&.{tok(.word, "someday")}, &week));
}
