//! The schedule of the work items, by the availability of the people who
//! do them (design, section 10.6; after TaskJuggler's model, in code of
//! Skein's own).
//!
//! Fixed items keep the dates written for them, and their people are
//! booked on those dates first. Float items are then taken in order: the
//! higher priority first, then the more contended path (criticalness.zig),
//! then the order of the plan; each time, the first in that order whose
//! start is known. A float item starts no earlier than the first working
//! day after all its predecessors have finished (plus its lag), or, with
//! none, when its parent starts, or on the plan's start.
//!
//! How long it takes follows from its size. An estimate is effort: its
//! people are booked day by day, each for the hours they have free, until
//! it is put in, and it finishes on the last of those days. A duration is
//! a span of working days: it does not move, and its people are booked in
//! it where they are free (up to its estimate, when it has both). No
//! booking is taken back for work placed later. What its people can give
//! it on a day is in Offer.zig; one of an efficiency other than 1 does
//! that much work in each hour booked.
//!
//! A parent with neither predecessors nor a parent's start spans its
//! children. Then the slack of each and the critical path (slack.zig).

const std = @import("std");

const Book = @import("Book.zig");
const Calendar = @import("Calendar.zig");
const Offer = @import("Offer.zig");
const Planning = @import("../schema/Planning.zig");
const Project = @import("../Project.zig");
const Resources = @import("Resources.zig");
const Time = @import("Time.zig");
const Work = @import("Work.zig");
const assign = @import("assign.zig");
const criticalness = @import("criticalness.zig");
const day = @import("day.zig");
const slack = @import("slack.zig");
const tracking = @import("tracking.zig");

const Error = std.mem.Allocator.Error;

/// The longest skein looks for room for work, in days
pub const horizon = 1830;

pub const Source = enum {
    /// the dates written for a fixed item
    written,
    /// computed from predecessors, parents, children or people's time
    computed,
    /// a float item with nothing to schedule it from, or with no room
    unscheduled,
    /// its finish is the due day of its issue's milestone on the forge, its
    /// start that many working days before
    forge,
};

/// What the project's `[schedule]` says of how to schedule
pub const Settings = struct {
    /// the minutes of a slot
    slot: u16 = 60,
    /// where float work with nothing else to place it starts
    start: ?day.Day = null,
    /// how one of alternatives is picked
    select: assign.Select = .least_asked,
    /// the day the plan is as of, and the hours logged (tracking.zig)
    as_of: ?day.Day = null,
    logged: []const Time.Entry = &.{},

    /// The settings of the project's configuration, without the hours
    /// logged: tracking.settings reads those
    pub fn of(project: *const Project) Settings {
        return .{ .slot = project.schedule_slot, .start = project.schedule_start, .select = project.schedule_select, .as_of = project.schedule_as_of };
    }
};

/// The hours of a person booked to a task
pub const Share = struct { handle: []const u8, hours: f64 };

pub const Entry = struct {
    work: *const Work,
    mode: Planning.Mode,
    source: Source,
    start: ?day.Day = null,
    finish: ?day.Day = null,
    /// working days it can slip without moving the end of the plan
    slack: ?u32 = null,
    /// the hours it asks of the people listed, and those it got, with
    /// those logged before the plan's day, which are among them
    wanted: f64 = 0,
    hours: f64 = 0,
    logged: f64 = 0,
    /// who is booked to it, in the order of the people
    booked: []const Share = &.{},
    /// how contended its path is (criticalness.zig)
    criticalness: f64 = 0,
    /// who does it: its assignees, a team for its members, one of
    /// alternatives; once `picked`
    assigned: []const []const u8 = &.{},
    picked: bool = false,
    /// its people have no room for its effort within the horizon
    stuck: bool = false,

    pub fn critical(self: *const Entry) bool {
        return self.slack != null and self.slack.? == 0;
    }

    /// Whether it got fewer hours than it asks
    pub fn short(self: *const Entry) bool {
        return self.wanted > self.hours + 0.01;
    }
};

pub const Plan = struct {
    entries: []Entry,
    book: Book,
};

pub fn compute(arena: std.mem.Allocator, works: []const Work, resources: *const Resources, settings: Settings) Error![]Entry {
    return (try plan(arena, works, resources, settings)).entries;
}

