//! `skein cost`: what the plan costs and brings in, per account of
//! `.skein/resources.toml`, month by month (planning/cost.zig).

const std = @import("std");
const Io = std.Io;

const Json = @import("../output/Json.zig");
const Resources = @import("../planning/Resources.zig");
const Workspace = @import("Workspace.zig");
const cli = @import("../cli.zig");
const cost = @import("../planning/cost.zig");
const day = @import("../planning/day.zig");
const planning_forge = @import("../planning/forge.zig");
const schedule = @import("../planning/schedule.zig");
const tracking = @import("../planning/tracking.zig");

pub fn run(io: Io, arena: std.mem.Allocator, options: cli.Load) !Workspace.Outcome {
    var ws = switch (try Workspace.open(io, arena, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    if (!ws.items_read) return ws.problems();
    const before = ws.report.problems.items.len;
    const resources = try Resources.of(io, arena, &ws, &ws.report) orelse return .{
        .text = try arena.print("skein: the project has no {s}, which gives the rates and the accounts\n", .{Resources.file}),
        .status = .misuse,
    };
    if (ws.report.problems.items.len > before) return ws.problems();
    const works = (try planning_forge.collect(io, arena, ws.root, &ws.project, &ws.graph, options.common.offline)).works;
    const plan = try schedule.plan(arena, works, &resources, try tracking.settings(io, arena, ws.root, &ws.project));
    const rows = try cost.compute(arena, works, plan, &resources);
    return .{ .text = if (options.json) try json(arena, rows, resources.currency) else try text(arena, rows, resources.currency) };
}

fn month(first: day.Day) [7]u8 {
    return day.format(first)[0..7].*;
}

fn json(arena: std.mem.Allocator, rows: []const cost.Row, currency: []const u8) ![]const u8 {
    var j: Json = .{ .arena = arena };
    try j.beginObject();
    try j.key("currency");
    try j.string(currency);
    try j.key("accounts");
    try j.beginArray();
    for (rows) |r| {
        try j.beginObject();
        try j.key("account");
        try j.optional(if (r.account) |a| a.key else null);
        try j.key("parent");
        try j.optional(if (r.account) |a| a.parent else null);
        try j.key("cost");
        try j.hundredths(r.cost);
        try j.key("revenue");
        try j.hundredths(r.revenue);
        try j.key("months");
        try j.beginArray();
        for (r.months) |m| {
            try j.beginObject();
            try j.key("month");
            try j.string(try arena.dupe(u8, &month(m.first)));
            try j.key("cost");
            try j.hundredths(m.cost);
            try j.key("revenue");
            try j.hundredths(m.revenue);
            try j.endObject();
        }
        try j.endArray();
        try j.endObject();
    }
    try j.endArray();
    try j.endObject();
    return j.finish();
}

fn text(arena: std.mem.Allocator, rows: []const cost.Row, currency: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var all_cost: f64 = 0;
    var all_revenue: f64 = 0;
    for (rows, 0..) |r, i| {
        if (i > 0) try out.append(arena, '\n');
        const indent = try arena.alloc(u8, 2 * r.depth);
        @memset(indent, ' ');
        if (r.account) |a| {
            try out.print(arena, "{s}{s}", .{ indent, a.key });
            if (a.name.len > 0) try out.print(arena, " ({s})", .{a.name});
            try out.append(arena, '\n');
            if (r.depth == 0) {
                all_cost += r.cost;
                all_revenue += r.revenue;
            }
        } else {
            try out.appendSlice(arena, "no account\n");
            all_cost += r.cost;
            all_revenue += r.revenue;
        }
        if (r.months.len == 0) try out.print(arena, "{s}  nothing charged\n", .{indent});
        for (r.months) |m| try line(arena, &out, indent, &month(m.first), m.cost, m.revenue, currency);
        if (r.months.len > 1) try line(arena, &out, indent, "in all ", r.cost, r.revenue, currency);
    }
    if (rows.len == 0) return "Nothing is charged: no one booked has a rate, and no work has a charge.\n";
    try out.print(arena, "\nIn all: cost {s}, revenue {s}, balance {s}\n", .{ try cost.format(arena, all_cost, currency), try cost.format(arena, all_revenue, currency), try cost.format(arena, all_revenue - all_cost, currency) });
    return out.items;
}

fn line(arena: std.mem.Allocator, out: *std.ArrayList(u8), indent: []const u8, label: []const u8, c: f64, revenue: f64, currency: []const u8) !void {
    try out.print(arena, "{s}  {s}  cost {s}", .{ indent, label, try cost.format(arena, c, currency) });
    if (revenue != 0) try out.print(arena, ", revenue {s}", .{try cost.format(arena, revenue, currency)});
    try out.append(arena, '\n');
}
