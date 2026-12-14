//! When float work may start, and what its other dependencies ask of its
//! dates: start to start, finish to finish and start to finish, written on
//! the dependent work (Work.Bound), each setting a day it starts or
//! finishes no earlier than.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const Work = @import("Work.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");

const Entry = schedule.Entry;

pub fn find(entries: []Entry, id: []const u8) ?*Entry {
    for (entries) |*e| if (std.mem.eql(u8, e.work.id, id)) return e;
    return null;
}

/// The days the dependencies other than finish to start set: it starts no
/// earlier than `start` and finishes no earlier than `finish`
pub const Floors = struct { start: ?day.Day = null, finish: ?day.Day = null };

/// What the other dependencies of `w` ask; null while work it depends on
/// has no dates yet
pub fn floorsOf(entries: []Entry, w: *const Work) ?Floors {
    var out: Floors = .{};
    for (w.bounds) |b| {
        const t = find(entries, b.target) orelse continue;
        const date = (switch (b.kind) {
            .start_to_start, .start_to_finish => t.start,
            .finish_to_finish => t.finish,
        }) orelse return null;
        const floor = switch (b.kind) {
            .start_to_start => &out.start,
            .finish_to_finish, .start_to_finish => &out.finish,
        };
        floor.* = if (floor.*) |f| @max(f, date) else date;
    }
    return out;
}

/// The moment a float item can start: when its predecessors end (plus its
/// lag in working time), else with its parent, else, for work that is no
/// parent, on the plan's start; and no earlier than what it starts with.
/// Predecessors scheduled late are placed after it, backward, and give it
/// no start. Null while what it waits for has no dates.
pub fn startOf(entries: []Entry, e: *const Entry, clock: Clock, calendar: *const Calendar, settings: schedule.Settings, parent_of_others: bool) ?Clock.Moment {
    const floors = floorsOf(entries, e.work) orelse return null;
    const base = baseOf(entries, e, clock, calendar, settings, parent_of_others) catch return null;
    const start = Clock.at(calendar.atOrAfter(floors.start orelse return base), 0);
    return @max(base orelse start, start);
}

fn baseOf(entries: []Entry, e: *const Entry, clock: Clock, calendar: *const Calendar, settings: schedule.Settings, parent_of_others: bool) error{Waiting}!?Clock.Moment {
    if (e.work.after.len > 0) {
        var latest: ?Clock.Moment = null;
        var only_late = true;
        for (e.work.after) |id| {
            const before = find(entries, id) orelse {
                only_late = false;
                continue;
            };
            if (before.mode == .late) continue;
            only_late = false;
            const end = before.endMoment() orelse return error.Waiting;
            if (latest == null or end > latest.?) latest = end;
        }
        if (latest) |l| return clock.afterWorking(calendar, l, clock.nearest(e.work.lag.hours(calendar)));
        if (!only_late) return null;
    }
    for (e.work.parents) |id| {
        const parent = find(entries, id) orelse continue;
        // a parent that spans its children gives them no start
        if (parent.source == .written or (parent.source == .computed and parent.work.after.len > 0)) {
            const s = parent.start orelse continue;
            return parent.start_at orelse Clock.at(calendar.atOrAfter(s), 0);
        }
    }
    if (parent_of_others) return null;
    return Clock.at(calendar.atOrAfter(settings.start orelse return null), 0);
}

/// What the children of `e` span: from the first moment one starts to the
/// last one ends
pub const Span = struct { begin: Clock.Moment, end: Clock.Moment };

/// What the children of `e` span, once all have dates; null when it has
/// no children, or some have none yet
pub fn children(entries: []Entry, e: *const Entry) ?Span {
    var out: ?Span = null;
    for (entries) |*child| {
        const is_child = for (child.work.parents) |p| {
            if (std.mem.eql(u8, p, e.work.id)) break true;
        } else false;
        if (!is_child) continue;
        const begin = child.startMoment() orelse return null;
        const end = child.endMoment() orelse return null;
        if (out) |*r| {
            r.begin = @min(r.begin, begin);
            r.end = @max(r.end, end);
        } else out = .{ .begin = begin, .end = end };
    }
    return out;
}
