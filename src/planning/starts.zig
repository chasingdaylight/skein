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
pub fn floorsOf(entries: []Entry, w: *const Work, calendar: *const Calendar) ?Floors {
    var out: Floors = .{};
    for (w.bounds) |b| {
        const t = find(entries, b.target) orelse continue;
        const on = (switch (b.kind) {
            .start_to_start, .start_to_finish => t.start,
            .finish_to_finish => t.finish,
        }) orelse return null;
        const date = w.gapTo(b.target).onDay(calendar, on);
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
/// Null while what it waits for, late work too, has no dates.
pub fn startOf(entries: []Entry, e: *const Entry, clock: Clock, calendar: *const Calendar, settings: schedule.Settings, parent_of_others: bool) ?Clock.Moment {
    const floors = floorsOf(entries, e.work, calendar) orelse return null;
    const base = baseOf(entries, e, clock, calendar, settings, parent_of_others) catch return null;
    const start = Clock.at(calendar.atOrAfter(floors.start orelse return base), 0);
    return @max(base orelse start, start);
}

fn baseOf(entries: []Entry, e: *const Entry, clock: Clock, calendar: *const Calendar, settings: schedule.Settings, parent_of_others: bool) error{Waiting}!?Clock.Moment {
    if (e.work.after.len > 0) {
        const a = try afterAll(entries, e, clock, calendar) orelse return null;
        if (a.may >= a.latest) return a.may;
        // a lead starts no earlier than the plan and its parent (#461)
        return @max(a.may, @min(a.latest, try leadFloor(entries, e, calendar, settings) orelse return a.may));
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

/// When the predecessors of `e` let it start, by its links' waits, and
/// the last moment one of them ends
pub const After = struct { may: Clock.Moment, latest: Clock.Moment };

/// When the predecessors of `e` let it start; null when it has none
pub fn afterAll(entries: []Entry, e: *const Entry, clock: Clock, calendar: *const Calendar) error{Waiting}!?After {
    var out: ?After = null;
    for (e.work.after) |id| {
        const before = find(entries, id) orelse continue;
        const end = before.endMoment() orelse return error.Waiting;
        const may = e.work.afterGap(clock, calendar, id, end);
        out = if (out) |o| .{ .may = @max(o.may, may), .latest = @max(o.latest, end) } else .{ .may = may, .latest = end };
    }
    return out;
}

/// The moment a lead of `e` would start it, before what it may start on,
/// `floor`; null when it has no such lead
pub const Clipped = struct { would: Clock.Moment, floor: Clock.Moment };

pub fn clippedLead(entries: []Entry, e: *const Entry, clock: Clock, calendar: *const Calendar, settings: schedule.Settings) ?Clipped {
    const floor = (leadFloor(entries, e, calendar, settings) catch return null) orelse return null;
    var would: ?Clock.Moment = null;
    if (afterAll(entries, e, clock, calendar) catch null) |a| if (a.may < a.latest and a.may < floor) {
        would = a.may;
    };
    // what it starts with
    for (e.work.bounds) |b| if (b.kind == .start_to_start and e.work.gapTo(b.target).isLead()) {
        const s = (find(entries, b.target) orelse continue).start orelse continue;
        const m = Clock.at(e.work.gapTo(b.target).onDay(calendar, s), 0);
        if (m < floor) would = @min(would orelse m, m);
    };
    return .{ .would = would orelse return null, .floor = floor };
}

/// The first moment a lead may start `e`: the plan's start, and its
/// parent's where the parent has a start of its own; null for neither
pub fn leadFloor(entries: []Entry, e: *const Entry, calendar: *const Calendar, settings: schedule.Settings) error{Waiting}!?Clock.Moment {
    var out: ?Clock.Moment = if (settings.start) |s| Clock.at(calendar.atOrAfter(s), 0) else null;
    for (e.work.parents) |id| {
        const parent = find(entries, id) orelse continue;
        if (parent.source == .written or (parent.source == .computed and parent.work.after.len > 0)) {
            const s = parent.start orelse return error.Waiting;
            const m = parent.start_at orelse Clock.at(calendar.atOrAfter(s), 0);
            out = if (out) |o| @max(o, m) else m;
        }
    }
    return out;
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
