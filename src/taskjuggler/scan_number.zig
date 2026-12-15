//! Dates, times and numbers as tj3 reads them (#471; the second reading on
//! #457, question 7), the first form that fits: a date
//! `YYYY-M-D[-h:m[:s][-[+-]hhmm]]`, a time `h:mm`, a float `[digits].digits`,
//! an integer. `5d` is the integer 5 and the ID `d`.

const std = @import("std");

const Scanner = @import("Scanner.zig");
const Source = @import("Source.zig");
const Token = @import("Token.zig");

const Error = Scanner.Error;

/// A date, a time or a number at the next token; null when none starts there
pub fn token(s: *Scanner) Error!?Token {
    const first = s.source.peekAt(0) orelse return null;
    if (!std.ascii.isDigit(first) and first != '.') return null;
    const at = s.source.here();
    const call = s.source.current();
    var t: Token = .{ .kind = .integer, .text = "", .at = at, .call = call };
    var c: Cursor = .{ .src = &s.source };
    if (c.date()) |d| {
        t.kind = .date;
        t.text = try s.take(c.n);
        t.value = .{ .date = try checkDate(s, t, d) };
        return t;
    }
    c = .{ .src = &s.source };
    if (c.digits(1, 2) and c.char(':') and c.digits(2, 2)) {
        t.kind = .time;
        t.text = try s.take(c.n);
        t.value = .{ .time = try checkTime(s, t) };
        return t;
    }
    c = .{ .src = &s.source };
    _ = c.digits(0, std.math.maxInt(usize));
    if (c.char('.') and c.digits(1, std.math.maxInt(usize))) {
        t.kind = .float;
        t.text = try s.take(c.n);
        t.value = .{ .float = std.fmt.parseFloat(f64, t.text) catch unreachable };
        return t;
    }
    c = .{ .src = &s.source };
    if (!c.digits(1, std.math.maxInt(usize))) return null;
    t.text = try s.take(c.n);
    t.value = .{ .integer = std.fmt.parseInt(i64, t.text, 10) catch blk: {
        try s.report(.@"error", "skein_integer_range", at, call, "the integer {s} is too large", .{t.text});
        break :blk 0;
    } };
    return t;
}

/// Where each part of a date is, from the date's first character
const Parts = struct {
    year: [2]usize,
    month: [2]usize,
    day: [2]usize,
    hour: ?[2]usize = null,
    minute: ?[2]usize = null,
    second: ?[2]usize = null,
    zone: ?[2]usize = null,
};

const Cursor = struct {
    src: *const Source,
    n: usize = 0,

    fn char(self: *Cursor, c: u8) bool {
        if (self.src.peekAt(self.n) != c) return false;
        self.n += 1;
        return true;
    }

    /// From `min` to `max` digits, as many as there are
    fn digits(self: *Cursor, min: usize, max: usize) bool {
        var k: usize = 0;
        while (k < max and std.ascii.isDigit(self.src.peekAt(self.n + k) orelse 0)) k += 1;
        if (k < min) return false;
        self.n += k;
        return true;
    }

    fn part(self: *Cursor, min: usize, max: usize) ?[2]usize {
        const start = self.n;
        return if (self.digits(min, max)) .{ start, self.n } else null;
    }

    fn date(self: *Cursor) ?Parts {
        const year = self.part(4, 4) orelse return null;
        if (!self.char('-')) return null;
        const month = self.part(1, 2) orelse return null;
        if (!self.char('-')) return null;
        var p: Parts = .{ .year = year, .month = month, .day = self.part(1, 2) orelse return null };
        var t = self.*;
        if (!t.char('-')) return p;
        const hour = t.part(1, 2) orelse return p;
        if (!t.char(':')) return p;
        const minute = t.part(1, 2) orelse return p;
        p.hour = hour;
        p.minute = minute;
        self.* = t;
        var u = t;
        if (u.char(':')) if (u.part(1, 2)) |second| {
            p.second = second;
            t = u;
            self.* = t;
        };
        if (t.char('-')) {
            const start = t.n;
            if (t.src.peekAt(t.n) == '+' or t.src.peekAt(t.n) == '-') t.n += 1;
            if (t.digits(4, 4)) {
                p.zone = .{ start, t.n };
                self.* = t;
            }
        }
        return p;
    }
};

