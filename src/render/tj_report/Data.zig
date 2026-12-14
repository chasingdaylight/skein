//! What a TaskJuggler report is rendered from (#482): the plan as read,
//! its schedule, and who is booked to which task, day by day.

const std = @import("std");

const Graph = @import("../../graph/Graph.zig");
const Model = @import("../../taskjuggler/Model.zig");
const day = @import("../../planning/day.zig");
const gantt = @import("../gantt.zig");
const schedule = @import("../../planning/schedule.zig");
const subject = @import("../../planning/tj_subject.zig");

const Data = @This();

pub const Error = std.mem.Allocator.Error;

arena: std.mem.Allocator,
model: *const Model,
graph: *const Graph,
/// the schedule; null when there is none
plan: ?*const gantt.Plan,
/// each task's entry of the schedule, by its place in `model.tasks`
entries: []const ?*const schedule.Entry,
/// each work item's task, and each person's resource, by place
task_of_work: []const ?usize,
resource_of_person: []const ?usize,

pub fn init(arena: std.mem.Allocator, model: *const Model, graph: *const Graph, plan: ?*const gantt.Plan) Error!Data {
    const entries: []const ?*const schedule.Entry = if (plan) |p| try subject.entriesOf(arena, model, p.entries) else blk: {
        const none = try arena.alloc(?*const schedule.Entry, model.tasks.len);
        @memset(none, null);
        break :blk none;
    };
    const works = if (plan) |p| p.works else &.{};
    const task_of_work = try arena.alloc(?usize, works.len);
    for (works, task_of_work) |w, *t| t.* = if (w.repo != null) null else if (w.item.task) |x| x else null;
    const people = if (plan) |p| p.people else &.{};
    const resource_of_person = try arena.alloc(?usize, people.len);
    for (people, resource_of_person) |person, *r| {
        r.* = null;
        for (model.resources, 0..) |res, i| if (std.mem.eql(u8, model.handle(res.id), person.handle)) {
            r.* = i;
        };
    }
    return .{ .arena = arena, .model = model, .graph = graph, .plan = plan, .entries = entries, .task_of_work = task_of_work, .resource_of_person = resource_of_person };
}

/// A span of days, the first and the last, of a report's period
pub const Days = struct { first: day.Day, last: day.Day };

/// Whether the task `i` is `of` or under it
pub fn taskUnder(self: *const Data, i: usize, of: usize) bool {
    const a = self.model.tasks[i].id;
    const b = self.model.tasks[of].id;
    return std.mem.eql(u8, a, b) or (a.len > b.len and std.mem.startsWith(u8, a, b) and a[b.len] == '.');
}

/// Whether the resource `i` is `of` or in its group, or a group in it
pub fn resourceUnder(self: *const Data, i: usize, of: usize) bool {
    var at: ?[]const u8 = self.model.resources[i].id;
    const want = self.model.resources[of].id;
    var n: usize = 0;
    while (at) |id| : (n += 1) {
        if (std.mem.eql(u8, id, want)) return true;
        if (n > self.model.resources.len) return false;
        const r = self.model.resource(id) orelse return false;
        at = r.parent;
    }
    return false;
}

/// The hours booked to the task `t` (and those under it) by the resource
/// `r` (and those in it), each null for any, on the days `in`, or before
/// the day `before`
pub fn hours(self: *const Data, t: ?usize, r: ?usize, in: ?Days, before: ?day.Day) f64 {
    const plan = self.plan orelse return 0;
    var sum: f64 = 0;
    for (plan.bookings) |b| {
        if (in) |d| if (b.on < d.first or b.on > d.last) continue;
        if (before) |d| if (b.on >= d) continue;
        if (t) |want| {
            const ti = self.task_of_work[b.work] orelse continue;
            if (!self.taskUnder(ti, want)) continue;
        }
        if (r) |want| {
            const ri = self.resource_of_person[b.person] orelse continue;
            if (!self.resourceUnder(ri, want)) continue;
        }
        sum += @as(f64, @floatFromInt(b.slots)) * plan.slot_hours;
    }
    return sum;
}

/// The start and end of the task `i` as scheduled: the earliest of it and
/// those under it, and the latest
pub fn span(self: *const Data, i: usize) ?struct { start: i64, end: i64 } {
    var start: ?i64 = null;
    var end: ?i64 = null;
    for (self.model.tasks, 0..) |_, j| {
        if (!self.taskUnder(j, i)) continue;
        const e = self.entries[j] orelse continue;
        if (e.startMoment()) |s| start = if (start) |x| @min(x, s) else s;
        if (e.endMoment()) |x| end = if (end) |y| @max(x, y) else x;
    }
    return .{ .start = start orelse return null, .end = end orelse return null };
}

/// The day of `now`, as the plan gives it, else today
pub fn today(self: *const Data) day.Day {
    if (self.model.now) |n| return n;
    return if (self.plan) |p| p.today else 0;
}
