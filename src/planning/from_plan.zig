//! A work item's planning values from its task in the plan (`[schedule]
//! file`, #473), in place of its attributes: TaskJuggler's keywords are the
//! roles, its `depends` and `precedes` the order, its task tree the parents.

const std = @import("std");

const Model = @import("../taskjuggler/Model.zig");
const Work = @import("Work.zig");
const amount = @import("amount.zig");

const Error = std.mem.Allocator.Error;

/// Gives `w` the values of its task `t` of `model`
pub fn fill(arena: std.mem.Allocator, w: *Work, model: *const Model, t: *const Model.Task) Error!void {
    w.start = t.start;
    w.finish = t.last;
    w.duration = if (t.milestone) .none else if (t.length) |l| amount.parse(l) else null;
    w.estimate = if (t.effort) |e| amount.parse(e) else null;
    w.daily = if (t.daily) |d| amount.parse(d) else null;
    w.weekly = if (t.weekly) |d| amount.parse(d) else null;
    // Skein waits once after all of them: the largest gap
    var gap: u32 = 0;
    for (t.depends) |d| if (!d.on_start) {
        gap = @max(gap, d.gap);
    };
    w.lag = if (gap > 0) .days(gap) else .none;
    w.priority = t.priority orelse Work.default_priority;
    const assignees = try arena.alloc([]const u8, t.allocate.len);
    for (t.allocate, assignees) |x, *a| a.* = try model.handles(arena, x);
    w.assignees = assignees;
    w.written_mode = if (t.late) "late" else null;
    w.issue = if (t.attribute("Issue")) |a| a.value else null;
    w.account = t.account;
    w.start_charge = if (t.start_charge) |c| try arena.print("{d}", .{c}) else null;
    w.finish_charge = if (t.end_charge) |c| try arena.print("{d}", .{c}) else null;
}

/// The IDs of the work items of the tasks, by the tasks' full TaskJuggler IDs
pub const Ids = std.StringHashMapUnmanaged([]const u8);

/// Where `w`'s task stands in the order: what it starts with (`bounds`)
/// and is part of (`parents`); returned, the work it follows. Each by its
/// ID in `ids`, qualified with the repository `repo`.
pub fn order(arena: std.mem.Allocator, w: *Work, t: *const Model.Task, ids: *const Ids, repo: ?[]const u8) Error![]const []const u8 {
    var after: std.ArrayList([]const u8) = .empty;
    var bounds: std.ArrayList(Work.Bound) = .empty;
    for (t.depends) |d| {
        const target = try Work.qualify(arena, repo, ids.get(d.target) orelse continue);
        if (d.on_start) try bounds.append(arena, .{ .kind = .start_to_start, .target = target }) else try after.append(arena, target);
    }
    w.bounds = bounds.items;
    if (t.parent) |p| if (ids.get(p)) |id| {
        w.parents = try arena.dupe([]const u8, &.{try Work.qualify(arena, repo, id)});
    };
    return after.items;
}
