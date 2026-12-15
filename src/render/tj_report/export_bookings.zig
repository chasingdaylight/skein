//! What an `export` writes of times (#607): the schedule's bookings as
//! exact intervals, by their slots, a week's working hours, and moments.

const std = @import("std");

const Data = @import("Data.zig");
const columns = @import("columns.zig");
const day = @import("../../planning/day.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const values = @import("../../taskjuggler/values.zig");

const Error = Data.Error;

/// A run of booked slots: who, to what, from when, for how many minutes
pub const Run = struct { task: usize, resource: usize, from: i64, minutes: i64 };

/// `booking` lines of the task `task` (by resource) or of the resource
/// `resource` (by task), in the report's period
pub fn write(d: *const Data, rep: *const report_model.Report, out: *std.ArrayList(u8), task: ?usize, resource: ?usize, indent: []const u8) Error!void {
    const a = d.arena;
    const list = try runs(d, rep, task, resource);
    // one line for each of the other kind, in the order first met
    var done = try a.alloc(bool, list.len);
    @memset(done, false);
    for (list, 0..) |first, k| {
        if (done[k]) continue;
        const other = if (task != null) first.resource else first.task;
        var parts: std.ArrayList([]const u8) = .empty;
        for (list[k..], k..) |r, j| {
            if ((if (task != null) r.resource else r.task) != other) continue;
            done[j] = true;
            try parts.append(a, try a.print("{s} +{s}", .{ try moment(a, r.from), try length(a, r.minutes) }));
        }
        const id = if (task != null) d.model.resources[other].id else d.model.tasks[other].id;
        try out.print(a, "{s}booking {s} {s}\n", .{ indent, id, try std.mem.join(a, ", ", parts.items) });
    }
}

/// The runs of booked slots of the task `task` and the resource `resource`
/// (each null for any) in the report's period, by time
pub fn runs(d: *const Data, rep: *const report_model.Report, task: ?usize, resource: ?usize) Error![]const Run {
    const plan = d.plan orelse return &.{};
    const slot: i64 = @intFromFloat(@round(plan.slot_hours * 60));
    const period = columns.period(rep);
    var out: std.ArrayList(Run) = .empty;
    for (plan.bookings) |b| {
        const t = d.task_of_work[b.work] orelse continue;
        const r = d.resource_of_person[b.person] orelse continue;
        if (task) |x| if (x != t) continue;
        if (resource) |x| if (x != r) continue;
        if (period) |p| if (b.on < p.first or b.on > p.last) continue;
        const sorted = try d.arena.dupe(u16, b.at);
        std.mem.sort(u16, sorted, {}, std.sort.asc(u16));
        var k: usize = 0;
        while (k < sorted.len) {
            var end = k + 1;
            while (end < sorted.len and sorted[end] == sorted[end - 1] + 1) end += 1;
            const from = @as(i64, b.on) * 24 * 60 + @as(i64, sorted[k]) * slot;
            try out.append(d.arena, .{ .task = t, .resource = r, .from = from, .minutes = @as(i64, @intCast(end - k)) * slot });
            k = end;
        }
    }
    std.mem.sort(Run, out.items, {}, struct {
        fn lt(_: void, x: Run, y: Run) bool {
            return x.from < y.from;
        }
    }.lt);
    return out.items;
}

/// `2027-03-01-09:00`
pub fn moment(a: std.mem.Allocator, minutes: i64) Error![]const u8 {
    const of_day: i64 = @mod(minutes, 24 * 60);
    const d: day.Day = @intCast(@divFloor(minutes, 24 * 60));
    return a.print("{s}-{d:0>2}:{d:0>2}", .{ &day.format(d), @as(u32, @intCast(@divFloor(of_day, 60))), @as(u32, @intCast(@mod(of_day, 60))) });
}

/// `4h`, else `90min`
fn length(a: std.mem.Allocator, minutes: i64) Error![]const u8 {
    if (@mod(minutes, 60) == 0) return a.print("{d}h", .{@divExact(minutes, 60)});
    return a.print("{d}min", .{minutes});
}

/// `workinghours` lines of the week, a day to a line
pub fn week(a: std.mem.Allocator, out: *std.ArrayList(u8), w: *const values.Week, indent: []const u8) Error!void {
    const names = [_][]const u8{ "mon", "tue", "wed", "thu", "fri", "sat", "sun" };
    for (w.days, names) |spans, name| {
        if (spans.len == 0) {
            try out.print(a, "{s}workinghours {s} off\n", .{ indent, name });
            continue;
        }
        var parts: std.ArrayList([]const u8) = .empty;
        for (spans) |s| try parts.append(a, try a.print("{d}:{d:0>2} - {d}:{d:0>2}", .{ s.from / 60, s.from % 60, s.to / 60, s.to % 60 }));
        try out.print(a, "{s}workinghours {s} {s}\n", .{ indent, name, try std.mem.join(a, ", ", parts.items) });
    }
}