const Placer = struct {
    arena: std.mem.Allocator,
    works: []const Work,
    entries: []Entry,
    calendar: *const Calendar,
    book: Book,
    has_children: []bool,
    /// slots of work, per entry: asked of the people listed, and done
    wanted: []f64,
    got: []f64,
    resources: *const Resources,
    select: assign.Select,
    /// each person's criticalness, for `least_asked`
    contention: []const f64,
    as_of: ?day.Day,
    logs: tracking.Logs,

    /// Whether entry `i` is finished, and the plan is as of a day: it books
    /// nothing more than was logged
    fn finished(self: *const Placer, i: usize) bool {
        return self.as_of != null and self.entries[i].work.done;
    }

    /// The slots logged on entry `i` before the plan's day
    fn loggedSlots(self: *const Placer, i: usize) f64 {
        return self.logs.hours[i] / self.book.slot;
    }

    /// The slots of effort entry `i` has left: as of the plan's day, its
    /// `remaining`, else its estimate less what was logged
    fn todo(self: *const Placer, i: usize) f64 {
        const w = self.entries[i].work;
        if (self.as_of != null) if (w.remaining) |r| return @floatFromInt(self.book.slotsOf(r.hours(self.calendar)));
        const all: f64 = @floatFromInt(self.book.slotsOf(w.estimate.?.hours(self.calendar)));
        return @max(0, all - self.loggedSlots(i));
    }

    /// `d`, or the plan's day when that is later
    fn notBefore(self: *const Placer, d: day.Day) day.Day {
        const a = self.as_of orelse return d;
        return @max(d, self.calendar.atOrAfter(a));
    }

    /// Who does the work of entry `i`, picked the first time it is asked
    /// and kept: one of each alternatives, none picked twice
    fn who(self: *Placer, i: usize) Error![]const []const u8 {
        const e = &self.entries[i];
        if (e.picked) return e.assigned;
        var out: std.ArrayList([]const u8) = .empty;
        for (try assign.choices(self.arena, self.resources, e.work.assignees)) |options| {
            var best: ?[]const u8 = null;
            var lowest: f64 = 0;
            for (options) |h| {
                if (assign.among(out.items, h)) continue;
                const p = self.book.personOf(h);
                // one who is not among the people only when nobody else is left
                const score: f64 = if (p) |x| switch (self.select) {
                    .first => 0,
                    .least_asked => self.contention[x],
                    .least_booked => @floatFromInt(self.book.totals[x]),
                    .most_booked => -@as(f64, @floatFromInt(self.book.totals[x])),
                } else std.math.inf(f64);
                if (best == null or score < lowest) {
                    best = h;
                    lowest = score;
                }
            }
            if (best) |b| try out.append(self.arena, b);
        }
        e.assigned = out.items;
        e.picked = true;
        return out.items;
    }

    /// Books the people of entry `i` within its dates, from the plan's day
    /// on: up to what is left of its estimate when it has one, else all
    /// they can give it
    fn span(self: *Placer, i: usize) Error!void {
        const e = &self.entries[i];
        const w = e.work;
        self.wanted[i] = self.loggedSlots(i);
        self.got[i] = self.loggedSlots(i);
        if (self.has_children[i] or w.assignees.len == 0 or self.finished(i)) return;
        const first = self.notBefore(e.start orelse return);
        const last = e.finish orelse return;
        var offer = try Offer.init(self.arena, &self.book, self.calendar, i, w, try self.who(i));
        var left: ?f64 = if (w.estimate != null) self.todo(i) else null;
        if (left) |n| self.wanted[i] += n else for (offer.people, 0..) |maybe, k| if (maybe) |p| {
            const could: f64 = @floatFromInt(try self.book.capacity(p, first, last, offer.caps));
            self.wanted[i] += could * offer.efficiency(k);
        };
        var d = first;
        while (d <= last) : (d += 1) self.got[i] += try self.work(&offer, d, if (left) |*l| l else null);
    }

    /// Books what the people of `offer` give on `d`, for no more work than
    /// `left` slots when the work has a size; the work done, in slots. One
    /// who is not listed counts only toward work that has a size.
    fn work(self: *Placer, offer: *Offer, d: day.Day, left: ?*f64) Error!f64 {
        _ = self;
        const can = try offer.on(d);
        var done: f64 = 0;
        // how long the task is worked on that day
        var longest: u32 = if (left == null and !offer.works()) std.math.maxInt(u32) else 0;
        for (can, 0..) |has, k| {
            const each = offer.efficiency(k);
            if (each == 0) continue;
            var n = has;
            if (left) |l| n = @min(n, @as(u32, @intFromFloat(@ceil(l.* / each - 1e-9))));
            if (n == 0) continue;
            try offer.take(k, d, n);
            var did = @as(f64, @floatFromInt(n)) * each;
            if (left) |l| {
                did = @min(did, l.*);
                l.* -= did;
            }
            if (offer.people[k] != null or left != null) done += did;
            longest = @max(longest, n);
        }
        try offer.hold(d, longest);
        return done;
    }

    /// Books the effort of entry `i` left from `from` (or the plan's day)
    /// on, day by day, and gives it its dates, from the first day logged;
    /// false when it found no room, or none of its people does work
    fn effort(self: *Placer, i: usize, start: day.Day) Error!bool {
        const e = &self.entries[i];
        const logged = self.loggedSlots(i);
        const all = self.todo(i);
        self.wanted[i] = logged + all;
        self.got[i] = logged;
        const from = self.notBefore(start);
        if (all <= 1e-9) {
            e.start = self.logs.first[i] orelse from;
            e.finish = self.logs.last[i] orelse from;
            return true;
        }
        var offer = try Offer.init(self.arena, &self.book, self.calendar, i, e.work, try self.who(i));
        if (!offer.works()) return false;
        var left = all;
        const mark = self.book.all.items.len;
        var first: ?day.Day = null;
        var last = from;
        var d = from;
        while (left > 1e-9 and d < from + horizon) : (d += 1) {
            if (try self.work(&offer, d, &left) == 0) continue;
            if (first == null) first = d;
            last = d;
        }
        if (left > 1e-9) {
            self.book.undo(mark);
            return false;
        }
        self.got[i] = logged + all;
        e.start = self.logs.first[i] orelse first orelse from;
        e.finish = last;
        return true;
    }

    /// Schedules the float entry `i`, which may start on `start`
    fn place(self: *Placer, i: usize, start: day.Day) Error!void {
        const e = &self.entries[i];
        const w = e.work;
        e.source = .computed;
        if (self.finished(i)) {
            // finished work keeps what was logged, and books nothing
            e.start = self.logs.first[i] orelse start;
            e.finish = self.logs.last[i] orelse self.calendar.finishOf(start, w.spanDays(self.calendar));
            try self.span(i);
            return;
        }
        const by_effort = w.estimate != null and w.duration == null and w.assignees.len > 0 and !self.has_children[i];
        if (by_effort and !w.estimate.?.isZero()) {
            if (try self.effort(i, start)) return;
            e.source = .unscheduled;
            e.stuck = true;
            return;
        }
        // a span begun runs from its first day logged
        e.start = self.logs.first[i] orelse self.notBefore(start);
        // work nobody is assigned takes its estimate in working days
        e.finish = self.calendar.finishOf(e.start.?, w.spanDays(self.calendar));
        try self.span(i);
    }
};

