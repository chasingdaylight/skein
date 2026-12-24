//! A work item: an item of a type with `[planning]`, with the values of
//! its planning roles and its links that plan (predecessors, parent).
//!
//! In a planning repository (`[planning] span`) the work items of the
//! repositories it declares are among them, each known by the name of its
//! repository and its ID there (`compiler:t.parser`), and a link to such an
//! item orders work across repositories.

const std = @import("std");

const Graph = @import("../graph/Graph.zig");
const Item = @import("../graph/Item.zig");
const Network = @import("../network/Network.zig");
const Planning = @import("../schema/Planning.zig");
const Project = @import("../Project.zig");
const Schema = @import("../schema/Schema.zig");
const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const Gap = @import("Gap.zig");
const amount = @import("amount.zig");
const assign = @import("assign.zig");
const day = @import("day.zig");
const from_plan = @import("from_plan.zig");

const Amount = amount.Amount;

const Work = @This();

item: *const Item,
/// what names it: its ID, or `repository:ID` for an item of another repository
id: []const u8,
/// the repository it is in, when not this one
repo: ?[]const u8 = null,
start: ?day.Day = null,
finish: ?day.Day = null,
/// the times of day it starts and ends at, in minutes, where the plan writes them (#554)
start_minute: ?u16 = null,
end_minute: ?u16 = null,
duration: ?Amount = null,
/// the effort expected, in days
estimate: ?Amount = null,
/// working time to wait after what it depends on, negative for a lead
lag: Amount = .none,
/// calendar time to wait after what it depends on, in minutes, as well as
/// `lag` (TaskJuggler's `gapduration`), negative for a lead
gap: i32 = 0,
/// the waits of single links, where the plan gives them (TaskJuggler's
/// gaps on `depends`); the others wait `lag` and `gap`
link_gaps: []const LinkGap = &.{},
/// its span in calendar time, in minutes, in place of a duration of
/// working time (TaskJuggler's `duration`)
elapsed: ?u32 = null,
/// the most a day, and a week, it takes of each of its people
daily: ?Amount = null,
/// the effort still to do, as of the plan's day
remaining: ?Amount = null,
weekly: ?Amount = null,
/// how urgent it is, 1 to 1000: the greater goes first
priority: u32 = default_priority,
/// handles of the people who do it
assignees: []const []const u8 = &.{},
/// what each of its assignees says besides who, where the plan gives it
allocation: []const assign.Options = &.{},
/// what it belongs to: the value of its `milestone` role
milestone: ?[]const u8 = null,
/// the issue on the forge that it is (`#12`)
issue: ?[]const u8 = null,
/// the account its cost is charged to, as written; null to take its parent's
account: ?[]const u8 = null,
/// money charged on its first day and on its last, as written
start_charge: ?[]const u8 = null,
finish_charge: ?[]const u8 = null,
/// whether it is finished: its status is a finished one, or its issue is closed
done: bool = false,
/// when the forge says it is due: its issue's milestone's due day
forge_due: ?day.Day = null,
/// what the item writes that the forge says otherwise of: "assignees"
conflict: ?[]const u8 = null,
/// as written; null when the item names none (`mode`)
written_mode: ?[]const u8 = null,
/// the first and last day it may start, and end on, where the plan says
/// (TaskJuggler's `minstart`, `maxstart`, `minend`, `maxend`): checked only
min_start: ?day.Day = null,
max_start: ?day.Day = null,
min_end: ?day.Day = null,
max_end: ?day.Day = null,
/// the items it follows (its predecessors), by `id`
after: []const []const u8 = &.{},
/// the work items it is part of, by `id`
parents: []const []const u8 = &.{},
/// its dependencies other than finish to start
bounds: []const Bound = &.{},
/// work done that the plan books to it (TaskJuggler's `booking`, #476)
bookings: []const Booking = &.{},
/// the effort done and the effort left, where the plan says
/// (TaskJuggler's `effortdone`, `effortleft`)
effort_done: ?Amount = null,
effort_left: ?Amount = null,
/// the shifts it is worked in, in their intervals (TaskJuggler's `shifts`)
shifts: []const Calendar.Shift = &.{},

/// A person booked to it from one moment to another, as the plan writes it
pub const Booking = struct {
    handle: []const u8,
    /// the first moment and the one after the last
    from: Clock.Moment,
    to: Clock.Moment,
    /// 1 books hours off duty too, 2 days of leave too
    overtime: u8 = 0,
    /// 1 lets hours off duty go unbooked, 2 days of leave too
    sloppy: u8 = 0,
    file: []const u8,
    line: u32,
};

