//! What work costs and what it brings in, as the resources file says:
//!
//!     [cost]
//!     currency = "EUR"
//!     rate = 60                    # an hour, for those who give none
//!
//!     [people.ann]
//!     rate = 80                    # an hour; or `day_rate = 640`
//!
//!     [accounts.dev]
//!     name = "Development"
//!     [accounts.web]
//!     parent = "dev"
//!     [accounts.sales]
//!     revenue = true               # what is charged here is income
//!     [accounts.tools]
//!     credits = [{ on = 2027-03-01, text = "March", amount = 200 }]
//!
//! Accounts form a tree by their parents; an account under a revenue
//! account is one too. An account's credits are amounts booked to it on
//! their days, whatever the schedule: TaskJuggler's `credits`.

const std = @import("std");

const Reader = @import("../schema/Reader.zig");
const Resources = @import("Resources.zig");
const day = @import("day.zig");

pub const Account = struct {
    /// its key, which work names as its account
    key: []const u8,
    name: []const u8 = "",
    parent: ?[]const u8 = null,
    revenue: bool = false,
    credits: []const Credit = &.{},
};

/// An amount booked to an account on a day
pub const Credit = struct {
    on: day.Day,
    text: []const u8 = "",
    amount: f64,
};

/// The `[accounts]` of the resources file, in the order written; problems
/// go to the reader's report
pub fn read(r: Reader) Reader.Error![]const Account {
    const list = try r.child("accounts") orelse return &.{};
    var out: std.ArrayList(Account) = .empty;
    for (list.table.keys()) |key| {
        const a = try list.child(key) orelse continue;
        try a.known(&.{ "name", "parent", "revenue", "credits" });
        try out.append(r.arena, .{ .key = key, .name = try a.string("name") orelse "", .parent = try a.string("parent"), .revenue = try a.boolean("revenue", false), .credits = try credits(a) });
    }
    for (out.items) |*a| {
        const parent = a.parent orelse continue;
        const a_reader = try list.child(a.key) orelse continue;
        if (find(out.items, parent) == null) {
            try a_reader.complain("parent", "there is no account '{s}'", .{parent});
            a.parent = null;
        } else if (loops(out.items, a)) {
            try a_reader.complain("parent", "the account '{s}' is among its own parents", .{a.key});
            a.parent = null;
        }
    }
    return out.items;
}

/// `credits = [{ on = 2027-03-01, text = "March", amount = 200 }]`
fn credits(a: Reader) Reader.Error![]const Credit {
    var out: std.ArrayList(Credit) = .empty;
    for (try a.children("credits")) |one| {
        try one.known(&.{ "on", "text", "amount" });
        const on = (if (one.table.get("on")) |v| Resources.dateOf(v) else null) orelse {
            try one.complain("on", "a credit needs its day: on = 2027-03-01", .{});
            continue;
        };
        const amount = try Resources.number(one, "amount") orelse {
            try one.complain("amount", "a credit needs its amount: amount = 200", .{});
            continue;
        };
        try out.append(a.arena, .{ .on = on, .text = try one.string("text") orelse "", .amount = amount });
    }
    return out.items;
}

pub fn find(accounts: []const Account, key: []const u8) ?*const Account {
    for (accounts) |*a| if (std.mem.eql(u8, a.key, key)) return a;
    return null;
}

/// Whether what is charged to `a` is income: it or one of its parents is
/// a revenue account
pub fn isRevenue(accounts: []const Account, a: *const Account) bool {
    var at: ?*const Account = a;
    var steps: usize = 0;
    while (at) |x| : (steps += 1) {
        if (x.revenue) return true;
        if (steps > accounts.len) return false;
        at = find(accounts, x.parent orelse return false);
    }
    return false;
}

/// How deep `a` is in the tree: 0 for an account without a parent
pub fn depth(accounts: []const Account, a: *const Account) usize {
    var n: usize = 0;
    var at = a;
    while (at.parent) |p| : (n += 1) {
        at = find(accounts, p) orelse break;
        if (n > accounts.len) break;
    }
    return n;
}

/// Whether `inner` is `outer` or under it
pub fn within(accounts: []const Account, inner: *const Account, outer: *const Account) bool {
    var at: ?*const Account = inner;
    var steps: usize = 0;
    while (at) |x| : (steps += 1) {
        if (x == outer) return true;
        if (steps > accounts.len) return false;
        at = find(accounts, x.parent orelse return false);
    }
    return false;
}

fn loops(accounts: []const Account, a: *const Account) bool {
    var at = a;
    for (0..accounts.len) |_| {
        at = find(accounts, at.parent orelse return false) orelse return false;
        if (at == a) return true;
    }
    return true;
}

/// An amount of money as written: a number, which may have decimals
/// (`1250`, `1250.50`); null when it is none
pub fn money(text: []const u8) ?f64 {
    const n = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " ")) catch return null;
    return if (std.math.isFinite(n)) n else null;
}

const testing = std.testing;

test "money is a number, with decimals or not" {
    try testing.expectEqual(@as(?f64, 1250), money("1250"));
    try testing.expectEqual(@as(?f64, 1250.5), money(" 1250.50 "));
    try testing.expectEqual(@as(?f64, null), money("much"));
    try testing.expectEqual(@as(?f64, null), money("inf"));
}
