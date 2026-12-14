//! The schedules of the plan's other scenarios (#481): for each active one
//! after the first, the project read again as that scenario and scheduled,
//! for `skein schedule` to store, `skein check` to check and the Gantt to
//! draw.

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
        if (try read(io, arena, root, project, graph, offline, s.id)) |x| try out.append(arena, x);
    }
    return out.items;
}

/// The active scenario `id` of `graph`'s plan, read and scheduled; null
/// when the plan has none of that ID, or it is not active
pub fn one(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, graph: *const Graph, offline: bool, id: []const u8) !?Scenario {
    const plan = if (graph.plan) |*p| p else return null;
    const s = plan.scenario(id) orelse return null;
    if (!s.active) return null;
    return read(io, arena, root, project, graph, offline, id);
}

fn read(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, graph: *const Graph, offline: bool, id: []const u8) !?Scenario {
    // what is wrong with the files was reported as the first was read
    var ignored: Report = .{ .arena = arena };
    const p = try arena.create(Project);
    p.* = try Project.load(io, arena, root, &ignored);
    p.unsaved = project.unsaved;
    p.baseline = project.baseline;
    p.scenario = id;
    const g = try arena.create(Graph);
    g.* = try Graph.load(io, arena, root, p, &ignored);
    g.others = graph.others;
    const plan = if (g.plan) |*x| x else return null;
    plan.settle(p);
    const r = try arena.create(Resources);
    r.* = try Resources.fromPlan(arena, plan);
    const collected = try planning_forge.collect(io, arena, root, p, g, offline);
    const entries = try schedule.compute(arena, collected.works, r, try tracking.settings(io, arena, root, p));
    return .{ .id = id, .project = p, .graph = g, .resources = r, .entries = entries };
}
