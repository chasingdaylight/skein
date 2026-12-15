//! `skein schedule`: computes the schedule of the work items and writes it
//! to `.skein/schedule.toml` (and the formats `[schedule] also` names),
//! and writes `float` into the float items that name no mode, so that from
//! then on every item gives its mode. A plan's other active scenarios are
//! scheduled and stored beside its first (#481).

const std = @import("std");
const file_reads = @import("../files.zig");
const Io = std.Io;

const Project = @import("../Project.zig");
const Resources = @import("../planning/Resources.zig");
const Workspace = @import("Workspace.zig");
const attribute = @import("../edit/attribute.zig");
const approve = @import("approve.zig");
const cli = @import("../cli.zig");
const config_key = @import("../edit/config_key.zig");
const day = @import("../planning/day.zig");
const Clock = @import("../planning/Clock.zig");
const Time = @import("../planning/Time.zig");
const Work = @import("../planning/Work.zig");
const baseline_schedule = @import("../planning/baseline_schedule.zig");
const earned = @import("../planning/earned.zig");
const earned_report = @import("../planning/earned_report.zig");
const planning_forge = @import("../planning/forge.zig");
const tracking = @import("../planning/tracking.zig");
const schedule = @import("../planning/schedule.zig");
const scenario_schedules = @import("../planning/scenario_schedules.zig");
const stored = @import("../planning/stored.zig");

