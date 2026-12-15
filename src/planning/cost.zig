//! What the plan costs and brings in, per account, month by month
//! (`skein cost`). The cost of work is its booked hours at the rates of
//! those booked (schedule.zig), charged to its account on the days they
//! are booked; a charge of a fixed amount (`start_charge`,
//! `finish_charge`) is charged on the day the work starts or finishes, and
//! an account's credits on their days. A
//! charge to a revenue account is income; all else is cost. Work that
//! names no account takes its parent's.

const std = @import("std");

const Report = @import("../Report.zig");
const Resources = @import("Resources.zig");
const Work = @import("Work.zig");
const accounts = @import("accounts.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");

const Account = accounts.Account;
const Error = std.mem.Allocator.Error;

/// An amount of money, with the currency after it when there is one
pub fn format(arena: std.mem.Allocator, amount: f64, currency: []const u8) Error![]const u8 {
    return if (currency.len == 0) arena.print("{d:.2}", .{amount}) else arena.print("{d:.2} {s}", .{ amount, currency });
}

/// The account `w` is charged to: its own, else its nearest parent's
pub fn accountOf(works: []const Work, w: *const Work) ?[]const u8 {
    var at = w;
    for (0..works.len) |_| {
        if (at.account) |a| return a;
        if (at.parents.len == 0) return null;
        at = Work.find(works, at.parents[0]) orelse return null;
    }
    return null;
}

pub const Month = struct {
    /// its first day
    first: day.Day,
    cost: f64 = 0,
    revenue: f64 = 0,
};

pub const Row = struct {
    /// null for what names no account
    account: ?*const Account,
    /// how deep the account is in the tree
    depth: usize = 0,
    /// in order, each month with an amount; an account's include its children's
    months: []const Month,
    cost: f64 = 0,
    revenue: f64 = 0,
};

/// An amount charged on a day, to an account by its key
const Charge = struct { account: ?[]const u8, on: day.Day, amount: f64, revenue: bool };

/// A row for each account, in the order of the tree, and one for what
/// names no account, when there is any
pub fn compute(arena: std.mem.Allocator, works: []const Work, plan: schedule.Plan, resources: *const Resources) Error![]const Row {
    var charges: std.ArrayList(Charge) = .empty;
    for (plan.book.all.items) |b| {
        const rate = resources.people[b.person].rate orelse continue;
        const key = accountOf(works, &works[b.work]);
        try charges.append(arena, .{ .account = key, .on = b.on, .amount = plan.book.hoursOf(b.slots) * rate, .revenue = false });
    }
    for (plan.entries) |*e| {
        const key = accountOf(works, e.work);
        const revenue = if (key) |k| if (accounts.find(resources.accounts, k)) |a| accounts.isRevenue(resources.accounts, a) else false else false;
        if (e.work.start_charge) |text| if (accounts.money(text)) |amount| if (e.start) |on| {
            try charges.append(arena, .{ .account = key, .on = on, .amount = amount, .revenue = revenue });
        };
        if (e.work.finish_charge) |text| if (accounts.money(text)) |amount| if (e.finish) |on| {
            try charges.append(arena, .{ .account = key, .on = on, .amount = amount, .revenue = revenue });
        };
    }
    for (resources.accounts) |*a| for (a.credits) |c| {
        try charges.append(arena, .{ .account = a.key, .on = c.on, .amount = c.amount, .revenue = accounts.isRevenue(resources.accounts, a) });
    };

    var out: std.ArrayList(Row) = .empty;
    var placed: std.ArrayList(*const Account) = .empty;
    for (resources.accounts) |*a| if (a.parent == null) try inTree(arena, resources.accounts, a, &placed);
    for (placed.items) |a| {
        var row = try rowOf(arena, charges.items, struct {
            all: []const Account,
            outer: *const Account,
            fn has(self: @This(), key: ?[]const u8) bool {
                const inner = accounts.find(self.all, key orelse return false) orelse return false;
                return accounts.within(self.all, inner, self.outer);
            }
        }{ .all = resources.accounts, .outer = a });
        row.account = a;
        row.depth = accounts.depth(resources.accounts, a);
        try out.append(arena, row);
    }
    // what names no account, or one that is not there
    const rest = try rowOf(arena, charges.items, struct {
        all: []const Account,
        fn has(self: @This(), key: ?[]const u8) bool {
            return accounts.find(self.all, key orelse return true) == null;
        }
    }{ .all = resources.accounts });
    if (rest.months.len > 0) try out.append(arena, rest);
    return out.items;
}

/// Adds `a` and the accounts under it, depth first, in the order written
fn inTree(arena: std.mem.Allocator, all: []const Account, a: *const Account, out: *std.ArrayList(*const Account)) Error!void {
    if (out.items.len > all.len) return;
    try out.append(arena, a);
    for (all) |*child| if (child.parent) |p| if (std.mem.eql(u8, p, a.key)) try inTree(arena, all, child, out);
}

/// The charges that `filter.has` takes, month by month
fn rowOf(arena: std.mem.Allocator, charges: []const Charge, filter: anytype) Error!Row {
    var months: std.array_hash_map.Auto(day.Day, Month) = .empty;
    var row: Row = .{ .account = null, .months = &.{} };
    for (charges) |c| {
        if (!filter.has(c.account)) continue;
        const first = day.firstOfMonth(c.on);
        const m = try months.getOrPut(arena, first);
        if (!m.found_existing) m.value_ptr.* = .{ .first = first };
        if (c.revenue) {
            m.value_ptr.revenue += c.amount;
            row.revenue += c.amount;
        } else {
            m.value_ptr.cost += c.amount;
            row.cost += c.amount;
        }
    }
    const sorted = months.values();
    std.mem.sort(Month, sorted, {}, struct {
        fn lt(_: void, a: Month, b: Month) bool {
            return a.first < b.first;
        }
    }.lt);
    row.months = sorted;
    return row;
}

/// Reports work charged to an account the resources file does not have
pub fn check(works: []const Work, resources: *const Resources, report: *Report) Error!void {
    for (works) |*w| {
        const key = w.account orelse continue;
        if (accounts.find(resources.accounts, key) == null) {
            try report.add(w.item.file, w.item.line, 1, "{s}: '{s}' is not among the accounts of {s}", .{ w.item.id, key, Resources.file });
        }
    }
}
