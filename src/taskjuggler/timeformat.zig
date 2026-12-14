//! TaskJuggler's times as text (#471): the default format of dates, and
//! the strftime directives of `timeformat`, with tj3's `%Q` for the
//! quarter (the fourth reading on #457, question 8).

// cspell:ignore strftime

const std = @import("std");
const Allocator = std.mem.Allocator;

const day = @import("../planning/day.zig");
const Token = @import("Token.zig");

/// Seconds since 1970-01-01 00:00 UTC
pub const Seconds = i64;

const month_names = [_][]const u8{ "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" };
const day_names = [_][]const u8{ "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" };

/// The moment a date names; one written with no zone is taken in `zone`, in minutes east of UTC
pub fn seconds(d: Token.Date, zone: i16) Seconds {
    const days: Seconds = day.fromCivil(d.year, d.month, d.day);
    const offset: Seconds = d.zone orelse zone;
    return days * 86400 + @as(Seconds, d.hour) * 3600 + @as(Seconds, d.minute) * 60 + d.second - offset * 60;
}

/// tj3's default: `2027-03-01-09:00-+0000`, the seconds only when not zero
pub fn default(arena: Allocator, at: Seconds, zone: i16) Allocator.Error![]const u8 {
    return format(arena, if (@mod(at, 60) == 0) "%Y-%m-%d-%H:%M-%z" else "%Y-%m-%d-%H:%M:%S-%z", at, zone);
}

/// `at` in `zone` as `fmt` says; a directive Skein does not know is written as it is
pub fn format(arena: Allocator, fmt: []const u8, at: Seconds, zone: i16) Allocator.Error![]const u8 {
    const local = at + @as(Seconds, zone) * 60;
    const d: day.Day = @intCast(@divFloor(local, 86400));
    const s: u32 = @intCast(@mod(local, 86400));
    const c = day.civil(d);
    const hour = s / 3600;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < fmt.len) : (i += 1) {
        if (fmt[i] != '%' or i + 1 == fmt.len) {
            try out.append(arena, fmt[i]);
            continue;
        }
        i += 1;
        switch (fmt[i]) {
            'Y' => try out.print(arena, "{d:0>4}", .{@as(u32, @intCast(c.year))}),
            'y' => try out.print(arena, "{d:0>2}", .{@as(u32, @intCast(@mod(c.year, 100)))}),
            'm' => try out.print(arena, "{d:0>2}", .{c.month}),
            'd' => try out.print(arena, "{d:0>2}", .{c.day}),
            'e' => try out.print(arena, "{d: >2}", .{c.day}),
            'j' => try out.print(arena, "{d:0>3}", .{@as(u32, @intCast(d - day.fromCivil(c.year, 1, 1) + 1))}),
            'H' => try out.print(arena, "{d:0>2}", .{hour}),
            'I' => try out.print(arena, "{d:0>2}", .{if (hour % 12 == 0) 12 else hour % 12}),
            'M' => try out.print(arena, "{d:0>2}", .{s / 60 % 60}),
            'S' => try out.print(arena, "{d:0>2}", .{s % 60}),
            'p' => try out.appendSlice(arena, if (hour < 12) "AM" else "PM"),
            'B' => try out.appendSlice(arena, month_names[c.month - 1]),
            'b', 'h' => try out.appendSlice(arena, month_names[c.month - 1][0..3]),
            'A' => try out.appendSlice(arena, day_names[day.weekday(d)]),
            'a' => try out.appendSlice(arena, day_names[day.weekday(d)][0..3]),
            'u' => try out.print(arena, "{d}", .{@as(u32, day.weekday(d)) + 1}),
            'w' => try out.print(arena, "{d}", .{(@as(u32, day.weekday(d)) + 1) % 7}),
            'Q' => try out.print(arena, "{d}", .{(c.month - 1) / 3 + 1}),
            'z' => {
                const east = zone >= 0;
                const m: u32 = @abs(zone);
                try out.print(arena, "{s}{d:0>2}{d:0>2}", .{ if (east) "+" else "-", m / 60, m % 60 });
            },
            '%' => try out.append(arena, '%'),
            else => try out.appendSlice(arena, fmt[i - 1 .. i + 1]),
        }
    }
    return out.items;
}

test {
    _ = @import("_test/timeformat.zig");
}
