//! What places the work: the book, the people picked, the slots asked and
//! got, and how effort and spans are booked (schedule.zig, late.zig).

const std = @import("std");

const Book = @import("Book.zig");
const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const Offer = @import("Offer.zig");
const Resources = @import("Resources.zig");
const Work = @import("Work.zig");
const amount = @import("amount.zig");
const assign = @import("assign.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");
const starts = @import("starts.zig");
const tracking = @import("tracking.zig");

const Entry = schedule.Entry;
const Error = std.mem.Allocator.Error;
const Placer = @This();
const horizon = schedule.horizon;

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
/// for picks at random, seeded by the project
random: std.Random.Xoshiro256,
as_of: ?day.Day,
/// the plan's `now`: work begun goes on from it
now: ?Clock.Moment = null,
logs: tracking.Logs,
/// the plan's first and last days, where its file gives them: effort is
/// booked within them (TaskJuggler's frame), else within the horizon
frame: ?struct { first: ?day.Day, last: day.Day } = null,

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
    const estimate = w.estimate orelse return 0;
    const all: f64 = @floatFromInt(self.clock().nearest(estimate.hours(self.calendar)));
    return @max(0, all - self.loggedSlots(i));
}

/// `d`, or the plan's day when that is later
pub fn notBefore(self: *const Placer, d: day.Day) day.Day {
    const a = self.as_of orelse return d;
    return @max(d, self.calendar.atOrAfter(a));
}

/// `m`, or the start of the plan's day, or its `now`, when that is later
pub fn notBeforeAt(self: *const Placer, m: Clock.Moment) Clock.Moment {
    const a = self.as_of orelse return m;
    const floor = Clock.at(self.calendar.atOrAfter(a), 0);
    return @max(m, floor, self.now orelse floor);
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

/// What the people of entry `i` can give it, one of each alternatives
/// picked for each slot; its people noted as those it may be given
pub fn offerOf(self: *Placer, i: usize) Error!Offer {
    const e = &self.entries[i];
    const picks = try assign.picks(self.arena, self.resources, e.work.assignees, e.work.allocation);
    const offer = try Offer.init(self.arena, &self.book, self.calendar, i, e.work, picks, .{ .select = self.select, .contention = self.contention, .random = &self.random });
    e.assigned = offer.handles;
    return offer;
}

/// Notes on entry `i` what its offer found: one kept who had no time left
pub fn noteOffer(self: *Placer, i: usize, offer: *const Offer) void {
    if (offer.broken) |b| self.entries[i].broken = b;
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
    var offer = try self.offerOf(i);
    defer self.noteOffer(i, &offer);
    var left: ?f64 = if (w.estimate != null) self.todo(i) else null;
    if (left) |n| self.wanted[i] += n else for (offer.people, 0..) |maybe, k| if (maybe) |p| {
        const could: f64 = @floatFromInt(try self.book.capacity(p, first, last, offer.caps, .{ .first_slot = Clock.minuteOf(from) / c.slot, .end_slot = if (Clock.dayOf(to) == last) Clock.minuteOf(to) / c.slot else null }));
        self.wanted[i] += could * offer.efficiency(k);
    };
    var d = first;
    while (d <= last) : (d += 1) {
        const lo: u32 = if (d == first) Clock.minuteOf(from) / c.slot else 0;
        const hi: u32 = if (d == Clock.dayOf(to)) Clock.minuteOf(to) / c.slot else c.perDay();
        if (hi > lo) self.got[i] += (try self.workIn(&offer, d, lo, hi, if (left) |*l| l else null, .forward)).done;
    }
}

/// What the people of an offer gave in a day: the work done, in slots,
/// and the first and the last slot worked, by their place in the day
pub const Worked = struct { done: f64 = 0, first: ?u32 = null, last: ?u32 = null };

/// Which slots of a day are taken first: the earliest, or the latest
pub const Order = enum { forward, backward };

/// Books what the people of `offer` give in the slots `from` to `to` of
/// `d`, slot by slot: in each, the one of each choice picked for it,
/// while those who must be free are, for no more work than `left`
/// slots when the work has a size, in `order`. One who is not listed
/// counts only toward work that has a size.
pub fn workIn(self: *Placer, offer: *Offer, d: day.Day, from: u32, to: u32, left: ?*f64, order: Order) Error!Worked {
    try offer.on(d);
    const n = offer.people.len;
    const at = try self.arena.alloc(std.ArrayList(u16), n);
    @memset(at, .empty);
    const chosen = try self.arena.alloc(bool, n);
    // those who do no work, alone: held wherever they are free
    const hold_only = left == null and !offer.works();
    var out: Worked = .{};
    var j = from;
    while (j < to) : (j += 1) {
        if (left) |l| if (l.* <= 1e-9) break;
        const i = switch (order) {
            .forward => j,
            .backward => to - 1 - (j - from),
        };
        // one of each choice; those who must be free are
        if (!try offer.choose(d, i, at, chosen, order)) continue;
        var worked = hold_only;
        for (0..n) |k| {
            const each = offer.efficiency(k);
            if (each == 0 or !chosen[k]) continue;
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
        for (0..n) |k| if (chosen[k] and offer.efficiency(k) == 0) try at[k].append(self.arena, @intCast(i));
        out.first = @min(out.first orelse i, i);
        out.last = @max(out.last orelse i, i);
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
    var from = c.alignUp(self.notBeforeAt(start));
    // what is left of work begun goes on from `now` (TaskJuggler)
    if (logged > 0) if (self.now) |n| {
        from = @max(from, c.alignUp(n));
    };
    if (all <= 1e-9) {
        if (self.logs.first[i]) |f| e.setDays(f, self.logs.last[i]) else e.setMoments(from, from);
        return true;
    }
    var offer = try self.offerOf(i);
    defer self.noteOffer(i, &offer);
    if (!offer.works()) return false;
    var left = all;
    const mark = self.book.all.items.len;
    var first: ?Clock.Moment = null;
    var last: Clock.Moment = from;
    const day0 = Clock.dayOf(from);
    var d = day0;
    const stop = if (self.frame) |f| f.last + 1 else day0 + horizon;
    while (left > 1e-9 and d < stop) : (d += 1) {
        const lo: u32 = if (d == day0) Clock.minuteOf(from) / c.slot else 0;
        const worked = try self.workIn(&offer, d, lo, c.perDay(), &left, .forward);
        if (worked.done == 0) continue;
        const first_slot = worked.first orelse continue;
        const last_slot = worked.last orelse continue;
        if (first == null) first = Clock.at(d, first_slot * c.slot);
        last = Clock.at(d, (last_slot + 1) * c.slot);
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
    const finish_floor = (starts.floorsOf(self.entries, w, self.calendar) orelse starts.Floors{}).finish;
    const by_effort = w.byEffort() and !self.has_children[i];
    if (by_effort and w.estimated()) {
        if (try self.effort(i, start)) {
            // effort put in early waits to finish with it
            if (finish_floor) |f| if ((e.finish orelse f) < f) {
                e.finish = f;
                e.end_at = null;
            };
            return;
        }
        e.source = .unscheduled;
        e.stuck = true;
        return;
    }
    var first = if (self.logs.first[i]) |f| Clock.at(f, 0) else self.notBeforeAt(start);
    // calendar time runs from where it may start, working or not
    if (w.elapsed) |m| {
        e.setMoments(c.alignUp(first), c.afterCalendar(first, m / c.slot));
        try self.span(i);
        return;
    }
    const slots = self.spanSlots(w);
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
