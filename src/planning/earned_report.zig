//! Earned value as `skein schedule --baseline NAME` says it, and as JSON
//! (`--json`), and the rows of a table of it (earned.zig).

const std = @import("std");

const Json = @import("../output/Json.zig");
const day = @import("day.zig");
const earned = @import("earned.zig");

const Error = std.mem.Allocator.Error;

/// What a value is in: the currency, `money` without one, or `hours`
pub fn unitOf(r: earned.Result, currency: []const u8) []const u8 {
    if (!r.money) return "hours";
    return if (currency.len > 0) currency else "money";
}

/// The figures of a row, in the order of the table's columns
pub const columns = [_][]const u8{ "BAC", "PV", "EV", "AC", "SV", "CV", "SPI", "CPI", "EAC", "ETC", "VAC" };

/// A row's figures in the order of `columns`; null for one not known
pub fn values(f: earned.Figures) [columns.len]?f64 {
    return .{ f.bac, f.pv, f.ev, f.ac, f.sv(), f.cv(), f.spi(), f.cpi(), f.eac(), f.etc(), f.vac() };
}

/// A row's figures as text, in the order of `columns`; `-` for one not known
pub fn cells(arena: std.mem.Allocator, f: earned.Figures) Error![columns.len][]const u8 {
    var out: [columns.len][]const u8 = undefined;
    for (values(f), &out) |v, *c| c.* = if (v) |x| try arena.print("{d:.2}", .{x}) else "-";
    return out;
}

/// The plan's figures, then each milestone's and account's, a line each
pub fn text(arena: std.mem.Allocator, r: earned.Result, baseline: []const u8, currency: []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.print(arena, "skein: earned value as of {s}, against the baseline {s}, in {s}:\n", .{ &day.format(r.as_of), baseline, unitOf(r, currency) });
    for ([_]earned.Kind{ .plan, .milestone, .account }) |kind| for (r.rows) |row| {
        if (row.kind != kind) continue;
        const c = try cells(arena, row.figures);
        const name = if (kind == .plan) "the plan" else try arena.print("{t} {s}", .{ kind, row.id });
        try out.print(arena, "  {s}:", .{name});
        for (columns, c, 0..) |col, v, i| try out.print(arena, "{s} {s} {s}", .{ if (i == 0) "" else if (i == 4 or i == 6 or i == 8) ";" else ",", col, v });
        try out.append(arena, '\n');
    };
    return out.items;
}

pub fn json(arena: std.mem.Allocator, r: earned.Result, baseline: []const u8, currency: []const u8) Error![]const u8 {
    var j: Json = .{ .arena = arena };
    try j.beginObject();
    try j.key("baseline");
    try j.string(baseline);
    try j.key("as_of");
    try j.string(try arena.dupe(u8, &day.format(r.as_of)));
    try j.key("unit");
    try j.string(unitOf(r, currency));
    try j.key("rows");
    try j.beginArray();
    for (r.rows) |row| {
        try j.beginObject();
        try j.key("kind");
        try j.string(@tagName(row.kind));
        if (row.kind != .plan) {
            try j.key("id");
            try j.string(row.id);
        }
        for (columns, values(row.figures)) |col, v| if (v) |x| {
            try j.key(try std.ascii.allocLowerString(arena, col));
            try j.hundredths(x);
        };
        try j.endObject();
    }
    try j.endArray();
    try j.endObject();
    return j.finish();
}
