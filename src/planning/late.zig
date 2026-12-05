//! Late work (`mode = "late"`): placed after all other work, backward,
//! with what that left. Each is placed once what follows it has dates, in
//! the order of the plan (priority, then contention): it finishes by the
//! working day before the first of what follows it starts (less that
//! one's lag); with nothing after it, by its written finish, else by its
//! issue's due day, else by the end of the plan. Its effort is booked day
//! by day backward from there until put in; a span ends there. It starts
//! no earlier than its predecessors and what it starts with allow: when
//! its effort does not fit, it stays unscheduled.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Offer = @import("Offer.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");
const starts = @import("starts.zig");

const Entry = schedule.Entry;
const Error = std.mem.Allocator.Error;
const Placer = schedule.Placer;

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

/// The day `e` finishes by; null when nothing gives one
fn deadline(entries: []Entry, e: *const Entry, calendar: *const Calendar) ?day.Day {
    var out: ?day.Day = null;
    for (entries) |*after| {
        const follows = for (after.work.after) |id| {
            if (std.mem.eql(u8, id, e.work.id)) break true;
        } else false;
        if (!follows) continue;
        const s = after.start orelse continue;
        const by = calendar.back(calendar.previous(s), after.work.lag.wholeDays(calendar));
        out = if (out) |o| @min(o, by) else by;
    }
    if (out == null) out = e.work.finish orelse e.work.forge_due;
    if (out == null) for (entries) |*other| {
        const f = other.finish orelse continue;
        if (out == null or f > out.?) out = f;
    };
    // what it finishes with: no earlier
    if (starts.floorsOf(entries, e.work)) |floors| if (floors.finish) |f| if (out) |o| {
        out = @max(o, f);
    };
    const d = out orelse return null;
    return if (!calendar.works() or calendar.isWorking(d)) d else calendar.previous(d);
}

/// The first day `e` may start: after its predecessors that are not late,
/// and with what it starts with; null when nothing bounds it
fn earliest(entries: []Entry, e: *const Entry, calendar: *const Calendar) ?day.Day {
    var out: ?day.Day = null;
    for (e.work.after) |id| {
        const before = starts.find(entries, id) orelse continue;
        if (before.mode == .late) continue;
        const f = before.finish orelse continue;
        const may = calendar.forward(calendar.next(f), e.work.lag.wholeDays(calendar));
        out = if (out) |o| @max(o, may) else may;
    }
    if (starts.floorsOf(entries, e.work)) |floors| if (floors.start) |s| {
        out = if (out) |o| @max(o, s) else s;
    };
    return out;
}

fn place(placer: *Placer, i: usize) Error!void {
    const entries = placer.entries;
    const calendar = placer.calendar;
    const e = &entries[i];
    const w = e.work;
    const last = deadline(entries, e, calendar) orelse return;
    const floor: ?day.Day = if (earliest(entries, e, calendar)) |f| placer.notBefore(f) else if (placer.as_of) |a| calendar.atOrAfter(a) else null;
    e.source = .computed;
    if (placer.finished(i)) {
        e.start = placer.logs.first[i] orelse last;
        e.finish = placer.logs.last[i] orelse last;
        try placer.span(i);
        return;
    }
    const by_effort = w.estimate != null and w.duration == null and w.assignees.len > 0;
    if (by_effort and !w.estimate.?.isZero()) {
        if (!try backward(placer, i, last, floor)) {
            e.source = .unscheduled;
            e.stuck = true;
        }
        return;
    }
    const days = w.spanDays(calendar);
    var start = calendar.back(last, days -| 1);
    if (floor) |f| start = @max(start, f);
    e.start = placer.logs.first[i] orelse start;
    e.finish = calendar.finishOf(e.start.?, days);
    try placer.span(i);
}

/// Books the effort left of entry `i` day by day backward from `last`, no
/// further back than `floor`; false when it does not fit
fn backward(placer: *Placer, i: usize, last: day.Day, floor: ?day.Day) Error!bool {
    const e = &placer.entries[i];
    const logged = placer.loggedSlots(i);
    const all = placer.todo(i);
    placer.wanted[i] = logged + all;
    placer.got[i] = logged;
    if (all <= 1e-9) {
        e.start = placer.logs.first[i] orelse last;
        e.finish = placer.logs.last[i] orelse last;
        return true;
    }
    var offer = try Offer.init(placer.arena, &placer.book, placer.calendar, i, e.work, try placer.who(i));
    if (!offer.works()) return false;
    const stop = floor orelse last - schedule.horizon;
    var left = all;
    const mark = placer.book.all.items.len;
    var latest: ?day.Day = null;
    var first = last;
    var d = last;
    while (left > 1e-9 and d >= stop) : (d -= 1) {
        if (try placer.work(&offer, d, &left) == 0) continue;
        if (latest == null) latest = d;
        first = d;
    }
    if (left > 1e-9) {
        placer.book.undo(mark);
        return false;
    }
    placer.got[i] = logged + all;
    e.start = placer.logs.first[i] orelse first;
    e.finish = latest orelse last;
    return true;
}
