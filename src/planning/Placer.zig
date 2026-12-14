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
        if (hi > lo) self.got[i] += (try self.workIn(&offer, d, lo, hi, if (left) |*l| l else null, .forward)).done;
    }
}

/// What the people of an offer gave in a day: the work done, in slots,
/// and the first and the last slot worked, by their place in the day
pub const Worked = struct { done: f64 = 0, first: ?u32 = null, last: ?u32 = null };

/// Which slots of a day are taken first: the earliest, or the latest
pub const Order = enum { forward, backward };

/// Books what the people of `offer` give in the slots `from` to `to` of
/// `d`, slot by slot: in each, every one of them who is free, while
/// those who do no work are free too, for no more work than `left`
/// slots when the work has a size, in `order`. One who is not listed
/// counts only toward work that has a size.
pub fn workIn(self: *Placer, offer: *Offer, d: day.Day, from: u32, to: u32, left: ?*f64, order: Order) Error!Worked {
    try offer.on(d);
    const n = offer.people.len;
    const at = try self.arena.alloc(std.ArrayList(u16), n);
    @memset(at, .empty);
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
        const worked = try self.workIn(&offer, d, lo, c.perDay(), &left, .forward);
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
    const by_effort = w.byEffort() and !self.has_children[i];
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
