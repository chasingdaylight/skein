//! The schedule at times of day (#472): work starts in the slot after
//! what it follows, effort is rounded to the nearest slot, and lags and
//! spans count working time.

// req: planning.tj.time
const std = @import("std");
const testing = std.testing;

const Clock = @import("../Clock.zig");
const Item = @import("../../graph/Item.zig");
const Resources = @import("../Resources.zig");
const Work = @import("../Work.zig");
const amount = @import("../amount.zig");
const day = @import("../day.zig");
const schedule = @import("../schedule.zig");

const week: [7]bool = .{ true, true, true, true, true, false, false };
const monday = day.parse("2027-03-01").?;
const item: Item = .{ .id = "t", .type_name = "task", .file = "plan.md", .line = 1 };

fn hours(h: f64) amount.Amount {
    return .{ .value = h, .unit = .h };
}

fn hm(d: day.Day, h: u32, m: u32) Clock.Moment {
    return Clock.at(d, h * 60 + m);
}

fn plan(a: std.mem.Allocator, works: []const Work) ![]schedule.Entry {
    const resources = try a.create(Resources);
    resources.* = .{
        .calendar = .{ .workdays = week },
        .people = &.{
            .{ .handle = "ann", .calendar = .{ .workdays = week } },
            .{ .handle = "ben", .calendar = .{ .workdays = week } },
            .{ .handle = "cy", .calendar = .{ .workdays = week } },
        },
    };
    return schedule.compute(a, works, resources, .{ .start = monday });
}

test "what follows starts in the slot after it, the same day when there is time" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const e = try plan(arena.allocator(), &.{
        .{ .item = &item, .id = "a", .estimate = hours(3), .assignees = &.{"ann"} },
        .{ .item = &item, .id = "b", .estimate = hours(4), .assignees = &.{"ben"}, .after = &.{"a"} },
        .{ .item = &item, .id = "c", .estimate = hours(3), .assignees = &.{"ann"}, .after = &.{"b"} },
    });
    try testing.expectEqual(hm(monday, 9, 0), e[0].start_at.?);
    try testing.expectEqual(hm(monday, 12, 0), e[0].end_at.?);
    try testing.expectEqual(hm(monday, 12, 0), e[1].start_at.?);
    try testing.expectEqual(hm(monday, 16, 0), e[1].end_at.?);
    // one hour left on Monday, two on Tuesday
    try testing.expectEqual(hm(monday, 16, 0), e[2].start_at.?);
    try testing.expectEqual(hm(monday + 1, 11, 0), e[2].end_at.?);
    try testing.expectEqual(monday, e[2].start.?);
    try testing.expectEqual(monday + 1, e[2].finish.?);
}

test "effort to the nearest slot, as tj3 rounds it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const e = try plan(arena.allocator(), &.{
        .{ .item = &item, .id = "a", .estimate = hours(1.4), .assignees = &.{"ann"} },
        .{ .item = &item, .id = "b", .estimate = hours(1.5), .assignees = &.{"ben"} },
    });
    try testing.expectEqual(@as(f64, 1), e[0].hours);
    try testing.expectEqual(@as(f64, 2), e[1].hours);
}

test "a lag and a span count working time from the moment before them" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const e = try plan(arena.allocator(), &.{
        .{ .item = &item, .id = "a", .estimate = hours(4), .assignees = &.{"ann"} },
        // a day's lag after 13:00 on Monday: 13:00 on Tuesday
        .{ .item = &item, .id = "b", .estimate = hours(2), .assignees = &.{"ben"}, .after = &.{"a"}, .lag = .days(1) },
        // a span of a working day from 13:00 on Friday: to 13:00 on Monday
        .{ .item = &item, .id = "c", .estimate = hours(36), .assignees = &.{"cy"} },
        .{ .item = &item, .id = "d", .duration = .days(1), .after = &.{"c"} },
        // a milestone when what it follows ends
        .{ .item = &item, .id = "e", .duration = .days(0), .after = &.{"b"} },
    });
    try testing.expectEqual(hm(monday + 1, 13, 0), e[1].start_at.?);
    try testing.expectEqual(hm(monday + 4, 13, 0), e[2].end_at.?);
    try testing.expectEqual(hm(monday + 4, 13, 0), e[3].start_at.?);
    try testing.expectEqual(hm(monday + 7, 13, 0), e[3].end_at.?);
    try testing.expectEqual(monday + 7, e[3].finish.?);
    try testing.expectEqual(hm(monday + 1, 15, 0), e[4].start_at.?);
    try testing.expectEqual(monday + 1, e[4].finish.?);
}

test "late work ends where what follows starts, or with its finish; slack in working time" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const e = try plan(arena.allocator(), &.{
        .{ .item = &item, .id = "a", .estimate = hours(3), .assignees = &.{"ann"} },
        .{ .item = &item, .id = "b", .estimate = hours(4), .assignees = &.{"ben"}, .after = &.{ "a", "m" } },
        .{ .item = &item, .id = "l", .estimate = hours(2), .assignees = &.{"ann"}, .written_mode = "late", .finish = monday + 1 },
        .{ .item = &item, .id = "m", .estimate = hours(3), .assignees = &.{"cy"}, .written_mode = "late" },
    });
    // b starts when a ends, at 12:00; m, late, ends then
    try testing.expectEqual(hm(monday, 12, 0), e[1].start_at.?);
    try testing.expectEqual(hm(monday, 9, 0), e[3].start_at.?);
    try testing.expectEqual(hm(monday, 12, 0), e[3].end_at.?);
    // l ends at the end of its finish day
    try testing.expectEqual(hm(monday + 1, 15, 0), e[2].start_at.?);
    try testing.expectEqual(hm(monday + 1, 17, 0), e[2].end_at.?);
    // a can end as late as b can start, at 13:00 on Tuesday: nine working
    // hours, a working day to the nearest
    try testing.expectEqual(@as(?u32, 1), e[0].slack);
    try testing.expect(e[2].critical());
}
