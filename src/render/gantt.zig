//! The Gantt chart a document asks for, as a Mermaid `gantt` diagram, with
//! a table of the dates, slack and predecessors under it:
//!
//!     ```skein
//!     gantt [TYPE...] [category=C] [status=S] [profile=P] [ATTRIBUTE=V]
//!           [by=parent|assignee] [baseline=NAME]
//!           [scenario=ID | scenarios=ID,ID]
//!     ```
//!
//! Bars on the critical path are marked critical, work of no duration is a
//! milestone, and with `baseline=NAME` each item's bar in the schedule
//! stored at that baseline (a tag) is drawn under its bar now. With a plan
//! of several scenarios (#481), `scenario=ID` draws that one's schedule,
//! and `scenarios=A,B` A's with each bar of B under it.

const std = @import("std");

const Book = @import("../planning/Book.zig");
const Calendar = @import("../planning/Calendar.zig");
const Resources = @import("../planning/Resources.zig");
const burn_points = @import("../planning/burn.zig");
const day = @import("../planning/day.zig");
const generated = @import("generated.zig");
const Time = @import("../planning/Time.zig");
const Work = @import("../planning/Work.zig");
const schedule = @import("../planning/schedule.zig");
const baseline_schedule = @import("../planning/baseline_schedule.zig");
const earned = @import("../planning/earned.zig");

pub const Error = generated.Error;

/// The schedule, for the pages that draw it
pub const Plan = struct {
    /// the work items, with what the forge holds of their issues
    works: []const Work,
    /// the time spent on them, and the hours of a working day
    spent: []const Time.Entry = &.{},
    hours_a_day: f64 = 8,
    entries: []const schedule.Entry,
    /// who is booked to which work, day by day, the hours of a slot, and the people
    bookings: []const Book.Booking = &.{},
    slot_hours: f64 = 1,
    people: []const Resources.Person = &.{},
    calendar: *const Calendar,
    /// the resources file's, for the cost of work
    currency: []const u8 = "",
    /// The bars of the schedule stored at a baseline; null when the baseline
    /// or its schedule is not there
    baseline: *const fn (ctx: *const anyopaque, name: []const u8) Error!?[]const Bar,
    /// The days of a milestone's burndown and burnup, read from git
    burn: *const fn (ctx: *const anyopaque, milestone: []const u8, first: day.Day, last: day.Day, count: burn_points.Count) Error![]const burn_points.Point,
    /// what `baseline`, `burn` and `scenario` draw on
    baseline_ctx: *const anyopaque,
    /// the ID of the plan's scenario `entries` are of; "" without a plan
    scenario_id: []const u8 = "",
    /// The schedule of the plan's scenario `id`; null when the plan has
    /// none of that ID, or it is not active
    scenario: *const fn (ctx: *const anyopaque, id: []const u8) Error!?[]const schedule.Entry = noScenario,
    /// the day it is, for what is drawn up to today
    today: day.Day,
    /// the plan's day, where it has one: `[schedule] as_of`, else its `now`
    as_of: ?day.Day = null,
    /// The tasks of the baseline `name` (#462): the plan's scenario of that
    /// ID, else a baseline's tag; null for neither
    base: *const fn (ctx: *const anyopaque, name: []const u8) Error!?[]const earned.Base = noBase,

    /// The schedule of the scenario `id`
    fn scenarioEntries(self: *const Plan, id: []const u8) Error!?[]const schedule.Entry {
        if (std.mem.eql(u8, id, self.scenario_id)) return self.entries;
        return self.scenario(self.baseline_ctx, id);
    }
};

pub const Bar = struct { id: []const u8, start: day.Day, finish: day.Day };

fn noScenario(_: *const anyopaque, _: []const u8) Error!?[]const schedule.Entry {
    return null;
}

fn noBase(_: *const anyopaque, _: []const u8) Error!?[]const earned.Base {
    return null;
}