/// What a link to `target` waits
pub const LinkGap = struct { target: []const u8, gap: Gap };

/// A dependency other than finish to start, written on the dependent work
pub const Bound = struct {
    kind: enum { start_to_start, finish_to_finish, start_to_finish },
    /// the work it depends on, by `id`
    target: []const u8,
};

/// Its mode: as written, else fixed with a start and float without
pub fn mode(self: *const Work) ?Planning.Mode {
    if (self.written_mode) |m| return std.meta.stringToEnum(Planning.Mode, m);
    return if (self.start != null) .fixed else .float;
}

/// Whether its length is known: a duration, an estimate, or a start and a finish
pub fn hasLength(self: *const Work) bool {
    return self.duration != null or self.elapsed != null or self.estimate != null or (self.start != null and self.finish != null);
}

/// Its last day: as written, else from its start and duration; null when
/// neither is known
pub fn lastDay(self: *const Work, calendar: *const Calendar) ?day.Day {
    if (self.finish) |f| return f;
    const start = self.start orelse return null;
    if (self.elapsed) |m| return start + @as(day.Day, @intCast((m -| 1) / Clock.day_minutes));
    return calendar.finishOf(start, (self.duration orelse return null).wholeDays(calendar));
}

pub const Moments = struct { start: Clock.Moment, end: ?Clock.Moment };

/// Its start and end as moments, where the plan writes a time of day for
/// either (#554): the end as written, else after its size from the start;
/// null when neither has a time
pub fn writtenMoments(self: *const Work, clock: Clock, calendar: *const Calendar) ?Moments {
    if (self.start_minute == null and self.end_minute == null) return null;
    const s = self.start orelse return null;
    const start = Clock.at(s, self.start_minute orelse 0);
    if (self.finish) |f| return .{ .start = start, .end = if (self.end_minute) |m| Clock.at(f, m) else Clock.at(f + 1, 0) };
    if (self.elapsed) |m| return .{ .start = start, .end = start + m };
    if (self.duration) |d| return .{ .start = start, .end = clock.afterWorking(calendar, start, clock.nearest(d.hours(calendar))) };
    return .{ .start = start, .end = null };
}

/// The working days it spans when its size alone says: its duration, else
/// its estimate, else one
pub fn spanDays(self: *const Work, calendar: *const Calendar) u32 {
    if (self.elapsed) |m| return @max(1, (m + Clock.day_minutes - 1) / Clock.day_minutes);
    const size: Amount = self.duration orelse self.estimate orelse .days(1);
    return size.wholeDays(calendar);
}

/// The first line of its text, else its ID
pub fn title(self: *const Work) []const u8 {
    const text = std.mem.trim(u8, self.item.text, " \t\r\n");
    const end = std.mem.findAny(u8, text, "\r\n") orelse text.len;
    return if (end > 0) text[0..end] else self.id;
}

/// Whether it is a milestone: a duration of nothing
pub fn isMilestone(self: *const Work) bool {
    return if (self.duration) |d| d.isZero() else false;
}

/// What its link to `target` waits
pub fn gapTo(self: *const Work, target: []const u8) Gap {
    for (self.link_gaps) |g| if (std.mem.eql(u8, g.target, target)) return g.gap;
    return .{ .lag = self.lag, .gap = self.gap };
}

/// The first moment it may start after the predecessor `target` ends at `m`
pub fn afterGap(self: *const Work, c: Clock, calendar: *const Calendar, target: []const u8, m: Clock.Moment) Clock.Moment {
    return self.gapTo(target).after(c, calendar, m);
}

/// The last moment the predecessor `target` may end for it to start at `m`
pub fn beforeGap(self: *const Work, c: Clock, calendar: *const Calendar, target: []const u8, m: Clock.Moment) Clock.Moment {
    return self.gapTo(target).before(c, calendar, m);
}

/// Whether it takes its people's effort until done: an estimate and no span
/// Whether it has an estimate of more than nothing
pub fn estimated(self: *const Work) bool {
    const e = self.estimate orelse return false;
    return !e.isZero();
}

pub fn byEffort(self: *const Work) bool {
    return self.estimate != null and self.duration == null and self.elapsed == null and self.assignees.len > 0;
}

/// The priority of work that names none
pub const default_priority = 500;

