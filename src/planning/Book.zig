//! Whose time is booked to which work. Time is counted in slots of working
//! time (an hour by default); a person has each slot once, so what one
//! task books is not free for another. Skein plans days and the hours in
//! them, not times of day: a person's day is so many slots, of which some
//! are booked.
//!
//! What a person can be booked is limited by the day (their capacity that
//! day, rounded up to a slot) and by the week (their capacity of its days,
//! to the nearest slot), so that someone of four fifths works 32 hours a
//! week whatever the slot is. A person's own limits (`limits` in the
//! resources file) are further ones: so many hours a day, a week and a
//! month, each counted in whole slots.

const std = @import("std");

const Resources = @import("Resources.zig");
const day = @import("day.zig");

const Error = std.mem.Allocator.Error;

const Book = @This();

const Slots = std.AutoHashMapUnmanaged(day.Day, u32);

arena: std.mem.Allocator,
resources: *const Resources,
/// the hours of a slot
slot: f64,
/// per person: the slots booked each day, each week by its Monday, and
/// each month by its first day
days: []Slots,
weeks: []Slots,
months: []Slots,
/// per person: the slots booked in all
totals: []u32,
/// per person: the slots of each week, once asked for
week_caps: []Slots,
all: std.ArrayList(Booking) = .empty,

pub const Booking = struct {
    /// the work, by its place among the work items
    work: usize,
    /// the person, by their place among the people
    person: usize,
    on: day.Day,
    slots: u32,
};

pub fn init(arena: std.mem.Allocator, resources: *const Resources, slot_minutes: u16) Error!Book {
    const n = resources.people.len;
    const days = try arena.alloc(Slots, n);
    const weeks = try arena.alloc(Slots, n);
    const months = try arena.alloc(Slots, n);
    @memset(months, .empty);
    const totals = try arena.alloc(u32, n);
    @memset(totals, 0);
    const caps = try arena.alloc(Slots, n);
    @memset(days, .empty);
    @memset(weeks, .empty);
    @memset(caps, .empty);
    return .{ .arena = arena, .resources = resources, .slot = @as(f64, @floatFromInt(slot_minutes)) / 60.0, .days = days, .weeks = weeks, .months = months, .totals = totals, .week_caps = caps };
}

/// The slots that hold `hours`, the last one begun counted whole
pub fn slotsOf(self: *const Book, hours: f64) u32 {
    if (hours <= 0) return 0;
    return @intFromFloat(@ceil(hours / self.slot - 1e-9));
}

pub fn hoursOf(self: *const Book, slots: u32) f64 {
    return @as(f64, @floatFromInt(slots)) * self.slot;
}

/// The slots of a working day of the project's calendar
pub fn daySlots(self: *const Book) u32 {
    return @intFromFloat(@floor(self.resources.calendar.hours / self.slot + 1e-9));
}

/// The most slots the person can be booked on `d`, with nothing booked
pub fn dayCap(self: *const Book, p: usize, d: day.Day) u32 {
    const person = &self.resources.people[p];
    return @min(self.slotsOf(person.capacity(d)), self.within(person.day_limit));
}

/// The whole slots of a limit in hours; no limit when there is none
pub fn within(self: *const Book, limit: ?f64) u32 {
    const hours = limit orelse return std.math.maxInt(u32);
    return @intFromFloat(@floor(@min(hours, 1e6) / self.slot + 1e-9));
}

/// The most slots the person can be booked in the week of `monday`
pub fn weekCap(self: *Book, p: usize, monday: day.Day) Error!u32 {
    const e = try self.week_caps[p].getOrPut(self.arena, monday);
    if (!e.found_existing) {
        var hours: f64 = 0;
        for (0..7) |i| hours += self.resources.people[p].capacity(monday + @as(day.Day, @intCast(i)));
        e.value_ptr.* = @min(@as(u32, @intFromFloat(@round(hours / self.slot))), self.within(self.resources.people[p].week_limit));
    }
    return e.value_ptr.*;
}

/// The slots the person still has on `d`
pub fn free(self: *Book, p: usize, d: day.Day) Error!u32 {
    const cap = self.dayCap(p, d);
    if (cap == 0) return 0;
    const monday = day.monday(d);
    const in_day = cap -| (self.days[p].get(d) orelse 0);
    const in_week = (try self.weekCap(p, monday)) -| (self.weeks[p].get(monday) orelse 0);
    const in_month = self.within(self.resources.people[p].month_limit) -| (self.months[p].get(day.firstOfMonth(d)) orelse 0);
    return @min(in_day, in_week, in_month);
}

