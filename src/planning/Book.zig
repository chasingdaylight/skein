//! Whose time is booked to which work. Time is counted in slots of working
//! time (an hour by default) at times of day (#472); a person has each slot
//! once, so what one task books is not free for another. A person's
//! working day runs from 9:00 for their capacity that day (Clock.zig).
//!
//! What a person can be booked is limited by the day (their capacity that
//! day, rounded up to a slot) and by the week (their capacity of its days,
//! to the nearest slot), so that someone of four fifths works 32 hours a
//! week whatever the slot is. A person's own limits (`limits` in the
//! resources file) are further ones: so many hours a day, a week and a
//! month, each counted in whole slots.

const std = @import("std");

const Clock = @import("Clock.zig");
const Resources = @import("Resources.zig");
const day = @import("day.zig");

const Error = std.mem.Allocator.Error;

const Book = @This();

const Slots = std.AutoHashMapUnmanaged(day.Day, u32);
/// per day, the slots booked, by their place in the day
const Used = std.AutoHashMapUnmanaged(day.Day, std.DynamicBitSetUnmanaged);

arena: std.mem.Allocator,
resources: *const Resources,
/// the hours of a slot
slot: f64,
clock: Clock,
/// per person: which slots of each day are booked
used: []Used,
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
    /// the slots booked, by their place in the day
    at: []const u16,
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
    const used = try arena.alloc(Used, n);
    @memset(used, .empty);
    return .{ .arena = arena, .resources = resources, .slot = @as(f64, @floatFromInt(slot_minutes)) / 60.0, .clock = .{ .slot = slot_minutes }, .used = used, .days = days, .weeks = weeks, .months = months, .totals = totals, .week_caps = caps };
}

/// The person's working slots on `d`, by their place in the day: in
/// their spans where the plan gives them (#554), else from 9:00 for their
/// capacity that day, each slot begun counted
pub fn window(self: *const Book, p: usize, d: day.Day) Clock.Window {
    const person = &self.resources.people[p];
    if (person.calendar.spans != null) return self.clock.working(&person.calendar, d);
    const first = Clock.day_start / self.clock.slot;
    var w: Clock.Window = .{};
    w.add(first, first + @min(self.slotsOf(person.capacity(d)), self.clock.perDay() - first));
    return w;
}

