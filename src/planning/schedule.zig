//! The schedule of the work items, by the availability of the people who
//! do them (design, section 10.6; after TaskJuggler's model, in code of
//! Skein's own).
//!
//! Fixed items keep the dates written for them, and their people are
//! booked on those dates first. Float items are then taken in order: the
//! higher priority first, then the more contended path (criticalness.zig),
//! then the order of the plan; each time, the first in that order whose
//! start is known, or, for late work (late.zig), its end. Time is counted in slots at times of day (Clock.zig,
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
const bookings = @import("bookings.zig");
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
    /// the plan's last day, where its file gives one
    end: ?day.Day = null,
    /// how one of alternatives is picked
    select: assign.Select = .least_asked,
    /// the seed of picks at random
    seed: u64 = 0,
    /// the day the plan is as of, and the hours logged (tracking.zig)
    as_of: ?day.Day = null,
    logged: []const Time.Entry = &.{},
    /// the plan's `now`: work begun goes on from it
    now: ?Clock.Moment = null,

    /// The settings of the project's configuration, without the hours
    /// logged: tracking.settings reads those
    pub fn of(project: *const Project) Settings {
        return .{ .slot = project.schedule_slot, .start = project.schedule_start, .end = project.schedule_end, .select = project.schedule_select, .seed = project.schedule_seed, .as_of = project.schedule_as_of, .now = project.schedule_now };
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
    /// the minute of the day it starts and ends, where within its working
    /// day (`setTimes`)
    start_minute: ?u16 = null,
    end_minute: ?u16 = null,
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
    /// who may do it: its assignees, a team for its members, all of
    /// alternatives; once placed
    assigned: []const []const u8 = &.{},
    /// one kept for it (`persistent`) who had no time left for it
    broken: ?[]const u8 = null,
    /// its people have no room for its effort within the horizon
    stuck: bool = false,
    /// its place in the order float work was placed in
    rank: ?u32 = null,
    /// what is wrong with the bookings the plan gives it
    booking_problems: []const bookings.Problem = &.{},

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

    /// Notes the times of day where it starts or ends within the working
    /// day of the calendar, not at its beginning or its end
    pub fn setTimes(self: *Entry, clock: Clock, calendar: *const Calendar) void {
        if (self.start_at) |m| self.start_minute = within(clock, calendar, Clock.dayOf(m), Clock.minuteOf(m));
        if (self.end_at) |m| self.end_minute = within(clock, calendar, Clock.lastDayOf(m), Clock.minuteOf(m));
    }

    fn within(clock: Clock, calendar: *const Calendar, d: day.Day, minute: u32) ?u16 {
        const w = clock.working(calendar, d);
        if (w.len == 0 or minute <= w.first() * clock.slot or minute >= w.end() * clock.slot) return null;
        return @intCast(minute);
    }

    /// Its first day, and the time it starts where `setTimes` noted one
    pub fn startText(self: *const Entry, buf: *[16]u8) []const u8 {
        return dayTime(buf, self.start.?, self.start_minute);
    }

    /// Its last day, and the time it ends where `setTimes` noted one
    pub fn finishText(self: *const Entry, buf: *[16]u8) []const u8 {
        return dayTime(buf, self.finish.?, self.end_minute);
    }

    pub fn critical(self: *const Entry) bool {
        return self.slack != null and self.slack.? == 0;
    }

    /// Whether it got fewer hours than it asks
    pub fn short(self: *const Entry) bool {
        return self.wanted > self.hours + 0.01;
    }
};

/// `d` as `YYYY-MM-DD`, and ` HH:MM` after it when `minute` is given
pub fn dayTime(buf: *[16]u8, d: day.Day, minute: ?u16) []const u8 {
    buf[0..10].* = day.format(d);
    const m = minute orelse return buf[0..10];
    _ = std.mem.print(buf[10..], " {d:0>2}:{d:0>2}", .{ m / 60, m % 60 }) catch unreachable;
    return buf;
}

/// `minute` of the day as `HH:MM`
pub fn timeText(buf: *[5]u8, minute: u16) []const u8 {
    _ = std.mem.print(buf, "{d:0>2}:{d:0>2}", .{ minute / 60, minute % 60 }) catch unreachable;
    return buf;
}