/// The most that work takes of each of its people: slots a day and a week
pub const Caps = struct {
    daily: u32 = std.math.maxInt(u32),
    weekly: u32 = std.math.maxInt(u32),
};

/// The slots the person could be booked from `first` to `last`, were
/// nothing booked, by work that takes no more of them than `caps`
pub fn capacity(self: *Book, p: usize, first: day.Day, last: day.Day, caps: Caps) Error!u32 {
    const month_limit = self.within(self.resources.people[p].month_limit);
    var total: u32 = 0;
    // what is left of the week and of the month
    var week: u32 = 0;
    var month: u32 = 0;
    var d = first;
    while (d <= last) : (d += 1) {
        if (d == first or day.weekday(d) == 0) week = @min(try self.weekCap(p, day.monday(d)), caps.weekly);
        if (d == first or day.firstOfMonth(d) == d) month = month_limit;
        const n = @min(self.dayCap(p, d), caps.daily, week, month);
        total += n;
        week -= n;
        month -= n;
    }
    return total;
}

/// Books `n` slots of the person on `d` to the work
pub fn take(self: *Book, work: usize, p: usize, d: day.Day, n: u32) Error!void {
    if (n == 0) return;
    try add(self.arena, &self.days[p], d, n);
    try add(self.arena, &self.weeks[p], day.monday(d), n);
    try add(self.arena, &self.months[p], day.firstOfMonth(d), n);
    self.totals[p] += n;
    try self.all.append(self.arena, .{ .work = work, .person = p, .on = d, .slots = n });
}

fn add(arena: std.mem.Allocator, map: *Slots, key: day.Day, n: u32) Error!void {
    const e = try map.getOrPut(arena, key);
    if (!e.found_existing) e.value_ptr.* = 0;
    e.value_ptr.* += n;
}

/// Takes back every booking made since there were `count` of them
pub fn undo(self: *Book, count: usize) void {
    for (self.all.items[count..]) |b| {
        self.days[b.person].getPtr(b.on).?.* -= b.slots;
        self.weeks[b.person].getPtr(day.monday(b.on)).?.* -= b.slots;
        self.months[b.person].getPtr(day.firstOfMonth(b.on)).?.* -= b.slots;
        self.totals[b.person] -= b.slots;
    }
    self.all.shrinkRetainingCapacity(count);
}

/// The person `handle`, by their place among the people
pub fn personOf(self: *const Book, handle: []const u8) ?usize {
    for (self.resources.people, 0..) |p, i| if (std.mem.eql(u8, p.handle, handle)) return i;
    return null;
}

const testing = std.testing;

// req: planning.booking
test "a person's slots: by the day and by the week, each booked once" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const week: [7]bool = .{ true, true, true, true, true, false, false };
    const resources: Resources = .{
        .calendar = .{ .workdays = week },
        .people = &.{
            .{ .handle = "ann", .share = 0.8, .calendar = .{ .workdays = week } },
            .{ .handle = "ben", .calendar = .{ .workdays = week } },
        },
    };
    var book = try Book.init(a, &resources, 60);
    const monday = day.parse("2027-03-01").?;
    try testing.expectEqual(8, book.daySlots());
    // four fifths of 8 hours: 7 slots a day at most, 32 a week
    try testing.expectEqual(7, try book.free(0, monday));
    try testing.expectEqual(32, try book.capacity(0, monday, monday + 6, .{}));
    try testing.expectEqual(0, try book.free(0, monday + 5));
    for (0..4) |i| try book.take(0, 0, monday + @as(day.Day, @intCast(i)), 7);
    try testing.expectEqual(4, try book.free(0, monday + 4));
    try testing.expectEqual(8, try book.free(1, monday));
    try book.take(1, 1, monday, 5);
    try testing.expectEqual(3, try book.free(1, monday));
    book.undo(4);
    try testing.expectEqual(8, try book.free(1, monday));
    try testing.expectEqual(4, try book.free(0, monday + 4));
    // half-hour slots: 6.4 hours are 13 slots
    var fine = try Book.init(a, &resources, 30);
    try testing.expectEqual(13, try fine.free(0, monday));
    try testing.expectEqual(64, try fine.capacity(0, monday, monday + 6, .{}));
}
