//! Late work (`mode = "late"`, TaskJuggler's `alap`): placed backward,
//! in the one order of all float work (schedule.zig), once the moment it
//! ends by is known: the first start of what follows it (less that one's
//! lag in working time), once all that has dates; with nothing after it,
//! the end of its written finish, else of its issue's due day, else of
//! its parent's written finish. Late work with none of these ends by the
//! plan's last day, or else by the end of all work placed, and is placed
//! only when no other work can be. It waits for its predecessors that are
//! not late. Its effort is booked slot by slot backward from the end of a
//! working slot until put in; a span ends there. When its effort does not
//! fit after its predecessors, it stays unscheduled.

const std = @import("std");

const Clock = @import("Clock.zig");
const Placer = @import("Placer.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");
const starts = @import("starts.zig");

const Entry = schedule.Entry;
const Error = std.mem.Allocator.Error;
const Moment = Clock.Moment;

/// When late work ends by: not yet known, given by nothing, or the moment
pub const End = union(enum) { waiting, none, by: Moment };

/// When the late work `e` ends by, as far as is known yet
pub fn endOf(placer: *const Placer, e: *const Entry) End {
    const entries = placer.entries;
    const c = placer.clock();
    const calendar = placer.calendar;
    for (e.work.after) |id| {
        const before = starts.find(entries, id) orelse continue;
        if (before.mode != .late and before.endMoment() == null) return .waiting;
    }
    var out: ?Moment = null;
    for (entries) |*after| {
        const follows = for (after.work.after) |id| {
            if (std.mem.eql(u8, id, e.work.id)) break true;
        } else false;
        if (!follows) continue;
        const s = after.startMoment() orelse return .waiting;
        const by = after.work.beforeGap(c, calendar, e.work.id, s);
        out = if (out) |o| @min(o, by) else by;
    }
    if (out == null) if (e.work.finish orelse e.work.forge_due orelse parentFinish(entries, e)) |d| {
        out = Clock.at(d + 1, 0);
    };
    return .{ .by = out orelse return .none };
}

/// The written finish of a parent of `e`
fn parentFinish(entries: []Entry, e: *const Entry) ?day.Day {
    for (e.work.parents) |id| {
        const parent = starts.find(entries, id) orelse continue;
        if (parent.source == .written) if (parent.finish) |f| return f;
    }
    return null;
}

/// The moment late work with nothing to end it by ends by: the end of the
/// plan's last day, or else of all work placed; null when there is none
pub fn planEnd(placer: *const Placer, last: ?day.Day) ?Moment {
    if (last) |l| return Clock.at(l + 1, 0);
    var out: ?Moment = null;
    for (placer.entries) |*other| {
        const f = other.endMoment() orelse continue;
        if (if (out) |had| f > had else true) out = f;
    }
    return out;
}

/// The moment `e` ends at, by `by`: no earlier than what it finishes
/// with, at the end of a working slot
fn deadline(placer: *const Placer, e: *const Entry, by: Moment) Moment {
    var out = by;
    if (starts.floorsOf(placer.entries, e.work, placer.calendar)) |floors| if (floors.finish) |f| {
        out = @max(out, Clock.at(f + 1, 0));
    };
    return placer.clock().prevWorking(placer.calendar, out);
}

/// The first moment `e` may start: after its predecessors that are not
/// late, and with what it starts with; null when nothing bounds it
fn earliest(placer: *const Placer, e: *const Entry) ?Moment {
    const calendar = placer.calendar;
    const c = placer.clock();
    var out: ?Moment = null;
    for (e.work.after) |id| {
        const before = starts.find(placer.entries, id) orelse continue;
        if (before.mode == .late) continue;
        const end = before.endMoment() orelse continue;
        const may = e.work.afterGap(c, calendar, id, end);
        out = if (out) |o| @max(o, may) else may;
    }
    if (starts.floorsOf(placer.entries, e.work, calendar)) |floors| if (floors.start) |s| {
        const may = Clock.at(calendar.atOrAfter(s), 0);
        out = if (out) |o| @max(o, may) else may;
    };
    return out;
}

