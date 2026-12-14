//! The schedule of the work items, by the availability of the people who
//! do them (design, section 10.6; after TaskJuggler's model, in code of
//! Skein's own).
//!
//! Fixed items keep the dates written for them, and their people are
//! booked on those dates first. Float items are then taken in order: the
//! higher priority first, then the more contended path (criticalness.zig),
//! then the order of the plan; each time, the first in that order whose
//! start is known. Time is counted in slots at times of day (Clock.zig,
//! #472): a float item starts no earlier than the slot after all its
//! predecessors have finished (plus its lag in working time), or, with
//! none, when its parent starts, or on the plan's start.
//!
//! How long it takes follows from its size. An estimate is effort: its
//! people are booked slot by slot, each in the slots they have free, until
//! it is put in, and it finishes at the end of the last of those slots. A
//! duration is a span of working time: it does not move, and its people
//! are booked in it where they are free (up to its estimate, when it has
//! both). No
//! booking is taken back for work placed later. What its people can give
//! it on a day is in Offer.zig; one of an efficiency other than 1 does
//! that much work in each hour booked.
//!
//! A parent with neither predecessors nor a parent's start spans its
//! children. Then the slack of each and the critical path (slack.zig).

// implements: DES-013
const std = @import("std");

const Book = @import("Book.zig");
const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const Offer = @import("Offer.zig");
const Planning = @import("../schema/Planning.zig");
const Project = @import("../Project.zig");
const Resources = @import("Resources.zig");
const Time = @import("Time.zig");
const Work = @import("Work.zig");
const amount = @import("amount.zig");
const assign = @import("assign.zig");
const criticalness = @import("criticalness.zig");
const day = @import("day.zig");
const late = @import("late.zig");
const slack = @import("slack.zig");
const starts = @import("starts.zig");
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
    /// the moments it starts and ends, the first after it, where it was
    /// placed at times of day; else its days give them
    start_at: ?Clock.Moment = null,
    end_at: ?Clock.Moment = null,
    /// working days it can slip without moving the end of the plan
    slack: ?u32 = null,
    /// the hours it asks of the people listed, and those it got, with
    /// those logged before the plan's day, which are among them
    wanted: f64 = 0,
    hours: f64 = 0,
    logged: f64 = 0,
    /// who is booked to it, in the order of the people
    booked: []const Share = &.{},
    /// its booked hours at the rates of those booked; null when none of
    /// them has a rate
    cost: ?f64 = null,
    /// how contended its path is (criticalness.zig)
    criticalness: f64 = 0,
    /// who does it: its assignees, a team for its members, one of
    /// alternatives; once `picked`
    assigned: []const []const u8 = &.{},
    picked: bool = false,
    /// its people have no room for its effort within the horizon
    stuck: bool = false,
    /// for late work, its place in the order late work was booked in
    late_rank: ?u32 = null,

    /// The moment it starts: as placed, else the start of its first day
    pub fn startMoment(self: *const Entry) ?Clock.Moment {
        if (self.start_at) |m| return m;
        return Clock.at(self.start orelse return null, 0);
    }

    /// The moment it ends, the first after it: as placed, else the end of its last day
    pub fn endMoment(self: *const Entry) ?Clock.Moment {
        if (self.end_at) |m| return m;
        return Clock.at((self.finish orelse return null) + 1, 0);
    }

    /// Places it from `start` to `end`, the first moment after it; a
    /// milestone, which takes no time, on the day of its moment
    pub fn setMoments(self: *Entry, start: Clock.Moment, end: Clock.Moment) void {
        self.start_at = start;
        self.end_at = end;
        self.start = Clock.dayOf(start);
        self.finish = if (end > start) Clock.lastDayOf(end) else Clock.dayOf(start);
    }

    /// Gives it days only, from which its moments follow
    pub fn setDays(self: *Entry, start: ?day.Day, finish: ?day.Day) void {
        self.start = start;
        self.finish = finish;
        self.start_at = null;
        self.end_at = null;
    }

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

