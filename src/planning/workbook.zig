//! The plan as a workbook whose dates are formulas (#463), for
//! `skein export xlsx` and `[schedule] also`: `Tasks`, `Links`, `Calendar`,
//! `Gantt`, `People` and `Cost` where the plan has people, and `Earned
//! value` against a baseline. Each link gives
//! the first day it lets its task start; a float task starts on the latest
//! of its links' and its parents' links', and ends after its length. Work
//! that ends within a day (`Ends at`) lets what follows start that day,
//! and work of calendar time starts on the day what it follows ends.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Gap = @import("Gap.zig");
const Resources = @import("Resources.zig");
const day = @import("day.zig");
const earned = @import("earned.zig");
const schedule = @import("schedule.zig");
const workbook_cost = @import("workbook_cost.zig");
const workbook_earned = @import("workbook_earned.zig");
const workbook_gantt = @import("workbook_gantt.zig");
const xlsx = @import("../output/xlsx.zig");

const Cell = xlsx.Cell;
const Day = day.Day;

const Kind = enum { finish_to_start, start_to_start, finish_to_finish, start_to_finish };

const Link = struct { from: usize, target: []const u8, kind: Kind, gap: Gap };

const workday = "_xlfn.WORKDAY.INTL";

pub const Input = struct {
    entries: []const schedule.Entry,
    resources: *const Resources,
    /// earned value against a baseline, for its sheet
    earned: ?Earned = null,

    pub const Earned = struct { result: earned.Result, baseline: []const u8, unit: []const u8 };
};

pub fn write(arena: std.mem.Allocator, in: Input) ![]const u8 {
    const calendar = &in.resources.calendar;
    var b: Builder = try .init(arena, in.entries, calendar);
    b.resources = if (in.resources.people.len > 0) in.resources else null;
    const off = try daysOff(arena, calendar);
    var sheets: std.ArrayList(xlsx.Sheet) = .empty;
    try sheets.appendSlice(arena, &.{
        .{ .name = "Tasks", .rows = try b.tasks(), .widths = &.{ 16, 40, 22, 8, 12, 12, 13, 13, 9, 10, 10, 12 } },
        .{ .name = "Links", .rows = try b.linkRows(), .widths = &.{ 16, 16, 16, 8, 8, 18 } },
        .{ .name = "Calendar", .rows = try calendarRows(arena, calendar, off), .widths = &.{ 12, 4, 10, 44 } },
        try workbook_gantt.sheet(arena, in.entries),
    });
    if (b.resources) |r| try sheets.appendSlice(arena, &.{
        .{ .name = "People", .rows = try workbook_cost.people(arena, r), .widths = &.{ 12, 24, 20 } },
        .{ .name = "Cost", .rows = try workbook_cost.cost(arena, in.entries, r), .widths = &.{ 16, 12, 10, 10, 12 } },
    });
    if (in.earned) |e| try sheets.append(arena, try workbook_earned.sheet(arena, e.result, e.baseline, e.unit));
    return xlsx.write(arena, sheets.items, &.{
        .{ .name = "Holidays", .ref = try arena.print("Calendar!$A$2:$A${d}", .{@max(2, off.len + 1)}) },
        .{ .name = "Weekend", .ref = "Calendar!$C$2" },
    });
}

