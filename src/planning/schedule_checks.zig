//! What `skein check` holds the schedule to: a fixed item that starts
//! before its predecessors let it, a child outside its parent's dates, an
//! item that finishes after its milestone, a float item with nothing to
//! schedule it from, and a stored schedule that is not the one the items
//! give now; in the plan's first scenario, and of each other active one
//! what is wrong in it alone (#481).

const std = @import("std");
const Io = std.Io;

const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const Resources = @import("Resources.zig");
const Graph = @import("../graph/Graph.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Work = @import("Work.zig");
const assign = @import("assign.zig");
const bookings = @import("bookings.zig");
const Overlay = @import("../forge/Overlay.zig");
const planning_forge = @import("forge.zig");
const day = @import("day.zig");
const tj_checks = @import("tj_checks.zig");
const schedule = @import("schedule.zig");
const scenario_schedules = @import("scenario_schedules.zig");
const stored = @import("stored.zig");
const starts = @import("starts.zig");
const tracking = @import("tracking.zig");

const Error = std.mem.Allocator.Error;

pub fn run(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *const Project, graph: *const Graph, resources: *const Resources, offline: bool, report: *Report) !void {
    const collected = try planning_forge.collect(arena, io, root, project, graph, offline);
    const works = collected.works;
    if (works.len == 0) return;
    for (collected.overlay_problems) |p| try report.add(Overlay.file, 0, 0, "{s}", .{p});
    for (works) |w| if (w.conflict) |what| {
        try report.warn(w.item.file, w.item.line, 1, "{s}: it writes {s} that its issue {s} on the forge says otherwise of; the forge's are the truth, so leave them out", .{ w.item.id, what, w.issue orelse continue });
    };
    const entries = try schedule.compute(arena, works, resources, try tracking.settings(arena, io, root, project));
    try entryChecks(arena, project, graph, resources, entries, report);
    // the other scenarios: what is wrong in one and not in the first, said of it
    const others = try scenario_schedules.others(arena, io, root, project, graph, offline);
    for (others) |o| {
        var own: Report = .{ .arena = arena };
        try entryChecks(arena, o.project, o.graph, o.resources, o.entries, &own);
        try merge(report, &own, o.id);
    }
    // what the forge says is part of the schedule: without it, the stored one is not compared
    if (collected.unlearned > 0) {
        try report.warn(stored.toml_file, 0, 0, "the stored schedule is not checked: {d} issue{s} of work items could not be learned from the forge ({s})", .{ collected.unlearned, if (collected.unlearned == 1) "" else "s", collected.why });
        return;
    }
    try checkStored(arena, io, root, project, resources, entries, others, if (graph.plan) |*plan| plan.model.scenario else "", report);
}

/// What is wrong with the schedule `entries` of `project`
fn entryChecks(arena: std.mem.Allocator, project: *const Project, graph: *const Graph, resources: *const Resources, entries: []schedule.Entry, report: *Report) Error!void {
    const calendar = &resources.calendar;
    const tj: Tags = .{ .on = project.schedule_file != null };
    for (entries) |*e| {
        // what is wrong with another repository's work is for its own `check`
        if (e.work.repo != null) continue;
        const item = e.work.item;
        if (e.stuck and idle(resources, e.assigned)) {
            try report.warn(item.file, item.line, 1, "{s}: it cannot be scheduled: none of its people does work (an efficiency of 0)", .{item.id});
            continue;
        }
        if (e.stuck and e.mode == .late) {
            try report.warn(item.file, item.line, 1, "{s}: it cannot be scheduled late: its people have no room for its {d:.1} hours before what follows it{s}", .{ item.id, e.wanted, try placedBefore(arena, entries, e, .lower) });
            continue;
        }
        if (e.stuck) if (project.schedule_end) |last| {
            try report.add(item.file, item.line, 1, "{s}: its {d:.1} hours of effort do not fit in the plan's time, whose last day is {s}{s}{s}", .{ item.id, e.wanted, &day.format(last), try placedBefore(arena, entries, e, .any), tj.of("runaway") });
            continue;
        };
        if (e.stuck) {
            try report.warn(item.file, item.line, 1, "{s}: it cannot be scheduled: its people have no room for its {d:.1} hours within {d} days", .{ item.id, e.wanted, schedule.horizon });
            continue;
        }
        if (e.broken) |who| try report.warn(item.file, item.line, 1, "{s}: {s}, kept for it (persistent), has no time left for it, so others do the rest{s}", .{ item.id, who, if (tj.on) tj.of("broken_persistence") else " (TaskJuggler's broken_persistence)" });
        try bookings.check(e, calendar, report);
        if (e.short()) try report.warn(item.file, item.line, 1, "{s}: its people have {d:.1} of the {d:.1} hours it asks of them on its dates{s}", .{ item.id, e.hours, e.wanted, try bookedOf(arena, e) });
        try tracked(e, project, calendar, report);
        if (e.source == .unscheduled) if (try waitsOn(arena, entries, e)) |others| {
            try report.warn(item.file, item.line, 1, "{s}: it cannot be scheduled: it waits for the dates of {s}, which wait in turn (a deadlock): give one of them a start or an end{s}", .{ item.id, others, tj.of("deadlock") });
            continue;
        };
        if (e.source == .unscheduled) {
            try report.warn(item.file, item.line, 1, "{s}: it cannot be scheduled: it follows nothing with dates, and has no parent with a start{s}", .{ item.id, tj.of("unscheduled_tasks") });
            continue;
        }
        const start = e.start orelse continue;
        const finish = e.finish orelse continue;
        try bounds(e, report);
        if (project.schedule_start) |first| if (tj.on and start < first) {
            try report.add(item.file, item.line, 1, "{s}: it starts on {s}, before the plan's first day, {s}{s}", .{ item.id, &day.format(start), &day.format(first), tj.of("task_start_range") });
        };
        if (project.schedule_end) |last| if (tj.on and finish > last) {
            try report.add(item.file, item.line, 1, "{s}: it finishes on {s}, after the plan's last day, {s}{s}", .{ item.id, &day.format(finish), &day.format(last), tj.of("task_end_range") });
        };
        if (e.mode == .fixed and e.work.after.len > 0) {
            if (earliest(entries, e, .{ .slot = project.schedule_slot }, calendar)) |may| if ((e.startMoment() orelse may.at) < may.at) {
                try report.add(item.file, item.line, 1, "{s}: it starts on {s}, and its predecessors let it start on {s} at the earliest{s}", .{ item.id, &day.format(start), &day.format(may.on), tj.of("task_pred_before") });
            };
        }
        if (e.mode != .fixed) if (starts.clippedLead(entries, e, .{ .slot = project.schedule_slot }, calendar, schedule.Settings.of(project))) |c| {
            try report.warn(item.file, item.line, 1, "{s}: its lead would start it on {s}, before the plan or its parent starts; it starts on {s} at the earliest", .{ item.id, &day.format(Clock.dayOf(c.would)), &day.format(Clock.dayOf(c.floor)) });
        };
        if (e.mode == .fixed) if (starts.floorsOf(entries, e.work, calendar)) |floors| {
            if (floors.start) |may| if (start < may) {
                try report.add(item.file, item.line, 1, "{s}: it starts on {s}, before what it starts with, on {s}{s}", .{ item.id, &day.format(start), &day.format(may), tj.of("task_pred_before") });
            };
            if (floors.finish) |may| if (finish < may) {
                try report.add(item.file, item.line, 1, "{s}: it finishes on {s}, and what it finishes with lets it finish on {s} at the earliest", .{ item.id, &day.format(finish), &day.format(may) });
            };
        };
        for (e.work.parents) |id| {
            const parent = find(entries, id) orelse continue;
            // a parent that spans its children holds them all
            if (parent.mode == .float and parent.work.after.len == 0) continue;
            const ps = parent.start orelse continue;
            const pf = parent.finish orelse continue;
            if (start < ps or finish > pf) {
                try report.add(item.file, item.line, 1, "{s}: it runs from {s} to {s}, outside its parent {s} ({s} to {s}){s}", .{ item.id, &day.format(start), &day.format(finish), id, &day.format(ps), &day.format(pf), if (start < ps) tj.of("task_start_in_parent") else tj.of("task_end_in_parent") });
            }
        }
        if (milestoneOf(project, e.work)) |m| {
            const target = graph.find(m) orelse continue;
            const milestone = find(entries, target.id) orelse continue;
            const due = milestone.finish orelse continue;
            if (finish > due) try report.add(item.file, item.line, 1, "{s}: it finishes on {s}, after its milestone {s} ({s})", .{ item.id, &day.format(finish), target.id, &day.format(due) });
        }
    }
    if (graph.plan) |*plan| try tj_checks.run(arena, &plan.model, entries, report);
}

/// Adds what `own`, the report of the scenario `id`, has and `report`
/// has not, saying of which scenario
fn merge(report: *Report, own: *const Report, id: []const u8) Error!void {
    for (own.problems.items) |p| if (!has(report.problems.items, p)) try report.add(p.file, p.line, p.column, "in the scenario {s}: {s}", .{ id, p.message });
    for (own.warnings.items) |p| if (!has(report.warnings.items, p)) try report.warn(p.file, p.line, p.column, "in the scenario {s}: {s}", .{ id, p.message });
}

fn has(list: []const Report.Problem, p: Report.Problem) bool {
    for (list) |q| if (q.line == p.line and std.mem.eql(u8, q.file, p.file) and std.mem.eql(u8, q.message, p.message)) return true;
    return false;
}

/// TaskJuggler's ID for a message, where the plan is its file
const Tags = struct {
    on: bool,

    fn of(self: Tags, comptime id: []const u8) []const u8 {
        return if (self.on) " (" ++ id ++ ")" else "";
    }
};

fn find(entries: []schedule.Entry, id: []const u8) ?*schedule.Entry {
    for (entries) |*e| if (std.mem.eql(u8, e.work.id, id)) return e;
    return null;
}

/// Who is booked to `e`, for a message: " (ann 4.0, ben 2.0)"
fn bookedOf(arena: std.mem.Allocator, e: *const schedule.Entry) Error![]const u8 {
    if (e.booked.len == 0) return "";
    var out: std.ArrayList(u8) = .empty;
    for (e.booked, 0..) |b, i| try out.print(arena, "{s}{s} {d:.1}", .{ if (i == 0) " (" else ", ", b.handle, b.hours });
    try out.append(arena, ')');
    return out.items;
}

/// Warns, when the plan is as of a day, of unfinished work that ends
/// before it with nothing left to book, and of hours logged beyond the
/// estimate
fn tracked(e: *const schedule.Entry, project: *const Project, calendar: *const Calendar, report: *Report) Error!void {
    const as_of = project.schedule_as_of orelse return;
    const w = e.work;
    if (w.estimate) |estimate| if (w.bookings.len == 0 and e.logged > estimate.hours(calendar) + 0.01) {
        try report.warn(w.item.file, w.item.line, 1, "{s}: {d:.1} hours are logged on it, beyond its estimate of {d:.1}", .{ w.item.id, e.logged, estimate.hours(calendar) });
    };
    if (w.done) return;
    const finish = e.finish orelse return;
    if (finish < as_of) try report.warn(w.item.file, w.item.line, 1, "{s}: it is not done, and its dates end on {s}, before the plan's day ({s}): give what remains of it, or finish it", .{ w.item.id, &day.format(finish), &day.format(as_of) });
}

/// Warns of work that starts or ends outside the days its plan allows
/// (TaskJuggler's `minstart`, `maxstart`, `minend`, `maxend`)
fn bounds(e: *const schedule.Entry, report: *Report) Error!void {
    const w = e.work;
    const start = e.start orelse return;
    const finish = e.finish orelse return;
    const checks = [_]struct { []const u8, ?day.Day, day.Day, bool }{
        .{ "minstart", w.min_start, start, true },
        .{ "maxstart", w.max_start, start, false },
        .{ "minend", w.min_end, finish, true },
        .{ "maxend", w.max_end, finish, false },
    };
    for (checks) |c| {
        const limit = c[1] orelse continue;
        const outside = if (c[3]) c[2] < limit else c[2] > limit;
        if (!outside) continue;
        const what = if (c[0][3] == 's') "starts" else "ends";
        try report.warn(w.item.file, w.item.line, 1, "{s}: it {s} on {s}, {s} its {s}, {s} ({s})", .{ w.item.id, what, &day.format(c[2]), if (c[3]) "before" else "after", c[0], &day.format(limit), c[0] });
    }
}

/// The work placed before `e` that shares its people, of lower priority
/// or `any`, as a clause; empty when there is none
fn placedBefore(arena: std.mem.Allocator, entries: []const schedule.Entry, e: *const schedule.Entry, which: enum { lower, any }) Error![]const u8 {
    const rank = e.rank orelse return "";
    var out: std.ArrayList(u8) = .empty;
    for (entries) |*other| {
        const r = other.rank orelse continue;
        if (r >= rank or (which == .lower and other.work.priority >= e.work.priority)) continue;
        const shares = for (other.assigned) |h| {
            if (assign.among(e.assigned, h)) break true;
        } else false;
        if (!shares) continue;
        const lead = if (which == .lower) "; work of lower priority placed before it took their time: " else "; work placed before it took their time: ";
        try out.print(arena, "{s}{s}", .{ if (out.items.len == 0) lead else ", ", other.work.id });
    }
    return out.items;
}

/// The unscheduled work `e` waits for the dates of, as a list; null when
/// it waits for none: its predecessors, and, late, what follows it
fn waitsOn(arena: std.mem.Allocator, entries: []schedule.Entry, e: *const schedule.Entry) Error!?[]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (entries) |*other| {
        if (other == e or other.source != .unscheduled or other.stuck or other.mode == .fixed) continue;
        const before = for (e.work.after) |id| {
            if (std.mem.eql(u8, id, other.work.id)) break true;
        } else false;
        const after = e.mode == .late and for (other.work.after) |id| {
            if (std.mem.eql(u8, id, e.work.id)) break true;
        } else false;
        if (!before and !after) continue;
        try out.print(arena, "{s}{s}", .{ if (out.items.len == 0) "" else ", ", other.work.id });
    }
    return if (out.items.len == 0) null else out.items;
}

