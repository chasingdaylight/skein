//! What `skein check` holds work items to, before any schedule: dates that
//! agree with the duration, a fixed item with a start, a mode that is
//! `fixed` or `float`, no loop of predecessors or parents, and a length for
//! every item that others depend on.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const Graph = @import("../graph/Graph.zig");
const Report = @import("../Report.zig");
const Schema = @import("../schema/Schema.zig");
const Planning = @import("../schema/Planning.zig");
const Work = @import("Work.zig");
const accounts = @import("accounts.zig");
const amount = @import("amount.zig");
const day = @import("day.zig");

const Error = std.mem.Allocator.Error;

pub fn run(arena: std.mem.Allocator, schema: *const Schema, graph: *const Graph, calendar: *const Calendar, slot_minutes: u16, report: *Report) Error!void {
    const works = try Work.collect(arena, schema, graph);
    for (works) |*w| try own(w, calendar, report);
    for (works) |*w| try amounts(schema, w, calendar, slot_minutes, report);
    // a predecessor's finish is what the items after it are scheduled from
    var without_length: std.StringHashMapUnmanaged(void) = .empty;
    for (works) |*w| for (w.after) |id| {
        const before = Work.find(works, id) orelse continue;
        if (before.hasLength() or (try without_length.getOrPut(arena, id)).found_existing) continue;
        try report.add(before.item.file, before.item.line, 1, "{s}: '{s}' follows it, and it has no duration", .{ id, w.item.id });
    };
    for (works) |*w| {
        for (w.item.links) |link| {
            const role = (schema.linkType(link.type_name) orelse continue).planning orelse continue;
            if (role == .blocks) continue;
            const target = graph.find(link.target) orelse graph.formerly(link.target) orelse continue;
            if (Work.find(works, target.id) == null) {
                try report.add(w.item.file, if (link.line > 0) link.line else w.item.line, 1, "{s}: {s}: '{s}' is not a work item", .{ w.item.id, link.type_name, target.id });
            }
        }
    }
    try loops(arena, works, report, .after);
    try loops(arena, works, report, .parents);
}

/// The amounts of time the item writes: each must be one; a fixed span is
/// in whole days, the rest to the nearest slot, and limits in whole slots
fn amounts(schema: *const Schema, w: *const Work, calendar: *const Calendar, slot_minutes: u16, report: *Report) Error!void {
    const item = w.item;
    const roles = (schema.itemType(item.type_name) orelse return).planning orelse return;
    for ([_]Planning.Role{ .start_charge, .finish_charge }) |role| {
        const value = item.attribute(roles.attribute(role) orelse continue) orelse continue;
        if (accounts.money(value) == null) try report.add(item.file, item.line, 1, "{s}: {t}: '{s}' is no amount of money: a number, like 1250 or 1250.50", .{ item.id, role, value });
    }
    for ([_]Planning.Role{ .duration, .estimate, .remaining, .lag, .daily, .weekly }) |role| {
        const value = item.attribute(roles.attribute(role) orelse continue) orelse continue;
        const written = (if (role == .lag) amount.parseSigned(value) else amount.parse(value)) orelse {
            try report.add(item.file, item.line, 1, "{s}: {t}: '{s}' is no amount of time: " ++ amount.expected, .{ item.id, role, value });
            continue;
        };
        if (role == .duration and w.mode() == .fixed and !written.isWholeDays(calendar)) {
            try report.warn(item.file, item.line, 1, "{s}: its {t} of {s} is counted as {d} working days: a fixed item's span is in whole days", .{ item.id, role, value, written.wholeDays(calendar) });
            continue;
        }
        const clock: Clock = .{ .slot = slot_minutes };
        const hours = @abs(written.hours(calendar));
        const slots = hours * 60.0 / @as(f64, @floatFromInt(slot_minutes));
        if (@abs(slots - @round(slots)) > 1e-9) {
            const n = if (role == .daily or role == .weekly) @as(u32, @intFromFloat(@floor(slots))) else clock.nearest(hours);
            try report.warn(item.file, item.line, 1, "{s}: its {t} of {s} is counted as {d} slots of {d} minutes ([schedule] slot)", .{ item.id, role, value, n, slot_minutes });
        }
    }
}

/// The item's own values
fn own(w: *const Work, calendar: *const Calendar, report: *Report) Error!void {
    const item = w.item;
    if (w.written_mode != null and w.mode() == null) {
        try report.add(item.file, item.line, 1, "{s}: '{s}' is no scheduling mode: \"fixed\", \"float\" or \"late\"", .{ item.id, w.written_mode orelse "" });
    }
    if (w.mode() == .fixed and w.start == null) {
        try report.add(item.file, item.line, 1, "{s}: a fixed work item needs a start", .{item.id});
    }
    const start = w.start orelse return;
    const finish = w.finish orelse return;
    if (finish < start) {
        try report.add(item.file, item.line, 1, "{s}: it finishes ({s}) before it starts ({s})", .{ item.id, &day.format(finish), &day.format(start) });
        return;
    }
    const duration = (w.duration orelse return).wholeDays(calendar);
    const expected = calendar.finishOf(start, duration);
    if (expected != finish) {
        try report.add(item.file, item.line, 1, "{s}: a start of {s} and a duration of {d} working days finish on {s}, not {s}", .{ item.id, &day.format(start), duration, &day.format(expected), &day.format(finish) });
    }
}

/// Reports each loop of `field` (predecessors or parents) once, at the
/// item of the loop that comes first
fn loops(arena: std.mem.Allocator, works: []Work, report: *Report, comptime field: enum { after, parents }) Error!void {
    // 0 not seen, 1 on the path being walked, 2 done
    const state = try arena.alloc(u8, works.len);
    @memset(state, 0);
    var path: std.ArrayList(usize) = .empty;
    for (0..works.len) |i| try walk(arena, works, state, &path, i, report, field);
}

fn walk(arena: std.mem.Allocator, works: []Work, state: []u8, path: *std.ArrayList(usize), i: usize, report: *Report, comptime field: anytype) Error!void {
    if (state[i] == 2) return;
    if (state[i] == 1) {
        // the loop: from where `i` is on the path to its end, and back to `i`
        // zwanzig-disable-next-line optional-unwrap -- state 1 marks the works on the path
        const at = std.mem.findScalar(usize, path.items, i).?;
        var text: std.ArrayList(u8) = .empty;
        for (path.items[at..]) |j| try text.print(arena, "{s} -> ", .{works[j].item.id});
        try text.appendSlice(arena, works[i].item.id);
        const first = works[i].item;
        const what = if (field == .after) "predecessors" else "parents";
        // a task of the plan's file: tj3's ID for it
        const tag = if (first.task != null and field == .after) " (loop_end)" else "";
        try report.add(first.file, first.line, 1, "{s}: a loop of {s}: {s}{s}", .{ first.id, what, text.items, tag });
        return;
    }
    state[i] = 1;
    try path.append(arena, i);
    const next = if (field == .after) works[i].after else works[i].parents;
    for (next) |id| {
        const j = indexOf(works, id) orelse continue;
        try walk(arena, works, state, path, j, report, field);
    }
    _ = path.pop();
    state[i] = 2;
}

fn indexOf(works: []const Work, id: []const u8) ?usize {
    for (works, 0..) |w, i| if (std.mem.eql(u8, w.id, id)) return i;
    return null;
}
