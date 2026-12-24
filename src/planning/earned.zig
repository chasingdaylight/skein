//! Earned value (#462), Skein's own: as of the plan's day, the planned
//! value (what the baseline's schedule booked by then), the earned value
//! (each task's baseline budget times the share of it done) and the actual
//! cost (the hours logged, at the rates of those who logged them), with the
//! indices and forecasts; per task, per milestone, per account and for the
//! plan. In money where the baseline has costs, else in hours.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const Resources = @import("Resources.zig");
const Time = @import("Time.zig");
const Work = @import("Work.zig");
const cost = @import("cost.zig");
const day = @import("day.zig");

const Error = std.mem.Allocator.Error;

/// Hours spent on a task by someone on a day
pub const Spent = struct { item: []const u8, by: []const u8, on: day.Day, hours: f64 };

/// What was spent: the hours logged (`skein time`), and a plan's bookings
/// (TaskJuggler's `booking`, #476) in the working time they span
pub fn spentOf(arena: std.mem.Allocator, works: []const Work, logged: []const Time.Entry, clock: Clock, calendar: *const Calendar) Error![]const Spent {
    var out: std.ArrayList(Spent) = .empty;
    for (logged) |t| try out.append(arena, .{ .item = t.item, .by = t.by, .on = day.parse(t.on) orelse continue, .hours = t.hours });
    for (works) |*w| for (w.bookings) |b| {
        const slots = clock.workingBetween(calendar, b.from, b.to);
        try out.append(arena, .{ .item = w.id, .by = b.handle, .on = Clock.dayOf(b.from), .hours = clock.hoursOf(slots) });
    };
    return out.items;
}

/// A task of the baseline's schedule: its days, and the hours and cost booked to it
pub const Base = struct {
    id: []const u8,
    start: day.Day,
    finish: day.Day,
    hours: f64 = 0,
    cost: ?f64 = null,
};

/// The values of a task or of a sum of them, and what they give
pub const Figures = struct {
    /// the budget at completion: the baseline's whole
    bac: f64 = 0,
    pv: f64 = 0,
    ev: f64 = 0,
    ac: f64 = 0,

    pub fn add(self: *Figures, other: Figures) void {
        self.bac += other.bac;
        self.pv += other.pv;
        self.ev += other.ev;
        self.ac += other.ac;
    }

    pub fn sv(self: Figures) f64 {
        return self.ev - self.pv;
    }

    pub fn cv(self: Figures) f64 {
        return self.ev - self.ac;
    }

    /// The schedule performance index; null with nothing planned yet
    pub fn spi(self: Figures) ?f64 {
        return if (self.pv > 0) self.ev / self.pv else null;
    }

    /// The cost performance index; null with nothing spent yet
    pub fn cpi(self: Figures) ?f64 {
        return if (self.ac > 0) self.ev / self.ac else null;
    }

    /// The estimate at completion: the budget at the cost performance so
    /// far; null while that is not known or nothing is earned
    pub fn eac(self: Figures) ?f64 {
        const i = self.cpi() orelse return null;
        return if (i > 0) self.bac / i else null;
    }

    /// The estimate to complete
    pub fn etc(self: Figures) ?f64 {
        return (self.eac() orelse return null) - self.ac;
    }

    /// The variance at completion
    pub fn vac(self: Figures) ?f64 {
        return self.bac - (self.eac() orelse return null);
    }
};

pub const Kind = enum { task, milestone, account, plan };

pub const Row = struct { kind: Kind, id: []const u8, figures: Figures };

pub const Result = struct {
    /// in money, else in hours
    money: bool,
    as_of: day.Day,
    /// the tasks, then the milestones, then the accounts, each in order, then the plan
    rows: []const Row,

    pub fn plan(self: Result) Figures {
        return self.rows[self.rows.len - 1].figures;
    }
};

pub const Input = struct {
    works: []const Work,
    base: []const Base,
    spent: []const Spent,
    /// who did the work, with their rates
    people: []const Resources.Person,
    calendar: *const Calendar,
    /// the plan's day: what is logged before it counts
    as_of: day.Day,
};

