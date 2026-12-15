//! How contended the work is, which orders it among work of the same
//! priority, as TaskJuggler orders it. A person's criticalness is the
//! effort asked of them against their free time in the span of the plan:
//! above 1, some work of theirs will wait. A task's is its effort, in
//! days, times the mean criticalness of its people; a milestone's its
//! priority over 500. A path's is the largest sum of that along a chain of
//! what follows the task, and what follows its parents.

const std = @import("std");

const Book = @import("Book.zig");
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
    /// each person's: the effort asked of them against their free time
    people: []const f64,
};

/// The span of the plan, its first and last day; with no last day, all
/// its work one after the other
pub const Span = struct { first: ?day.Day, last: ?day.Day = null };

/// The contention of `works`. `has_children` says which work is only the
/// sum of its parts; `book` holds what is booked already (hours logged),
/// which is not free.
pub fn of(arena: std.mem.Allocator, works: []const Work, resources: *const Resources, book: *const Book, span: Span, has_children: []const bool) Error!Contention {
    const own = try arena.alloc(f64, works.len);
    @memset(own, 0);
    const people = resources.people;
    const of_person = try arena.alloc(f64, people.len);
    @memset(of_person, 0);
    const calendar = &resources.calendar;

    // each task's people: every one it may be given, once
    const candidates = try arena.alloc([]const usize, works.len);
    for (works, candidates) |*w, *c| c.* = try candidatesOf(arena, resources, w.assignees);
    if (span.first) |from| if (people.len > 0) {
        var length: u32 = 0;
        for (works) |*w| length +|= w.spanDays(calendar);
        const last = span.last orelse from + @as(day.Day, @intCast(@min(length * 2 + 14, longest)));
        // the effort of each task, spread evenly over its people
        const asked = try arena.alloc(f64, people.len);
        @memset(asked, 0);
        for (works, has_children, candidates) |w, parent, list| {
            const effort = effortOf(&w, parent, calendar) orelse continue;
            if (list.len == 0) continue;
            const each = effort * calendar.hours / @as(f64, @floatFromInt(list.len));
            for (list) |p| asked[p] += each;
        }
        const booked = try arena.alloc(f64, people.len);
        @memset(booked, 0);
        for (book.all.items) |b| if (b.on >= from and b.on <= last) {
            booked[b.person] += book.hoursOf(b.slots);
        };
        for (people, asked, booked, of_person) |*p, hours, taken, *c| {
            if (hours == 0) continue;
            var has: f64 = 0;
            var d = from;
            while (d <= last) : (d += 1) has += p.capacity(d);
            has -= taken;
            c.* = if (has <= 0) 1 else hours / has;
        }
    };
    for (works, has_children, candidates, own) |w, parent, list, *c| {
        if (!parent and w.isMilestone()) {
            c.* = @as(f64, @floatFromInt(w.priority)) / 500;
            continue;
        }
        const effort = effortOf(&w, parent, calendar) orelse continue;
        if (list.len == 0) continue;
        var sum: f64 = 0;
        for (list) |p| sum += of_person[p];
        c.* = effort * sum / @as(f64, @floatFromInt(list.len));
    }

    var walker: Walker = .{
        .works = works,
        .own = own,
        .has_children = has_children,
        .memo = try arena.alloc(?f64, works.len),
        .visiting = try arena.alloc(bool, works.len),
    };
    @memset(walker.memo, null);
    @memset(walker.visiting, false);
    const out = try arena.alloc(f64, works.len);
    for (out, 0..) |*o, i| o.* = walker.path(i);
    return .{ .paths = out, .people = of_person };
}

/// The effort of work that is placed by it, in days
fn effortOf(w: *const Work, parent: bool, calendar: *const Calendar) ?f64 {
    if (parent or w.assignees.len == 0) return null;
    return (w.estimate orelse return null).inDays(calendar);
}

/// The people `assignees` may give the work: each handle of each choice,
/// alternatives included, once, by their place among the people
fn candidatesOf(arena: std.mem.Allocator, resources: *const Resources, assignees: []const []const u8) Error![]const usize {
    var out: std.ArrayList(usize) = .empty;
    for (try assign.choices(arena, resources, assignees)) |options| for (options) |handle| {
        const p = indexOf(resources.people, handle) orelse continue;
        if (std.mem.findScalar(usize, out.items, p) == null) try out.append(arena, p);
    };
    return out.items;
}

fn indexOf(people: []const Resources.Person, handle: []const u8) ?usize {
    for (people, 0..) |p, i| if (std.mem.eql(u8, p.handle, handle)) return i;
    return null;
}

/// The heaviest chain from each task on
const Walker = struct {
    works: []const Work,
    own: []const f64,
    has_children: []const bool,
    memo: []?f64,
    visiting: []bool,

    /// A parent's is the largest of its children's; other work's its own
    /// and the heaviest of what follows it or its parents
    fn path(self: *Walker, i: usize) f64 {
        if (self.memo[i]) |m| return m;
        // a loop adds nothing: `check` reports it
        if (self.visiting[i]) return 0;
        self.visiting[i] = true;
        defer self.visiting[i] = false;
        var most: f64 = 0;
        const works = self.works;
        if (self.has_children[i]) {
            for (works, 0..) |w, j| if (contains(w.parents, works[i].id)) {
                most = @max(most, self.path(j));
            };
            self.memo[i] = most;
            return most;
        }
        most = self.after(i, true);
        // what follows its parents, and theirs
        // a loop of parents ends within as many steps as there is work
        var ancestor = parentOf(works, i);
        var steps: usize = 0;
        while (ancestor) |a| : (ancestor = parentOf(works, a)) {
            steps += 1;
            if (steps > works.len) break;
            most = @max(most, self.after(a, false));
        }
        const total = self.own[i] + most;
        self.memo[i] = total;
        return total;
    }

    /// The heaviest path of what follows `i`: what follows its end, and,
    /// with `starts`, what follows its start
    fn after(self: *Walker, i: usize, starts: bool) f64 {
        const works = self.works;
        const id = works[i].id;
        var most: f64 = 0;
        for (works, 0..) |w, j| {
            const follows = contains(w.after, id) or for (w.bounds) |b| {
                if (!std.mem.eql(u8, b.target, id)) continue;
                const on_start = b.kind != .finish_to_finish;
                if (starts or !on_start) break true;
            } else false;
            if (follows) most = @max(most, self.path(j));
        }
        return most;
    }
};

fn contains(ids: []const []const u8, id: []const u8) bool {
    for (ids) |x| if (std.mem.eql(u8, x, id)) return true;
    return false;
}

/// The first parent of work `i` among the work; null when it has none
fn parentOf(works: []const Work, i: usize) ?usize {
    for (works[i].parents) |p| {
        for (works, 0..) |w, j| if (std.mem.eql(u8, w.id, p)) return j;
    }
    return null;
}