/// A date's parts, checked as tj3 checks them; the day too, which tj3 leaves unchecked
fn checkDate(s: *Scanner, t: Token, p: Parts) Error!Token.Date {
    const num = struct {
        fn of(text: []const u8, r: [2]usize) u16 {
            return std.fmt.parseInt(u16, text[r[0]..r[1]], 10) catch unreachable;
        }
    }.of;
    var d: Token.Date = .{ .year = num(t.text, p.year), .month = @intCast(num(t.text, p.month)), .day = @intCast(num(t.text, p.day)) };
    if (p.hour) |h| d.hour = @intCast(num(t.text, h));
    if (p.minute) |m| d.minute = @intCast(num(t.text, m));
    if (p.second) |x| d.second = @intCast(num(t.text, x));
    const problem: ?[]const u8 = if (d.year < 1970 or d.year > 2035)
        "the year must be from 1970 to 2035"
    else if (d.month < 1 or d.month > 12)
        "the month must be from 1 to 12"
    else if (d.day < 1 or d.day > daysIn(d.year, d.month))
        "the month has no such day"
    else if (d.hour > 23)
        "the hour must be from 0 to 23"
    else if (d.minute > 59)
        "the minute must be from 0 to 59"
    else if (d.second > 59)
        "the second must be from 0 to 59"
    else
        null;
    if (problem) |why| try s.report(.@"error", "time_error", t.at, t.call, "{s}: {s}", .{ t.text, why });
    if (p.zone) |z| {
        const text = t.text[z[0]..z[1]];
        const hhmm = std.fmt.parseInt(i16, text, 10) catch unreachable;
        if (text.len != 5)
            try s.report(.@"error", "time_error", t.at, t.call, "{s}: the time zone starts with + or -, so one behind UTC is written --0500", .{t.text})
        else if (hhmm < -1200 or hhmm > 1400)
            try s.report(.@"error", "time_error", t.at, t.call, "{s}: the time zone must be from -1200 to +1400", .{t.text})
        else {
            const abs: i16 = @intCast(@abs(hhmm));
            const minutes = @divFloor(abs, 100) * 60 + @mod(abs, 100);
            d.zone = if (hhmm < 0) -minutes else minutes;
        }
    }
    return d;
}

/// A time's seconds from midnight; `24:00` is the end of the day
fn checkTime(s: *Scanner, t: Token) Error!u32 {
    // zwanzig-disable-next-line optional-unwrap -- a time token holds a colon
    const colon = std.mem.findScalar(u8, t.text, ':').?;
    const h = std.fmt.parseInt(u32, t.text[0..colon], 10) catch unreachable;
    const m = std.fmt.parseInt(u32, t.text[colon + 1 ..], 10) catch unreachable;
    if (h > 24) {
        try s.report(.@"error", "time_bad_hour", t.at, t.call, "{s}: the hour must be from 0 to 24", .{t.text});
    } else if (h == 24 and m != 0) {
        try s.report(.@"error", "time_bad_time", t.at, t.call, "{s}: no time of day comes after 24:00", .{t.text});
    } else if (m > 59) {
        try s.report(.warning, "skein_time_minutes", t.at, t.call, "{s}: the minutes are over 59; tj3 reads them as minutes after the hour, as Skein does", .{t.text});
    }
    return h * 3600 + m * 60;
}

fn daysIn(year: u16, month: u8) u8 {
    return switch (month) {
        2 => if (year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)) 29 else 28,
        4, 6, 9, 11 => 30,
        else => 31,
    };
}