/// The bars of a schedule's entries that have dates
fn barsOfEntries(a: std.mem.Allocator, entries: []const schedule.Entry) Error![]const Bar {
    var out: std.ArrayList(Bar) = .empty;
    for (entries) |e| {
        const start = e.start orelse continue;
        const finish = e.finish orelse continue;
        try out.append(a, .{ .id = e.work.id, .start = start, .finish = finish });
    }
    return out.items;
}

/// The bars of a stored schedule's text; null when it is no schedule
pub fn barsOf(arena: std.mem.Allocator, text: []const u8) Error!?[]const Bar {
    const base = try baseline_schedule.ofStored(arena, text) orelse return null;
    const out = try arena.alloc(Bar, base.len);
    for (base, out) |b, *bar| bar.* = .{ .id = b.id, .start = b.start, .finish = b.finish };
    return out;
}

pub fn render(ctx: generated.Context, args: []const []const u8) Error![]const u8 {
    const a = ctx.arena;
    const plan = ctx.planning orelse return a.print("> **skein:** the schedule is not drawn here\n", .{});
    var by: enum { parent, assignee } = .parent;
    var baseline: ?[]const u8 = null;
    // the scenario drawn, and the one drawn under it
    var drawn: ?[]const u8 = null;
    var under: ?[]const u8 = null;
    var conditions: std.ArrayList([]const u8) = .empty;
    for (args) |word| {
        if (std.mem.startsWith(u8, word, "by=")) {
            const v = word["by=".len..];
            by = if (std.mem.eql(u8, v, "parent")) .parent else if (std.mem.eql(u8, v, "assignee")) .assignee else return a.print("> **skein:** by= takes parent or assignee, not '{s}'\n", .{v});
        } else if (std.mem.startsWith(u8, word, "baseline=")) {
            baseline = word["baseline=".len..];
        } else if (std.mem.startsWith(u8, word, "scenario=")) {
            drawn = word["scenario=".len..];
        } else if (std.mem.startsWith(u8, word, "scenarios=")) {
            const v = word["scenarios=".len..];
            const comma = std.mem.findScalar(u8, v, ',') orelse return a.print("> **skein:** scenarios= takes two, as scenarios=plan,late\n", .{});
            const first = v[0..comma];
            const second = v[comma + 1 ..];
            drawn = first;
            under = second;
            if (first.len == 0 or second.len == 0 or std.mem.findScalar(u8, second, ',') != null) return a.print("> **skein:** scenarios= takes two, as scenarios=plan,late\n", .{});
        } else try conditions.append(a, word);
    }
    if (baseline != null and under != null) return a.print("> **skein:** give baseline= or scenarios=, not both\n", .{});
    const entries = if (drawn) |id| try plan.scenarioEntries(id) orelse return noSuch(a, id) else plan.entries;
    var filter: generated.Filter = .{ .profile = ctx.default_profile };
    if (try generated.readFilter(ctx, conditions.items, &filter, true)) |message| return message;

    var shown: std.ArrayList(*const schedule.Entry) = .empty;
    var unscheduled: std.ArrayList(*const schedule.Entry) = .empty;
    for (entries) |*e| {
        if (!generated.passesWork(&filter, &ctx.project.schema, ctx.graph, e.work)) continue;
        if (e.start == null or e.finish == null) try unscheduled.append(a, e) else try shown.append(a, e);
    }
    if (shown.items.len == 0 and unscheduled.items.len == 0) return a.print("*No work item is selected.*\n", .{});
    const old: ?[]const Bar = if (baseline) |name| try plan.baseline(plan.baseline_ctx, name) orelse
        return a.print("> **skein:** there is no schedule stored at the baseline '{s}'\n", .{name}) else if (under) |id|
        try barsOfEntries(a, try plan.scenarioEntries(id) orelse return noSuch(a, id))
    else
        null;

    var out: std.ArrayList(u8) = .empty;
    if (shown.items.len > 0) {
        // times of day, where a bar starts or ends within a working day
        const timed = for (shown.items) |e| {
            if (e.start_minute != null or e.end_minute != null) break true;
        } else false;
        try out.print(a, "```mermaid\ngantt\n  dateFormat {s}\n", .{if (timed) "YYYY-MM-DD HH:mm" else "YYYY-MM-DD"});
        try excludes(a, &out, plan.calendar);
        var rows: Rows = .{ .a = a, .out = &out, .old = old, .baseline = baseline orelse under orelse "", .in = if (under != null) "in" else "at", .timed = timed };
        switch (by) {
            .parent => try byParent(&rows, shown.items),
            .assignee => try byAssignee(&rows, shown.items),
        }
        try out.appendSlice(a, "```\n\n");
        try table(ctx, &out, shown.items, plan.currency);
    }
    if (unscheduled.items.len > 0) {
        try out.appendSlice(a, if (shown.items.len > 0) "\nNot scheduled: " else "Not scheduled: ");
        for (unscheduled.items, 0..) |e, i| {
            if (i > 0) try out.appendSlice(a, ", ");
            try generated.linkWork(ctx, &out, e.work);
        }
        try out.appendSlice(a, ".\n");
    }
    return out.items;
}