pub fn run(arena: std.mem.Allocator, io: Io, options: cli.Schedule) !Workspace.Outcome {
    var ws = switch (try Workspace.open(arena, io, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    if (!ws.items_read) return ws.problems();
    var set_day: ?[]const u8 = null;
    if (options.as_of != null or options.today) {
        const date = if (options.as_of) |text| approve.parseDate(text) orelse return .{ .text = try arena.print("skein: '{s}' is no date; write it like 2027-03-01\n", .{text}), .status = .misuse } else approve.today(io);
        const text = try arena.print("{d:0>4}-{d:0>2}-{d:0>2}", .{ date.year, date.month, date.day });
        // a date in the configuration, so that the same files give the same schedule
        const config = try file_reads.readOrEmpty(arena, io, ws.root, Project.config_file, .limited(1 << 24));
        try ws.root.writeFile(io, .{ .sub_path = Project.config_file, .data = try config_key.set(arena, config, "schedule", "as_of", text) });
        ws.project.schedule_as_of = day.fromCivil(date.year, date.month, date.day);
        set_day = text;
    }
    const before = ws.report.problems.items.len;
    const resources = try Resources.of(arena, io, &ws, &ws.report);
    if (ws.report.problems.items.len > before) return ws.problems();
    const all: *const Resources = if (resources) |*r| r else &Resources.none;

    const works = (try planning_forge.collect(arena, io, ws.root, &ws.project, &ws.graph, options.common.offline)).works;
    if (works.len == 0) return .{ .text = try arena.print("skein: there are no work items: no item type has [planning]\n", .{}), .status = .misuse };
    const entries = try schedule.compute(arena, works, all, try tracking.settings(arena, io, ws.root, &ws.project));
    const others = try scenario_schedules.others(arena, io, ws.root, &ws.project, &ws.graph, options.common.offline);
    const first = if (ws.graph.plan) |*p| p.model.scenario else "";

    var out: std.ArrayList(u8) = .empty;
    // the mode, where the type has one and the item names none; a plan's tasks say theirs
    var marked: usize = 0;
    var by_hand: std.ArrayList([]const u8) = .empty;
    for (if (ws.graph.plan == null) entries else entries[0..0]) |*e| {
        // another repository's work is written by its own `skein schedule`
        if (e.work.repo != null) continue;
        if (e.mode != .float or e.work.written_mode != null) continue;
        const item = e.work.item;
        const t = ws.project.schema.itemType(item.type_name) orelse continue;
        const planning = t.planning orelse continue;
        const key = planning.attribute(.mode) orelse continue;
        if (ws.project.readOnlySource(item.file) != null) continue;
        const text = try ws.root.readFileAlloc(io, item.file, arena, .limited(1 << 26));
        const edited = (if (item.in_document) try attribute.marker(arena, text, item.line, key, "float") else try attribute.frontMatter(arena, text, key, "\"float\"")) orelse {
            try by_hand.append(arena, item.id);
            continue;
        };
        try ws.root.writeFile(io, .{ .sub_path = item.file, .data = edited });
        marked += 1;
    }

    try ws.root.writeFile(io, .{ .sub_path = stored.toml_file, .data = try stored.toml(arena, entries, others) });
    var files: std.ArrayList([]const u8) = .empty;
    try files.append(arena, stored.toml_file);
    for (ws.project.schedule_also) |format| {
        const data = try stored.also(arena, format, entries, others, first, all);
        try ws.root.writeFile(io, .{ .sub_path = stored.fileOf(format), .data = data });
        try files.append(arena, stored.fileOf(format));
    }

    var critical: usize = 0;
    var unscheduled: usize = 0;
    var short: usize = 0;
    for (entries) |*e| {
        if (e.critical()) critical += 1;
        if (e.source == .unscheduled) unscheduled += 1;
        if (e.short() and !e.stuck) short += 1;
    }
    try out.print(arena, "skein: {d} work items scheduled, {d} on the critical path", .{ entries.len - unscheduled, critical });
    if (unscheduled > 0) try out.print(arena, "; {d} cannot be scheduled", .{unscheduled});
    if (short > 0) try out.print(arena, "; {d} without the hours asked", .{short});
    if (others.len > 0) {
        var ids: std.ArrayList([]const u8) = .empty;
        for (others) |s| try ids.append(arena, s.id);
        try out.print(arena, "; and the scenario{s} {s}", .{ if (others.len == 1) "" else "s", try std.mem.join(arena, ", ", ids.items) });
    }
    try out.print(arena, "; wrote {s}\n", .{try std.mem.join(arena, ", ", files.items)});
    if (options.baseline orelse ws.project.schedule_baseline) |name| {
        const result = try earnedOf(arena, io, &ws, works, all, name, options.common.offline) orelse return noBaseline(arena, name);
        if (options.json) return .{ .text = try earned_report.json(arena, result, name, all.currency) };
        try out.appendSlice(arena, try earned_report.text(arena, result, name, all.currency));
    } else if (options.json) return .{ .text = "skein: --json gives earned value, which takes a baseline: --baseline NAME or [schedule] baseline\n", .status = .misuse };
    if (set_day) |d| try out.print(arena, "skein: the plan is as of {s} ([schedule] as_of in {s})\n", .{ d, Project.config_file });
    if (marked > 0) try out.print(arena, "skein: wrote the mode float into {d} items that named none\n", .{marked});
    if (by_hand.items.len > 0) try out.print(arena, "skein: write the mode float by hand into {s}\n", .{try std.mem.join(arena, ", ", by_hand.items)});
    return .{ .text = out.items };
}

/// Earned value against the baseline `name` as of the plan's day, else
/// today; null when there is no such baseline
pub fn earnedOf(arena: std.mem.Allocator, io: Io, ws: *Workspace, works: []const Work, all: *const Resources, name: []const u8, offline: bool) !?earned.Result {
    const as_of = ws.project.schedule_as_of orelse if (ws.project.schedule_now) |m| Clock.dayOf(m) else todayOf(io);
    const base = try baseline_schedule.load(arena, io, ws.root, &ws.project, &ws.graph, offline, name) orelse return null;
    const logged = (try Time.load(arena, io, ws.root, &ws.report)).all.items;
    const spent = try earned.spentOf(arena, works, logged, .{ .slot = ws.project.schedule_slot }, &all.calendar);
    return try earned.compute(arena, .{ .works = works, .base = base, .spent = spent, .people = all.people, .calendar = &all.calendar, .as_of = as_of });
}

pub fn noBaseline(arena: std.mem.Allocator, name: []const u8) !Workspace.Outcome {
    return .{ .text = try arena.print("skein: '{s}' is no baseline: neither a scenario of the plan nor a tag with a stored schedule\n", .{name}), .status = .misuse };
}

/// Today, as a day of the plan
fn todayOf(io: Io) day.Day {
    const t = approve.today(io);
    return day.fromCivil(t.year, t.month, t.day);
}