/// The priority a value of the attribute `name` gives: a number from 1 to
/// 1000 as it is; a value of an attribute that declares its values by its
/// place among them, the later the more urgent; the default otherwise
fn priorityOf(t: *const Schema.ItemType, name: []const u8, value: []const u8) u32 {
    if (std.fmt.parseInt(u32, value, 10)) |n| return std.math.clamp(n, 1, 1000) else |_| {}
    for (t.attributes) |a| {
        if (!std.mem.eql(u8, a.name, name)) continue;
        for (a.values, 1..) |v, place| {
            if (std.mem.eql(u8, v, value)) return @intCast(place * 1000 / a.values.len);
        }
    }
    return default_priority;
}

const Edges = std.StringHashMapUnmanaged(std.ArrayList([]const u8));

/// The work items of `graph`, in its order, with their planning links
pub fn collect(arena: std.mem.Allocator, schema: *const Schema, graph: *const Graph) std.mem.Allocator.Error![]Work {
    var out: std.ArrayList(Work) = .empty;
    var after: Edges = .empty;
    try gather(arena, &out, &after, schema, graph, null, null);
    return withPredecessors(&out, &after);
}

/// As `collect`; and in a planning repository, the work items of the
/// repositories it declares too
pub fn collectAll(arena: std.mem.Allocator, project: *const Project, graph: *const Graph) std.mem.Allocator.Error![]Work {
    const network = graph.others orelse return collect(arena, &project.schema, graph);
    if (!project.planning_span) return collect(arena, &project.schema, graph);
    var out: std.ArrayList(Work) = .empty;
    var after: Edges = .empty;
    try gather(arena, &out, &after, &project.schema, graph, null, network);
    for (network.members) |*m| {
        if (m.unavailable != null) continue;
        try gather(arena, &out, &after, &m.project.schema, &m.graph, m.repository.name, network);
    }
    return withPredecessors(&out, &after);
}

fn withPredecessors(out: *std.ArrayList(Work), after: *const Edges) []Work {
    for (out.items) |*w| {
        if (after.get(w.id)) |l| w.after = l.items;
    }
    return out.items;
}

/// `id`, as `repo:id` for an item of the repository `repo`
pub fn qualify(arena: std.mem.Allocator, repo: ?[]const u8, id: []const u8) std.mem.Allocator.Error![]const u8 {
    const name = repo orelse return id;
    return arena.print("{s}:{s}", .{ name, id });
}

/// Adds the work items of `graph` (of the repository `repo`, null for this
/// one) to `out`, and their links to `after` and their `parents`. A link of
/// this repository to an item of another that `network` resolves orders
/// work across them. With a plan, the work is its tasks, in its order.
fn gather(arena: std.mem.Allocator, out: *std.ArrayList(Work), after: *Edges, schema: *const Schema, graph: *const Graph, repo: ?[]const u8, network: ?*const Network) std.mem.Allocator.Error!void {
    const first = out.items.len;
    for (graph.items) |*item| {
        const t = schema.itemType(item.type_name) orelse continue;
        const p = t.planning orelse continue;
        if (item.isTombstone(t)) continue;
        var w: Work = .{ .item = item, .id = try qualify(arena, repo, item.id), .repo = repo };
        if (graph.plan) |*plan| {
            // work with no task is not scheduled
            try from_plan.fill(arena, &w, &plan.model, &plan.model.tasks[item.task orelse continue]);
        } else try fromAttributes(arena, &w, t, &p, item, repo);
        w.done = Schema.names.contains(p.doneStatuses(t.statuses, t.tombstone), item.effectiveStatus(t));
        try out.append(arena, w);
    }
    if (graph.plan) |*plan| {
        var ids: from_plan.Ids = .empty;
        for (graph.items) |item| if (item.task) |i| try ids.put(arena, plan.model.tasks[i].id, item.id);
        for (out.items[first..]) |*w| {
            const task = w.item.task orelse continue;
            for (try from_plan.order(arena, w, &plan.model.tasks[task], &ids, repo)) |before| try addAfter(arena, after, w.id, before);
        }
        try from_plan.scopes(arena, out.items[first..], &plan.model);
        return;
    }
    for (out.items[first..]) |*w| try linksOf(arena, w, after, schema, graph, repo, network);
}

