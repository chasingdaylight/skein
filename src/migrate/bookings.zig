//! The hours logged with `skein time` before the plan was TaskJuggler's
//! (`.skein/time/`), as `booking`s (#479): those before the day the plan
//! was as of, which it counted; each day's hours of a person from 9:00,
//! where the plan written from the project begins the working day, one
//! entry after another; beyond the person's hours that day, or on a day
//! off, with `overtime 2`, which books them all the same.

const std = @import("std");

const Resources = @import("../planning/Resources.zig");
const Time = @import("../planning/Time.zig");
const Work = @import("../planning/Work.zig");
const day = @import("../planning/day.zig");
const write = @import("../taskjuggler/write.zig");

const Error = std.mem.Allocator.Error;

pub const Bookings = struct {
    /// `supplement task ID { booking ... }` lines, a note's comment before its line
    text: []const u8,
    count: usize,
    /// the hours booked to each work item, by its place
    hours: []const f64,
    /// what could not be booked
    notes: []const []const u8,
    /// the files of time spent with hours not booked, which are kept
    kept: []const []const u8,
};

/// `tj`: each work item's full TaskJuggler ID, by its place in `works`;
/// `as_of`: the day the plan was as of, without which nothing is booked
pub fn of(arena: std.mem.Allocator, works: []const Work, tj: []const []const u8, resources: *const Resources, logged: []const Time.Entry, as_of: ?day.Day) Error!Bookings {
    var out: std.ArrayList(u8) = .empty;
    var notes: std.ArrayList([]const u8) = .empty;
    var used: std.StringHashMapUnmanaged(u32) = .empty;
    var kept: std.array_hash_map.String(void) = .empty;
    const hours = try arena.alloc(f64, works.len);
    @memset(hours, 0);
    var count: usize = 0;
    var later: usize = 0;
    for (logged) |e| {
        const d = day.parse(e.on) orelse continue;
        if (if (as_of) |had| d >= had else true) {
            later += 1;
            try kept.put(arena, e.file, {});
            continue;
        }
        const i = for (works, 0..) |w, k| {
            if (w.repo == null and std.mem.eql(u8, w.item.id, e.item)) break k;
        } else {
            try notes.append(arena, try arena.print("{s}: hours of {s}, which is no work item", .{ e.file, e.item }));
            try kept.put(arena, e.file, {});
            continue;
        };
        const p = resources.person(e.by) orelse {
            try notes.append(arena, try arena.print("{s}: hours of {s} by {s}, who is not among the people", .{ e.file, e.item, e.by }));
            try kept.put(arena, e.file, {});
            continue;
        };
        const minutes: u32 = @intFromFloat(@round(e.hours * 60));
        if (minutes == 0) continue;
        const slot = try used.getOrPut(arena, try arena.print("{s} {s}", .{ e.by, e.on }));
        if (!slot.found_existing) slot.value_ptr.* = 0;
        const from = 9 * 60 + slot.value_ptr.*;
        if (from + minutes > 24 * 60) {
            try notes.append(arena, try arena.print("{s}: hours of {s} on {s} past the end of the day", .{ e.file, e.by, e.on }));
            try kept.put(arena, e.file, {});
            continue;
        }
        const capacity: u32 = @intFromFloat(@round(p.capacity(d) * 60));
        const over = slot.value_ptr.* + minutes > capacity;
        slot.value_ptr.* += minutes;
        hours[i] += @as(f64, @floatFromInt(minutes)) / 60;
        if (e.note) |n| {
            const line = try arena.dupe(u8, n);
            std.mem.replaceScalar(u8, line, '\n', ' ');
            try out.print(arena, "# {s}\n", .{line});
        }
        const span = if (minutes % 60 == 0) try arena.print("{d}h", .{minutes / 60}) else try arena.print("{d}min", .{minutes});
        try out.print(arena, "supplement task {s} {{ booking {s} {s}-{d}:{d:0>2} +{s}{s} }}\n", .{ tj[i], try write.idOf(arena, p.handle), &day.format(d), from / 60, from % 60, span, if (over) " { overtime 2 }" else "" });
        count += 1;
    }
    if (later > 0) try notes.append(arena, if (as_of == null)
        try arena.print("{d} entries of hours logged stay in .skein/time/: the plan, with no day it is as of ([schedule] as_of), did not count them; give it one ('skein schedule --as-of DATE') before migrating, and those before it are booked", .{later})
    else
        try arena.print("{d} entries of hours logged on or after the day the plan is as of stay in .skein/time/: the plan did not count them", .{later}));
    return .{ .text = out.items, .count = count, .hours = hours, .notes = notes.items, .kept = kept.keys() };
}