fn noSuch(a: std.mem.Allocator, id: []const u8) Error![]const u8 {
    return a.print("> **skein:** the plan has no active scenario '{s}'\n", .{id});
}

/// The days the chart leaves out: those that are not working days
fn excludes(a: std.mem.Allocator, out: *std.ArrayList(u8), calendar: *const Calendar) Error!void {
    const names = [_][]const u8{ "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday" };
    if (!calendar.works()) return;
    var list: std.ArrayList([]const u8) = .empty;
    if (!calendar.workdays[5] and !calendar.workdays[6]) try list.append(a, "weekends");
    for (calendar.workdays, 0..) |w, i| {
        if (w or (i >= 5 and !calendar.workdays[5] and !calendar.workdays[6])) continue;
        try list.append(a, names[i]);
    }
    for (calendar.holidays) |h| try list.append(a, try a.dupe(u8, &day.format(h)));
    if (list.items.len > 0) try out.print(a, "  excludes {s}\n", .{try std.mem.join(a, ", ", list.items)});
}

/// The rows of the chart, each item's bar and, at a baseline, its bar then
/// (in another scenario, its bar there)
const Rows = struct {
    a: std.mem.Allocator,
    out: *std.ArrayList(u8),
    old: ?[]const Bar,
    baseline: []const u8,
    /// "at" a baseline, "in" a scenario
    in: []const u8 = "at",
    /// whether the chart gives times of day
    timed: bool = false,
    n: usize = 0,

    fn section(self: *Rows, name: []const u8) Error!void {
        try self.out.print(self.a, "  section {s}\n", .{try safe(self.a, name)});
    }

    fn bar(self: *Rows, e: *const schedule.Entry) Error!void {
        const start_day = e.start orelse return;
        const a = self.a;
        const id = e.work.id;
        const label = try safe(a, id);
        self.n += 1;
        var s: [16]u8 = undefined;
        var f: [16]u8 = undefined;
        const start = self.at(&s, start_day, e.start_minute);
        if (e.work.isMilestone()) {
            try self.out.print(a, "  {s} :milestone, t{d}, {s}, 0d\n", .{ label, self.n, start });
        } else {
            // the end Mermaid takes is the first moment after the bar
            const finish_day = e.finish orelse start_day;
            const end = if (e.end_minute) |m| self.at(&f, finish_day, m) else self.at(&f, finish_day + 1, null);
            try self.out.print(a, "  {s} :{s}t{d}, {s}, {s}\n", .{ label, if (e.critical()) "crit, " else "", self.n, start, end });
        }
        const old = self.old orelse return;
        for (old) |b| if (std.mem.eql(u8, b.id, id)) {
            self.n += 1;
            try self.out.print(a, "  {s} {s} {s} :done, t{d}, {s}, {s}\n", .{ label, self.in, self.baseline, self.n, self.at(&s, b.start, null), self.at(&f, b.finish + 1, null) });
            break;
        };
    }

    /// `d` as the chart takes it, at `minute` or the start of the day
    fn at(self: *const Rows, buf: *[16]u8, d: day.Day, minute: ?u16) []const u8 {
        if (!self.timed) return schedule.dayTime(buf, d, null);
        return schedule.dayTime(buf, d, minute orelse 0);
    }
};

