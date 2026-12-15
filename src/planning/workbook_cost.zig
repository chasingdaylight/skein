//! The workbook's `People` and `Cost` (#463): each person's rate, and each
//! booking's hours at the rate looked up by its person, so that changing a
//! rate or hours changes the cost of the task and the total.

const std = @import("std");

const Resources = @import("Resources.zig");
const schedule = @import("schedule.zig");
const xlsx = @import("../output/xlsx.zig");

const Cell = xlsx.Cell;

/// The last row of `Cost` that holds a booking: its rows begin at 2
pub fn lastRow(entries: []const schedule.Entry) usize {
    var n: usize = 0;
    for (entries) |e| n += e.booked.len;
    return n + 1;
}

/// The cost of a task, the column `Cost` of `Tasks`: the sum of its bookings
pub fn taskCell(a: std.mem.Allocator, entries: []const schedule.Entry, resources: *const Resources, e: *const schedule.Entry, r: usize) !Cell {
    var sum: f64 = 0;
    for (e.booked) |s| sum += s.hours * rateOf(resources, s.handle);
    const last = @max(2, lastRow(entries));
    return .{ .value = .{ .number = sum }, .formula = try a.print("SUMIF(Cost!$A$2:$A${d},A{d},Cost!$E$2:$E${d})", .{ last, r, last }) };
}

fn rateOf(resources: *const Resources, handle: []const u8) f64 {
    const p = resources.person(handle) orelse return 0;
    return p.rate orelse 0;
}

pub fn people(a: std.mem.Allocator, resources: *const Resources) ![]const []const Cell {
    var rows: std.ArrayList([]const Cell) = .empty;
    const rate = if (resources.currency.len > 0) try a.print("Rate ({s} an hour)", .{resources.currency}) else "Rate (an hour)";
    try rows.append(a, try xlsx.headings(a, &.{ "Handle", "Name", rate }));
    for (resources.people) |p| {
        const row = try a.alloc(Cell, 3);
        @memset(row, .{});
        row[0] = .{ .value = .{ .text = p.handle } };
        row[1] = .{ .value = .{ .text = p.name } };
        if (p.rate) |x| row[2] = .{ .value = .{ .number = x } };
        try rows.append(a, row);
    }
    return rows.items;
}

pub fn cost(a: std.mem.Allocator, entries: []const schedule.Entry, resources: *const Resources) ![]const []const Cell {
    var rows: std.ArrayList([]const Cell) = .empty;
    try rows.append(a, try xlsx.headings(a, &.{ "Task", "Person", "Hours", "Rate", "Cost" }));
    const people_last = @max(2, resources.people.len + 1);
    var total: f64 = 0;
    for (entries) |e| for (e.booked) |s| {
        const r = rows.items.len + 1;
        const rate = rateOf(resources, s.handle);
        total += s.hours * rate;
        const row = try a.alloc(Cell, 5);
        row[0] = .{ .value = .{ .text = e.work.id } };
        row[1] = .{ .value = .{ .text = s.handle } };
        row[2] = .{ .value = .{ .number = s.hours } };
        row[3] = .{ .value = .{ .number = rate }, .formula = try a.print("IFERROR(INDEX(People!$C$2:$C${d},MATCH(B{d},People!$A$2:$A${d},0)),0)", .{ people_last, r, people_last }) };
        row[4] = .{ .value = .{ .number = s.hours * rate }, .formula = try a.print("C{d}*D{d}", .{ r, r }) };
        try rows.append(a, row);
    };
    const row = try a.alloc(Cell, 5);
    @memset(row, .{});
    row[0] = .{ .value = .{ .text = "Total" }, .style = .bold };
    row[4] = .{ .value = .{ .number = total }, .formula = try a.print("SUM(E2:E{d})", .{@max(2, rows.items.len)}), .style = .bold };
    try rows.append(a, row);
    return rows.items;
}
