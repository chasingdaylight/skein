//! Each person's load, week by week: the hours the schedule books them
//! (schedule.zig), beside what the person can work that week. Work without
//! dates books nobody until it is scheduled.

const std = @import("std");
const Io = std.Io;

const Graph = @import("../graph/Graph.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Resources = @import("Resources.zig");
const Work = @import("Work.zig");
const cost = @import("cost.zig");
const day = @import("day.zig");
const planning_forge = @import("forge.zig");
const schedule = @import("schedule.zig");

const Error = std.mem.Allocator.Error;

pub const Week = struct {
    monday: day.Day,
    hours: f64 = 0,
    capacity: f64 = 0,
    /// the hours at the person's rate; null when they have none
    cost: ?f64 = null,
};

pub const Load = struct {
    person: *const Resources.Person,
    /// in order, each week with work
    weeks: []const Week,
};

pub fn compute(arena: std.mem.Allocator, works: []const Work, resources: *const Resources, settings: schedule.Settings) Error![]const Load {
    const plan = try schedule.plan(arena, works, resources, settings);
    var out: std.ArrayList(Load) = .empty;
    for (resources.people, 0..) |*p, at| {
        var weeks: std.array_hash_map.Auto(day.Day, Week) = .empty;
        for (plan.book.all.items) |b| {
            if (b.person != at) continue;
            const e = try weeks.getOrPut(arena, day.monday(b.on));
            if (!e.found_existing) e.value_ptr.* = .{ .monday = day.monday(b.on) };
            e.value_ptr.hours += plan.book.hoursOf(b.slots);
            if (p.rate) |r| e.value_ptr.cost = e.value_ptr.hours * r;
        }
        const sorted = weeks.values();
        std.mem.sort(Week, sorted, {}, struct {
            fn lt(_: void, a: Week, b: Week) bool {
                return a.monday < b.monday;
            }
        }.lt);
        for (sorted) |*week| {
            for (0..7) |i| week.capacity += p.capacity(week.monday + @as(day.Day, @intCast(i)));
        }
        try out.append(arena, .{ .person = p, .weeks = sorted });
    }
    return out.items;
}

/// Reports assignees, and alternatives (`ann|ben`), that are neither
/// among the people nor a team, and accounts that are not there
pub fn check(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, graph: *const Graph, resources: *const Resources, offline: bool, report: *Report) !void {
    const works = (try planning_forge.collect(io, arena, root, project, graph, offline)).works;
    try cost.check(works, resources, report);
    for (works) |*w| for (w.assignees) |written| {
        var parts = std.mem.splitScalar(u8, written, '|');
        while (parts.next()) |raw| {
            const a = std.mem.trim(u8, raw, " ");
            if (a.len == 0 or resources.person(a) != null or resources.team(a) != null) continue;
            try report.add(w.item.file, w.item.line, 1, "{s}: '{s}' is not among the people of {s}", .{ w.item.id, a, Resources.file });
        }
    };
}
