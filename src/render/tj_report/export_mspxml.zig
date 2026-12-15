//! An `export` as Microsoft Project XML (#607; `formats mspxml`): the
//! plan as scheduled in Microsoft's Project XML Data Interchange schema,
//! its elements in the schema's order: the tasks its rows show in the
//! order of the breakdown (its sorting ignored), each with its start,
//! finish, working duration, work, completion, note and dependencies;
//! the leaf resources that `hideresource` does not hide; and who is
//! assigned to which task, with the work booked. Skein's own rules until
//! #457 says what tj3 does: resources are written unless hidden; a
//! duration is the project's working hours in the task's span; a rate is
//! a day's over the hours of a day.

const std = @import("std");

const Data = @import("Data.zig");
const bookings = @import("export_bookings.zig");
const columns = @import("columns.zig");
const day = @import("../../planning/day.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const rows = @import("rows.zig");

const Error = Data.Error;
const Report = report_model.Report;

/// The XML of the export `rep`
pub fn write(d: *const Data, rep: *const Report) Error![]const u8 {
    const a = d.arena;
    const m = d.model;
    // the breakdown's order
    var plain = rep.*;
    plain.sorttasks = &.{};
    plain.sortresources = &.{};
    var tasks: std.ArrayList(rows.Row) = .empty;
    for (try rows.of(d, &plain, .task)) |r| if (r.kind == .task) try tasks.append(a, r);
    var people: std.ArrayList(usize) = .empty;
    for (try rows.of(d, &plain, .resource)) |r| if (r.kind == .resource and d.isLeaf(.resource, r.index)) try people.append(a, r.index);

    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<Project xmlns=\"http://schemas.microsoft.com/project\">\n");
    try element(a, &out, 1, "Name", if (m.name.len > 0) m.name else m.id);
    if (m.start) |s| try element(a, &out, 1, "StartDate", try stamp(a, @as(i64, s) * 24 * 60));
    if (m.last) |l| try element(a, &out, 1, "FinishDate", try stamp(a, @as(i64, l + 1) * 24 * 60));
    try element(a, &out, 1, "MinutesPerDay", try a.print("{d:.0}", .{m.hours_a_day * 60}));
    try element(a, &out, 1, "MinutesPerWeek", try a.print("{d:.0}", .{m.hours_a_day * 60 * 5}));

    try out.appendSlice(a, "  <Tasks>\n");
    for (tasks.items, 1..) |r, no| {
        const t = &m.tasks[r.index];
        const container = !d.isLeaf(.task, r.index);
        const wbs = try columns.cell(d, rep, .{ .kind = .task, .i = r.index }, no, "bsi");
        try out.appendSlice(a, "    <Task>\n");
        try element(a, &out, 3, "UID", try a.print("{d}", .{r.index + 1}));
        try element(a, &out, 3, "ID", try a.print("{d}", .{no}));
        try element(a, &out, 3, "Name", t.name);
        try element(a, &out, 3, "WBS", wbs);
        try element(a, &out, 3, "OutlineNumber", wbs);
        try element(a, &out, 3, "OutlineLevel", try a.print("{d}", .{r.level + 1}));
        try element(a, &out, 3, "Priority", try a.print("{d}", .{t.priority orelse 500}));
        const s = d.span(r.index);
        if (s) |x| {
            try element(a, &out, 3, "Start", try stamp(a, x.start));
            try element(a, &out, 3, "Finish", try stamp(a, x.end));
            try element(a, &out, 3, "Duration", try length(a, workingMinutes(d, x.start, x.end)));
            try element(a, &out, 3, "DurationFormat", "7");
        }
        try element(a, &out, 3, "Work", try length(a, @intFromFloat(@round(d.hours(r.index, null, null, null) * 60))));
        try element(a, &out, 3, "Milestone", if (s) |x| (if (x.end <= x.start) "1" else "0") else "0");
        try element(a, &out, 3, "Summary", if (container) "1" else "0");
        if (columns.complete(d, r.index)) |c| try element(a, &out, 3, "PercentComplete", try a.print("{d:.0}", .{c}));
        if (t.note.len > 0) try element(a, &out, 3, "Notes", t.note);
        for (t.depends) |dep| {
            const target = d.indexOf(.task, dep.target) orelse continue;
            try out.appendSlice(a, "      <PredecessorLink>\n");
            try element(a, &out, 4, "PredecessorUID", try a.print("{d}", .{target + 1}));
            // start to start, else finish to start
            try element(a, &out, 4, "Type", if (dep.on_start) "3" else "1");
            if (dep.gap != 0) {
                // tenths of a minute, in working days; a lead is negative
                try element(a, &out, 4, "LinkLag", try a.print("{d:.0}", .{@as(f64, @floatFromInt(dep.gap)) * m.hours_a_day * 600}));
                try element(a, &out, 4, "LagFormat", "7");
            }
            try out.appendSlice(a, "      </PredecessorLink>\n");
        }
        try out.appendSlice(a, "    </Task>\n");
    }
    try out.appendSlice(a, "  </Tasks>\n  <Resources>\n");
    for (people.items, 1..) |i, no| {
        const r = &m.resources[i];
        try out.appendSlice(a, "    <Resource>\n");
        try element(a, &out, 3, "UID", try a.print("{d}", .{i + 1}));
        try element(a, &out, 3, "ID", try a.print("{d}", .{no}));
        try element(a, &out, 3, "Name", r.name);
        // a work resource
        try element(a, &out, 3, "Type", "1");
        if (r.rate orelse m.rate) |x| try element(a, &out, 3, "StandardRate", try a.print("{d:.2}", .{x / m.hours_a_day}));
        try out.appendSlice(a, "    </Resource>\n");
    }
    try out.appendSlice(a, "  </Resources>\n  <Assignments>\n");
    var uid: usize = 0;
    for (tasks.items) |t| {
        if (!d.isLeaf(.task, t.index)) continue;
        for (people.items) |p| {
            const runs = try bookings.runs(d, rep, t.index, p);
            if (runs.len == 0) continue;
            var minutes: i64 = 0;
            for (runs) |x| minutes += x.minutes;
            uid += 1;
            const last = runs[runs.len - 1];
            try out.appendSlice(a, "    <Assignment>\n");
            try element(a, &out, 3, "UID", try a.print("{d}", .{uid}));
            try element(a, &out, 3, "TaskUID", try a.print("{d}", .{t.index + 1}));
            try element(a, &out, 3, "ResourceUID", try a.print("{d}", .{p + 1}));
            try element(a, &out, 3, "Finish", try stamp(a, last.from + last.minutes));
            try element(a, &out, 3, "Start", try stamp(a, runs[0].from));
            try element(a, &out, 3, "Units", "1");
            try element(a, &out, 3, "Work", try length(a, minutes));
            try out.appendSlice(a, "    </Assignment>\n");
        }
    }
    try out.appendSlice(a, "  </Assignments>\n</Project>\n");
    return out.items;
}

