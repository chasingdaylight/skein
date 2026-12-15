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
//! booked unless one of the choice is free. A team picked books each of
//! its members who is free (with `mandatory`, all must be); it goes by
//! the mean of its members' values.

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
/// one kept for the task (`persistent`) who had no time left for it, by name
broken: ?[]const u8 = null,
/// the task's shifts: in their intervals, only their working slots are booked
shifts: []const Calendar.Shift = &.{},

/// How the project picks among alternatives where an allocation does not say
pub const Way = struct {
    select: assign.Select = .least_asked,
    /// each person's criticalness, for `least_asked`
    contention: []const f64 = &.{},
    random: ?*std.Random.Xoshiro256 = null,
};

const Choice = struct {
    /// its candidates, each its people by their place in `people`
    of: []const []const usize,
    names: []const []const u8,
    how: assign.Options,
    /// the candidate kept, with `persistent`
    kept: ?usize = null,
    /// a day the one kept has time on, that far from the slot
    free_on: ?day.Day = null,
};

/// What the people of `picks` can give the work `w`, at place `work`
pub fn init(arena: std.mem.Allocator, book: *Book, calendar: *const Calendar, work: usize, w: *const Work, picks: []const assign.Pick, way: Way) Error!Offer {
    var handles: std.ArrayList([]const u8) = .empty;
    var widest: usize = 0;
    for (picks) |p| {
        widest = @max(widest, p.candidates.len);
        for (p.options) |h| if (!assign.among(handles.items, h)) try handles.append(arena, h);
    }
    const people = try arena.alloc(?usize, handles.items.len);
    for (handles.items, people) |handle, *p| p.* = book.personOf(handle);
    const choices = try arena.alloc(Choice, picks.len);
    for (picks, choices) |p, *c| {
        const of = try arena.alloc([]const usize, p.candidates.len);
        const names = try arena.alloc([]const u8, p.candidates.len);
        for (p.candidates, of, names) |candidate, *members, *name| {
            const list = try arena.alloc(usize, candidate.members.len);
            for (candidate.members, list) |h, *k| k.* = for (handles.items, 0..) |x, n| {
                if (std.mem.eql(u8, x, h)) break n;
            } else unreachable;
            members.* = list;
            name.* = candidate.name;
        }
        c.* = .{ .of = of, .names = names, .how = p.how };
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
        .shifts = w.shifts,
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
    if (if (self.monday) |had| had != monday else true) {
        self.monday = monday;
        @memset(self.in_week, 0);
    }
    for (self.people, self.slots, self.in_week) |maybe, *n, taken| {
        const has = if (maybe) |p| try self.book.free(p, d) else self.book.clock.working(self.calendar, d).count();
        n.* = @min(has, self.caps.daily, self.caps.weekly -| taken);
    }
}

/// Whether the person `k` can give the slot `i` of `d`, after `on(d)`,
/// having given `used` slots that day already
pub fn can(self: *const Offer, k: usize, d: day.Day, i: u32, used: usize) bool {
    if (self.slots[k] <= used) return false;
    if (self.people[k]) |p| return self.book.freeAt(p, d, i);
    return self.book.clock.working(self.calendar, d).contains(i);
}

/// Picks one of each choice for the slot `i` of `d`, marking them in
/// `chosen`; `at` holds the slots each gave that day. False when the slot
/// cannot be booked: a choice that is mandatory, or of people who do no
/// work, has nobody free.
pub fn choose(self: *Offer, d: day.Day, i: u32, at: []const std.ArrayList(u16), chosen: []bool, order: Placer.Order) Error!bool {
    @memset(chosen, false);
    if (!self.book.clock.allows(self.shifts, d, i)) return false;
    const slot: Slot = .{ .d = d, .i = i, .at = at, .chosen = chosen };
    for (self.choices) |*c| {
        const must = c.how.mandatory or !self.anyWorks(c);
        // an allocation's shifts: none of it outside their working slots
        if (!self.book.clock.allows(c.how.shifts, d, i)) {
            if (must) return false;
            continue;
        }
        if (c.how.persistent) if (c.kept) |x| {
            if (self.isOpen(c, x, slot)) {
                mark(self, c.of[x], slot);
                continue;
            }
            // kept while they have time left
            if (try self.hasLater(c, x, d, i, order)) {
                if (must) return false;
                continue;
            }
            self.broken = c.names[x];
            c.kept = null;
            c.free_on = null;
        };
        const picked = self.first(c, slot) orelse {
            if (must) return false;
            continue;
        };
        mark(self, c.of[picked], slot);
        if (c.how.persistent) c.kept = picked;
    }
    return true;
}

/// A slot being picked for: its day and place, what each gave that day,
/// and who is picked in it so far
const Slot = struct { d: day.Day, i: u32, at: []const std.ArrayList(u16), chosen: []bool };

/// Whether person `k` can give the slot and no other choice has them in it
fn open(self: *const Offer, k: usize, slot: Slot) bool {
    return !slot.chosen[k] and self.can(k, slot.d, slot.i, slot.at[k].items.len);
}

/// Whether candidate `x` of `c` can give the slot: one of its people,
/// or, mandatory, all
fn isOpen(self: *const Offer, c: *const Choice, x: usize, slot: Slot) bool {
    for (c.of[x]) |k| {
        if (open(self, k, slot) != c.how.mandatory) return !c.how.mandatory;
    }
    return c.how.mandatory;
}

/// Picks those of `members` who can give the slot
fn mark(self: *const Offer, members: []const usize, slot: Slot) void {
    for (members) |k| if (open(self, k, slot)) {
        slot.chosen[k] = true;
    };
}

/// Whether one of the people of `c` does work
fn anyWorks(self: *const Offer, c: *const Choice) bool {
    for (c.of) |members| for (members) |k| if (self.efficiency(k) > 0) return true;
    return false;
}

/// The first candidate of `c` who can give the slot, in the order its way gives
fn first(self: *Offer, c: *const Choice, slot: Slot) ?usize {
    const select = c.how.select orelse self.way.select;
    if (select == .random) {
        const order = self.scratch[0..c.of.len];
        for (order, 0..) |*o, x| o.* = x;
        if (self.way.random) |r| {
            var n = order.len;
            while (n > 1) : (n -= 1) std.mem.swap(usize, &order[n - 1], &order[@intCast(r.next() % n)]);
        }
        for (order) |x| if (self.isOpen(c, x, slot)) return x;
        return null;
    }
    var best: ?usize = null;
    for (0..c.of.len) |x| {
        if (!self.isOpen(c, x, slot)) continue;
        if (if (best) |had| self.before(c, select, slot.at, x, had) else true) best = x;
    }
    return best;
}

/// What candidate `x` of `c` goes by: the mean slots booked of its
/// people who are listed, with those of the day picked so far, and their
/// mean criticalness; null when none is listed
fn valuesOf(self: *const Offer, c: *const Choice, x: usize, at: []const std.ArrayList(u16)) ?struct { booked: f64, contention: f64 } {
    var booked: f64 = 0;
    var critical: f64 = 0;
    var n: f64 = 0;
    for (c.of[x]) |k| {
        const p = self.people[k] orelse continue;
        booked += @floatFromInt(self.book.totals[p] + at[k].items.len);
        critical += if (p < self.way.contention.len) self.way.contention[p] else 0;
        n += 1;
    }
    if (n == 0) return null;
    return .{ .booked = booked / n, .contention = critical / n };
}

/// Whether candidate `a` goes before `b` in choice `c`, picking by
/// `select`; one with nobody listed only when nobody else is left
fn before(self: *const Offer, c: *const Choice, select: assign.Select, at: []const std.ArrayList(u16), a: usize, b: usize) bool {
    const va = self.valuesOf(c, a, at) orelse return false;
    const vb = self.valuesOf(c, b, at) orelse return true;
    return switch (select) {
        .first, .random => false,
        .least_asked => if (c.how.persistent and va.booked != vb.booked) va.booked < vb.booked else va.contention < vb.contention,
        .least_booked => va.booked < vb.booked,
        .most_booked => va.booked > vb.booked,
    };
}

/// Whether one of the people of candidate `x` of `c`, kept, has a slot
/// free after the slot `i` of `d`, in `order`, within the horizon
fn hasLater(self: *Offer, c: *Choice, x: usize, d: day.Day, i: u32, order: Placer.Order) Error!bool {
    const forward = order == .forward;
    if (c.free_on) |f| if (if (forward) f > d else f < d) return true;
    for (c.of[x]) |k| {
        const p = self.people[k] orelse return true;
        if (try self.book.free(p, d) > 0) {
            const per = self.book.clock.perDay();
            var s = i;
            while (if (forward) s + 1 < per else s > 0) {
                s = if (forward) s + 1 else s - 1;
                if (self.book.freeAt(p, d, s)) return true;
            }
        }
        var y = d;
        for (0..schedule.horizon) |_| {
            y = if (forward) y + 1 else y - 1;
            if (try self.book.free(p, y) > 0) {
                c.free_on = y;
                return true;
            }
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
