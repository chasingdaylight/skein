//! The stored schedule: `.skein/schedule.toml`, which skein writes and the
//! project commits, the one source of the schedule offline; and, beside it
//! when the configuration asks (`[schedule] also`), the same as JSON and
//! CSV for tools that read those, and the plan as a workbook (#463). skein
//! reads only the TOML. The plan's
//! first scenario is the schedule; each other active one is beside it
//! (#481): `[scenarios.ID.items."X"]`, `"scenarios": {"ID": {"items": ...}}`,
//! and a column `scenario`.

const std = @import("std");

const Json = @import("../output/Json.zig");
const Project = @import("../Project.zig");
const Resources = @import("Resources.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");
const scenario_schedules = @import("scenario_schedules.zig");
const workbook = @import("workbook.zig");

pub const Others = []const scenario_schedules.Scenario;

const Error = std.mem.Allocator.Error;

pub const toml_file = Project.dir_name ++ "/schedule.toml";

/// The files of the formats `also` names, besides the TOML
pub fn fileOf(format: []const u8) []const u8 {
    if (std.mem.eql(u8, format, "json")) return Project.dir_name ++ "/schedule.json";
    if (std.mem.eql(u8, format, "xlsx")) return Project.dir_name ++ "/schedule.xlsx";
    return Project.dir_name ++ "/schedule.csv";
}

/// The schedule in a format `also` names
pub fn also(arena: std.mem.Allocator, format: []const u8, entries: []const schedule.Entry, others: Others, first: []const u8, resources: *const Resources) ![]const u8 {
    if (std.mem.eql(u8, format, "json")) return json(arena, entries, others);
    if (std.mem.eql(u8, format, "xlsx")) return workbook.write(arena, .{ .entries = entries, .resources = resources });
    return csv(arena, entries, others, first);
}

pub fn toml(arena: std.mem.Allocator, entries: []const schedule.Entry, others: Others) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "# The schedule of the work items, written by 'skein schedule'; not to be\n# edited. 'skein check' reports when it is not the one the items give.\n");
    try tomlItems(arena, &out, "", entries);
    for (others) |s| try tomlItems(arena, &out, try arena.print("scenarios.{s}.", .{s.id}), s.entries);
    return out.items;
}

fn tomlItems(arena: std.mem.Allocator, out: *std.ArrayList(u8), prefix: []const u8, entries: []const schedule.Entry) Error!void {
    for (entries) |e| {
        try out.print(arena, "\n[{s}items.\"{s}\"]\n", .{ prefix, e.work.id });
        var t: [5]u8 = undefined;
        if (e.start) |s| try out.print(arena, "start = {s}\n", .{&day.format(s)});
        if (e.start_minute) |m| try out.print(arena, "start_time = \"{s}\"\n", .{schedule.timeText(&t, m)});
        if (e.finish) |f| try out.print(arena, "finish = {s}\n", .{&day.format(f)});
        if (e.end_minute) |m| try out.print(arena, "end_time = \"{s}\"\n", .{schedule.timeText(&t, m)});
        try out.print(arena, "mode = \"{t}\"\nsource = \"{t}\"\n", .{ e.mode, e.source });
        if (e.slack) |s| try out.print(arena, "slack = {d}\ncritical = {}\n", .{ s, e.critical() });
        // what its people are booked, where it has people who are listed
        if (e.wanted > 0 or e.hours > 0) {
            try out.print(arena, "hours = {d:.1}\n", .{e.hours});
            if (e.short()) try out.print(arena, "wanted = {d:.1}\n", .{e.wanted});
        }
        if (e.logged > 0) try out.print(arena, "logged = {d:.1}\n", .{e.logged});
        if (e.cost) |c| try out.print(arena, "cost = {d:.2}\n", .{c});
        if (e.criticalness > 0) try out.print(arena, "criticalness = {d:.2}\n", .{e.criticalness});
        if (e.booked.len > 0) {
            try out.appendSlice(arena, "booked = {");
            for (e.booked, 0..) |b, i| try out.print(arena, "{s} \"{s}\" = {d:.1}", .{ if (i > 0) "," else "", b.handle, b.hours });
            try out.appendSlice(arena, " }\n");
        }
    }
}

