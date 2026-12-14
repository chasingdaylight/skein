//! The rows of a task or resource report (#482): from its root (`taskroot`,
//! `resourceroot`) down, less those its `hide` expression is true for (a
//! row with rows shown under it stays, in a tree), and those under one
//! its `rollup` expression is true for; a task outside the report's
//! period is left out. In the tree (`sorttasks tree`, the default) each
//! row's children follow it, sorted among themselves by the criteria
//! after `tree`; without `tree`, every row is sorted by the criteria.
//! Under each row come those of the other kind booked to it in the
//! period that `hideresource` (of a task report) or `hidetask` (of a
//! resource report) shows; none where it is not written.

const std = @import("std");

const Data = @import("Data.zig");
const Tree = @import("../../taskjuggler/grammar/Tree.zig");
const columns = @import("columns.zig");
const eval = @import("../../taskjuggler/eval.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const subject = @import("../../planning/tj_subject.zig");

const Error = Data.Error;
const Report = report_model.Report;
const eql = std.mem.eql;

pub const Kind = columns.Kind;

pub const Row = struct {
    kind: Kind,
    /// the task's or resource's place in the model
    index: usize,
    /// how deep in the tree it is shown, 0 at the top
    level: usize,
    /// the row of the other kind it is under
    scope: ?usize = null,
};

/// The rows of the report `rep`, of tasks or of resources
pub fn of(d: *const Data, rep: *const Report, kind: Kind) Error![]const Row {
    const n = if (kind == .task) d.model.tasks.len else d.model.resources.len;
    const hide = if (kind == .task) rep.hidetask else rep.hideresource;
    const rollup = if (kind == .task) rep.rolluptask else rep.rollupresource;
    const root = if (kind == .task) rep.taskroot else rep.resourceroot;
    const shown = try d.arena.alloc(bool, n);
    const rolled = try d.arena.alloc(bool, n);
    for (0..n) |i| {
        shown[i] = !(try isTrue(d, kind, i, hide)) and inPeriod(d, rep, kind, i);
        rolled[i] = try isTrue(d, kind, i, rollup);
    }
    const sorts = if (kind == .task) rep.sorttasks else rep.sortresources;
    const tree = sorts.len == 0 or sorts[0].tree;
    const criteria = if (sorts.len > 0 and sorts[0].tree) sorts[1..] else sorts;
    var out: std.ArrayList(Row) = .empty;
    const tops = try children(d, kind, root);
    if (tree) {
        try walk(d, rep, kind, tops, criteria, shown, rolled, 0, &out);
        return withNested(d, rep, kind, out.items);
    }
    // every row shown, by the criteria alone
    var all: std.ArrayList(usize) = .empty;
    try gather(d, kind, tops, rolled, &all);
    for (all.items) |i| if (shown[i]) try out.append(d.arena, .{ .kind = kind, .index = i, .level = 0 });
    const ctx: SortCtx = .{ .d = d, .rep = rep, .kind = kind, .criteria = criteria };
    std.mem.sort(Row, out.items, ctx, rowLess);
    return withNested(d, rep, kind, out.items);
}

/// `main`, each row followed by the rows of the other kind under it
fn withNested(d: *const Data, rep: *const Report, kind: Kind, main: []const Row) Error![]const Row {
    const expr = (if (kind == .task) rep.hideresource else rep.hidetask) orelse return main;
    const other: Kind = if (kind == .task) .resource else .task;
    const count = if (other == .task) d.model.tasks.len else d.model.resources.len;
    const days = columns.period(rep);
    var out: std.ArrayList(Row) = .empty;
    for (main) |r| {
        try out.append(d.arena, r);
        for (0..count) |j| {
            if (!isLeaf(d, other, j)) continue;
            const booked = if (kind == .task) d.hours(r.index, j, days, null) else d.hours(j, r.index, days, null);
            if (booked <= 0 or try isTrue(d, other, j, expr)) continue;
            try out.append(d.arena, .{ .kind = other, .index = j, .level = r.level + 1, .scope = r.index });
        }
    }
    return out.items;
}

fn isLeaf(d: *const Data, kind: Kind, i: usize) bool {
    const id = idOf(d, kind, i);
    switch (kind) {
        .task => for (d.model.tasks) |t| if (t.parent) |p| if (eql(u8, p, id)) return false,
        .resource => return !d.model.isGroup(id),
    }
    return true;
}

/// Whether `e` is true for the task or resource `i`; false without one,
/// and where Skein cannot tell
pub fn isTrue(d: *const Data, kind: Kind, i: usize, e: ?*const Tree.Expr) Error!bool {
    const expr = e orelse return false;
    const outcome = switch (kind) {
        .task => blk: {
            const s: subject.Task = .{ .arena = d.arena, .model = d.model, .entries = d.entries, .i = i };
            break :blk eval.truth(s.subject(), expr);
        },
        .resource => blk: {
            const s: subject.Resource = .{ .model = d.model, .entries = if (d.plan) |p| p.entries else &.{}, .r = &d.model.resources[i] };
            break :blk eval.truth(s.subject(), expr);
        },
    };
    return switch (outcome) {
        .truth => |t| t,
        .failed => false,
    };
}

/// Whether a task is scheduled in the report's period, or not scheduled at all
fn inPeriod(d: *const Data, rep: *const Report, kind: Kind, i: usize) bool {
    if (kind == .resource) return true;
    const s = d.span(i) orelse return true;
    if (rep.start) |from| if (s.end <= from) return false;
    if (rep.end) |to| if (s.start >= to) return false;
    return true;
}

/// The tasks or resources right under `root` (by ID), in the model's order; the top ones without
fn children(d: *const Data, kind: Kind, root: ?[]const u8) Error![]const usize {
    var out: std.ArrayList(usize) = .empty;
    switch (kind) {
        .task => for (d.model.tasks, 0..) |t, i| if (sameParent(t.parent, root)) try out.append(d.arena, i),
        .resource => for (d.model.resources, 0..) |r, i| if (sameParent(r.parent, root)) try out.append(d.arena, i),
    }
    return out.items;
}

fn sameParent(parent: ?[]const u8, root: ?[]const u8) bool {
    if (parent == null or root == null) return parent == null and root == null;
    return eql(u8, parent.?, root.?);
}

fn idOf(d: *const Data, kind: Kind, i: usize) []const u8 {
    return if (kind == .task) d.model.tasks[i].id else d.model.resources[i].id;
}

/// The rows of `nodes` and those under them, each before its children
fn walk(d: *const Data, rep: *const Report, kind: Kind, nodes: []const usize, criteria: []const report_model.Sort, shown: []const bool, rolled: []const bool, level: usize, out: *std.ArrayList(Row)) Error!void {
    const sorted = try d.arena.dupe(usize, nodes);
    const ctx: SortCtx = .{ .d = d, .rep = rep, .kind = kind, .criteria = criteria };
    std.mem.sort(usize, sorted, ctx, indexLess);
    for (sorted) |i| {
        const mark = out.items.len;
        try out.append(d.arena, .{ .kind = kind, .index = i, .level = level });
        if (!rolled[i]) try walk(d, rep, kind, try children(d, kind, idOf(d, kind, i)), criteria, shown, rolled, level + 1, out);
        // hidden, it stays only for the rows under it
        if (!shown[i] and out.items.len == mark + 1) out.items.len = mark;
    }
}

/// `nodes` and every one under them, but under those rolled up
fn gather(d: *const Data, kind: Kind, nodes: []const usize, rolled: []const bool, out: *std.ArrayList(usize)) Error!void {
    for (nodes) |i| {
        try out.append(d.arena, i);
        if (!rolled[i]) try gather(d, kind, try children(d, kind, idOf(d, kind, i)), rolled, out);
    }
}

const SortCtx = struct { d: *const Data, rep: *const Report, kind: Kind, criteria: []const report_model.Sort };

fn rowLess(ctx: SortCtx, a: Row, b: Row) bool {
    return indexLess(ctx, a.index, b.index);
}

/// By each criterion in turn; a value Skein does not have comes last; the model's order breaks ties
fn indexLess(ctx: SortCtx, a: usize, b: usize) bool {
    for (ctx.criteria) |c| {
        const x = columns.sortKey(ctx.d, ctx.rep, ctx.kind, a, c.by);
        const y = columns.sortKey(ctx.d, ctx.rep, ctx.kind, b, c.by);
        const order = columns.compare(x, y);
        if (order == .eq) continue;
        // what has no value comes last either way
        if (x == .none or y == .none) return y == .none;
        return if (c.down) order == .gt else order == .lt;
    }
    return a < b;
}
