//! The workbook's `Gantt` (#463): a column a day, or a week for a plan of
//! more than a quarter, its cells filled by conditional formatting between
//! the task's start and end, which are those of `Tasks`, so that the bars
//! move with them.

const std = @import("std");

const day = @import("day.zig");
const schedule = @import("schedule.zig");
const xlsx = @import("../output/xlsx.zig");

const Cell = xlsx.Cell;
const Day = day.Day;

/// The most columns of days or weeks
const most = 260;

pub fn sheet(a: std.mem.Allocator, entries: []const schedule.Entry) !xlsx.Sheet {
    var first: ?Day = null;
    var last: ?Day = null;
    for (entries) |e| {
        const s = e.start orelse continue;
        const f = e.finish orelse continue;
        first = @min(first orelse s, s);
        last = @max(last orelse f, f);
    }
    const weekly = if (first) |f| (last orelse f) - f >= 92 else false;
    const step: Day = if (weekly) 7 else 1;
    const begin = if (first) |f| (if (weekly) day.monday(f) else f) else 0;
    // a margin after the end, for work that moves later
    const span: usize = if (last) |l| @intCast(@divFloor(l - begin, step) + 1) else 0;
    const count: usize = if (first == null) 0 else @min(most, span + @as(usize, if (weekly) 4 else 7));

    var rows: std.ArrayList([]const Cell) = .empty;
    const head = try a.alloc(Cell, 3 + count);
    @memcpy(head[0..3], try xlsx.headings(a, &.{ "ID", "Start", "End" }));
    for (head[3..], 0..) |*c, i| c.* = .{ .value = .{ .date = begin + @as(Day, @intCast(i)) * step }, .style = .month_day };
    try rows.append(a, head);
    for (entries, 0..) |e, i| {
        const r = i + 2;
        const row = try a.alloc(Cell, 3);
        row[0] = .{ .value = .{ .text = e.work.id } };
        row[1] = .{ .value = if (e.start) |s| .{ .date = s } else .{ .text = "" }, .formula = try a.print("IF(Tasks!E{d}=\"\",\"\",Tasks!E{d})", .{ r, r }) };
        row[2] = .{ .value = if (e.finish) |f| .{ .date = f } else .{ .text = "" }, .formula = try a.print("IF(Tasks!F{d}=\"\",\"\",Tasks!F{d})", .{ r, r }) };
        try rows.append(a, row);
    }

    const widths = try a.alloc(f64, 3 + count);
    @memcpy(widths[0..3], &[_]f64{ 16, 11, 11 });
    @memset(widths[3..], 6);
    var conditional: []const xlsx.Conditional = &.{};
    if (count > 0 and entries.len > 0) {
        var buf: [4]u8 = undefined;
        const range = try a.print("D2:{s}{d}", .{ xlsx.column(&buf, 2 + count), entries.len + 1 });
        const rule = if (weekly) "AND(D$1+6>=$B2,D$1<=$C2)" else "AND(D$1>=$B2,D$1<=$C2)";
        conditional = try a.dupe(xlsx.Conditional, &.{.{ .range = range, .formula = rule }});
    }
    return .{ .name = "Gantt", .rows = rows.items, .widths = widths, .conditional = conditional };
}