const Builder = struct {
    a: std.mem.Allocator,
    entries: []const schedule.Entry,
    calendar: *const Calendar,
    /// for the cost of each task, where the plan has people
    resources: ?*const Resources = null,
    index: std.StringHashMapUnmanaged(usize) = .empty,
    links: std.ArrayList(Link) = .empty,
    /// where the links of each entry begin, and one past the last
    first: []usize,
    children: []std.ArrayList(usize),

    fn init(a: std.mem.Allocator, entries: []const schedule.Entry, calendar: *const Calendar) !Builder {
        var b: Builder = .{ .a = a, .entries = entries, .calendar = calendar, .first = try a.alloc(usize, entries.len + 1), .children = try a.alloc(std.ArrayList(usize), entries.len) };
        for (b.children) |*c| c.* = .empty;
        for (entries, 0..) |e, i| try b.index.put(a, e.work.id, i);
        for (entries, 0..) |e, i| {
            const w = e.work;
            b.first[i] = b.links.items.len;
            for (w.after) |t| try b.links.append(a, .{ .from = i, .target = t, .kind = .finish_to_start, .gap = w.gapTo(t) });
            for (w.bounds) |bound| try b.links.append(a, .{ .from = i, .target = bound.target, .gap = w.gapTo(bound.target), .kind = switch (bound.kind) {
                .start_to_start => .start_to_start,
                .finish_to_finish => .finish_to_finish,
                .start_to_finish => .start_to_finish,
            } });
            for (w.parents) |p| if (b.index.get(p)) |j| try b.children[j].append(a, i);
        }
        b.first[entries.len] = b.links.items.len;
        return b;
    }

    /// Its first and last day, when it has both
    fn datesOf(self: *const Builder, i: usize) ?[2]Day {
        const e = self.entries[i];
        return .{ e.start orelse return null, e.finish orelse return null };
    }

    /// The task a link depends on, where the link gives a day to start from
    fn source(self: *const Builder, l: usize) ?usize {
        const link = self.links.items[l];
        if (link.kind != .finish_to_start and link.kind != .start_to_start) return null;
        const j = self.index.get(link.target) orelse return null;
        return if (j != link.from and self.datesOf(j) != null) j else null;
    }

    fn tasks(self: *Builder) ![]const []const Cell {
        const a = self.a;
        var rows: std.ArrayList([]const Cell) = .empty;
        const names = [_][]const u8{ "ID", "Title", "Mode", "Days", "Start", "End", "Skein's start", "Skein's end", "Differs", "Starts at", "Ends at", "Cost" };
        const width: usize = if (self.resources == null) names.len - 1 else names.len;
        try rows.append(a, try xlsx.headings(a, names[0..width]));
        for (self.entries, 0..) |*e, i| {
            const r = i + 2;
            const w = e.work;
            const row = try a.alloc(Cell, width);
            @memset(row, .{});
            row[0] = .{ .value = .{ .text = w.id } };
            row[1] = .{ .value = .{ .text = w.title() } };
            row[2] = .{ .value = .{ .text = if (w.elapsed != null) try a.print("{t} (calendar days)", .{e.mode}) else @tagName(e.mode) } };
            if (e.start) |s| {
                row[4] = .{ .value = .{ .date = s } };
                row[6] = .{ .value = .{ .date = s } };
            }
            if (e.finish) |f| {
                row[5] = .{ .value = .{ .date = f } };
                row[7] = .{ .value = .{ .date = f } };
            }
            if (self.datesOf(i)) |dates| {
                const s, const f = dates;
                const length: Day = if (w.elapsed != null) f - s + 1 else if (w.isMilestone()) 0 else @intCast(self.calendar.workingDays(s, f));
                row[3] = .{ .value = .{ .number = @floatFromInt(length) } };
                row[8] = .{ .value = .{ .boolean = false }, .formula = try a.print("OR(E{d}<>G{d},F{d}<>H{d})", .{ r, r, r, r }) };
                if (e.mode == .float) {
                    if (self.children[i].items.len > 0) {
                        if (try self.span(i, "MIN", 'E')) |x| row[4].formula = x;
                        if (try self.span(i, "MAX", 'F')) |x| row[5].formula = x;
                    } else {
                        row[4].formula = try self.start(i);
                        row[5].formula = if (w.elapsed != null)
                            try a.print("E{d}+D{d}-1", .{ r, r })
                        else
                            try a.print("IF(D{d}<1,E{d}," ++ workday ++ "(E{d},D{d}-1,Weekend,Holidays))", .{ r, r, r, r });
                    }
                }
            }
            var buf: [5]u8 = undefined;
            if (e.start_minute) |m| row[9] = .{ .value = .{ .text = try a.dupe(u8, schedule.timeText(&buf, m)) } };
            if (e.end_minute) |m| row[10] = .{ .value = .{ .text = try a.dupe(u8, schedule.timeText(&buf, m)) } };
            if (self.resources) |res| row[11] = try workbook_cost.taskCell(a, self.entries, res, e, r);
            try rows.append(a, row);
        }
        return rows.items;
    }

    /// The earliest start, or the latest end, of a parent's parts, when
    /// each of them has its days
    fn span(self: *const Builder, i: usize, f: []const u8, col: u8) !?[]const u8 {
        var out: std.ArrayList(u8) = .empty;
        try out.print(self.a, "{s}(", .{f});
        for (self.children[i].items, 0..) |c, n| {
            if (self.datesOf(c) == null) return null;
            if (n > 0) try out.append(self.a, ',');
            try out.print(self.a, "{c}{d}", .{ col, c + 2 });
        }
        try out.append(self.a, ')');
        return out.items;
    }

    /// The latest day its links and its parents' links let it start, when
    /// each of them gives one
    fn start(self: *const Builder, i: usize) !?[]const u8 {
        const a = self.a;
        var line: std.ArrayList(usize) = .empty;
        try line.append(a, i);
        var k: usize = 0;
        while (k < line.items.len) : (k += 1) {
            for (self.entries[line.items[k]].work.parents) |p| {
                const j = self.index.get(p) orelse continue;
                if (std.mem.findScalar(usize, line.items, j) == null) try line.append(a, j);
            }
        }
        var refs: std.ArrayList(u8) = .empty;
        var count: usize = 0;
        for (line.items) |at| for (self.first[at]..self.first[at + 1]) |l| {
            const j = self.source(l) orelse return null;
            if (std.mem.findScalar(usize, line.items, j) != null) return null;
            if (count > 0) try refs.append(a, ',');
            try refs.print(a, "Links!$F${d}", .{l + 2});
            count += 1;
        };
        return switch (count) {
            0 => null,
            1 => refs.items,
            else => try a.print("MAX({s})", .{refs.items}),
        };
    }

    fn linkRows(self: *const Builder) ![]const []const Cell {
        const a = self.a;
        var rows: std.ArrayList([]const Cell) = .empty;
        try rows.append(a, try xlsx.headings(a, &.{ "Task", "Depends on", "Kind", "Lag", "Gap", "Lets it start on" }));
        for (self.links.items, 0..) |link, l| {
            const r = l + 2;
            const lag = link.gap.lag.signedDays(self.calendar);
            const gap = link.gap.days();
            const row = try a.alloc(Cell, 6);
            @memset(row, .{});
            row[0] = .{ .value = .{ .text = self.entries[link.from].work.id } };
            row[1] = .{ .value = .{ .text = link.target } };
            row[2] = .{ .value = .{ .text = try kindText(a, link.kind) } };
            row[3] = .{ .value = .{ .number = @floatFromInt(lag) } };
            row[4] = .{ .value = .{ .number = @floatFromInt(gap) } };
            if (self.source(l)) |j| {
                const t = self.entries[j];
                const from_start, const from_finish = self.datesOf(j) orelse continue;
                const base, const base_ref = if (link.kind == .start_to_start)
                    .{ from_start - 1, try a.print("Tasks!$E${d}-1", .{j + 2}) }
                else if (self.entries[link.from].work.elapsed != null)
                    .{ from_finish - 1, try a.print("Tasks!$F${d}-1", .{j + 2}) }
                else
                    .{ from_finish - @intFromBool(t.end_minute != null), try a.print("Tasks!$F${d}-(Tasks!$K${d}<>\"\")", .{ j + 2, j + 2 }) };
                const by_lag = try a.print(workday ++ "({s},1+$D{d},Weekend,Holidays)", .{ base_ref, r });
                const by_gap = try a.print(workday ++ "({s}+$E{d},1,Weekend,Holidays)", .{ base_ref, r });
                row[5] = .{
                    .value = .{ .date = self.letsStart(base, lag, gap) },
                    .formula = try a.print("IF($D{d}=0,{s},IF($E{d}=0,{s},MAX({s},{s})))", .{ r, by_gap, r, by_lag, by_lag, by_gap }),
                };
            }
            try rows.append(a, row);
        }
        return rows.items;
    }

    /// What the formula of `Lets it start on` gives
    fn letsStart(self: *const Builder, base: Day, lag: Day, gap: Day) Day {
        const by_lag = self.workdays(base, 1 + lag);
        const by_gap = self.workdays(base + gap, 1);
        if (lag == 0) return by_gap;
        if (gap == 0) return by_lag;
        return @max(by_lag, by_gap);
    }

    /// `WORKDAY.INTL(d, n)` over the calendar
    fn workdays(self: *const Builder, d: Day, n: Day) Day {
        if (n > 0) return self.calendar.forward(d, @intCast(n));
        if (n < 0) return self.calendar.back(d, @intCast(-n));
        return d;
    }
};