/// Gives `w` the values of its item's attributes, by the planning roles of its type
fn fromAttributes(arena: std.mem.Allocator, w: *Work, t: *const Schema.ItemType, p: *const Planning, item: *const Item, repo: ?[]const u8) std.mem.Allocator.Error!void {
    if (p.attribute(.start)) |a| w.start = if (item.attribute(a)) |v| day.parse(v) else null;
    if (p.attribute(.finish)) |a| w.finish = if (item.attribute(a)) |v| day.parse(v) else null;
    if (p.attribute(.duration)) |a| w.duration = if (item.attribute(a)) |v| amount.parse(v) else null;
    if (p.attribute(.estimate)) |a| w.estimate = if (item.attribute(a)) |v| amount.parse(v) else null;
    if (p.attribute(.lag)) |a| w.lag = if (item.attribute(a)) |v| amount.parseSigned(v) orelse .none else .none;
    if (p.attribute(.remaining)) |a| w.remaining = if (item.attribute(a)) |v| amount.parse(v) else null;
    if (p.attribute(.daily)) |a| w.daily = if (item.attribute(a)) |v| amount.parse(v) else null;
    if (p.attribute(.weekly)) |a| w.weekly = if (item.attribute(a)) |v| amount.parse(v) else null;
    if (p.attribute(.assignees)) |a| for (item.attributes) |attr| {
        if (!std.mem.eql(u8, attr.name, a)) continue;
        w.assignees = if (attr.values.len > 0) attr.values else try arena.dupe([]const u8, &.{attr.value});
    };
    if (p.attribute(.priority)) |a| if (item.attribute(a)) |v| {
        w.priority = priorityOf(t, a, v);
    };
    if (p.attribute(.mode)) |a| w.written_mode = item.attribute(a);
    if (p.attribute(.milestone)) |a| if (item.attribute(a)) |m| {
        // a milestone of another repository's own is named with its repository
        w.milestone = if (repo != null and std.mem.findScalar(u8, m, ':') == null) try qualify(arena, repo, m) else m;
    };
    if (p.attribute(.issue)) |a| w.issue = item.attribute(a);
    if (p.attribute(.account)) |a| w.account = item.attribute(a);
    if (p.attribute(.start_charge)) |a| w.start_charge = item.attribute(a);
    if (p.attribute(.finish_charge)) |a| w.finish_charge = item.attribute(a);
}

/// The links of `w`'s item that plan: `a precedes b` and `b follows a`
/// make a a predecessor of b; `a parent b` makes b a parent of a
fn linksOf(arena: std.mem.Allocator, w: *Work, after: *Edges, schema: *const Schema, graph: *const Graph, repo: ?[]const u8, network: ?*const Network) std.mem.Allocator.Error!void {
    var parents: std.ArrayList([]const u8) = .empty;
    var bounds: std.ArrayList(Bound) = .empty;
    for (w.item.links) |link| {
        const role = (schema.linkType(link.type_name) orelse continue).planning orelse continue;
        const target = (try targetOf(arena, graph, repo, network, link.target)) orelse continue;
        switch (role) {
            .precedes => try addAfter(arena, after, target, w.id),
            .follows => try addAfter(arena, after, w.id, target),
            .start_to_start => try bounds.append(arena, .{ .kind = .start_to_start, .target = target }),
            .finish_to_finish => try bounds.append(arena, .{ .kind = .finish_to_finish, .target = target }),
            .start_to_finish => try bounds.append(arena, .{ .kind = .start_to_finish, .target = target }),
            .parent => try parents.append(arena, target),
            .blocks => {},
        }
    }
    w.parents = parents.items;
    w.bounds = bounds.items;
}
/// Records `before` as a predecessor of `later`
fn addAfter(arena: std.mem.Allocator, after: *Edges, later: []const u8, before: []const u8) std.mem.Allocator.Error!void {
    const e = try after.getOrPut(arena, later);
    if (!e.found_existing) e.value_ptr.* = .empty;
    try e.value_ptr.append(arena, before);
}

/// What a link's target names among the work items: its `id` here, or, for
/// an item of another repository (`name:id`) of this repository's network,
/// that
fn targetOf(arena: std.mem.Allocator, graph: *const Graph, repo: ?[]const u8, network: ?*const Network, target: []const u8) std.mem.Allocator.Error!?[]const u8 {
    if (graph.find(target) orelse graph.formerly(target)) |found| return try qualify(arena, repo, found.id);
    // only this repository's links to others place work across them
    if (repo != null) return null;
    const n = network orelse return null;
    if (Network.split(target) == null) return null;
    return switch (n.resolve(target)) {
        .item => |f| try qualify(arena, f.member.repository.name, f.item.id),
        else => null,
    };
}

/// The work item `id` among `works`
pub fn find(works: []const Work, id: []const u8) ?*const Work {
    for (works) |*w| if (std.mem.eql(u8, w.id, id)) return w;
    return null;
}
