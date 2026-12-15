//! The plan as of a day (`[schedule] as_of`): hours logged with `skein
//! time` before it are bookings that have happened, on their days; what is
//! left of unfinished work is booked from it on (schedule.zig). Without
//! the day, the log is not read and the plan is made as from scratch.

const std = @import("std");
const Io = std.Io;

const Book = @import("Book.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Time = @import("Time.zig");
const Work = @import("Work.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");

const Error = std.mem.Allocator.Error;

/// The settings of the project's `[schedule]`, with the hours logged when
/// the plan has a day it is as of; a TaskJuggler plan's hours are its
/// bookings. What is wrong with the log is for `check` to report.
pub fn settings(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *const Project) Error!schedule.Settings {
    var s: schedule.Settings = .of(project);
    if (s.as_of == null or project.schedule_file != null) return s;
    var ignored: Report = .{ .arena = arena };
    s.logged = (try Time.load(arena, io, root, &ignored)).all.items;
    return s;
}

/// What was logged of each work item before the plan's day
pub const Logs = struct {
    /// hours, per work item by its place
    hours: []f64,
    first: []?day.Day,
    last: []?day.Day,

    pub fn begun(self: *const Logs, i: usize) bool {
        return self.first[i] != null;
    }
};

/// Books the hours `logged` before `as_of` to the work items of this
/// repository they were logged on, for those who logged them who are among
/// the people; hours of others count as done, and book nobody
pub fn book(arena: std.mem.Allocator, works: []const Work, logged: []const Time.Entry, as_of: ?day.Day, into: *Book) Error!Logs {
    const out: Logs = .{
        .hours = try arena.alloc(f64, works.len),
        .first = try arena.alloc(?day.Day, works.len),
        .last = try arena.alloc(?day.Day, works.len),
    };
    @memset(out.hours, 0);
    @memset(out.first, null);
    @memset(out.last, null);
    const until = as_of orelse return out;
    for (logged) |e| {
        const d = day.parse(e.on) orelse continue;
        if (d >= until or e.hours <= 0) continue;
        const i = for (works, 0..) |w, i| {
            if (w.repo == null and std.mem.eql(u8, w.item.id, e.item)) break i;
        } else continue;
        out.hours[i] += e.hours;
        if (out.first[i] == null or d < out.first[i].?) out.first[i] = d;
        if (out.last[i] == null or d > out.last[i].?) out.last[i] = d;
        if (into.personOf(e.by)) |p| try into.takeFirst(i, p, d, into.slotsOf(e.hours));
    }
    return out;
}