pub fn compute(arena: std.mem.Allocator, in: Input) Error!Result {
    const calendar = in.calendar;
    const money = inMoney(in.base);
    var tasks: std.ArrayList(Row) = .empty;
    var groups: [2]std.array_hash_map.String(Figures) = .{ .empty, .empty };
    var whole: Figures = .{};
    // the baseline's tasks, then those added since that cost something
    for (in.base) |b| {
        const w = Work.find(in.works, b.id);
        var f: Figures = .{ .bac = budget(b, money) };
        f.pv = f.bac * planned(calendar, b, in.as_of);
        const spent = actual(in, b.id, money, in.as_of);
        f.ac = spent.ac;
        if (w) |work| f.ev = f.bac * doneShare(work, calendar, spent.hours);
        // what costs nothing, a milestone, has no row
        if (f.bac == 0 and f.ac == 0) continue;
        try tasks.append(arena, .{ .kind = .task, .id = b.id, .figures = f });
    }
    for (in.works) |*w| {
        if (findBase(in.base, w.id) != null) continue;
        const spent = actual(in, w.id, money, in.as_of);
        if (spent.ac > 0) try tasks.append(arena, .{ .kind = .task, .id = w.id, .figures = .{ .ac = spent.ac } });
    }
    for (tasks.items) |row| {
        whole.add(row.figures);
        const w = Work.find(in.works, row.id) orelse continue;
        if (w.milestone) |m| try addTo(arena, &groups[0], m, row.figures);
        if (cost.accountOf(in.works, w)) |a| try addTo(arena, &groups[1], a, row.figures);
    }
    var rows: std.ArrayList(Row) = .empty;
    try rows.appendSlice(arena, tasks.items);
    for (groups, [_]Kind{ .milestone, .account }) |g, kind| {
        for (g.keys(), g.values()) |id, f| try rows.append(arena, .{ .kind = kind, .id = id, .figures = f });
    }
    try rows.append(arena, .{ .kind = .plan, .id = "", .figures = whole });
    return .{ .money = money, .as_of = in.as_of, .rows = rows.items };
}

fn addTo(arena: std.mem.Allocator, map: *std.array_hash_map.String(Figures), key: []const u8, f: Figures) Error!void {
    const e = try map.getOrPut(arena, key);
    if (!e.found_existing) e.value_ptr.* = .{};
    e.value_ptr.add(f);
}

fn findBase(base: []const Base, id: []const u8) ?*const Base {
    for (base) |*b| if (std.mem.eql(u8, b.id, id)) return b;
    return null;
}

/// The share of `b` its baseline booked before `as_of`: by its working days
pub fn planned(calendar: *const Calendar, b: Base, as_of: day.Day) f64 {
    if (as_of <= b.start) return 0;
    if (as_of > b.finish) return 1;
    const all = calendar.workingDays(b.start, b.finish);
    if (all == 0) return 0;
    const before = calendar.workingDays(b.start, as_of - 1);
    return @as(f64, @floatFromInt(before)) / @as(f64, @floatFromInt(all));
}

/// Whether the baseline's figures are in money: it has costs
pub fn inMoney(base: []const Base) bool {
    for (base) |b| if (b.cost != null) return true;
    return false;
}

/// A task's budget: its cost in the baseline, or its hours
pub fn budget(b: Base, money: bool) f64 {
    return if (money) b.cost orelse 0 else b.hours;
}

/// The rate of the person `handle`; none for one not among the people
fn rateOf(people: []const Resources.Person, handle: []const u8) f64 {
    for (people) |p| if (std.mem.eql(u8, p.handle, handle)) return p.rate orelse 0;
    return 0;
}

/// The hours spent on `id` before `before`, and what they cost
pub fn actual(in: Input, id: []const u8, money: bool, before: day.Day) struct { hours: f64, ac: f64 } {
    var hours: f64 = 0;
    var ac: f64 = 0;
    for (in.spent) |s| {
        if (!std.mem.eql(u8, s.item, id) or s.on >= before) continue;
        hours += s.hours;
        ac += if (money) s.hours * rateOf(in.people, s.by) else s.hours;
    }
    return .{ .hours = hours, .ac = ac };
}

/// The share of `w` done: all of it when done; else the effort done of
/// the effort done and left, where the plan gives them; else its hours
/// logged of those and its `remaining`, or of its estimate
pub fn doneShare(w: *const Work, calendar: *const Calendar, logged: f64) f64 {
    if (w.done) return 1;
    if (w.effort_done) |d| {
        const done = d.hours(calendar);
        const left = if (w.effort_left) |l| l.hours(calendar) else @max((if (w.estimate) |e| e.hours(calendar) else done) - done, 0);
        return share(done, done + left);
    }
    if (w.remaining) |r| return share(logged, logged + r.hours(calendar));
    if (w.estimate) |e| return share(logged, e.hours(calendar));
    return 0;
}

fn share(part: f64, all: f64) f64 {
    if (all <= 0) return 0;
    return @min(part / all, 1);
}

test {
    _ = @import("_test/earned.zig");
}
