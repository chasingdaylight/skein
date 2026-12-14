//! The schedule for rendering: computed from the items with the project's
//! calendar, as `skein schedule` stores it; the schedules stored at
//! baselines; the plan's other scenarios (#481); and a milestone's history
//! for burndown and burnup charts, read from git.

const std = @import("std");
const Io = std.Io;

const Calendar = @import("../planning/Calendar.zig");
const Clock = @import("../planning/Clock.zig");
const baseline_schedule = @import("../planning/baseline_schedule.zig");
const earned = @import("../planning/earned.zig");
const Resources = @import("../planning/Resources.zig");
const Report = @import("../Report.zig");
const Time = @import("../planning/Time.zig");
const Work = @import("../planning/Work.zig");
const Workspace = @import("../commands/Workspace.zig");
const burn = @import("../planning/burn.zig");
const day = @import("../planning/day.zig");
const gantt = @import("gantt.zig");
const planning_forge = @import("../planning/forge.zig");
const tracking = @import("../planning/tracking.zig");
const git = @import("../git.zig");
const schedule = @import("../planning/schedule.zig");
const scenario_schedules = @import("../planning/scenario_schedules.zig");
const stored = @import("../planning/stored.zig");

/// The plan of the project; null when it has no work items. All of it is
/// in `arena`.
pub fn load(io: Io, arena: std.mem.Allocator, ws: *const Workspace, offline: bool) !?*const gantt.Plan {
    const works = (try planning_forge.collect(io, arena, ws.root, &ws.project, &ws.graph, offline)).works;
    if (works.len == 0) return null;
    // the resources file's mistakes are `check`'s to report
    var ignored: Report = .{ .arena = arena };
    const resources = try arena.create(Resources);
    resources.* = try Resources.of(io, arena, ws, &ignored) orelse .none;
    const calendar = &resources.calendar;
    const spent = try Time.load(io, arena, ws.root, &ignored);
    const at = try arena.create(History);
    const scenarios = try arena.create(std.StringHashMapUnmanaged(?[]const schedule.Entry));
    scenarios.* = .empty;
    at.* = .{ .io = io, .arena = arena, .root = ws.root, .works = works, .ws = ws, .offline = offline, .scenarios = scenarios };
    const settings = try tracking.settings(io, arena, ws.root, &ws.project);
    const planned = try schedule.plan(arena, works, resources, settings);
    const plan = try arena.create(gantt.Plan);
    plan.* = .{
        .works = works,
        .spent = spent.all.items,
        .hours_a_day = calendar.hours,
        .entries = planned.entries,
        .bookings = planned.book.all.items,
        .slot_hours = planned.book.slot,
        .people = resources.people,
        .calendar = calendar,
        .currency = resources.currency,
        .baseline = History.bars,
        .burn = History.points,
        .scenario_id = if (ws.graph.plan) |*p| p.model.scenario else "",
        .scenario = History.scenario,
        .baseline_ctx = at,
        .today = @intCast(@divFloor(Io.Clock.real.now(io).toSeconds(), 86400)),
        .as_of = settings.as_of orelse if (settings.now) |m| Clock.dayOf(m) else null,
        .base = History.base,
    };
    return plan;
}

/// What the plan reads from git, and the project as it is
const History = struct {
    io: Io,
    arena: std.mem.Allocator,
    root: Io.Dir,
    works: []const Work,
    ws: *const Workspace,
    offline: bool,
    /// the other scenarios' schedules, each read once
    scenarios: *std.StringHashMapUnmanaged(?[]const schedule.Entry),

    fn bars(ctx: *const anyopaque, name: []const u8) gantt.Error!?[]const gantt.Bar {
        const self: *const History = @ptrCast(@alignCast(ctx));
        // a name git could take for an option is no tag
        if (name.len == 0 or name[0] == '-') return null;
        const text = try git.output(self.io, self.arena, self.root, &.{ "show", try self.arena.print("refs/tags/{s}:{s}", .{ name, stored.toml_file }) }) orelse return null;
        return gantt.barsOf(self.arena, text);
    }

    fn scenario(ctx: *const anyopaque, id: []const u8) gantt.Error!?[]const schedule.Entry {
        const self: *const History = @ptrCast(@alignCast(ctx));
        if (self.scenarios.get(id)) |known| return known;
        const got = try scenario_schedules.one(self.io, self.arena, self.root, &self.ws.project, &self.ws.graph, self.offline, id);
        const entries: ?[]const schedule.Entry = if (got) |s| s.entries else null;
        try self.scenarios.put(self.arena, id, entries);
        return entries;
    }

    fn base(ctx: *const anyopaque, name: []const u8) gantt.Error!?[]const earned.Base {
        const self: *const History = @ptrCast(@alignCast(ctx));
        return baseline_schedule.load(self.io, self.arena, self.root, &self.ws.project, &self.ws.graph, self.offline, name);
    }

    fn points(ctx: *const anyopaque, milestone: []const u8, first: day.Day, last: day.Day, count: burn.Count) gantt.Error![]const burn.Point {
        const self: *const History = @ptrCast(@alignCast(ctx));
        const today: day.Day = @intCast(@divFloor(Io.Clock.real.now(self.io).toSeconds(), 86400));
        return burn.compute(self.io, self.arena, self.root, .{ .works = self.works }, milestone, first, last, today, count);
    }
};
