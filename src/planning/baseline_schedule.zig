//! The schedule of a baseline: a scenario of the plan (#481), scheduled,
//! or the schedule stored at a baseline's tag (`skein baseline`), each task
//! with its days and the hours and cost booked to it.

const std = @import("std");
const Io = std.Io;

const Graph = @import("../graph/Graph.zig");
const Project = @import("../Project.zig");
const day = @import("day.zig");
const earned = @import("earned.zig");
const git = @import("../git.zig");
const scenario_schedules = @import("scenario_schedules.zig");
const schedule = @import("schedule.zig");
const stored = @import("stored.zig");
const toml = @import("../toml.zig");

const Base = earned.Base;
const Error = std.mem.Allocator.Error;

/// The baseline `name`: the plan's scenario of that ID, else the tag of
/// that name; null when there is neither, or the tag holds no schedule
pub fn load(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *const Project, graph: *const Graph, offline: bool, name: []const u8) !?[]const Base {
    if (try scenario_schedules.one(arena, io, root, project, graph, offline, name)) |s| return try ofEntries(arena, s.entries);
    // a name git could take for an option is no tag
    if (name.len == 0 or name[0] == '-') return null;
    const text = try git.output(arena, io, root, &.{ "show", try arena.print("refs/tags/{s}:{s}", .{ name, stored.toml_file }) }) orelse return null;
    return ofStored(arena, text);
}

/// The tasks of a schedule that have dates
pub fn ofEntries(arena: std.mem.Allocator, entries: []const schedule.Entry) Error![]const Base {
    var out: std.ArrayList(Base) = .empty;
    for (entries) |e| {
        const start = e.start orelse continue;
        const finish = e.finish orelse continue;
        try out.append(arena, .{ .id = e.work.id, .start = start, .finish = finish, .hours = e.hours, .cost = e.cost });
    }
    return out.items;
}

/// The tasks of a stored schedule's text (stored.zig) that have dates;
/// null when it is no schedule
pub fn ofStored(arena: std.mem.Allocator, text: []const u8) Error!?[]const Base {
    var diag: toml.Diagnostic = .{};
    const root = toml.parse(arena, text, &diag) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
    const items = root.get("items") orelse return null;
    if (items != .table) return null;
    var out: std.ArrayList(Base) = .empty;
    for (items.table.keys(), items.table.values()) |id, t| {
        if (t != .table) continue;
        const start = dateOf(t.table.get("start")) orelse continue;
        const finish = dateOf(t.table.get("finish")) orelse continue;
        try out.append(arena, .{ .id = id, .start = start, .finish = finish, .hours = number(t.table.get("hours")) orelse 0, .cost = number(t.table.get("cost")) });
    }
    return out.items;
}

fn dateOf(v: ?toml.Value) ?day.Day {
    const value = v orelse return null;
    if (value != .datetime) return null;
    const d = value.datetime.date orelse return null;
    return day.fromCivil(d.year, d.month, d.day);
}

fn number(v: ?toml.Value) ?f64 {
    return switch (v orelse return null) {
        .integer => |i| @floatFromInt(i),
        .float => |f| f,
        else => null,
    };
}
