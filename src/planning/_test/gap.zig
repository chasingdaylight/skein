//! What a link waits: lags and gaps, and leads, the negative ones (#461).

// req: planning.amounts, planning.link-roles
const std = @import("std");
const testing = std.testing;

const Calendar = @import("../Calendar.zig");
const Clock = @import("../Clock.zig");
const Gap = @import("../Gap.zig");
const amount = @import("../amount.zig");
const day = @import("../day.zig");

const week: Calendar = .{ .workdays = .{ true, true, true, true, true, false, false }, .hours = 8 };
const monday = day.parse("2027-03-01") orelse @compileError("not a date");
const friday = monday + 4;
const c: Clock = .{};

fn hm(d: day.Day, h: u32) Clock.Moment {
    return Clock.at(d, h * 60);
}

fn lag(text: []const u8) !Gap {
    return .{ .lag = amount.parseSigned(text) orelse return error.TestUnexpectedNull };
}

test "gaps: none waits nothing; a lag waits working time, a lead goes back by it" {
    const end = hm(friday, 17);
    try testing.expectEqual(end, (Gap{}).after(c, &week, end));
    try testing.expectEqual(hm(monday + 8, 17), (try lag("2d")).after(c, &week, end));
    try testing.expectEqual(hm(friday - 1, 9), (try lag("-2d")).after(c, &week, end));
    try testing.expectEqual(hm(friday, 13), (try lag("-4h")).after(c, &week, end));
    try testing.expect((try lag("-2d")).isLead());
    try testing.expect(!(try lag("2d")).isLead());
}

test "gaps: backward, each the inverse of forward" {
    for ([_][]const u8{ "2d", "-2d", "-4h", "3h" }) |text| {
        const g = try lag(text);
        const end = hm(friday, 13);
        try testing.expectEqual(end, g.before(c, &week, g.after(c, &week, end)));
    }
}

test "gaps: of calendar time, and both, the later counting" {
    const end = hm(friday, 17);
    const back: Gap = .{ .gap = -24 * 60 };
    try testing.expectEqual(hm(friday - 1, 17), back.after(c, &week, end));
    try testing.expect(back.isLead());
    // a lead of two working days and of one calendar day: the later
    const both: Gap = .{ .lag = (amount.parseSigned("-2d") orelse return error.TestUnexpectedNull), .gap = -24 * 60 };
    try testing.expectEqual(hm(friday - 1, 17), both.after(c, &week, end));
    try testing.expectEqual(end, both.before(c, &week, hm(friday - 1, 17)));
}

test "gaps: on days, for links to a start or a finish" {
    try testing.expectEqual(monday + 8, (try lag("2d")).onDay(&week, friday));
    try testing.expectEqual(friday - 2, (try lag("-2d")).onDay(&week, friday));
    // a lead of part of a day moves no day
    try testing.expectEqual(friday, (try lag("-4h")).onDay(&week, friday));
    try testing.expectEqual(friday - 1, (Gap{ .gap = -24 * 60 }).onDay(&week, friday));
    try testing.expectEqual(friday, (Gap{}).onDay(&week, friday));
}