/// `finish to start`
fn kindText(a: std.mem.Allocator, kind: Kind) ![]const u8 {
    const t = try a.dupe(u8, @tagName(kind));
    std.mem.replaceScalar(u8, t, '_', ' ');
    return t;
}

/// The holidays and the days of absence of the calendar, in order
fn daysOff(a: std.mem.Allocator, calendar: *const Calendar) ![]const Day {
    var out: std.ArrayList(Day) = .empty;
    try out.appendSlice(a, calendar.holidays);
    for (calendar.absences) |r| {
        var d = r.first;
        while (d <= r.last) : (d += 1) try out.append(a, d);
    }
    std.mem.sort(Day, out.items, {}, std.sort.asc(Day));
    var n: usize = 0;
    for (out.items) |d| {
        if (n > 0 and out.items[n - 1] == d) continue;
        out.items[n] = d;
        n += 1;
    }
    return out.items[0..n];
}

fn calendarRows(a: std.mem.Allocator, calendar: *const Calendar, off: []const Day) ![]const []const Cell {
    var rows: std.ArrayList([]const Cell) = .empty;
    try rows.append(a, try xlsx.headings(a, &.{ "Holidays", "", "Weekend" }));
    var weekend: [7]u8 = undefined;
    for (&weekend, calendar.workdays) |*c, works| c.* = if (calendar.works() and !works) '1' else '0';
    for (0..@max(1, off.len)) |n| {
        const row = try a.alloc(Cell, if (n == 0) 4 else 1);
        @memset(row, .{});
        if (n < off.len) row[0] = .{ .value = .{ .date = off[n] } };
        if (n == 0) {
            row[2] = .{ .value = .{ .text = try a.dupe(u8, &weekend) } };
            row[3] = .{ .value = .{ .text = "Days of the week off, from Monday: 1 is off" } };
        }
        try rows.append(a, row);
    }
    return rows.items;
}

test {
    _ = @import("_test/workbook.zig");
}
