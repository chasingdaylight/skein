//! TaskJuggler's values in Skein's terms: intervals, amounts, working hours.

// req: planning.tj.import
const std = @import("std");
const testing = std.testing;

const Parser = @import("../grammar/Parser.zig");
const Tree = @import("../grammar/Tree.zig");
const day = @import("../../planning/day.zig");
const values = @import("../values.zig");

/// The nodes of `text`, written in the project header's block or after it
fn nodes(arena: std.mem.Allocator, text: []const u8, in: enum { header, top }) ![]const Tree.Node {
    const source = switch (in) {
        .header => try arena.print("project p \"P\" 2027-03-01 - 2027-06-01 {{\n{s}\n}}\n", .{text}),
        .top => try arena.print("project p \"P\" 2027-03-01 - 2027-06-01\n{s}\n", .{text}),
    };
    const parsed = try Parser.parse(arena, "t.tjp", source, .{});
    try testing.expectEqual(@as(usize, 0), parsed.messages.len);
    return if (in == .header) parsed.nodes[0].values[4].block else parsed.nodes[1..];
}

test "an interval's end is the first moment after it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const march = day.parse("2027-03-01") orelse return error.TestUnexpectedNull;
    const leaves = try nodes(a,
        \\leaves annual 2027-03-01 - 2027-03-06, sick 2027-03-01 - 2027-03-06-17:00,
        \\  special 2027-03-01 + 3d, unpaid 2027-03-01, holiday %{2027-03-01 + 1w} + 1d
    , .top);
    const items = leaves[0].values[0].list;
    const at = struct {
        fn f(item: Tree.Value) !values.Range {
            return values.interval(item.group[2]) orelse return error.TestUnexpectedNull;
        }
    }.f;
    try testing.expectEqual(march, (try at(items[0])).first);
    try testing.expectEqual(march + 4, (try at(items[0])).last);
    try testing.expectEqual(march + 5, (try at(items[1])).last);
    try testing.expectEqual(march + 2, (try at(items[2])).last);
    try testing.expectEqual(march, (try at(items[3])).last);
    try testing.expectEqual(march + 7, (try at(items[4])).first);
}

test "amounts as Skein writes them, in hours, in days of the calendar" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const task = (try nodes(a, "task t \"T\" { effort 2.5d length 3 m duration 6h }", .top))[0].values[2].block;
    try testing.expectEqualStrings("2.5d", (try values.amountText(a, task[0].values[0])) orelse return error.TestUnexpectedNull);
    try testing.expectEqual(@as(?[]const u8, null), try values.amountText(a, task[1].values[0]));
    try testing.expectEqual(@as(?f64, 20), values.hoursOf(task[0].values[0], 8));
    try testing.expectEqual(@as(?day.Day, 90), values.calendarDays(task[1].values[0]));
    try testing.expectEqual(@as(?day.Day, 1), values.calendarDays(task[2].values[0]));
}

test "working hours: days and ranges of days, hours or off" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const given = try nodes(arena.allocator(),
        \\workinghours mon - thu 9:00 - 12:00, 13:00 - 16:30
        \\workinghours fri, sat off
        \\workinghours sun - mon 10:00 - 11:00
    , .header);
    var week = values.default_week;
    try values.workingHours(arena.allocator(), &given[0], &week);
    try testing.expectEqual(@as(f64, 6.5), week.hours(0));
    try testing.expectEqual(@as(f64, 8), week.hours(4));
    try values.workingHours(arena.allocator(), &given[1], &week);
    try testing.expectEqual(@as(f64, 0), week.hours(4));
    try values.workingHours(arena.allocator(), &given[2], &week);
    try testing.expectEqual(@as(f64, 1), week.hours(6));
    try testing.expectEqual(@as(f64, 1), week.hours(0));
}
