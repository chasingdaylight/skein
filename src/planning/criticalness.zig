//! How contended the work is, which orders it among work of the same
//! priority. A person's criticalness is the effort asked of them against
//! the time they have in the span of the plan: above 1, some work of
//! theirs will wait. A task's is its effort, in days, weighted by the mean
//! criticalness of its people. A path's is the largest sum of that along a
//! chain of dependencies through the task.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Resources = @import("Resources.zig");
const Work = @import("Work.zig");
const assign = @import("assign.zig");
const day = @import("day.zig");

const Error = std.mem.Allocator.Error;

/// The longest plan a person's time is counted over, in days
const longest = 3660;

/// How contended the plan is: each work item's path, and each person
pub const Contention = struct {
    /// the path criticalness of each work item, in their order
    paths: []const f64,
    /// each person's: the effort asked of them against the time they have
    people: []const f64,
};

/// The contention of `works`. `first` is the first day of the plan;
/// `has_children` says which work is only the sum of its parts. What
/// alternatives are asked is shared among them.
pub fn of(arena: std.mem.Allocator, works: []const Work, resources: *const Resources, first: ?day.Day, has_children: []const bool) Error!Contention {
    const own = try arena.alloc(f64, works.len);
    @memset(own, 0);
    const people = resources.people;
    const of_person = try arena.alloc(f64, people.len);
    @memset(of_person, 0);
    const from = first orelse return .{ .paths = own, .people = of_person };
    if (people.len == 0) return .{ .paths = own, .people = of_person };

    const choices = try arena.alloc([]const assign.Choice, works.len);
    for (works, choices) |*w, *c| c.* = try assign.choices(arena, resources, w.assignees);
    // the span of the plan: all its work one after the other
    var length: u32 = 0;
    for (works) |*w| length +|= w.spanDays(&resources.calendar);
    const last = from + @as(day.Day, @intCast(@min(length * 2 + 14, longest)));
    const asked = try arena.alloc(f64, people.len);
    @memset(asked, 0);
    for (works, has_children, choices) |w, parent, list| {
        const effort = effortOf(&w, parent, &resources.calendar) orelse continue;
        const each = effort * resources.calendar.hours / @as(f64, @floatFromInt(@max(list.len, 1)));
        for (list) |options| for (options) |handle| {
            const p = indexOf(people, handle) orelse continue;
            asked[p] += each / @as(f64, @floatFromInt(options.len));
        };
    }
    for (people, asked, of_person) |*p, hours, *c| {
        if (hours == 0) continue;
        var has: f64 = 0;
        var d = from;
        while (d <= last) : (d += 1) has += p.capacity(d);
        c.* = if (has == 0) 1 else hours / has;
    }
    for (works, has_children, choices, own) |w, parent, list, *c| {
        const effort = effortOf(&w, parent, &resources.calendar) orelse continue;
        var sum: f64 = 0;
        var n: f64 = 0;
        for (list) |options| for (options) |handle| {
            const p = indexOf(people, handle) orelse continue;
            sum += of_person[p] / @as(f64, @floatFromInt(options.len));
            n += 1 / @as(f64, @floatFromInt(options.len));
        };
        if (n > 0) c.* = effort * sum / n;
    }

    // the heaviest chain up to each task, and from it on
    const up = try arena.alloc(?f64, works.len);
    const down = try arena.alloc(?f64, works.len);
    @memset(up, null);
    @memset(down, null);
    const visiting = try arena.alloc(bool, works.len);
    @memset(visiting, false);
    const out = try arena.alloc(f64, works.len);
    for (out, 0..) |*o, i| o.* = walk(works, own, up, visiting, i, .up) + walk(works, own, down, visiting, i, .down) - own[i];
    return .{ .paths = out, .people = of_person };
}

/// The effort of work that is placed by it, in days
fn effortOf(w: *const Work, parent: bool, calendar: *const Calendar) ?f64 {
    if (parent or w.assignees.len == 0) return null;
    return (w.estimate orelse return null).inDays(calendar);
}

fn indexOf(people: []const Resources.Person, handle: []const u8) ?usize {
    for (people, 0..) |p, i| if (std.mem.eql(u8, p.handle, handle)) return i;
    return null;
}

const Direction = enum { up, down };

fn walk(works: []const Work, own: []const f64, memo: []?f64, visiting: []bool, i: usize, direction: Direction) f64 {
    if (memo[i]) |m| return m;
    // a loop of predecessors adds nothing: `check` reports it
    if (visiting[i]) return 0;
    visiting[i] = true;
    defer visiting[i] = false;
    var most: f64 = 0;
    switch (direction) {
        .up => for (works[i].after) |id| {
            const j = find(works, id) orelse continue;
            most = @max(most, walk(works, own, memo, visiting, j, direction));
        },
        .down => for (works, 0..) |w, j| {
            const follows = for (w.after) |id| {
                if (std.mem.eql(u8, id, works[i].id)) break true;
            } else false;
            if (follows) most = @max(most, walk(works, own, memo, visiting, j, direction));
        },
    }
    memo[i] = own[i] + most;
    return memo[i].?;
}

fn find(works: []const Work, id: []const u8) ?usize {
    for (works, 0..) |w, i| if (std.mem.eql(u8, w.id, id)) return i;
    return null;
}
