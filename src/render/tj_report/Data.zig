//! What a TaskJuggler report is rendered from (#482): the plan as read,
//! its schedule, who is booked to which task, day by day, and what is
//! charged to which account: the booked hours at the rates of those
//! booked, to the task's account (else its nearest parent's), a task's
//! `charge` `onstart` and `onend` on its first and last day, and an
//! account's `credits` on their days.

const std = @import("std");

const Book = @import("../../planning/Book.zig");
const Graph = @import("../../graph/Graph.zig");
const Model = @import("../../taskjuggler/Model.zig");
const day = @import("../../planning/day.zig");
const gantt = @import("../gantt.zig");
const schedule = @import("../../planning/schedule.zig");
const subject = @import("../../planning/tj_subject.zig");

const Data = @This();

pub const Error = std.mem.Allocator.Error;

/// What the rows of a report are
pub const Kind = enum { task, resource, account };

/// An amount charged to an account, by its place in `model.accounts`, on a day
pub const Charge = struct { account: usize, on: day.Day, amount: f64 };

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
charges: []const Charge = &.{},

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
    var d: Data = .{ .arena = arena, .model = model, .graph = graph, .plan = plan, .entries = entries, .task_of_work = task_of_work, .resource_of_person = resource_of_person };
    d.charges = try d.chargesOf();
    return d;
}

fn chargesOf(self: *const Data) Error![]const Charge {
    var out: std.ArrayList(Charge) = .empty;
    if (self.plan) |plan| for (plan.bookings) |b| {
        const t = self.task_of_work[b.work] orelse continue;
        const account = self.accountOf(t) orelse continue;
        const rate = plan.people[b.person].rate orelse continue;
        try out.append(self.arena, .{ .account = account, .on = b.on, .amount = rate * @as(f64, @floatFromInt(b.slots)) * plan.slot_hours });
    };
    for (self.model.tasks, 0..) |t, i| {
        const account = self.accountOf(i) orelse continue;
        const s = self.span(i) orelse continue;
        if (t.start_charge) |x| try out.append(self.arena, .{ .account = account, .on = @intCast(@divFloor(s.start, 24 * 60)), .amount = x });
        if (t.end_charge) |x| try out.append(self.arena, .{ .account = account, .on = @intCast(@divFloor(@max(s.end, s.start + 1) - 1, 24 * 60)), .amount = x });
    }
    for (self.model.accounts, 0..) |acc, i| for (acc.credits) |c| try out.append(self.arena, .{ .account = i, .on = c.on, .amount = c.amount });
    return out.items;
}

/// The account the task `i` is charged to: its own, else its nearest parent's
fn accountOf(self: *const Data, i: usize) ?usize {
    var at: ?usize = i;
    var n: usize = 0;
    while (at) |x| : (n += 1) {
        if (n > self.model.tasks.len) return null;
        const t = &self.model.tasks[x];
        if (t.account) |id| return self.indexOf(.account, id);
        at = if (t.parent) |p| self.indexOf(.task, p) else null;
    }
    return null;
}

/// What is charged to the account `a` and those under it, on the days
/// `in`, or before the day `before`
pub fn turnover(self: *const Data, a: usize, in: ?Days, before: ?day.Day) f64 {
    var sum: f64 = 0;
    for (self.charges) |c| {
        if (in) |d| if (c.on < d.first or c.on > d.last) continue;
        if (before) |d| if (c.on >= d) continue;
        if (self.under(.account, c.account, a)) sum += c.amount;
    }
    return sum;
}

/// How many tasks, resources or accounts there are
pub fn count(self: *const Data, kind: Kind) usize {
    return switch (kind) {
        .task => self.model.tasks.len,
        .resource => self.model.resources.len,
        .account => self.model.accounts.len,
    };
}

pub fn idOf(self: *const Data, kind: Kind, i: usize) []const u8 {
    return switch (kind) {
        .task => self.model.tasks[i].id,
        .resource => self.model.resources[i].id,
        .account => self.model.accounts[i].id,
    };
}

pub fn parentOf(self: *const Data, kind: Kind, i: usize) ?[]const u8 {
    return switch (kind) {
        .task => self.model.tasks[i].parent,
        .resource => self.model.resources[i].parent,
        .account => self.model.accounts[i].parent,
    };
}

/// The place of the one of the ID `id`
pub fn indexOf(self: *const Data, kind: Kind, id: []const u8) ?usize {
    for (0..self.count(kind)) |i| if (std.mem.eql(u8, self.idOf(kind, i), id)) return i;
    return null;
}

/// Whether `i` is `of` or under it, up its parents
pub fn under(self: *const Data, kind: Kind, i: usize, of: usize) bool {
    var at: ?usize = i;
    var n: usize = 0;
    while (at) |x| : (n += 1) {
        if (x == of) return true;
        if (n > self.count(kind)) return false;
        at = if (self.parentOf(kind, x)) |p| self.indexOf(kind, p) else null;
    }
    return false;
}

/// Whether nothing is under `i`
pub fn isLeaf(self: *const Data, kind: Kind, i: usize) bool {
    const id = self.idOf(kind, i);
    for (0..self.count(kind)) |j| if (self.parentOf(kind, j)) |p| if (std.mem.eql(u8, p, id)) return false;
    return true;
}

pub fn sameParent(a: ?[]const u8, b: ?[]const u8) bool {
    const x = a orelse return b == null;
    const y = b orelse return false;
    return std.mem.eql(u8, x, y);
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
        if (!self.bookedTo(b, t, r)) continue;
        sum += @as(f64, @floatFromInt(b.slots)) * plan.slot_hours;
    }
    return sum;
}

/// The hours booked to `t` by `r`, as `hours` counts them, in the slots
/// that start from the minute `from` to before the minute `to`
pub fn hoursWithin(self: *const Data, t: ?usize, r: ?usize, from: i64, to: i64) f64 {
    const plan = self.plan orelse return 0;
    const slot: i64 = @intFromFloat(@round(plan.slot_hours * 60));
    var sum: f64 = 0;
    for (plan.bookings) |b| {
        const midnight = @as(i64, b.on) * 24 * 60;
        if (midnight + 24 * 60 <= from or midnight >= to or !self.bookedTo(b, t, r)) continue;
        for (b.at) |k| {
            const at = midnight + @as(i64, k) * slot;
            if (at >= from and at < to) sum += plan.slot_hours;
        }
    }
    return sum;
}

/// Whether the booking `b` is of the task `t` (or one under it) and the
/// resource `r` (or one in it), each null for any
fn bookedTo(self: *const Data, b: Book.Booking, t: ?usize, r: ?usize) bool {
    if (t) |want| {
        const ti = self.task_of_work[b.work] orelse return false;
        if (!self.taskUnder(ti, want)) return false;
    }
    if (r) |want| {
        const ri = self.resource_of_person[b.person] orelse return false;
        if (!self.resourceUnder(ri, want)) return false;
    }
    return true;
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