/// The project's working minutes from `from` to `to`, its holidays left out
fn workingMinutes(d: *const Data, from: i64, to: i64) i64 {
    var sum: i64 = 0;
    var at: day.Day = @intCast(@divFloor(from, 24 * 60));
    const last: day.Day = @intCast(@divFloor(@max(to, from + 1) - 1, 24 * 60));
    while (at <= last) : (at += 1) {
        const holiday = for (d.model.holidays) |h| {
            if (at >= h.first and at <= h.last) break true;
        } else false;
        if (holiday) continue;
        const midnight = @as(i64, at) * 24 * 60;
        for (d.model.week.days[day.weekday(at)]) |s| {
            const begin = @max(midnight + s.from, from);
            const end = @min(midnight + s.to, to);
            if (end > begin) sum += end - begin;
        }
    }
    return sum;
}

/// `2027-03-01T09:00:00`
fn stamp(a: std.mem.Allocator, minutes: i64) Error![]const u8 {
    const text = try bookings.moment(a, minutes);
    return a.print("{s}T{s}:00", .{ text[0..10], text[11..] });
}

/// `PT16H30M0S`
fn length(a: std.mem.Allocator, minutes: i64) Error![]const u8 {
    return a.print("PT{d}H{d}M0S", .{ @divFloor(minutes, 60), @mod(minutes, 60) });
}

fn element(a: std.mem.Allocator, out: *std.ArrayList(u8), level: usize, name: []const u8, text: []const u8) Error!void {
    for (0..level) |_| try out.appendSlice(a, "  ");
    try out.print(a, "<{s}>", .{name});
    for (text) |c| switch (c) {
        '&' => try out.appendSlice(a, "&amp;"),
        '<' => try out.appendSlice(a, "&lt;"),
        '>' => try out.appendSlice(a, "&gt;"),
        else => try out.append(a, c),
    };
    try out.print(a, "</{s}>\n", .{name});
}