pub const Placer = struct {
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
    pub fn finished(self: *const Placer, i: usize) bool {
        return self.as_of != null and self.entries[i].work.done;
    }

    /// The slots logged on entry `i` before the plan's day
    pub fn loggedSlots(self: *const Placer, i: usize) f64 {
        return self.logs.hours[i] / self.book.slot;
    }

    /// The slots of effort entry `i` has left: as of the plan's day, its
    /// `remaining`, else its estimate less what was logged
    pub fn todo(self: *const Placer, i: usize) f64 {
        const w = self.entries[i].work;
        if (self.as_of != null) if (w.remaining) |r| return @floatFromInt(self.clock().nearest(r.hours(self.calendar)));
        const all: f64 = @floatFromInt(self.clock().nearest(w.estimate.?.hours(self.calendar)));
        return @max(0, all - self.loggedSlots(i));
    }

    /// `d`, or the plan's day when that is later
    pub fn notBefore(self: *const Placer, d: day.Day) day.Day {
        const a = self.as_of orelse return d;
        return @max(d, self.calendar.atOrAfter(a));
    }

    /// `m`, or the start of the plan's day when that is later
    pub fn notBeforeAt(self: *const Placer, m: Clock.Moment) Clock.Moment {
        const a = self.as_of orelse return m;
        return @max(m, Clock.at(self.calendar.atOrAfter(a), 0));
    }

    pub fn clock(self: *const Placer) Clock {
        return self.book.clock;
    }

    /// The slots of working time of the size of entry `i`'s work alone: its
    /// duration, else its estimate, else a day; to the nearest slot
    pub fn spanSlots(self: *const Placer, w: *const Work) u32 {
        const size = w.duration orelse w.estimate orelse amount.Amount.days(1);
        return self.clock().nearest(size.hours(self.calendar));
    }

    /// Who does the work of entry `i`, picked the first time it is asked
    /// and kept: one of each alternatives, none picked twice
    pub fn who(self: *Placer, i: usize) Error![]const []const u8 {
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

    /// Books the people of entry `i` within its moments, from the plan's
    /// day on: up to what is left of its estimate when it has one, else all
    /// they can give it
    pub fn span(self: *Placer, i: usize) Error!void {
        const e = &self.entries[i];
        const w = e.work;
        self.wanted[i] = self.loggedSlots(i);
        self.got[i] = self.loggedSlots(i);
        if (self.has_children[i] or w.assignees.len == 0 or self.finished(i)) return;
        const c = self.clock();
        const from = c.alignUp(self.notBeforeAt(e.startMoment() orelse return));
        const to = e.endMoment() orelse return;
        if (to <= from) return;
        const first = Clock.dayOf(from);
        const last = Clock.lastDayOf(to);
        var offer = try Offer.init(self.arena, &self.book, self.calendar, i, w, try self.who(i));
        var left: ?f64 = if (w.estimate != null) self.todo(i) else null;
        if (left) |n| self.wanted[i] += n else for (offer.people, 0..) |maybe, k| if (maybe) |p| {
            const could: f64 = @floatFromInt(try self.book.capacity(p, first, last, offer.caps));
            self.wanted[i] += could * offer.efficiency(k);
        };
        var d = first;
        while (d <= last) : (d += 1) {
            const lo: u32 = if (d == first) Clock.minuteOf(from) / c.slot else 0;
            const hi: u32 = if (d == Clock.dayOf(to)) Clock.minuteOf(to) / c.slot else c.perDay();
            if (hi > lo) self.got[i] += (try self.workIn(&offer, d, lo, hi, if (left) |*l| l else null)).done;
        }
    }

    /// What the people of an offer gave in a day: the work done, in slots,
    /// and the first and the last slot worked, by their place in the day
    pub const Worked = struct { done: f64 = 0, first: ?u32 = null, last: ?u32 = null };

    /// Books what the people of `offer` give on `d`, for no more work than
    /// `left` slots when the work has a size; the work done, in slots.
    pub fn work(self: *Placer, offer: *Offer, d: day.Day, left: ?*f64) Error!f64 {
        return (try self.workIn(offer, d, 0, self.clock().perDay(), left)).done;
    }

    /// Books what the people of `offer` give in the slots `from` to `to` of
    /// `d`, slot by slot: in each, every one of them who is free, while
    /// those who do no work are free too, for no more work than `left`
    /// slots when the work has a size. One who is not listed counts only
    /// toward work that has a size.
    pub fn workIn(self: *Placer, offer: *Offer, d: day.Day, from: u32, to: u32, left: ?*f64) Error!Worked {
        try offer.on(d);
        const n = offer.people.len;
        const at = try self.arena.alloc(std.ArrayList(u16), n);
        @memset(at, .empty);
        // those who do no work, alone: held wherever they are free
        const hold_only = left == null and !offer.works();
        var out: Worked = .{};
        var i = from;
        while (i < to) : (i += 1) {
            if (left) |l| if (l.* <= 1e-9) break;
            const held = for (0..n) |k| {
                if (offer.efficiency(k) == 0 and !offer.can(k, d, i, at[k].items.len)) break false;
            } else true;
            if (!held) continue;
            var worked = hold_only;
            for (0..n) |k| {
                const each = offer.efficiency(k);
                if (each == 0 or !offer.can(k, d, i, at[k].items.len)) continue;
                try at[k].append(self.arena, @intCast(i));
                var did = each;
                if (left) |l| {
                    did = @min(did, l.*);
                    l.* -= did;
                }
                if (offer.people[k] != null or left != null) out.done += did;
                worked = true;
                if (left) |l| if (l.* <= 1e-9) break;
            }
            if (!worked) continue;
            for (0..n) |k| if (offer.efficiency(k) == 0) try at[k].append(self.arena, @intCast(i));
            if (out.first == null) out.first = i;
            out.last = i;
        }
        for (at, 0..) |list, k| try offer.take(k, d, list.items);
        return out;
    }

    /// Books the effort of entry `i` left from `start` (or the plan's day)
    /// on, slot by slot, and gives it its moments, from the first day
    /// logged; false when it found no room, or none of its people does work
    pub fn effort(self: *Placer, i: usize, start: Clock.Moment) Error!bool {
        const e = &self.entries[i];
        const logged = self.loggedSlots(i);
        const all = self.todo(i);
        self.wanted[i] = logged + all;
        self.got[i] = logged;
        const c = self.clock();
        const from = c.alignUp(self.notBeforeAt(start));
        if (all <= 1e-9) {
            if (self.logs.first[i]) |f| e.setDays(f, self.logs.last[i].?) else e.setMoments(from, from);
            return true;
        }
        var offer = try Offer.init(self.arena, &self.book, self.calendar, i, e.work, try self.who(i));
        if (!offer.works()) return false;
        var left = all;
        const mark = self.book.all.items.len;
        var first: ?Clock.Moment = null;
        var last: Clock.Moment = from;
        const day0 = Clock.dayOf(from);
        var d = day0;
        while (left > 1e-9 and d < day0 + horizon) : (d += 1) {
            const lo: u32 = if (d == day0) Clock.minuteOf(from) / c.slot else 0;
            const worked = try self.workIn(&offer, d, lo, c.perDay(), &left);
            if (worked.done == 0) continue;
            if (first == null) first = Clock.at(d, worked.first.? * c.slot);
            last = Clock.at(d, (worked.last.? + 1) * c.slot);
        }
        if (left > 1e-9) {
            self.book.undo(mark);
            return false;
        }
        self.got[i] = logged + all;
        e.setMoments(first orelse from, last);
        if (self.logs.first[i]) |f| {
            e.start = f;
            e.start_at = null;
        }
        return true;
    }

    /// Schedules the float entry `i`, which may start at `start`
    pub fn place(self: *Placer, i: usize, start: Clock.Moment) Error!void {
        const e = &self.entries[i];
        const w = e.work;
        const c = self.clock();
        e.source = .computed;
        if (self.finished(i)) {
            // finished work keeps what was logged, and books nothing
            const s = self.logs.first[i] orelse Clock.dayOf(start);
            e.setDays(s, self.logs.last[i] orelse self.calendar.finishOf(s, w.spanDays(self.calendar)));
            try self.span(i);
            return;
        }
        // what it finishes with: it finishes no earlier (starts.zig)
        const finish_floor = (starts.floorsOf(self.entries, w) orelse starts.Floors{}).finish;
        const by_effort = w.estimate != null and w.duration == null and w.assignees.len > 0 and !self.has_children[i];
        if (by_effort and !w.estimate.?.isZero()) {
            if (try self.effort(i, start)) {
                // effort put in early waits to finish with it
                if (finish_floor) |f| if (e.finish.? < f) {
                    e.finish = f;
                    e.end_at = null;
                };
                return;
            }
            e.source = .unscheduled;
            e.stuck = true;
            return;
        }
        const slots = self.spanSlots(w);
        var first = if (self.logs.first[i]) |f| Clock.at(f, 0) else self.notBeforeAt(start);
        // a span moves later, whole, to finish with it
        if (finish_floor) |f| if (self.logs.first[i] == null) {
            const days = w.spanDays(self.calendar);
            first = @max(first, Clock.at(self.calendar.back(self.calendar.atOrAfter(f), days -| 1), 0));
        };
        // a span begun runs from its first day logged; work nobody is
        // assigned takes its estimate in working time
        if (slots > 0) first = c.nextWorking(self.calendar, first);
        e.setMoments(first, c.afterWorking(self.calendar, first, slots));
        try self.span(i);
    }
};

/// Gives each float parent that follows nothing the days of its children,
/// once all have dates; whether any got them
fn spanParents(entries: []Entry) bool {
    var changed = false;
    for (entries) |*e| {
        if (e.mode == .fixed or e.source != .unscheduled or e.stuck or e.work.after.len > 0) continue;
        if (starts.children(entries, e)) |s| {
            e.setMoments(s.begin, s.end);
            e.source = .computed;
            changed = true;
        }
    }
    return changed;
}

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
        if (try placer.effort(i, Clock.at(written, 0))) {
            e.start = written;
            e.start_at = null;
        } else e.stuck = true;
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
            if (e.mode == .fixed or e.source != .unscheduled or e.stuck or (e.mode == .late and !has_children[i])) continue;
            if (starts.startOf(entries, e, placer.clock(), calendar, settings, has_children[i])) |start| break .{ i, start };
        } else null;
        if (next) |n| {
            try placer.place(n[0], n[1]);
            continue;
        }
        if (!spanParents(entries)) break;
    }
    // then late work, backward from what follows it, with what is left;
    // and the parents of late work span it
    try late.placeAll(&placer, order);
    while (spanParents(entries)) {}

    // what each got, in hours, by person
    for (entries, 0..) |*e, i| {
        e.logged = placer.logs.hours[i];
        if (placer.finished(i) and e.mode == .fixed) if (placer.logs.last[i]) |l| if (e.finish) |f| {
            e.setDays(e.start, @max(f, l));
        };
        e.wanted = placer.wanted[i] * placer.book.slot;
        e.hours = placer.got[i] * placer.book.slot;
        var shares: std.ArrayList(Share) = .empty;
        for (resources.people, 0..) |person, p| {
            var slots: u32 = 0;
            for (placer.book.all.items) |b| {
                if (b.work == i and b.person == p) slots += b.slots;
            }
            if (slots == 0) continue;
            const hours = placer.book.hoursOf(slots);
            try shares.append(arena, .{ .handle = person.handle, .hours = hours });
            if (person.rate) |r| e.cost = (e.cost orelse 0) + hours * r;
        }
        e.booked = shares.items;
    }
    try slack.compute(arena, entries, calendar);
    return .{ .entries = entries, .book = placer.book };
}
