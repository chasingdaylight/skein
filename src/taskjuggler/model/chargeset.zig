//! `chargeset` as tj3 checks it (#471; the fourth reading on #457, question
//! 1, and the fifth, question 8): each account a leaf, all under one
//! top-level account, each once, shares from 0 to 100% that leave the
//! accounts without one an even part of what is left, and no two sets of a
//! property under the same top-level account.

const std = @import("std");

const Token = @import("../Token.zig");
const Tree = @import("../grammar/Tree.zig");
const Builder = @import("Builder.zig");
const refs = @import("refs.zig");

const Error = Builder.Error;

pub fn check(b: *Builder, i: u32, n: *const Tree.Node) Error!void {
    try refs.container(b, i, n);
    var top: ?u32 = null;
    var seen: std.ArrayList(u32) = .empty;
    var sum: f64 = 0;
    var unshared: usize = 0;
    for (n.values[0].list) |item| {
        const t = item.group[0].token;
        const acc = try b.find(.account, t.text) orelse {
            try b.report(.@"error", "unknown_account", t, "there is no account '{s}'{s}", .{ try b.prefixed(.account, t.text), b.whyNot(.account) });
            continue;
        };
        if (b.plan.get(acc).children.items.len > 0) try fail(b, t, "'{s}' is a group of accounts; a charge goes to one account", .{t.text});
        for (seen.items) |s| if (s == acc) try fail(b, t, "'{s}' is in the set twice", .{t.text});
        try seen.append(b.arena, acc);
        const r = b.plan.root(acc);
        if (top) |x| {
            if (x != r) try fail(b, t, "'{s}' is under another top-level account than the set's others", .{t.text});
        } else top = r;
        try aggregate(b, i, acc, t);
        switch (item.group[1]) {
            .group => |g| {
                const share = number(g[0].token);
                if (share < 0 or share > 100) try fail(b, g[0].token, "a share is from 0 to 100%", .{});
                sum += share;
            },
            else => unshared += 1,
        }
    }
    if (sum > 100) {
        try fail(b, n.token, "the shares come to more than 100%", .{});
    } else if (unshared > 0 and sum == 100) {
        try fail(b, n.token, "the shares come to 100%, leaving nothing for the accounts without one", .{});
    } else if (unshared == 0 and sum != 100) try fail(b, n.token, "the shares come to {d}%, not 100%", .{sum});
    try master(b, i, n, top orelse return);
}

fn fail(b: *Builder, t: Token, comptime fmt: []const u8, args: anytype) Error!void {
    try b.report(.@"error", "chargeset", t, fmt, args);
}

fn number(t: Token) f64 {
    return switch (t.value) {
        .integer => |x| @floatFromInt(x),
        .float => |x| x,
        else => 0,
    };
}

/// tj3 refuses an account that does not aggregate the property's kind; `tasks` when none is given
fn aggregate(b: *Builder, i: u32, acc: u32, t: Token) Error!void {
    const want = if (b.plan.get(i).kind == .resource) "resources" else "tasks";
    const has = if (b.plan.get(acc).value("aggregate", 0)) |a| a.nodes[0].values[0].token.text else "tasks";
    if (!std.mem.eql(u8, want, has)) try b.report(.@"error", "account_bad_aggregate", t, "'{s}' aggregates {s}, not {s}", .{ t.text, has, want });
}

/// `chargeset_master`: a set before, of the property's own or inherited, under the same top-level account
fn master(b: *Builder, i: u32, n: *const Tree.Node, top: u32) Error!void {
    const s = if (n.scenario) |t| b.plan.scenario(t.text) orelse 0 else 0;
    const before = b.plan.get(i).value("chargeset", s) orelse return;
    for (before.nodes) |other| {
        const first = other.values[0].list[0].group[0].token;
        const acc = b.plan.find(.account, first.text) orelse continue;
        if (b.plan.root(acc) == top) return b.report(.@"error", "chargeset_master", n.token, "a set under the same top-level account is given already", .{});
    }
}
