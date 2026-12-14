//! Work done that the plan books (TaskJuggler's `booking`, #476), or says is
//! done (`effortdone`, `effortleft`): bookings are booked
//! to its people before anything is scheduled, slot by slot, and counted
//! toward its work as hours logged are (tracking.zig). A slot off duty is
//! booked with `overtime 1`, a day of leave with `overtime 2`; `sloppy`
//! lets them go unbooked instead.

const std = @import("std");

const Book = @import("Book.zig");
const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const Report = @import("../Report.zig");
const Work = @import("Work.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");
const tracking = @import("tracking.zig");

const Error = std.mem.Allocator.Error;

/// What is wrong with a booking, once for each, with TaskJuggler's ID
pub const Problem = struct {
    kind: Kind,
    booking: *const Work.Booking,
    /// the first day it is wrong on
    on: day.Day,
};

pub const Kind = enum { conflict, no_duty, on_vacation, forward_only };

/// Books the bookings of each entry's work into `into`, adding their
/// hours and days to `logs`, with the effort the plan says is done
/// (`effortdone`, or the effort less `effortleft`); their problems go on
/// the entries
pub fn book(arena: std.mem.Allocator, entries: []schedule.Entry, calendar: *const Calendar, into: *Book, logs: *tracking.Logs) Error!void {
    for (entries, 0..) |*e, i| {
        if (e.work.estimate) |estimate| {
            const all = estimate.hours(calendar);
            const done: ?f64 = if (e.work.effort_done) |d| d.hours(calendar) else if (e.work.effort_left) |l| @max(0, all - l.hours(calendar)) else null;
            if (done) |h| logs.hours[i] += h;
        }
        var problems: std.ArrayList(Problem) = .empty;
        for (e.work.bookings) |*b| {
            if (e.mode == .late) {
                try problems.append(arena, .{ .kind = .forward_only, .booking = b, .on = Clock.dayOf(b.from) });
                continue;
            }
            const p = into.personOf(b.handle) orelse continue;
            try bookOne(arena, into, i, p, b, logs, &problems);
        }
        e.booking_problems = problems.items;
    }
}

fn bookOne(arena: std.mem.Allocator, into: *Book, i: usize, p: usize, b: *const Work.Booking, logs: *tracking.Logs, problems: *std.ArrayList(Problem)) Error!void {
    const c = into.clock;
    var seen: std.EnumSet(Kind) = .empty;
    var at: std.ArrayList(u16) = .empty;
    var m = @divFloor(b.from, c.slot) * c.slot;
    var d = Clock.dayOf(m);
    while (m < b.to) : (m += c.slot) {
        if (Clock.dayOf(m) != d) {
            try takeDay(into, i, p, d, at.items, logs);
            at.clearRetainingCapacity();
            d = Clock.dayOf(m);
        }
        const slot = Clock.minuteOf(m) / c.slot;
        switch (decide(into, p, d, slot, b, at.items)) {
            .book => try at.append(arena, @intCast(slot)),
            .skip => {},
            .wrong => |k| {
                if (!seen.contains(k)) try problems.append(arena, .{ .kind = k, .booking = b, .on = d });
                seen.insert(k);
            },
        }
    }
    try takeDay(into, i, p, d, at.items, logs);
}

/// Whether a slot of a booking is booked, left out (`sloppy`), or wrong
fn decide(into: *const Book, p: usize, d: day.Day, slot: u32, b: *const Work.Booking, at: []const u16) union(enum) { book, skip, wrong: Kind } {
    if (taken(into, p, d, slot) or contains(at, slot)) return .{ .wrong = .conflict };
    // the level of overtime or sloppy that lets it through
    const level: u8, const kind: Kind = if (onLeave(into, p, d)) .{ 2, .on_vacation } else if (!into.window(p, d).contains(slot)) .{ 1, .no_duty } else return .book;
    if (b.overtime >= level) return .book;
    if (b.sloppy >= level) return .skip;
    return .{ .wrong = kind };
}

fn takeDay(into: *Book, i: usize, p: usize, d: day.Day, at: []const u16, logs: *tracking.Logs) Error!void {
    if (at.len == 0) return;
    try into.take(i, p, d, at);
    logs.hours[i] += into.hoursOf(@intCast(at.len));
    if (logs.first[i] == null or d < logs.first[i].?) logs.first[i] = d;
    if (logs.last[i] == null or d > logs.last[i].?) logs.last[i] = d;
}

fn taken(into: *const Book, p: usize, d: day.Day, slot: u32) bool {
    const bits = into.used[p].getPtr(d) orelse return false;
    return bits.isSet(slot);
}

fn contains(at: []const u16, slot: u32) bool {
    for (at) |x| if (x == slot) return true;
    return false;
}

/// Whether `d` is a holiday or one of the person's days away
fn onLeave(into: *const Book, p: usize, d: day.Day) bool {
    const cal = &into.resources.people[p].calendar;
    for (cal.holidays) |h| if (h == d) return true;
    for (cal.absences) |r| if (d >= r.first and d <= r.last) return true;
    return false;
}

/// Reports what is wrong with the bookings of `e`, and booked hours
/// beyond its effort
pub fn check(e: *const schedule.Entry, calendar: *const Calendar, report: *Report) Error!void {
    const w = e.work;
    for (e.booking_problems) |x| {
        const b = x.booking;
        const on = day.format(x.on);
        switch (x.kind) {
            .conflict => try report.add(b.file, b.line, 1, "{s}: {s} is booked on {s} at a time already booked (booking_conflict)", .{ w.item.id, b.handle, &on }),
            .no_duty => try report.add(b.file, b.line, 1, "{s}: {s} is booked on {s} at a time off duty: give the booking overtime 1, or sloppy 1 to leave such times out (booking_no_duty)", .{ w.item.id, b.handle, &on }),
            .on_vacation => try report.add(b.file, b.line, 1, "{s}: {s} is booked on {s}, a day of leave: give the booking overtime 2, or sloppy 2 to leave such days out (booking_on_vacation)", .{ w.item.id, b.handle, &on }),
            .forward_only => try report.add(b.file, b.line, 1, "{s}: only work scheduled forward, not late (alap), may have bookings (booking_forward_only)", .{w.item.id}),
        }
    }
    if (w.effort_done != null or w.effort_left != null) {
        const which = if (w.effort_done != null) "effortdone" else "effortleft";
        if (w.start == null or w.estimate == null) try report.add(w.item.file, w.item.line, 1, "{s}: '{s}' needs a start and an effort", .{ w.item.id, which });
        if (w.bookings.len > 0) try report.add(w.item.file, w.item.line, 1, "{s}: '{s}' does not go with bookings: they say what is done", .{ w.item.id, which });
    }
    if (w.bookings.len == 0) return;
    const estimate = w.estimate orelse return;
    const effort = estimate.hours(calendar);
    if (e.logged > effort + 0.01) try report.warn(w.item.file, w.item.line, 1, "{s}: {d:.1} hours are booked to it, beyond its effort of {d:.1} (overbooked_effort)", .{ w.item.id, e.logged, effort });
}