/// Whether all who are assigned the work do none
fn idle(resources: *const Resources, assigned: []const []const u8) bool {
    for (assigned) |handle| {
        const p = resources.person(handle) orelse return false;
        if (p.efficiency > 0) return false;
    }
    return true;
}

/// The first moment the predecessors of `e` let it start, by its links'
/// waits, and the working day of it; null when one has no dates
fn earliest(entries: []schedule.Entry, e: *const schedule.Entry, c: Clock, calendar: *const Calendar) ?struct { at: Clock.Moment, on: day.Day } {
    var latest: ?Clock.Moment = null;
    for (e.work.after) |id| {
        const end = (find(entries, id) orelse continue).endMoment() orelse return null;
        const may = e.work.afterGap(c, calendar, id, end);
        if (if (latest) |had| may > had else true) latest = may;
    }
    const at = latest orelse return null;
    return .{ .at = at, .on = Clock.dayOf(c.nextWorking(calendar, at)) };
}

/// The value of the item's milestone role, when its type has one
fn milestoneOf(project: *const Project, w: *const Work) ?[]const u8 {
    const t = project.schema.itemType(w.item.type_name) orelse return null;
    const attr = (t.planning orelse return null).attribute(.milestone) orelse return null;
    return w.item.attribute(attr);
}

/// Each stored file must be what `skein schedule` writes now
fn checkStored(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *const Project, resources: *const Resources, entries: []const schedule.Entry, others: []const scenario_schedules.Scenario, first: []const u8, report: *Report) !void {
    try compare(arena, io, root, stored.toml_file, try stored.toml(arena, entries, others), report);
    for (project.schedule_also) |format| {
        try compare(arena, io, root, stored.fileOf(format), try stored.also(arena, format, entries, others, first, resources), report);
    }
}

fn compare(arena: std.mem.Allocator, io: Io, root: Io.Dir, file: []const u8, want: []const u8, report: *Report) Error!void {
    const have = root.readFileAlloc(io, file, arena, .limited(1 << 26)) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return report.add(file, 0, 0, "there is no stored schedule of the work items here: run 'skein schedule'", .{}),
    };
    // a checkout may have turned the line ends of text into CRLF; a workbook is compared as it is
    const lf = if (std.mem.endsWith(u8, file, ".xlsx")) have else try std.mem.replaceOwned(u8, arena, have, "\r\n", "\n");
    if (!std.mem.eql(u8, lf, want)) try report.add(file, 0, 0, "the stored schedule is not the one the work items give now: run 'skein schedule'", .{});
}
