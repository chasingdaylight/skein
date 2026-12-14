//! What the people of a task can give it on a day, slot by slot (#472):
//! the slots each has free, no more than the task takes of one person a
//! day and a week (its `daily` and `weekly` roles), and only in slots
//! where those of its people who must be free and do no work (an
//! efficiency of 0: a room, a machine) are free.
//!
//! Of each choice of alternatives, one is picked for each slot, as
//! TaskJuggler picks (#475): the first free in the order its way of
//! picking gives, ties to the first written; with `persistent`, the one
//! picked first while they have time left; with `mandatory`, no slot is
//! booked unless one of the choice is free.

const std = @import("std");

const Book = @import("Book.zig");
const Calendar = @import("Calendar.zig");
const Placer = @import("Placer.zig");
const Work = @import("Work.zig");
const assign = @import("assign.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");

const Error = std.mem.Allocator.Error;

const Offer = @This();

book: *Book,
calendar: *const Calendar,
/// the task, by its place among the work items
work: usize,
/// its people, every one a choice names, by their place among the
/// people; null for one who is not listed
people: []const ?usize,
handles: []const []const u8,
choices: []Choice,
way: Way,
caps: Book.Caps,
/// what the task took of each of its people in the week of `monday`
monday: ?day.Day = null,
in_week: []u32,
slots: []u32,
/// for a random pick, the order of a choice's people
scratch: []usize,
/// one kept for the task (`persistent`) who had no time left for it
broken: ?[]const u8 = null,

/// How the project picks among alternatives where an allocation does not say
pub const Way = struct {
    select: assign.Select = .least_asked,
    /// each person's criticalness, for `least_asked`
    contention: []const f64 = &.{},
    random: ?*std.Random.Xoshiro256 = null,
};

const Choice = struct {
    /// its people, by their place in `people`
    of: []const usize,
    how: assign.Options,
    /// the one kept, with `persistent`
    kept: ?usize = null,
    /// a day the one kept has time on, that far from the slot
    free_on: ?day.Day = null,
};

/// What the people of `picks` can give the work `w`, at place `work`
pub fn init(arena: std.mem.Allocator, book: *Book, calendar: *const Calendar, work: usize, w: *const Work, picks: []const assign.Pick, way: Way) Error!Offer {
    var handles: std.ArrayList([]const u8) = .empty;
    var widest: usize = 0;
    for (picks) |p| {
        widest = @max(widest, p.options.len);
        for (p.options) |h| if (!assign.among(handles.items, h)) try handles.append(arena, h);
    }
    const people = try arena.alloc(?usize, handles.items.len);
    for (handles.items, people) |handle, *p| p.* = book.personOf(handle);
    const choices = try arena.alloc(Choice, picks.len);
    for (picks, choices) |p, *c| {
        const of = try arena.alloc(usize, p.options.len);
        for (p.options, of) |h, *k| k.* = for (handles.items, 0..) |x, n| {
            if (std.mem.eql(u8, x, h)) break n;
        } else unreachable;
        c.* = .{ .of = of, .how = p.how };
    }
    const in_week = try arena.alloc(u32, people.len);
    @memset(in_week, 0);
    return .{
        .book = book,
        .calendar = calendar,
        .work = work,
        .people = people,
        .handles = handles.items,
        .choices = choices,
        .way = way,
        .caps = .{
            .daily = book.within(if (w.daily) |a| a.hours(calendar) else null),
            .weekly = book.within(if (w.weekly) |a| a.hours(calendar) else null),
        },
        .in_week = in_week,
        .slots = try arena.alloc(u32, people.len),
        .scratch = try arena.alloc(usize, widest),
    };
}

/// The work the person does per slot booked; one who is not listed, 1
pub fn efficiency(self: *const Offer, k: usize) f64 {
    return if (self.people[k]) |p| self.book.resources.people[p].efficiency else 1;
}

/// Whether one of the people does work
pub fn works(self: *const Offer) bool {
    for (0..self.people.len) |k| if (self.efficiency(k) > 0) return true;
    return false;
}

/// Counts the slots each of the people can give on `d`, for `can`. One
/// who is not listed has the calendar's working day, and no limit but the task's.
pub fn on(self: *Offer, d: day.Day) Error!void {
    const monday = day.monday(d);
    if (self.monday == null or self.monday.? != monday) {
        self.monday = monday;
        @memset(self.in_week, 0);
    }
    for (self.people, self.slots, self.in_week) |maybe, *n, taken| {
        const has = if (maybe) |p| try self.book.free(p, d) else self.book.clock.working(self.calendar, d).count;
        n.* = @min(has, self.caps.daily, self.caps.weekly -| taken);
    }
}