/// Whether the slot `i` of `d` is one the person works and nothing has booked
pub fn freeAt(self: *const Book, p: usize, d: day.Day, i: u32) bool {
    if (!self.window(p, d).contains(i)) return false;
    const bits = self.used[p].getPtr(d) orelse return true;
    return !bits.isSet(i);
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

/// Where a span starts on its first day and ends on its last, by slots
pub const Ends = struct { first_slot: u32 = 0, end_slot: ?u32 = null };

/// The slots the person could be booked from `first` to `last`, were
/// nothing booked, by work that takes no more of them than `caps`, from
/// the slot `ends` gives on the first day and to the one on the last
pub fn capacity(self: *Book, p: usize, first: day.Day, last: day.Day, caps: Caps, ends: Ends) Error!u32 {
    const month_limit = self.within(self.resources.people[p].month_limit);
    var total: u32 = 0;
    // what is left of the week and of the month
    var week: u32 = 0;
    var month: u32 = 0;
    var d = first;
    while (d <= last) : (d += 1) {
        if (d == first or day.weekday(d) == 0) week = @min(try self.weekCap(p, day.monday(d)), caps.weekly);
        if (d == first or day.firstOfMonth(d) == d) month = month_limit;
        var n = @min(self.dayCap(p, d), caps.daily, week, month);
        if (d == first or d == last) {
            const lo = if (d == first) ends.first_slot else 0;
            const hi = if (d == last) ends.end_slot orelse self.clock.perDay() else self.clock.perDay();
            var held: u32 = 0;
            for (self.window(p, d).items()) |r| held += @min(r.end, hi) -| @max(r.first, lo);
            n = @min(n, held);
        }
        total += n;
        week -= n;
        month -= n;
    }
    return total;
}

/// Books the slots `at` of the person on `d` to the work
pub fn take(self: *Book, work: usize, p: usize, d: day.Day, at: []const u16) Error!void {
    const n: u32 = @intCast(at.len);
    if (n == 0) return;
    const e = try self.used[p].getOrPut(self.arena, d);
    if (!e.found_existing) e.value_ptr.* = try .initEmpty(self.arena, self.clock.perDay());
    for (at) |i| e.value_ptr.set(i);
    try add(self.arena, &self.days[p], d, n);
    try add(self.arena, &self.weeks[p], day.monday(d), n);
    try add(self.arena, &self.months[p], day.firstOfMonth(d), n);
    self.totals[p] += n;
    try self.all.append(self.arena, .{ .work = work, .person = p, .on = d, .slots = n, .at = try self.arena.dupe(u16, at) });
}

/// Books `n` slots of the person on `d` where they are free: those they
/// work first, then the rest of the day
pub fn takeFirst(self: *Book, work: usize, p: usize, d: day.Day, n: u32) Error!void {
    var at: std.ArrayList(u16) = .empty;
    const w = self.window(p, d);
    const per = self.clock.perDay();
    for ([_]bool{ true, false }) |worked| {
        var i: u32 = 0;
        while (i < per and at.items.len < n) : (i += 1) {
            if (w.contains(i) != worked) continue;
            const taken = if (self.used[p].getPtr(d)) |bits| bits.isSet(i) else false;
            if (!taken) try at.append(self.arena, @intCast(i));
        }
    }
    try self.take(work, p, d, at.items);
}

fn add(arena: std.mem.Allocator, map: *Slots, key: day.Day, n: u32) Error!void {
    const e = try map.getOrPut(arena, key);
    if (!e.found_existing) e.value_ptr.* = 0;
    e.value_ptr.* += n;
}

/// Takes back every booking made since there were `count` of them
pub fn undo(self: *Book, count: usize) void {
    for (self.all.items[count..]) |b| {
        // zwanzig-disable-next-line optional-unwrap -- book() put the day of each booking
        const bits = self.used[b.person].getPtr(b.on).?;
        for (b.at) |i| bits.unset(i);
        // zwanzig-disable-next-line optional-unwrap -- book() put the day of each booking
        self.days[b.person].getPtr(b.on).?.* -= b.slots;
        // zwanzig-disable-next-line optional-unwrap -- book() put the week of each booking
        self.weeks[b.person].getPtr(day.monday(b.on)).?.* -= b.slots;
        // zwanzig-disable-next-line optional-unwrap -- book() put the month of each booking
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
    const monday = day.parse("2027-03-01") orelse return error.TestUnexpectedNull;
    try testing.expectEqual(8, book.daySlots());
    // four fifths of 8 hours: 7 slots a day at most, 32 a week
    try testing.expectEqual(7, try book.free(0, monday));
    try testing.expectEqual(32, try book.capacity(0, monday, monday + 6, .{}, .{}));
    try testing.expectEqual(0, try book.free(0, monday + 5));
    for (0..4) |i| try book.takeFirst(0, 0, monday + @as(day.Day, @intCast(i)), 7);
    try testing.expectEqual(4, try book.free(0, monday + 4));
    try testing.expectEqual(8, try book.free(1, monday));
    try book.takeFirst(1, 1, monday, 5);
    try testing.expectEqual(3, try book.free(1, monday));
    book.undo(4);
    try testing.expectEqual(8, try book.free(1, monday));
    try testing.expectEqual(4, try book.free(0, monday + 4));
    // half-hour slots: 6.4 hours are 13 slots
    var fine = try Book.init(a, &resources, 30);
    try testing.expectEqual(13, try fine.free(0, monday));
    try testing.expectEqual(64, try fine.capacity(0, monday, monday + 6, .{}, .{}));
}
