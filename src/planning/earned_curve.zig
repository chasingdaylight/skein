//! Earned value over time (#462), for an S-curve: on each day from the
//! baseline's first start to the plan's day, the planned value, the earned
//! value and the actual cost before it. What a task earned on a past day is
//! its share done now in step with the hours spent on it by then; a task
//! with no hours spent earned it when it finished, else by the plan's day.

const std = @import("std");

const Work = @import("Work.zig");
const day = @import("day.zig");
const earned = @import("earned.zig");
const schedule = @import("schedule.zig");

const Error = std.mem.Allocator.Error;

pub const Point = struct { on: day.Day, pv: f64 = 0, ev: f64 = 0, ac: f64 = 0 };

/// The days of the curve: each day for a month or less, else each week,
/// and the plan's day last; none when the plan's day is not after the
/// baseline's start
pub fn days(arena: std.mem.Allocator, base: []const earned.Base, as_of: day.Day) Error![]const day.Day {
    var first: ?day.Day = null;
    for (base) |b| first = if (first) |f| @min(f, b.start) else b.start;
    const from = first orelse return &.{};
    if (as_of <= from) return &.{};
    const step: day.Day = if (as_of - from <= 31) 1 else 7;
    var out: std.ArrayList(day.Day) = .empty;
    var d = from + step;
    while (d < as_of) : (d += step) try out.append(arena, d);
    try out.append(arena, as_of);
    return out.items;
}

/// The curve over `days`; `entries`, the schedule now, says when work finished
pub fn curve(arena: std.mem.Allocator, in: earned.Input, entries: []const schedule.Entry, on: []const day.Day) Error![]const Point {
    const money = earned.inMoney(in.base);
    const out = try arena.alloc(Point, on.len);
    for (on, out) |d, *p| p.* = .{ .on = d };
    for (in.base) |b| {
        const all = earned.budget(b, money);
        const now = earned.actual(in, b.id, money, in.as_of);
        const share = if (Work.find(in.works, b.id)) |w| earned.doneShare(w, in.calendar, now.hours) else 0;
        const finished = finishOf(entries, b.id);
        for (out) |*p| {
            p.pv += all * earned.planned(in.calendar, b, p.on);
            const then = earned.actual(in, b.id, money, p.on);
            p.ac += then.ac;
            const part = if (now.hours > 0) then.hours / now.hours else if (p.on >= in.as_of or (if (finished) |had| had < p.on else false)) @as(f64, 1) else 0;
            p.ev += all * share * part;
        }
    }
    // the cost of work not in the baseline
    for (in.works) |*w| {
        if (inBase(in.base, w.id)) continue;
        for (out) |*p| p.ac += earned.actual(in, w.id, money, p.on).ac;
    }
    return out;
}

fn finishOf(entries: []const schedule.Entry, id: []const u8) ?day.Day {
    for (entries) |e| if (std.mem.eql(u8, e.work.id, id)) return e.finish;
    return null;
}

fn inBase(base: []const earned.Base, id: []const u8) bool {
    for (base) |b| if (std.mem.eql(u8, b.id, id)) return true;
    return false;
}
