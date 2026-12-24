//! The rows of a task, resource or account report (#482): from its root
//! (`taskroot`, `resourceroot`, `accountroot`) down, less those its
//! `hide` expression is true for (a row with rows shown under it stays,
//! in a tree), and those under one its `rollup` expression is true for;
//! a task outside the report's period is left out. In the tree (`tree`,
//! the default) each row's children follow it, sorted among themselves by
//! the criteria after `tree`; without `tree`, every row is sorted by the
//! criteria. Under each row of a task or resource report come those of
//! the other kind booked to it in the period that `hideresource` (of a
//! task report) or `hidetask` (of a resource report) shows; none where it
//! is not written. An account report with a `balance` shows the cost
//! account and the revenue account, each with those under it.

const std = @import("std");

const Data = @import("Data.zig");
const Tree = @import("../../taskjuggler/grammar/Tree.zig");
const columns = @import("columns.zig");
const eval = @import("../../taskjuggler/eval.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const subject = @import("../../planning/tj_subject.zig");

const Error = Data.Error;
const Report = report_model.Report;

pub const Kind = Data.Kind;

pub const Row = struct {
    kind: Kind,
    /// the task's, resource's or account's place in the model
    index: usize,
    /// how deep in the tree it is shown, 0 at the top
    level: usize,
    /// the row of the other kind it is under
    scope: ?usize = null,
};

/// What a report's rows of `kind` are chosen and sorted by
const Choice = struct {
    hide: ?*const Tree.Expr,
    rollup: ?*const Tree.Expr,
    root: ?[]const u8,
    sorts: []const report_model.Sort,

    fn of(rep: *const Report, kind: Kind) Choice {
        return switch (kind) {
            .task => .{ .hide = rep.hidetask, .rollup = rep.rolluptask, .root = rep.taskroot, .sorts = rep.sorttasks },
            .resource => .{ .hide = rep.hideresource, .rollup = rep.rollupresource, .root = rep.resourceroot, .sorts = rep.sortresources },
            .account => .{ .hide = rep.hideaccount, .rollup = rep.rollupaccount, .root = rep.accountroot, .sorts = rep.sortaccounts },
        };
    }
};

/// The balance of an account report, by the accounts' places; null without one
pub fn balanceOf(d: *const Data, rep: *const Report) ?struct { cost: usize, revenue: usize } {
    if (rep.no_balance) return null;
    const b = rep.balance orelse d.model.balance orelse return null;
    return .{ .cost = d.indexOf(.account, b.cost) orelse return null, .revenue = d.indexOf(.account, b.revenue) orelse return null };
}

/// The rows of the report `rep`, of tasks, resources or accounts
pub fn of(d: *const Data, rep: *const Report, kind: Kind) Error![]const Row {
    const n = d.count(kind);
    const choice: Choice = .of(rep, kind);
    const shown = try d.arena.alloc(bool, n);
    const rolled = try d.arena.alloc(bool, n);
    for (0..n) |i| {
        shown[i] = !(try isTrue(d, kind, i, choice.hide)) and inPeriod(d, rep, kind, i);
        rolled[i] = try isTrue(d, kind, i, choice.rollup);
    }
    const tree = choice.sorts.len == 0 or choice.sorts[0].tree;
    const criteria = if (choice.sorts.len > 0 and choice.sorts[0].tree) choice.sorts[1..] else choice.sorts;
    var out: std.ArrayList(Row) = .empty;
    const tops = if (kind == .account) if (balanceOf(d, rep)) |b| try d.arena.dupe(usize, &.{ b.cost, b.revenue }) else try children(d, kind, choice.root) else try children(d, kind, choice.root);
    const ctx: SortCtx = .{ .d = d, .rep = rep, .kind = kind, .criteria = criteria };
    if (tree) {
        // the balance's two accounts stay in their order
        try walk(ctx, tops, shown, rolled, 0, &out, kind != .account or balanceOf(d, rep) == null);
        return withNested(d, rep, kind, out.items);
    }
    // every row shown, by the criteria alone
    var all: std.ArrayList(usize) = .empty;
    try gather(d, kind, tops, rolled, &all);
    for (all.items) |i| if (shown[i]) try out.append(d.arena, .{ .kind = kind, .index = i, .level = 0 });
    std.mem.sort(Row, out.items, ctx, rowLess);
    return withNested(d, rep, kind, out.items);
}

/// `main`, each row followed by the rows of the other kind under it
fn withNested(d: *const Data, rep: *const Report, kind: Kind, main: []const Row) Error![]const Row {
    const other: Kind, const expr = switch (kind) {
        .task => .{ .resource, rep.hideresource orelse return main },
        .resource => .{ .task, rep.hidetask orelse return main },
        .account => return main,
    };
    const days = columns.period(rep);
    var out: std.ArrayList(Row) = .empty;
    for (main) |r| {
        try out.append(d.arena, r);
        for (0..d.count(other)) |j| {
            if (!d.isLeaf(other, j)) continue;
            const booked = if (kind == .task) d.hours(r.index, j, days, null) else d.hours(j, r.index, days, null);
            if (booked <= 0 or try isTrue(d, other, j, expr)) continue;
            try out.append(d.arena, .{ .kind = other, .index = j, .level = r.level + 1, .scope = r.index });
        }
    }
    return out.items;
}

/// Whether `e` is true for the task, resource or account `i`; false
/// without one, and where Skein cannot tell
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
        .account => blk: {
            const s: subject.Account = .{ .model = d.model, .a = &d.model.accounts[i] };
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
    if (kind != .task) return true;
    const s = d.span(i) orelse return true;
    if (rep.start) |from| if (s.end <= from) return false;
    if (rep.end) |to| if (s.start >= to) return false;
    return true;
}

/// Those right under `root` (by ID), in the model's order; the top ones without
fn children(d: *const Data, kind: Kind, root: ?[]const u8) Error![]const usize {
    var out: std.ArrayList(usize) = .empty;
    for (0..d.count(kind)) |i| if (Data.sameParent(d.parentOf(kind, i), root)) try out.append(d.arena, i);
    return out.items;
}

/// The rows of `nodes` and those under them, each before its children;
/// `nodes` sorted by the criteria when `sort`
fn walk(ctx: SortCtx, nodes: []const usize, shown: []const bool, rolled: []const bool, level: usize, out: *std.ArrayList(Row), sort: bool) Error!void {
    const d = ctx.d;
    const sorted = try d.arena.dupe(usize, nodes);
    if (sort) std.mem.sort(usize, sorted, ctx, indexLess);
    for (sorted) |i| {
        const mark = out.items.len;
        try out.append(d.arena, .{ .kind = ctx.kind, .index = i, .level = level });
        if (!rolled[i]) try walk(ctx, try children(d, ctx.kind, d.idOf(ctx.kind, i)), shown, rolled, level + 1, out, true);
        // hidden, it stays only for the rows under it
        if (!shown[i] and out.items.len == mark + 1) out.items.len = mark;
    }
}

/// `nodes` and every one under them, but under those rolled up
fn gather(d: *const Data, kind: Kind, nodes: []const usize, rolled: []const bool, out: *std.ArrayList(usize)) Error!void {
    for (nodes) |i| {
        try out.append(d.arena, i);
        if (!rolled[i]) try gather(d, kind, try children(d, kind, d.idOf(kind, i)), rolled, out);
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
