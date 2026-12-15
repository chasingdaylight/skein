//! `skein time ITEM HOURS`: logs time spent on a work item, by a person on
//! a day, with a note. `skein time` alone sets what was spent against the
//! estimate of each work item that has either.

const std = @import("std");
const Io = std.Io;

const Calendar = @import("../planning/Calendar.zig");
const Json = @import("../output/Json.zig");
const Resources = @import("../planning/Resources.zig");
const Time = @import("../planning/Time.zig");
const Workspace = @import("Workspace.zig");
const approve = @import("approve.zig");
const cli = @import("../cli.zig");
const git = @import("../git.zig");
const Work = @import("../planning/Work.zig");
const cost = @import("../planning/cost.zig");
const planning_forge = @import("../planning/forge.zig");
const schedule = @import("../planning/schedule.zig");
const tracking = @import("../planning/tracking.zig");
const time_plan = @import("time_plan.zig");
const day = @import("../planning/day.zig");

pub fn run(io: Io, arena: std.mem.Allocator, options: cli.TimeSpent) !Workspace.Outcome {
    var ws = switch (try Workspace.open(io, arena, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    if (!ws.items_read) return ws.problems();
    const before = ws.report.problems.items.len;
    var time = try Time.load(arena, io, ws.root, &ws.report);
    const resources = try Resources.of(arena, io, &ws, &ws.report);
    if (ws.report.problems.items.len > before) return ws.problems();
    const works = (try planning_forge.collect(arena, io, ws.root, &ws.project, &ws.graph, options.common.offline)).works;
    if (works.len == 0) return misuse(arena, "there are no work items: no item type has [planning]", .{});

    const calendar: *const Calendar = if (resources) |*r| &r.calendar else &Calendar.every_day;
    // a plan's time spent is its bookings
    if (ws.graph.plan != null) time.all.items = @constCast(try time_plan.logged(arena, works));
    const id = options.id orelse {
        const rows = try Time.summarize(arena, works, time.all.items, calendar);
        const r = if (resources) |*r| r else return report(arena, rows, &.{}, "", options.json);
        return report(arena, rows, try costsOf(io, arena, &ws, works, rows, r), r.currency, options.json);
    };

    const item = ws.graph.find(id) orelse return misuse(arena, "there is no item '{s}'", .{id});
    if (Work.find(works, item.id) == null) return misuse(arena, "{s} is no work item", .{item.id});
    if (ws.project.readOnlySource(item.file)) |s| return misuse(arena, "{s} is in the read-only source '{s}'", .{ item.id, s.path });
    const text = options.hours orelse return misuse(arena, "say how many hours", .{});
    const hours = std.fmt.parseFloat(f64, text) catch return misuse(arena, "'{s}' is no number of hours", .{text});
    if (!(hours > 0) or hours > Time.max_hours_a_day) return misuse(arena, "hours are more than 0 and at most {d}", .{@as(u32, Time.max_hours_a_day)});
    const by = options.by orelse try git.userName(arena, io, ws.root) orelse return misuse(arena, "who spent it? Give --by NAME (git has no user.name to take it from)", .{});
    const on = if (options.on) |d| approve.parseDate(d) orelse return misuse(arena, "'{s}' is no date; write it like 2027-03-01", .{d}) else approve.today(io);
    const on_text = try arena.print("{d:0>4}-{d:0>2}-{d:0>2}", .{ on.year, on.month, on.day });

    if (ws.graph.plan) |*plan| if (item.task) |task| {
        switch (try time_plan.log(io, arena, ws.root, plan, task, by, day.fromCivil(on.year, on.month, on.day), hours, options.note)) {
            .refused => |why| return misuse(arena, "{s}", .{why}),
            .wrote => |w| return .{ .text = try arena.print("skein: booked {d} hours of {s} to {s} on {s}, in {s}\n", .{ hours, by, item.id, on_text, w.file }) },
        }
    };
    const file = try Time.fileOf(arena, item);
    switch (try time.log(arena, io, ws.root, file, item.id, by, on_text, hours, options.note)) {
        .refused => |why| return misuse(arena, "{s}", .{why}),
        .total => |day_total| return .{ .text = try arena.print("skein: {s} has {d} hours of {s} on {s}, in {s}\n", .{ item.id, day_total, by, on_text, file }) },
    }
}

/// What a work item costs: as the schedule books it, and as logged; null
/// where no one booked or who logged it has a rate
const Cost = struct { planned: ?f64 = null, spent: ?f64 = null };

/// The cost of each row, when anyone has a rate; else none
fn costsOf(io: Io, arena: std.mem.Allocator, ws: *const Workspace, works: []const Work, rows: []const Time.Row, resources: *const Resources) ![]const Cost {
    for (resources.people) |p| {
        if (p.rate != null) break;
    } else return &.{};
    const entries = try schedule.compute(arena, works, resources, try tracking.settings(arena, io, ws.root, &ws.project));
    const out = try arena.alloc(Cost, rows.len);
    for (rows, out) |r, *c| {
        c.* = .{};
        for (entries) |e| if (e.work == r.work) {
            c.planned = e.cost;
        };
        for (r.by) |b| {
            const rate = (resources.person(b.name) orelse continue).rate orelse continue;
            c.spent = (c.spent orelse 0) + b.hours * rate;
        }
    }
    return out;
}

fn report(arena: std.mem.Allocator, rows: []const Time.Row, costs: []const Cost, currency: []const u8, as_json: bool) !Workspace.Outcome {
    if (as_json) {
        var j: Json = .{ .arena = arena };
        try j.beginArray();
        for (rows, 0..) |r, at| {
            try j.beginObject();
            try j.key("item");
            try j.string(r.work.item.id);
            try j.key("estimate");
            if (r.estimate) |e| try j.tenths(e) else try j.optional(null);
            try j.key("spent");
            try j.tenths(r.spent);
            if (costs.len > 0) {
                try j.key("planned_cost");
                if (costs[at].planned) |c| try j.hundredths(c) else try j.optional(null);
                try j.key("spent_cost");
                if (costs[at].spent) |c| try j.hundredths(c) else try j.optional(null);
            }
            try j.key("by");
            try j.beginArray();
            for (r.by) |b| {
                try j.beginObject();
                try j.key("name");
                try j.string(b.name);
                try j.key("hours");
                try j.tenths(b.hours);
                try j.endObject();
            }
            try j.endArray();
            try j.endObject();
        }
        try j.endArray();
        return .{ .text = try j.finish() };
    }
    if (rows.len == 0) return .{ .text = "No work item has an estimate or time spent.\n" };
    var out: std.ArrayList(u8) = .empty;
    var estimate: f64 = 0;
    var spent: f64 = 0;
    var planned_cost: f64 = 0;
    var spent_cost: f64 = 0;
    for (rows, 0..) |r, at| {
        try out.print(arena, "{s}  ", .{r.work.item.id});
        if (r.estimate) |e| try out.print(arena, "estimate {d:.1} h  ", .{e}) else try out.appendSlice(arena, "no estimate    ");
        try out.print(arena, "spent {d:.1} h", .{r.spent});
        if (r.estimate) |e| {
            try out.print(arena, "  ({s}{d:.1} h)", .{ if (r.spent > e) "+" else "", r.spent - e });
            estimate += e;
        }
        spent += r.spent;
        for (r.by, 0..) |b, i| try out.print(arena, "{s}{s} {d:.1}", .{ if (i == 0) "  by " else ", ", b.name, b.hours });
        if (costs.len > 0) {
            const c = costs[at];
            if (c.planned) |p| try out.print(arena, "  cost planned {s}", .{try cost.format(arena, p, currency)});
            if (c.spent) |s| try out.print(arena, "{s} {s}", .{ if (c.planned == null) "  cost spent" else ", spent", try cost.format(arena, s, currency) });
            planned_cost += c.planned orelse 0;
            spent_cost += c.spent orelse 0;
        }
        try out.append(arena, '\n');
    }
    try out.print(arena, "\nIn all: estimate {d:.1} h, spent {d:.1} h", .{ estimate, spent });
    if (costs.len > 0) try out.print(arena, "; cost planned {s}, spent {s}", .{ try cost.format(arena, planned_cost, currency), try cost.format(arena, spent_cost, currency) });
    try out.append(arena, '\n');
    return .{ .text = out.items };
}

fn misuse(arena: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !Workspace.Outcome {
    return .{ .text = try arena.print("skein: " ++ fmt ++ "\n", args), .status = .misuse };
}