pub fn plan(arena: std.mem.Allocator, works: []const Work, resources: *const Resources, settings: Settings) Error!Plan {
    const calendar = &resources.calendar;
    const entries = try arena.alloc(Entry, works.len);
    const has_children = try arena.alloc(bool, works.len);
    @memset(has_children, false);
    for (works) |w| for (w.parents) |id| {
        for (works, has_children) |*parent, *has| {
            if (std.mem.eql(u8, parent.id, id)) has.* = true;
        }
    };
    var placer: Placer = .{
        .arena = arena,
        .works = works,
        .entries = entries,
        .calendar = calendar,
        .book = try Book.init(arena, resources, settings.slot),
        .has_children = has_children,
        .wanted = try arena.alloc(f64, works.len),
        .got = try arena.alloc(f64, works.len),
        .resources = resources,
        .select = settings.select,
        .contention = &.{},
        .as_of = settings.as_of,
        .logs = undefined,
    };
    @memset(placer.wanted, 0);
    @memset(placer.got, 0);

    var first: ?day.Day = settings.start;
    for (works, entries) |*w, *e| {
        const mode = w.mode() orelse .float;
        e.* = .{ .work = w, .mode = mode, .source = if (mode == .fixed) .written else .unscheduled };
        if (mode == .fixed) {
            e.start = w.start;
            if (w.start) |s| e.finish = w.lastDay(calendar) orelse s;
        } else if (w.forge_due) |due| if (w.after.len == 0 and w.start == null) {
            // what the forge says is due, when nothing else places it
            e.finish = due;
            e.start = calendar.back(due, (if (w.duration) |d| d.wholeDays(calendar) else 1) -| 1);
            e.source = .forge;
        };
        if (e.start) |s| if (first == null or s < first.?) {
            first = s;
        };
    }
    // what was logged before the plan's day has happened, and is booked first
    placer.logs = try tracking.book(arena, works, settings.logged, settings.as_of, &placer.book);
    const contention = try criticalness.of(arena, works, resources, first, has_children);
    placer.contention = contention.people;
    // work with dates of its own is booked first, in the order of the plan
    for (entries, 0..) |*e, i| {
        const w = e.work;
        const by_effort = e.mode == .fixed and e.start != null and w.finish == null and w.duration == null and w.estimate != null and !w.estimate.?.isZero() and w.assignees.len > 0 and !has_children[i] and !placer.finished(i);
        if (!by_effort) {
            try placer.span(i);
            continue;
        }
        // a written start and an estimate: effort from that day on
        const written = e.start.?;
        if (try placer.effort(i, written)) e.start = written else e.stuck = true;
    }

    const contended = contention.paths;
    for (entries, contended) |*e, c| e.criticalness = c;
    const order = try arena.alloc(usize, entries.len);
    for (order, 0..) |*o, i| o.* = i;
    const By = struct {
        works: []const Work,
        contended: []const f64,
        fn lt(self: @This(), a: usize, b: usize) bool {
            if (self.works[a].priority != self.works[b].priority) return self.works[a].priority > self.works[b].priority;
            if (self.contended[a] != self.contended[b]) return self.contended[a] > self.contended[b];
            return a < b;
        }
    };
    std.mem.sort(usize, order, By{ .works = works, .contended = contended }, By.lt);

    // each time the first in the order that can start; a loop of
    // predecessors stays unscheduled
    while (true) {
        const next = for (order) |i| {
            const e = &entries[i];
            if (e.mode == .fixed or e.source != .unscheduled or e.stuck) continue;
            if (startOf(entries, e, calendar, settings, has_children[i])) |start| break .{ i, start };
        } else null;
        if (next) |n| {
            try placer.place(n[0], n[1]);
            continue;
        }
        var changed = false;
        for (entries) |*e| {
            if (e.mode == .fixed or e.source != .unscheduled or e.stuck or e.work.after.len > 0) continue;
            if (span(entries, e)) |s| {
                e.start = s.first;
                e.finish = s.last;
                e.source = .computed;
                changed = true;
            }
        }
        if (!changed) break;
    }

    // what each got, in hours, by person
    for (entries, 0..) |*e, i| {
        e.logged = placer.logs.hours[i];
        if (placer.finished(i) and e.mode == .fixed) if (placer.logs.last[i]) |l| if (e.finish) |f| {
            e.finish = @max(f, l);
        };
        e.wanted = placer.wanted[i] * placer.book.slot;
        e.hours = placer.got[i] * placer.book.slot;
        var shares: std.ArrayList(Share) = .empty;
        for (resources.people, 0..) |person, p| {
            var slots: u32 = 0;
            for (placer.book.all.items) |b| {
                if (b.work == i and b.person == p) slots += b.slots;
            }
            if (slots > 0) try shares.append(arena, .{ .handle = person.handle, .hours = placer.book.hoursOf(slots) });
        }
        e.booked = shares.items;
    }
    try slack.compute(arena, entries, calendar);
    return .{ .entries = entries, .book = placer.book };
}