pub const Plan = struct {
    entries: []Entry,
    book: Book,
};

pub fn compute(arena: std.mem.Allocator, works: []const Work, resources: *const Resources, settings: Settings) Error![]Entry {
    return (try plan(arena, works, resources, settings)).entries;
}

pub const Placer = @import("Placer.zig");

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

/// Work ready to be placed: from the moment it starts, or, late, backward
/// from the moment it ends by
const Next = struct { i: usize, at: union(enum) { start: Clock.Moment, end: Clock.Moment } };

fn isLate(placer: *const Placer, i: usize) bool {
    return placer.entries[i].mode == .late and !placer.has_children[i];
}

fn waits(e: *const Entry) bool {
    return e.mode != .fixed and e.source == .unscheduled and !e.stuck;
}

/// The first work in `order` that is ready
fn nextOf(placer: *Placer, order: []const usize, settings: Settings) ?Next {
    for (order) |i| {
        const e = &placer.entries[i];
        if (!waits(e)) continue;
        if (isLate(placer, i)) switch (late.endOf(placer, e)) {
            .by => |m| return .{ .i = i, .at = .{ .end = m } },
            .waiting, .none => continue,
        };
        if (starts.startOf(placer.entries, e, placer.clock(), placer.calendar, settings, placer.has_children[i])) |s| return .{ .i = i, .at = .{ .start = s } };
    }
    return null;
}

/// The first late work in `order` with nothing to end it by, by the end of the plan
fn lastLate(placer: *Placer, order: []const usize, settings: Settings) ?Next {
    for (order) |i| {
        const e = &placer.entries[i];
        if (!waits(e) or !isLate(placer, i) or late.endOf(placer, e) != .none) continue;
        return .{ .i = i, .at = .{ .end = late.planEnd(placer, settings.end) orelse return null } };
    }
    return null;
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
        .random = .init(settings.seed),
        .as_of = settings.as_of,
        .now = settings.now,
        .frame = if (settings.end) |l| .{ .first = settings.start, .last = l } else null,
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
            if (w.writtenMoments(placer.clock(), calendar)) |m| {
                if (m.end) |end| e.setMoments(m.start, @max(end, m.start)) else e.start_at = m.start;
            }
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
    // and so is what the plan books (TaskJuggler's `booking`)
    try bookings.book(arena, entries, calendar, &placer.book, &placer.logs);
    const contention = try criticalness.of(arena, works, resources, &placer.book, .{ .first = first, .last = settings.end }, has_children);
    placer.contention = contention.people;
    // work with dates of its own is booked first, in the order of the plan
    for (entries, 0..) |*e, i| {
        const w = e.work;
        const by_effort = e.mode == .fixed and e.start != null and w.finish == null and w.duration == null and w.elapsed == null and w.estimate != null and !w.estimate.?.isZero() and w.assignees.len > 0 and !has_children[i] and !placer.finished(i);
        if (!by_effort) {
            try placer.span(i);
            continue;
        }
        // a written start and an estimate: effort from that day on
        const written = e.start.?;
        if (try placer.effort(i, e.startMoment().?)) {
            e.start = written;
            e.start_at = if (w.start_minute) |m| Clock.at(written, m) else null;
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

    // each time the first in the order whose start is known, or, for late
    // work, its end; late work with nothing to end it by only when no
    // other work can be placed; what waits on itself stays unscheduled
    var rank: u32 = 0;
    while (true) {
        const next = nextOf(&placer, order, settings) orelse if (spanParents(entries)) continue else lastLate(&placer, order, settings) orelse break;
        switch (next.at) {
            .start => |s| try placer.place(next.i, s),
            .end => |by| try late.place(&placer, next.i, by),
        }
        entries[next.i].rank = rank;
        rank += 1;
    }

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
    for (entries) |*e| e.setTimes(placer.clock(), calendar);
    try slack.compute(arena, entries, placer.clock(), calendar);
    return .{ .entries = entries, .book = placer.book };
}
