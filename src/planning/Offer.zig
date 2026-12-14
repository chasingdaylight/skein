//! What the people of a task can give it on a day, slot by slot (#472):
//! the slots each has free, no more than the task takes of one person a
//! day and a week (its `daily` and `weekly` roles), and only in slots
//! where those of its people who must be free and do no work (an
//! efficiency of 0: a room, a machine) are free.

const std = @import("std");

const Book = @import("Book.zig");
const Calendar = @import("Calendar.zig");
const Work = @import("Work.zig");
const day = @import("day.zig");

const Error = std.mem.Allocator.Error;

const Offer = @This();

book: *Book,
calendar: *const Calendar,
/// the task, by its place among the work items
work: usize,
/// its people, by their place; null for one who is not listed
people: []const ?usize,
caps: Book.Caps,
/// what the task took of each of its people in the week of `monday`
monday: ?day.Day = null,
in_week: []u32,
slots: []u32,

/// What the people `handles` can give the work `w`, at place `work`
pub fn init(arena: std.mem.Allocator, book: *Book, calendar: *const Calendar, work: usize, w: *const Work, handles: []const []const u8) Error!Offer {
    const people = try arena.alloc(?usize, handles.len);
    for (handles, people) |handle, *p| p.* = book.personOf(handle);
    const in_week = try arena.alloc(u32, people.len);
    @memset(in_week, 0);
    return .{
        .book = book,
        .calendar = calendar,
        .work = work,
        .people = people,
        .caps = .{
            .daily = book.within(if (w.daily) |a| a.hours(calendar) else null),
            .weekly = book.within(if (w.weekly) |a| a.hours(calendar) else null),
        },
        .in_week = in_week,
        .slots = try arena.alloc(u32, people.len),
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

/// Books the slots `at` of the task's person `k` on `d`; one who is not
/// listed is not booked
pub fn take(self: *Offer, k: usize, d: day.Day, at: []const u16) Error!void {
    const n: u32 = @intCast(at.len);
    self.in_week[k] += n;
    self.slots[k] -|= n;
    if (self.people[k]) |p| try self.book.take(self.work, p, d, at);
}