fn find(entries: []Entry, id: []const u8) ?*Entry {
    for (entries) |*e| if (std.mem.eql(u8, e.work.id, id)) return e;
    return null;
}

/// When a float item can start: after its predecessors, else with its
/// parent, else, for work that is no parent, on the plan's start; null
/// while what it waits for has no dates
fn startOf(entries: []Entry, e: *const Entry, calendar: *const Calendar, settings: Settings, parent_of_others: bool) ?day.Day {
    if (e.work.after.len > 0) {
        var latest: ?day.Day = null;
        for (e.work.after) |id| {
            const before = find(entries, id) orelse continue;
            const finish = before.finish orelse return null;
            if (latest == null or finish > latest.?) latest = finish;
        }
        return calendar.forward(calendar.next(latest orelse return null), e.work.lag.wholeDays(calendar));
    }
    for (e.work.parents) |id| {
        const parent = find(entries, id) orelse continue;
        // a parent that spans its children gives them no start
        if (parent.source == .written or (parent.source == .computed and parent.work.after.len > 0)) {
            return calendar.atOrAfter(parent.start orelse continue);
        }
    }
    if (parent_of_others) return null;
    return calendar.atOrAfter(settings.start orelse return null);
}

/// The days the children of `e` span, once all have dates; null when it
/// has no children, or some have none yet
fn span(entries: []Entry, e: *const Entry) ?Calendar.Range {
    var out: ?Calendar.Range = null;
    for (entries) |*child| {
        const is_child = for (child.work.parents) |p| {
            if (std.mem.eql(u8, p, e.work.id)) break true;
        } else false;
        if (!is_child) continue;
        const first = child.start orelse return null;
        const last = child.finish orelse return null;
        if (out) |*r| {
            r.first = @min(r.first, first);
            r.last = @max(r.last, last);
        } else out = .{ .first = first, .last = last };
    }
    return out;
}
