//! The cells of an account report (#482): an account's `turnover`, what
//! is charged to it and those under it in the column's period, and its
//! `balance`, what was charged before that period; the line of the
//! report's `balance`, its revenue account's less its cost account's.
//! Skein's own rules until #457 says what tj3 does: amounts with two
//! decimals; a balance without a period is nothing.

const std = @import("std");

const Data = @import("Data.zig");
const columns = @import("columns.zig");

const Error = Data.Error;
const eql = std.mem.eql;

/// The text of the cell of column `id` for the account `w.i`
pub fn cell(d: *const Data, w: columns.Where, id: []const u8) Error![]const u8 {
    const a = &d.model.accounts[w.i];
    if (eql(u8, id, "id")) return a.id;
    if (eql(u8, id, "name")) return a.name;
    if (eql(u8, id, "turnover")) return money(d.arena, d.turnover(w.i, w.days, null));
    if (eql(u8, id, "balance")) return money(d.arena, if (w.days) |x| d.turnover(w.i, null, x.first) else 0);
    return "";
}

/// The cell of column `id` on the line of the balance, for the days `days`;
/// `span` for a calendar column's
pub fn balanceCell(d: *const Data, cost: usize, revenue: usize, id: []const u8, days: ?Data.Days, span: bool) Error![]const u8 {
    if (eql(u8, id, "name")) return "Balance";
    if (span or eql(u8, id, "turnover")) {
        const x = d.turnover(revenue, days, null) - d.turnover(cost, days, null);
        // a calendar span with nothing charged is empty, as an account's
        if (span and d.turnover(revenue, days, null) == 0 and d.turnover(cost, days, null) == 0) return "";
        return money(d.arena, x);
    }
    if (eql(u8, id, "balance")) {
        const first = (days orelse return money(d.arena, 0)).first;
        return money(d.arena, d.turnover(revenue, null, first) - d.turnover(cost, null, first));
    }
    return "";
}

pub fn money(a: std.mem.Allocator, x: f64) Error![]const u8 {
    return a.print("{d:.2}", .{x});
}
