//! Earned value a document asks for (#462), against a baseline (a scenario
//! of the plan, or a baseline's tag), as of the plan's day, else today:
//!
//!     ```skein
//!     earned-value BASELINE [tasks]
//!     ```
//!
//! The S-curve of the planned value, the earned value and the actual cost
//! up to that day, as a Mermaid `xychart`, then a table of the plan, its
//! milestones and accounts (and its tasks, with `tasks`).

// cspell:ignore xychart
const std = @import("std");

const Clock = @import("../planning/Clock.zig");
const day = @import("../planning/day.zig");
const earned = @import("../planning/earned.zig");
const earned_curve = @import("../planning/earned_curve.zig");
const earned_report = @import("../planning/earned_report.zig");
const generated = @import("generated.zig");

const Error = generated.Error;

pub fn render(ctx: generated.Context, args: []const []const u8) Error![]const u8 {
    const a = ctx.arena;
    const plan = ctx.planning orelse return a.print("> **skein:** the plan is not drawn here\n", .{});
    if (args.len == 0) return a.print("> **skein:** earned-value needs a baseline: earned-value BASELINE\n", .{});
    const name = args[0];
    var tasks = false;
    for (args[1..]) |word| {
        if (std.mem.eql(u8, word, "tasks")) tasks = true else return a.print("> **skein:** earned-value takes a baseline and tasks, not '{s}'\n", .{word});
    }
    const base = try plan.base(plan.baseline_ctx, name) orelse return a.print("> **skein:** '{s}' is no baseline: neither a scenario of the plan nor a tag with a stored schedule\n", .{name});
    const clock: Clock = .{ .slot = @intFromFloat(@round(plan.slot_hours * 60)) };
    const spent = try earned.spentOf(a, plan.works, plan.spent, clock, plan.calendar);
    const in: earned.Input = .{ .works = plan.works, .base = base, .spent = spent, .people = plan.people, .calendar = plan.calendar, .as_of = plan.as_of orelse plan.today };
    const result = try earned.compute(a, in);
    const unit = earned_report.unitOf(result, plan.currency);

    var out: std.ArrayList(u8) = .empty;
    const on = try earned_curve.days(a, base, in.as_of);
    if (on.len > 0) {
        const points = try earned_curve.curve(a, in, plan.entries, on);
        var top: f64 = 1;
        for (points) |p| top = @max(top, @max(p.pv, @max(p.ev, p.ac)));
        try out.print(a, "```mermaid\nxychart-beta\n  title \"Earned value against {s}\"\n  x-axis [", .{name});
        for (points, 0..) |p, i| try out.print(a, "{s}\"{s}\"", .{ if (i > 0) ", " else "", (&day.format(p.on))[5..] });
        try out.print(a, "]\n  y-axis \"{s}\" 0 --> {d:.0}\n", .{ unit, @ceil(top) });
        for ([_]enum { pv, ev, ac }{ .pv, .ev, .ac }) |which| {
            try out.appendSlice(a, "  line [");
            for (points, 0..) |p, i| try out.print(a, "{s}{d:.2}", .{ if (i > 0) ", " else "", switch (which) {
                .pv => p.pv,
                .ev => p.ev,
                .ac => p.ac,
            } });
            try out.appendSlice(a, "]\n");
        }
        try out.appendSlice(a, "```\n\nThe lines are the planned value, the earned value and the actual cost, before each day.\n\n");
    }
    try out.print(a, "Earned value as of {s}, against the baseline {s}, in {s}.\n\n| |", .{ &day.format(in.as_of), name, unit });
    for (earned_report.columns) |c| try out.print(a, " {s} |", .{c});
    try out.appendSlice(a, "\n| --- |");
    for (earned_report.columns) |_| try out.appendSlice(a, " ---: |");
    try out.append(a, '\n');
    for ([_]earned.Kind{ .plan, .milestone, .account, .task }) |kind| for (result.rows) |row| {
        if (row.kind != kind or (kind == .task and !tasks)) continue;
        const label = if (kind == .plan) "The plan" else try a.print("{t} `{s}`", .{ kind, row.id });
        try out.print(a, "| {s} |", .{label});
        for (try earned_report.cells(a, row.figures)) |c| try out.print(a, " {s} |", .{c});
        try out.append(a, '\n');
    };
    return out.items;
}