/// A name as Mermaid takes it: a colon ends a task's name, so `repo:id` is `repo/id`
fn safe(a: std.mem.Allocator, name: []const u8) Error![]const u8 {
    if (std.mem.findScalar(u8, name, ':') == null) return name;
    const out = try a.dupe(u8, name);
    std.mem.replaceScalar(u8, out, ':', '/');
    return out;
}

/// A section for each item with parts, holding it and its parts; the rest
/// together
fn byParent(rows: *Rows, entries: []const *const schedule.Entry) Error!void {
    var done: std.StringHashMapUnmanaged(void) = .empty;
    for (entries) |e| {
        const id = e.work.id;
        var parts: std.ArrayList(*const schedule.Entry) = .empty;
        for (entries) |c| for (c.work.parents) |p| if (std.mem.eql(u8, p, id)) {
            try parts.append(rows.a, c);
            break;
        };
        if (parts.items.len == 0) continue;
        try rows.section(id);
        try rows.bar(e);
        try done.put(rows.a, id, {});
        for (parts.items) |c| {
            if ((try done.getOrPut(rows.a, c.work.id)).found_existing) continue;
            try rows.bar(c);
        }
    }
    var rest = false;
    for (entries) |e| {
        if (done.contains(e.work.id)) continue;
        if (!rest) try rows.section("Work");
        rest = true;
        try rows.bar(e);
    }
}

/// A section for each assignee; work of several in each of theirs
fn byAssignee(rows: *Rows, entries: []const *const schedule.Entry) Error!void {
    var people: std.ArrayList([]const u8) = .empty;
    for (entries) |e| for (e.work.assignees) |p| {
        for (people.items) |q| {
            if (std.mem.eql(u8, p, q)) break;
        } else try people.append(rows.a, p);
    };
    for (people.items) |p| {
        try rows.section(p);
        for (entries) |e| for (e.work.assignees) |q| if (std.mem.eql(u8, p, q)) {
            try rows.bar(e);
            break;
        };
    }
    var rest = false;
    for (entries) |e| {
        if (e.work.assignees.len > 0) continue;
        if (!rest) try rows.section("Unassigned");
        rest = true;
        try rows.bar(e);
    }
}

/// The dates, slack and predecessors of the bars; and their cost, where
/// any of them has one
fn table(ctx: generated.Context, out: *std.ArrayList(u8), entries: []const *const schedule.Entry, currency: []const u8) Error!void {
    const a = ctx.arena;
    const costs = for (entries) |e| {
        if (e.cost != null) break true;
    } else false;
    try out.appendSlice(a, "| Item | Start | Finish | Slack | After |");
    if (costs) try out.print(a, " Cost{s}{s} |", .{ if (currency.len > 0) " " else "", currency });
    try out.appendSlice(a, "\n| --- | --- | --- | ---: | --- |");
    if (costs) try out.appendSlice(a, " ---: |");
    try out.append(a, '\n');
    for (entries) |e| {
        try out.appendSlice(a, "| ");
        try generated.linkWork(ctx, out, e.work);
        var from: [16]u8 = undefined;
        var to: [16]u8 = undefined;
        try out.print(a, " | {s} | {s} | ", .{ e.startText(&from), e.finishText(&to) });
        if (e.slack) |s| try out.print(a, "{s}{d}", .{ if (e.critical()) "**critical** " else "", s });
        try out.appendSlice(a, " | ");
        for (e.work.after, 0..) |id, i| {
            if (i > 0) try out.appendSlice(a, ", ");
            if (ctx.graph.find(id)) |item| try generated.link(ctx, out, item) else try out.print(a, "`{s}`", .{id});
        }
        try out.appendSlice(a, " |");
        if (costs) {
            try out.append(a, ' ');
            if (e.cost) |c| try out.print(a, "{d:.2}", .{c});
            try out.appendSlice(a, " |");
        }
        try out.append(a, '\n');
    }
}