pub fn json(arena: std.mem.Allocator, entries: []const schedule.Entry, others: Others) Error![]const u8 {
    var j: Json = .{ .arena = arena };
    try j.beginObject();
    try jsonItems(arena, &j, entries);
    if (others.len > 0) {
        try j.key("scenarios");
        try j.beginObject();
        for (others) |s| {
            try j.key(s.id);
            try j.beginObject();
            try jsonItems(arena, &j, s.entries);
            try j.endObject();
        }
        try j.endObject();
    }
    try j.endObject();
    return j.finish();
}

fn jsonItems(arena: std.mem.Allocator, j: *Json, entries: []const schedule.Entry) Error!void {
    try j.key("items");
    try j.beginArray();
    for (entries) |e| {
        try j.beginObject();
        try j.key("id");
        try j.string(e.work.id);
        try j.key("start");
        try j.optional(if (e.start) |s| try arena.dupe(u8, &day.format(s)) else null);
        try j.key("finish");
        try j.optional(if (e.finish) |f| try arena.dupe(u8, &day.format(f)) else null);
        var t: [5]u8 = undefined;
        if (e.start_minute) |m| {
            try j.key("start_time");
            try j.string(try arena.dupe(u8, schedule.timeText(&t, m)));
        }
        if (e.end_minute) |m| {
            try j.key("end_time");
            try j.string(try arena.dupe(u8, schedule.timeText(&t, m)));
        }
        try j.key("mode");
        try j.string(@tagName(e.mode));
        try j.key("source");
        try j.string(@tagName(e.source));
        if (e.slack) |s| {
            try j.key("slack");
            try j.integer(s);
            try j.key("critical");
            try j.boolean(e.critical());
        }
        if (e.wanted > 0 or e.hours > 0) {
            try j.key("hours");
            try j.tenths(e.hours);
            try j.key("wanted");
            try j.tenths(e.wanted);
        }
        if (e.logged > 0) {
            try j.key("logged");
            try j.tenths(e.logged);
        }
        if (e.cost) |c| {
            try j.key("cost");
            try j.hundredths(c);
        }
        if (e.booked.len > 0) {
            try j.key("booked");
            try j.beginObject();
            for (e.booked) |b| {
                try j.key(b.handle);
                try j.tenths(b.hours);
            }
            try j.endObject();
        }
        try j.endObject();
    }
    try j.endArray();
}

pub fn csv(arena: std.mem.Allocator, entries: []const schedule.Entry, others: Others, first: []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "id,start,finish,mode,source,slack,critical,hours,wanted,cost,start_time,end_time");
    // the scenario of each row, where there is more than one
    try out.appendSlice(arena, if (others.len > 0) ",scenario\n" else "\n");
    try csvRows(arena, &out, entries, if (others.len > 0) first else null);
    for (others) |s| try csvRows(arena, &out, s.entries, s.id);
    return out.items;
}

fn csvRows(arena: std.mem.Allocator, out: *std.ArrayList(u8), entries: []const schedule.Entry, scenario: ?[]const u8) Error!void {
    for (entries) |e| {
        // IDs have no commas or quotes
        try out.print(arena, "{s},", .{e.work.id});
        if (e.start) |s| try out.appendSlice(arena, &day.format(s));
        try out.append(arena, ',');
        if (e.finish) |f| try out.appendSlice(arena, &day.format(f));
        try out.print(arena, ",{t},{t},", .{ e.mode, e.source });
        if (e.slack) |s| try out.print(arena, "{d},{}", .{ s, e.critical() }) else try out.append(arena, ',');
        if (e.wanted > 0 or e.hours > 0) try out.print(arena, ",{d:.1},{d:.1}", .{ e.hours, e.wanted }) else try out.appendSlice(arena, ",,");
        try out.append(arena, ',');
        if (e.cost) |c| try out.print(arena, "{d:.2}", .{c});
        var t: [5]u8 = undefined;
        try out.append(arena, ',');
        if (e.start_minute) |m| try out.appendSlice(arena, schedule.timeText(&t, m));
        try out.append(arena, ',');
        if (e.end_minute) |m| try out.appendSlice(arena, schedule.timeText(&t, m));
        if (scenario) |id| try out.print(arena, ",{s}", .{id});
        try out.append(arena, '\n');
    }
}
