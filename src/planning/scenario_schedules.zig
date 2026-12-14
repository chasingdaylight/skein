//! The schedules of the plan's other scenarios (#481): for each active one
//! after the first, the project read again as that scenario and scheduled,
//! for `skein schedule` to store and `skein check` to check.

const std = @import("std");
const Io = std.Io;

const Graph = @import("../graph/Graph.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Resources = @import("Resources.zig");
const planning_forge = @import("forge.zig");
const schedule = @import("schedule.zig");
const tracking = @import("tracking.zig");

/// A scenario read and scheduled
pub const Scenario = struct {
    id: []const u8,
    project: *const Project,
    graph: *const Graph,
    resources: *const Resources,
    entries: []schedule.Entry,
};

/// Each active scenario of `graph`'s plan other than its first, in the
/// order declared; none without a plan
pub fn others(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, graph: *const Graph, offline: bool) ![]const Scenario {
    const plan = if (graph.plan) |*p| p else return &.{};
    var out: std.ArrayList(Scenario) = .empty;
    for (plan.scenarios, 0..) |s, i| {
        if (i == 0 or !s.active) continue;
        // what is wrong with the files was reported as the first was read
        var ignored: Report = .{ .arena = arena };
        const p = try arena.create(Project);
        p.* = try Project.load(io, arena, root, &ignored);
        p.unsaved = project.unsaved;
        p.baseline = project.baseline;
        p.scenario = s.id;
        const g = try arena.create(Graph);
        g.* = try Graph.load(io, arena, root, p, &ignored);
        g.others = graph.others;
        const read = if (g.plan) |*x| x else continue;
        read.settle(p);
        const r = try arena.create(Resources);
        r.* = try Resources.fromPlan(arena, read);
        const collected = try planning_forge.collect(io, arena, root, p, g, offline);
        const entries = try schedule.compute(arena, collected.works, r, try tracking.settings(io, arena, root, p));
        try out.append(arena, .{ .id = s.id, .project = p, .graph = g, .resources = r, .entries = entries });
    }
    return out.items;
}
