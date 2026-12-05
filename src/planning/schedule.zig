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
//! booking is taken back for work placed later.
//!
//! A parent with neither predecessors nor a parent's start spans its
//! children. Then the slack of each and the critical path (slack.zig).

const std = @import("std");

const Book = @import("Book.zig");
const Calendar = @import("Calendar.zig");
const Planning = @import("../schema/Planning.zig");
const Project = @import("../Project.zig");
const Resources = @import("Resources.zig");
const Work = @import("Work.zig");
const criticalness = @import("criticalness.zig");
const day = @import("day.zig");
const slack = @import("slack.zig");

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

    pub fn of(project: *const Project) Settings {
        return .{ .slot = project.schedule_slot, .start = project.schedule_start };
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
    /// the hours it asks of the people listed, and those it got
    wanted: f64 = 0,
    hours: f64 = 0,
    /// who is booked to it, in the order of the people
    booked: []const Share = &.{},
    /// how contended its path is (criticalness.zig)
    criticalness: f64 = 0,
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
    /// slots, per entry: asked of the people listed, and got
    wanted: []u32,
    got: []u32,

    /// The people of the work who are listed, by their place
    fn peopleOf(self: *Placer, w: *const Work) Error![]const ?usize {
        const out = try self.arena.alloc(?usize, w.assignees.len);
        for (w.assignees, out) |handle, *p| p.* = self.book.personOf(handle);
        return out;
    }

    /// Books the people of entry `i` within its dates: up to its estimate
    /// when it has one, else all they have free
    fn span(self: *Placer, i: usize) Error!void {
        const e = &self.entries[i];
        const w = e.work;
        if (self.has_children[i] or w.assignees.len == 0) return;
        const first = e.start orelse return;
        const last = e.finish orelse return;
        const people = try self.peopleOf(w);
        var left: ?u32 = if (w.estimate) |asked| self.book.slotsOf(asked.hours(self.calendar)) else null;
        if (left) |n| self.wanted[i] = n else for (people) |maybe| if (maybe) |p| {
            self.wanted[i] += try self.book.capacity(p, first, last);
        };
        var d = first;
        while (d <= last) : (d += 1) {
            for (people) |maybe| {
                var n = if (maybe) |p| try self.book.free(p, d) else self.unlisted(d);
                if (left) |l| n = @min(n, l);
                if (n == 0) continue;
                if (maybe) |p| try self.book.take(i, p, d, n);
                // one who is not listed has no limit, and is not booked
                if (maybe != null or left != null) self.got[i] += n;
                if (left) |*l| l.* -= n;
            }
        }
    }

    /// The slots a day gives someone who is not among the people
    fn unlisted(self: *const Placer, d: day.Day) u32 {
        return if (self.calendar.isWorking(d)) self.book.daySlots() else 0;
    }

    /// Books the effort of entry `i` from `from` on, day by day, and gives
    /// it its dates; false when it found no room
    fn effort(self: *Placer, i: usize, from: day.Day) Error!bool {
        const e = &self.entries[i];
        const w = e.work;
        const people = try self.peopleOf(w);
        const all = self.book.slotsOf(w.estimate.?.hours(self.calendar));
        var left = all;
        const mark = self.book.all.items.len;
        var first: ?day.Day = null;
        var last = from;
        var d = from;
        while (left > 0 and d < from + horizon) : (d += 1) {
            for (people) |maybe| {
                const n = @min(left, if (maybe) |p| try self.book.free(p, d) else self.unlisted(d));
                if (n == 0) continue;
                if (maybe) |p| try self.book.take(i, p, d, n);
                left -= n;
                if (first == null) first = d;
                last = d;
            }
        }
        self.wanted[i] = all;
        if (left > 0) {
            self.book.undo(mark);
            return false;
        }
        self.got[i] = all;
        e.start = first orelse from;
        e.finish = last;
        return true;
    }

    /// Schedules the float entry `i`, which may start on `start`
    fn place(self: *Placer, i: usize, start: day.Day) Error!void {
        const e = &self.entries[i];
        const w = e.work;
        e.source = .computed;
        const by_effort = w.estimate != null and w.duration == null and w.assignees.len > 0 and !self.has_children[i];
        if (by_effort and !w.estimate.?.isZero()) {
            if (try self.effort(i, start)) return;
            e.source = .unscheduled;
            e.stuck = true;
            return;
        }
        e.start = start;
        // work nobody is assigned takes its estimate in working days
        e.finish = self.calendar.finishOf(start, w.spanDays(self.calendar));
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
        .wanted = try arena.alloc(u32, works.len),
        .got = try arena.alloc(u32, works.len),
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
    // work with dates of its own is booked first, in the order of the plan
    for (entries, 0..) |*e, i| {
        const w = e.work;
        const by_effort = e.mode == .fixed and e.start != null and w.finish == null and w.duration == null and w.estimate != null and !w.estimate.?.isZero() and w.assignees.len > 0 and !has_children[i];
        if (!by_effort) {
            try placer.span(i);
            continue;
        }
        // a written start and an estimate: effort from that day on
        const written = e.start.?;
        if (try placer.effort(i, written)) e.start = written else e.stuck = true;
    }

    const contended = try criticalness.paths(arena, works, resources, first, has_children);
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
        e.wanted = placer.book.hoursOf(placer.wanted[i]);
        e.hours = placer.book.hoursOf(placer.got[i]);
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
