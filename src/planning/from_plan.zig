//! A work item's planning values from its task in the plan (`[schedule]
//! file`, #473), in place of its attributes: TaskJuggler's keywords are the
//! roles, its `depends` and `precedes` the order, its task tree the parents,
//! and the work a milestone depends on its scope.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Model = @import("../taskjuggler/Model.zig");
const Work = @import("Work.zig");
const amount = @import("amount.zig");
const assign = @import("assign.zig");

const Error = std.mem.Allocator.Error;

/// Gives `w` the values of its task `t` of `model`
pub fn fill(arena: std.mem.Allocator, w: *Work, model: *const Model, t: *const Model.Task) Error!void {
    w.start = t.start;
    w.finish = t.last;
    w.start_minute = t.start_minute;
    w.end_minute = t.end_minute;
    w.min_start = t.min_start;
    w.max_start = t.max_start;
    w.min_end = t.min_end;
    w.max_end = t.max_end;
    w.duration = if (t.milestone) .none else if (t.length) |l| amount.parse(l) else null;
    w.estimate = if (t.effort) |e| amount.parse(e) else null;
    w.effort_done = if (t.effort_done) |e| amount.parse(e) else null;
    w.effort_left = if (t.effort_left) |e| amount.parse(e) else null;
    if (t.duration) |m| {
        // truncated to the slot; none left is no duration
        const kept: u32 = @intCast(@min(m / model.slot * model.slot, std.math.maxInt(u32)));
        if (kept > 0) w.elapsed = kept else if (isLeaf(model, t) and t.allocate.len == 0 and w.estimate == null and w.duration == null) {
            w.duration = .none;
        }
    }
    w.daily = if (t.daily) |d| amount.parse(d) else null;
    w.weekly = if (t.weekly) |d| amount.parse(d) else null;
    w.priority = t.priority orelse Work.default_priority;
    const assignees = try arena.alloc([]const u8, t.allocate.len);
    for (t.allocate, assignees) |x, *a| a.* = try model.handles(arena, x);
    w.assignees = assignees;
    const how = try arena.alloc(assign.Options, t.allocate_options.len);
    for (t.allocate_options, how) |o, *h| h.* = .{ .persistent = o.persistent, .mandatory = o.mandatory, .select = if (o.select) |s| assign.Select.ofTaskJuggler(s) else null, .shifts = o.shifts };
    w.allocation = how;
    w.shifts = t.shifts;
    const booked = try arena.alloc(Work.Booking, t.bookings.len);
    for (t.bookings, booked) |b, *x| x.* = .{ .handle = model.handle(b.resource), .from = b.from, .to = b.to, .overtime = b.overtime, .sloppy = b.sloppy, .file = b.file, .line = b.line };
    w.bookings = booked;
    // effort done or left makes it forward
    w.written_mode = if (t.late and t.effort_done == null and t.effort_left == null) "late" else null;
    w.issue = if (t.attribute("Issue")) |a| a.value else null;
    w.account = t.account;
    w.start_charge = if (t.start_charge) |c| try arena.print("{d}", .{c}) else null;
    w.finish_charge = if (t.end_charge) |c| try arena.print("{d}", .{c}) else null;
}

/// Gives each work of `works` the milestone whose scope it is in: all a
/// milestone depends on, directly or through other tasks, stopping at
/// another milestone, a container bringing in its children. Of two
/// milestones, the first written takes the work.
pub fn scopes(arena: std.mem.Allocator, works: []Work, model: *const Model) Error!void {
    const of_task = try arena.alloc(?*Work, model.tasks.len);
    @memset(of_task, null);
    for (works) |*w| of_task[w.item.task.?] = w;
    var index: std.StringHashMapUnmanaged(usize) = .empty;
    for (model.tasks, 0..) |t, i| try index.put(arena, t.id, i);
    const seen = try arena.alloc(bool, model.tasks.len);
    for (model.tasks, 0..) |*m, i| {
        if (!m.milestone) continue;
        const milestone = of_task[i] orelse continue;
        @memset(seen, false);
        var todo: std.ArrayList(usize) = .empty;
        for (m.depends) |d| if (index.get(d.target)) |x| try todo.append(arena, x);
        while (todo.pop()) |x| {
            const t = &model.tasks[x];
            if (seen[x] or t.milestone) continue;
            seen[x] = true;
            if (of_task[x]) |w| if (w.milestone == null) {
                w.milestone = milestone.id;
            };
            for (t.depends) |d| if (index.get(d.target)) |y| try todo.append(arena, y);
            for (model.tasks, 0..) |c, y| if (c.parent) |p| if (std.mem.eql(u8, p, t.id)) try todo.append(arena, y);
        }
    }
}

fn isLeaf(model: *const Model, t: *const Model.Task) bool {
    for (model.tasks) |c| if (c.parent) |p| if (std.mem.eql(u8, p, t.id)) return false;
    return true;
}

/// The IDs of the work items of the tasks, by the tasks' full TaskJuggler IDs
pub const Ids = std.StringHashMapUnmanaged([]const u8);

/// Where `w`'s task stands in the order: what it starts with (`bounds`)
/// and is part of (`parents`); returned, the work it follows. Each by its
/// ID in `ids`, qualified with the repository `repo`.
pub fn order(arena: std.mem.Allocator, w: *Work, t: *const Model.Task, ids: *const Ids, repo: ?[]const u8) Error![]const []const u8 {
    var after: std.ArrayList([]const u8) = .empty;
    var bounds: std.ArrayList(Work.Bound) = .empty;
    var gaps: std.ArrayList(Work.LinkGap) = .empty;
    for (t.depends) |d| {
        const target = try Work.qualify(arena, repo, ids.get(d.target) orelse continue);
        // each link waits its own gaps
        const lag = if (d.gap_length) |text| amount.parseSigned(text) orelse amount.Amount.none else amount.Amount.none;
        const gap: i32 = if (d.gap_duration) |m| @intCast(std.math.clamp(m, std.math.minInt(i32), std.math.maxInt(i32))) else 0;
        if (!lag.isZero() or gap != 0) try gaps.append(arena, .{ .target = target, .gap = .{ .lag = lag, .gap = gap } });
        if (d.on_start) try bounds.append(arena, .{ .kind = .start_to_start, .target = target }) else try after.append(arena, target);
    }
    w.bounds = bounds.items;
    w.link_gaps = gaps.items;
    if (t.parent) |p| if (ids.get(p)) |id| {
        w.parents = try arena.dupe([]const u8, &.{try Work.qualify(arena, repo, id)});
    };
    return after.items;
}
