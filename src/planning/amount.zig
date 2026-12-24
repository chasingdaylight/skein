//! An amount of working time, as a planning role holds it: a number of
//! days (`5`), or a number with a unit: minutes (`30min`), hours (`6h`),
//! days (`2.5d`) or weeks (`1w`). A day is the hours of the calendar's
//! working day, and a week its working days.

const std = @import("std");

const Calendar = @import("Calendar.zig");

pub const Unit = enum { min, h, d, w };

pub const Amount = struct {
    value: f64,
    unit: Unit = .d,

    pub const none: Amount = .{ .value = 0 };

    pub fn days(n: u32) Amount {
        return .{ .value = @floatFromInt(n) };
    }

    pub fn isZero(self: Amount) bool {
        return self.value == 0;
    }

    /// In hours of work
    pub fn hours(self: Amount, calendar: *const Calendar) f64 {
        return switch (self.unit) {
            .min => self.value / 60.0,
            .h => self.value,
            .d => self.value * calendar.hours,
            .w => self.value * calendar.hours * @as(f64, @floatFromInt(calendar.weekDays())),
        };
    }

    /// In working days, with parts of one
    pub fn inDays(self: Amount, calendar: *const Calendar) f64 {
        return switch (self.unit) {
            .d => self.value,
            .w => self.value * @as(f64, @floatFromInt(calendar.weekDays())),
            .min, .h => if (calendar.hours > 0) self.hours(calendar) / calendar.hours else 0,
        };
    }

    /// In whole working days, a day begun counted whole
    pub fn wholeDays(self: Amount, calendar: *const Calendar) u32 {
        return @intFromFloat(@ceil(self.inDays(calendar) - 1e-9));
    }

    /// In whole working days, up, with its sign: a lead of 2.5 days is -2
    pub fn signedDays(self: Amount, calendar: *const Calendar) i32 {
        return @intFromFloat(@ceil(self.inDays(calendar) - 1e-9));
    }

    /// Whether it is a whole number of working days
    pub fn isWholeDays(self: Amount, calendar: *const Calendar) bool {
        const d = self.inDays(calendar);
        return @abs(d - @round(d)) < 1e-9;
    }
};

/// What the units are, for a message
pub const expected = "a number of days, or a number with a unit: 30min, 6h, 2.5d, 1w";

/// The amount `text` writes, which may be negative (`-2d`, a lead, #461);
/// null when it writes none
pub fn parseSigned(text: []const u8) ?Amount {
    const t = std.mem.trim(u8, text, " ");
    if (t.len == 0 or t[0] != '-') return parse(t);
    if (t.len == 1 or !std.ascii.isDigit(t[1])) return null;
    const a = parse(t[1..]) orelse return null;
    return .{ .value = -a.value, .unit = a.unit };
}

/// The amount `text` writes; null when it writes none
pub fn parse(text: []const u8) ?Amount {
    const t = std.mem.trim(u8, text, " ");
    var end: usize = 0;
    while (end < t.len and (std.ascii.isDigit(t[end]) or t[end] == '.')) end += 1;
    if (end == 0) return null;
    const value = std.fmt.parseFloat(f64, t[0..end]) catch return null;
    if (!std.math.isFinite(value) or value > 1e6) return null;
    const unit = t[end..];
    if (unit.len == 0) return .{ .value = value };
    return .{ .value = value, .unit = std.meta.stringToEnum(Unit, unit) orelse return null };
}

const testing = std.testing;

// req: planning.amounts
test "amounts: days by default, and minutes, hours, days and weeks of the calendar" {
    const week: Calendar = .{ .workdays = .{ true, true, true, true, true, false, false }, .hours = 8 };
    try testing.expectEqual(40, (parse("5") orelse return error.TestUnexpectedNull).hours(&week));
    try testing.expectEqual(6, (parse("6h") orelse return error.TestUnexpectedNull).hours(&week));
    try testing.expectEqual(0.5, (parse("30min") orelse return error.TestUnexpectedNull).hours(&week));
    try testing.expectEqual(20, (parse("2.5d") orelse return error.TestUnexpectedNull).hours(&week));
    try testing.expectEqual(40, (parse("1w") orelse return error.TestUnexpectedNull).hours(&week));
    try testing.expectEqual(5, (parse("1w") orelse return error.TestUnexpectedNull).wholeDays(&week));
    try testing.expectEqual(3, (parse("2.5d") orelse return error.TestUnexpectedNull).wholeDays(&week));
    try testing.expectEqual(1, (parse("6h") orelse return error.TestUnexpectedNull).wholeDays(&week));
    try testing.expectEqual(2, (parse("12h") orelse return error.TestUnexpectedNull).wholeDays(&week));
    try testing.expect((parse("2d") orelse return error.TestUnexpectedNull).isWholeDays(&week));
    try testing.expect(!(parse("6h") orelse return error.TestUnexpectedNull).isWholeDays(&week));
    try testing.expect((parse("0") orelse return error.TestUnexpectedNull).isZero());
    // a calendar that counts every day has weeks of seven
    try testing.expectEqual(7, (parse("1w") orelse return error.TestUnexpectedNull).wholeDays(&Calendar.every_day));
    for ([_][]const u8{ "", "h", "-1", "5 days", "1e3", "2x", "soon" }) |bad| try testing.expect(parse(bad) == null);
}

// req: planning.amounts
test "amounts: a lag may be negative, a lead" {
    const week: Calendar = .{ .workdays = .{ true, true, true, true, true, false, false }, .hours = 8 };
    try testing.expectEqual(-16, (parseSigned("-2d") orelse return error.TestUnexpectedNull).hours(&week));
    try testing.expectEqual(-2, (parseSigned("-2.5d") orelse return error.TestUnexpectedNull).signedDays(&week));
    try testing.expectEqual(3, (parseSigned("2.5d") orelse return error.TestUnexpectedNull).signedDays(&week));
    try testing.expectEqual(-5, (parseSigned(" -1w ") orelse return error.TestUnexpectedNull).signedDays(&week));
    for ([_][]const u8{ "-", "--1", "- 1", "-h" }) |bad| try testing.expect(parseSigned(bad) == null);
}
