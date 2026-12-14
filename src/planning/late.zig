//! Late work (`mode = "late"`): placed after all other work, backward,
//! with what that left. Each is placed once what follows it has dates, in
//! the order of the plan (priority, then contention): it ends by the
//! moment the first of what follows it starts (less that one's lag in
//! working time); with nothing after it, by the end of its written finish,
//! else of its issue's due day, else by the end of the plan; at the end of
//! a working slot. Its effort is booked slot by slot backward from there
//! until put in; a span ends there. It starts no earlier than its
//! predecessors and what it starts with allow: when its effort does not
//! fit, it stays unscheduled.

const std = @import("std");

const Clock = @import("Clock.zig");
const Offer = @import("Offer.zig");
const Placer = @import("Placer.zig");
const schedule = @import("schedule.zig");
const starts = @import("starts.zig");

const Entry = schedule.Entry;
const Error = std.mem.Allocator.Error;
const Moment = Clock.Moment;

/// Places every late item, in `order`; each gets its rank among them
pub fn placeAll(placer: *Placer, order: []const usize) Error!void {
    const entries = placer.entries;
    var rank: u32 = 0;
    while (true) {
        // what follows it first; in a loop of late work, the first left
        const next = pick(placer, order, true) orelse pick(placer, order, false) orelse break;
        try place(placer, next);
        entries[next].late_rank = rank;
        rank += 1;
    }
}

fn pick(placer: *Placer, order: []const usize, wait: bool) ?usize {
    for (order) |i| {
        const e = &placer.entries[i];
        if (e.mode != .late or placer.has_children[i] or e.source != .unscheduled or e.stuck or e.late_rank != null) continue;
        if (wait and waiting(placer.entries, e)) continue;
        return i;
    }
    return null;
}

/// Whether late work that follows `e` is still to be placed
fn waiting(entries: []Entry, e: *const Entry) bool {
    for (entries) |*after| {
        if (after.mode != .late or after.source != .unscheduled or after.stuck or after.late_rank != null) continue;
        for (after.work.after) |id| if (std.mem.eql(u8, id, e.work.id)) return true;
    }
    return false;
}

/// The moment `e` ends by; null when nothing gives one
fn deadline(placer: *const Placer, e: *const Entry) ?Moment {
    const entries = placer.entries;
    const calendar = placer.calendar;
    const c = placer.clock();
    var out: ?Moment = null;
    for (entries) |*after| {
        const follows = for (after.work.after) |id| {
            if (std.mem.eql(u8, id, e.work.id)) break true;
        } else false;
        if (!follows) continue;
        const s = after.startMoment() orelse continue;
        const by = after.work.beforeGap(c, calendar, s);
        out = if (out) |o| @min(o, by) else by;
    }
    if (out == null) if (e.work.finish orelse e.work.forge_due) |d| {
        out = Clock.at(d + 1, 0);
    };
    if (out == null) for (entries) |*other| {
        const f = other.endMoment() orelse continue;
        if (out == null or f > out.?) out = f;
    };
    // what it finishes with: no earlier
    if (starts.floorsOf(entries, e.work)) |floors| if (floors.finish) |f| if (out) |o| {
        out = @max(o, Clock.at(f + 1, 0));
    };
    return c.prevWorking(calendar, out orelse return null);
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
        const may = e.work.afterGap(c, calendar, end);
        out = if (out) |o| @max(o, may) else may;
    }
    if (starts.floorsOf(placer.entries, e.work)) |floors| if (floors.start) |s| {
        const may = Clock.at(calendar.atOrAfter(s), 0);
        out = if (out) |o| @max(o, may) else may;
    };
    return out;
}

fn place(placer: *Placer, i: usize) Error!void {
    const e = &placer.entries[i];
    const w = e.work;
    const calendar = placer.calendar;
    const c = placer.clock();
    const last = deadline(placer, e) orelse return;
    const floor: ?Moment = if (earliest(placer, e)) |f| placer.notBeforeAt(f) else if (placer.as_of) |a| Clock.at(calendar.atOrAfter(a), 0) else null;
    e.source = .computed;
    if (placer.finished(i)) {
        const l = Clock.lastDayOf(last);
        e.setDays(placer.logs.first[i] orelse l, placer.logs.last[i] orelse l);
        try placer.span(i);
        return;
    }
    const by_effort = w.byEffort();
    if (by_effort and !w.estimate.?.isZero()) {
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
        if (placer.logs.first[i]) |f| e.setDays(f, placer.logs.last[i].?) else e.setMoments(last, last);
        return true;
    }
    var offer = try Offer.init(placer.arena, &placer.book, placer.calendar, i, e.work, try placer.who(i));
    if (!offer.works()) return false;
    const c = placer.clock();
    const end_day = Clock.lastDayOf(last);
    const stop = c.alignUp(floor orelse Clock.at(end_day - schedule.horizon, 0));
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
        if (latest == null) latest = Clock.at(d, (worked.last.? + 1) * c.slot);
        first = Clock.at(d, worked.first.? * c.slot);
    }
    if (left > 1e-9) {
        placer.book.undo(mark);
        return false;
    }
    placer.got[i] = logged + all;
    e.setMoments(first.?, latest.?);
    if (placer.logs.first[i]) |f| {
        e.start = f;
        e.start_at = null;
    }
    return true;
}