/// Whether the person `k` can give the slot `i` of `d`, after `on(d)`,
/// having given `used` slots that day already
pub fn can(self: *const Offer, k: usize, d: day.Day, i: u32, used: usize) bool {
    if (self.slots[k] <= used) return false;
    if (self.people[k]) |p| return self.book.freeAt(p, d, i);
    const w = self.book.clock.working(self.calendar, d);
    return i >= w.first and i < w.first + w.count;
}

/// Picks one of each choice for the slot `i` of `d`, marking them in
/// `chosen`; `at` holds the slots each gave that day. False when the slot
/// cannot be booked: a choice that is mandatory, or of people who do no
/// work, has nobody free.
pub fn choose(self: *Offer, d: day.Day, i: u32, at: []const std.ArrayList(u16), chosen: []bool, order: Placer.Order) Error!bool {
    @memset(chosen, false);
    for (self.choices) |*c| {
        const must = c.how.mandatory or for (c.of) |k| {
            if (self.efficiency(k) > 0) break false;
        } else true;
        if (c.how.persistent) if (c.kept) |k| {
            if (open(self, k, d, i, at, chosen)) {
                chosen[k] = true;
                continue;
            }
            // kept while they have time left
            if (try self.hasLater(c, k, d, i, order)) {
                if (must) return false;
                continue;
            }
            self.broken = self.handles[k];
            c.kept = null;
        };
        const picked = self.first(c, d, i, at, chosen) orelse {
            if (must) return false;
            continue;
        };
        chosen[picked] = true;
        if (c.how.persistent) c.kept = picked;
    }
    return true;
}

/// Whether person `k` can give the slot and no other choice has them in it
fn open(self: *const Offer, k: usize, d: day.Day, i: u32, at: []const std.ArrayList(u16), chosen: []const bool) bool {
    return !chosen[k] and self.can(k, d, i, at[k].items.len);
}

/// The first of choice `c` who is free, in the order its way gives
fn first(self: *Offer, c: *const Choice, d: day.Day, i: u32, at: []const std.ArrayList(u16), chosen: []const bool) ?usize {
    const select = c.how.select orelse self.way.select;
    if (select == .random) {
        const order = self.scratch[0..c.of.len];
        @memcpy(order, c.of);
        if (self.way.random) |r| {
            var n = order.len;
            while (n > 1) : (n -= 1) std.mem.swap(usize, &order[n - 1], &order[@intCast(r.next() % n)]);
        }
        for (order) |k| if (open(self, k, d, i, at, chosen)) return k;
        return null;
    }
    var best: ?usize = null;
    for (c.of) |k| {
        if (!open(self, k, d, i, at, chosen)) continue;
        if (best == null or self.before(c, select, at, k, best.?)) best = k;
    }
    return best;
}

/// Whether person `a` goes before `b` in choice `c`, picking by `select`;
/// one who is not listed only when nobody else is left. What each is
/// booked counts the slots of the day picked so far, `at`.
fn before(self: *const Offer, c: *const Choice, select: assign.Select, at: []const std.ArrayList(u16), a: usize, b: usize) bool {
    const pa = self.people[a] orelse return false;
    const pb = self.people[b] orelse return true;
    const ba = self.book.totals[pa] + at[a].items.len;
    const bb = self.book.totals[pb] + at[b].items.len;
    return switch (select) {
        .first, .random => false,
        .least_asked => if (c.how.persistent and ba != bb) ba < bb else self.contention(pa) < self.contention(pb),
        .least_booked => ba < bb,
        .most_booked => ba > bb,
    };
}

fn contention(self: *const Offer, p: usize) f64 {
    return if (p < self.way.contention.len) self.way.contention[p] else 0;
}

/// Whether the person `k` kept for choice `c` has a slot free after the
/// slot `i` of `d`, in `order`, within the horizon
fn hasLater(self: *Offer, c: *Choice, k: usize, d: day.Day, i: u32, order: Placer.Order) Error!bool {
    const p = self.people[k] orelse return true;
    const forward = order == .forward;
    if (c.free_on) |f| if (if (forward) f > d else f < d) return true;
    if (try self.book.free(p, d) > 0) {
        const per = self.book.clock.perDay();
        var s = i;
        while (if (forward) s + 1 < per else s > 0) {
            s = if (forward) s + 1 else s - 1;
            if (self.book.freeAt(p, d, s)) return true;
        }
    }
    var x = d;
    for (0..schedule.horizon) |_| {
        x = if (forward) x + 1 else x - 1;
        if (try self.book.free(p, x) > 0) {
            c.free_on = x;
            return true;
        }
    }
    return false;
}

/// Books the slots `at` of the task's person `k` on `d`; one who is not
/// listed is not booked
pub fn take(self: *Offer, k: usize, d: day.Day, at: []const u16) Error!void {
    const n: u32 = @intCast(at.len);
    self.in_week[k] += n;
    self.slots[k] -|= n;
    if (self.people[k]) |p| try self.book.take(self.work, p, d, at);
}
