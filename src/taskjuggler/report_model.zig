//! A TaskJuggler report as Skein renders it (#482; read_reports.zig): what
//! it lists, its columns, which rows, in which order, over which period,
//! its texts, and the formats it is written in.

const std = @import("std");

const Tree = @import("grammar/Tree.zig");

pub const Kind = enum { task, resource, account, text, trace, ical, @"export" };

pub const Format = enum { html, csv, tjp, mspxml };

pub const Column = struct {
    /// the column ID, as written: `name`, `start`, or an attribute of the plan's own
    id: []const u8,
    /// `title`, when given
    title: ?[]const u8 = null,
    /// `celltext`: the text of a cell its expression is true for, the first that is
    celltext: []const CellText = &.{},
    /// its own period (`start`, `end`, `period`), over the report's
    start: ?i64 = null,
    end: ?i64 = null,
    /// the formats of a calendar column's titles (`timeformat1`, `timeformat2`)
    timeformat1: ?[]const u8 = null,
    timeformat2: ?[]const u8 = null,
    /// `cellcolor`, `fontcolor`, `halign`, `tooltip`: each the value of the first whose expression is true
    cellcolor: []const CellText = &.{},
    fontcolor: []const CellText = &.{},
    halign: []const CellText = &.{},
    tooltip: []const CellText = &.{},
    /// how a list column writes its items (`listtype`, `listitem`)
    listtype: ?[]const u8 = null,
    listitem: ?[]const u8 = null,
    /// `width`, in pixels
    width: ?f64 = null,
};

pub const CellText = struct { expr: *const Tree.Expr, text: []const u8 };

/// `balance COST REVENUE`: the accounts of a profit and loss, by ID
pub const Balance = struct { cost: []const u8, revenue: []const u8 };

/// A sort criterion: `tree`, or a column ID up or down
pub const Sort = struct {
    tree: bool = false,
    by: []const u8 = "",
    down: bool = false,
};

/// A report's name as the path of its files under `reports/`, its
/// extension left off; null when it would leave that directory
pub fn fileName(name: []const u8) ?[]const u8 {
    var n = name;
    for ([_][]const u8{ ".html", ".csv", ".tjp", ".tji", ".xml" }) |ext| if (std.mem.endsWith(u8, n, ext)) {
        n = n[0 .. n.len - ext.len];
    };
    if (n.len == 0 or n[0] == '/' or n[0] == '\\' or std.mem.findScalar(u8, n, ':') != null) return null;
    var it = std.mem.tokenizeAny(u8, n, "/\\");
    while (it.next()) |part| if (std.mem.eql(u8, part, "..") or std.mem.eql(u8, part, ".")) return null;
    return n;
}

/// Whether `chosen` (an export's selection) has `word`
pub fn chooses(chosen: ?[]const []const u8, word: []const u8) bool {
    const list = chosen orelse return true;
    for (list) |w| if (std.mem.eql(u8, w, word)) return true;
    return false;
}

pub const Report = struct {
    kind: Kind,
    /// its full ID: its parents' and its own, with dots
    id: []const u8,
    /// the base name of the files it is written to
    name: []const u8,
    /// the report it is in, by index in `Model.reports`
    parent: ?u32 = null,
    formats: []const Format = &.{},
    columns: []const Column = &.{},
    headline: []const u8 = "",
    caption: []const u8 = "",
    prolog: []const u8 = "",
    epilog: []const u8 = "",
    header: []const u8 = "",
    footer: []const u8 = "",
    left: []const u8 = "",
    center: []const u8 = "",
    right: []const u8 = "",
    hidetask: ?*const Tree.Expr = null,
    hideresource: ?*const Tree.Expr = null,
    rolluptask: ?*const Tree.Expr = null,
    rollupresource: ?*const Tree.Expr = null,
    hideaccount: ?*const Tree.Expr = null,
    rollupaccount: ?*const Tree.Expr = null,
    hidejournalentry: ?*const Tree.Expr = null,
    /// an iCalendar report's: no events, to-dos alone
    novevents: bool = false,
    /// an export's `definitions`, `taskattributes` and `resourceattributes`:
    /// the words chosen; null for all (`*`, the default), none for `-`
    definitions: ?[]const []const u8 = null,
    taskattributes: ?[]const []const u8 = null,
    resourceattributes: ?[]const []const u8 = null,
    sorttasks: []const Sort = &.{},
    sortresources: []const Sort = &.{},
    sortaccounts: []const Sort = &.{},
    taskroot: ?[]const u8 = null,
    resourceroot: ?[]const u8 = null,
    accountroot: ?[]const u8 = null,
    /// its own `balance`; `balance -` sets `no_balance`; else the plan's
    balance: ?Balance = null,
    no_balance: bool = false,
    /// its period, minutes from the epoch's midnight: the first, and the one after the last
    start: ?i64 = null,
    end: ?i64 = null,
    loadunit: []const u8 = "days",
    timeformat: ?[]const u8 = null,
    file: []const u8 = "",
    line: u32 = 0,
};
