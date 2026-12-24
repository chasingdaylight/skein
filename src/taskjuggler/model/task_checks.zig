//! What tj3 checks of the task tree before it schedules (#477, from the
//! reading on the issue): a dependency on the task itself, on a task it
//! is part of or on one of its own, or given twice; a size or `milestone`
//! on a task with tasks under it; a milestone with a size or both dates;
//! a start, an end and a length or duration together.

const std = @import("std");

const Builder = @import("Builder.zig");
const Property = @import("Property.zig");
const Tree = @import("../grammar/Tree.zig");
const read_task = @import("../read_task.zig");

const Error = Builder.Error;
const eql = std.mem.eql;

/// Checks every task of the plan, as written for it, not as inherited, in
/// the first scenario and each other that is active (#481)
pub fn check(b: *Builder) Error!void {
    for (0..@max(1, b.plan.scenarios.items.len)) |s| {
        if (s > 0 and !b.plan.scenarios.items[s].active) continue;
        for (b.plan.properties.items) |*p| if (p.kind == .task) try task(b, p, @intCast(s));
    }
}

/// Checks `p` as written for the scenario `scenario`; what is written for every
/// scenario, in the first's
fn task(b: *Builder, p: *const Property, scenario: u32) Error!void {
    const container = p.children.items.len > 0;
    var milestone: ?*const Tree.Node = null;
    var size: ?*const Tree.Node = null;
    var start: ?*const Tree.Node = null;
    var end: ?*const Tree.Node = null;
    var scheduled = false;
    var targets: std.ArrayList([]const u8) = .empty;
    for (p.attrs.items) |a| {
        if ((a.scenario orelse 0) != scenario) continue;
        const word = a.keyword.word;
        if (eql(u8, word, "scheduled")) scheduled = true;
        if (a.inherited) continue;
        for (a.nodes) |n| {
            if (eql(u8, word, "effort") or eql(u8, word, "length") or eql(u8, word, "duration")) {
                size = n;
                if (container) try b.report(.@"error", "container_duration", n.token, "the task '{s}' has tasks under it: their sizes give it its own, and '{s}' is not given to it", .{ p.full_id, word });
            } else if (eql(u8, word, "milestone")) {
                milestone = n;
                if (container) try b.report(.@"error", "container_milestone", n.token, "the task '{s}' has tasks under it, so it is no milestone", .{p.full_id});
            } else if (eql(u8, word, "start")) {
                start = n;
            } else if (eql(u8, word, "end")) {
                end = n;
            } else if (eql(u8, word, "depends") or eql(u8, word, "precedes")) {
                try dependencies(b, p, n, &targets);
            }
        }
    }
    if (!container) if (milestone) |m| {
        if (size) |s| try b.report(.@"error", "milestone_duration", s.token, "the milestone '{s}' takes no time, so it has no '{s}'", .{ p.full_id, s.keyword.word });
        if (start != null and end != null) try b.report(.@"error", "milestone_start_end", m.token, "the milestone '{s}' is one moment: give it a start or an end, not both", .{p.full_id});
    };
    if (!container and milestone == null and start != null and end != null and !scheduled) if (size) |s| if (!eql(u8, s.keyword.word, "effort")) {
        try b.report(.@"error", "task_overspecified", s.token, "the task '{s}' has a start, an end and a '{s}': one of the three is too many", .{ p.full_id, s.keyword.word });
    };
}

/// Checks the dependencies of `n`, written for `p`; `seen` holds the
/// tasks it has named so far
fn dependencies(b: *Builder, p: *const Property, n: *const Tree.Node, seen: *std.ArrayList([]const u8)) Error!void {
    for (n.values[0].list) |item| {
        const t = item.group[0].token;
        const target = try read_task.resolve(b.arena, p.full_id, t.text);
        if (b.plan.find(.task, target)) |x| try b.use(t, x);
        if (eql(u8, target, p.full_id)) {
            try b.report(.@"error", "task_depend_self", t, "the task '{s}' depends on itself", .{p.full_id});
        } else if (within(p.full_id, target)) {
            try b.report(.@"error", "task_depend_parent", t, "the task '{s}' depends on '{s}', which it is part of", .{ p.full_id, target });
        } else if (within(target, p.full_id)) {
            try b.report(.@"error", "task_depend_child", t, "the task '{s}' depends on '{s}', which is part of it", .{ p.full_id, target });
        }
        const again = for (seen.items) |s| {
            if (eql(u8, s, target)) break true;
        } else false;
        if (again) {
            try b.report(.warning, "task_depend_multi", t, "the task '{s}' names '{s}' as a dependency again", .{ p.full_id, target });
        } else try seen.append(b.arena, target);
    }
}

/// Whether the task `inner` is under the task `outer`
fn within(inner: []const u8, outer: []const u8) bool {
    return inner.len > outer.len and std.mem.startsWith(u8, inner, outer) and inner[outer.len] == '.';
}