/// Places the late work `i` backward from `by`
pub fn place(placer: *Placer, i: usize, by: Moment) Error!void {
    const e = &placer.entries[i];
    const w = e.work;
    const calendar = placer.calendar;
    const c = placer.clock();
    const last = deadline(placer, e, by);
    const floor: ?Moment = if (earliest(placer, e)) |f| placer.notBeforeAt(f) else if (placer.as_of) |a| Clock.at(calendar.atOrAfter(a), 0) else null;
    e.source = .computed;
    if (placer.finished(i)) {
        const l = Clock.lastDayOf(last);
        e.setDays(placer.logs.first[i] orelse l, placer.logs.last[i] orelse l);
        try placer.span(i);
        return;
    }
    const by_effort = w.byEffort();
    if (by_effort and w.estimated()) {
        if (!try backward(placer, i, last, floor)) {
            e.source = .unscheduled;
            e.stuck = true;
        }
        return;
    }
    if (w.elapsed) |m| {
        const n = m / c.slot;
        var from = last - @as(Moment, n) * c.slot;
        if (floor) |f| from = @max(from, f);
        e.setMoments(c.alignUp(from), c.afterCalendar(from, n));
        try placer.span(i);
        return;
    }
    // a span ends by its deadline, or later when it may not start so early
    const slots = placer.spanSlots(w);
    var start = c.beforeWorking(calendar, last, slots);
    if (floor) |f| start = @max(start, f);
    if (placer.logs.first[i]) |f| start = Clock.at(f, 0);
    if (slots > 0) start = c.nextWorking(calendar, start);
    e.setMoments(start, c.afterWorking(calendar, start, slots));
    try placer.span(i);
}

/// Books the effort left of entry `i` slot by slot backward from `last`,
/// no further back than `floor`; false when it does not fit
fn backward(placer: *Placer, i: usize, last: Moment, floor: ?Moment) Error!bool {
    const e = &placer.entries[i];
    const logged = placer.loggedSlots(i);
    const all = placer.todo(i);
    placer.wanted[i] = logged + all;
    placer.got[i] = logged;
    if (all <= 1e-9) {
        if (placer.logs.first[i]) |f| e.setDays(f, placer.logs.last[i]) else e.setMoments(last, last);
        return true;
    }
    var offer = try placer.offerOf(i);
    defer placer.noteOffer(i, &offer);
    if (!offer.works()) return false;
    const c = placer.clock();
    const end_day = Clock.lastDayOf(last);
    const first_day = if (placer.frame) |f| f.first orelse end_day - schedule.horizon else end_day - schedule.horizon;
    const stop = c.alignUp(floor orelse Clock.at(first_day, 0));
    var left = all;
    const mark = placer.book.all.items.len;
    var first: ?Moment = null;
    var latest: ?Moment = null;
    var d = end_day;
    while (left > 1e-9 and Clock.at(d + 1, 0) > stop) : (d -= 1) {
        const hi: u32 = if (d == end_day) Clock.minuteOf(last - 1) / c.slot + 1 else c.perDay();
        const lo: u32 = if (stop > Clock.at(d, 0)) Clock.minuteOf(stop) / c.slot else 0;
        if (hi <= lo) continue;
        const worked = try placer.workIn(&offer, d, lo, hi, &left, .backward);
        if (worked.done == 0) continue;
        const first_slot = worked.first orelse continue;
        const last_slot = worked.last orelse continue;
        if (latest == null) latest = Clock.at(d, (last_slot + 1) * c.slot);
        first = Clock.at(d, first_slot * c.slot);
    }
    if (left > 1e-9) {
        placer.book.undo(mark);
        return false;
    }
    placer.got[i] = logged + all;
    // zwanzig-disable-next-line optional-unwrap -- some work was left, and none is: a slot was worked
    e.setMoments(first.?, latest.?);
    if (placer.logs.first[i]) |f| {
        e.start = f;
        e.start_at = null;
    }
    return true;
}
