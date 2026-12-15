//! `skein time ITEM HOURS` where the plan is a TaskJuggler file (#478):
//! the hours are a `booking` of the person's resource to the item's task,
//! written into `.skein/bookings.tji`, which the plan includes (#479).
//! They fill the person's working hours that day from the first, after
//! what is booked of them already, an interval for each span worked.

const std = @import("std");
const file_reads = @import("../files.zig");
const Io = std.Io;

const Graph = @import("../graph/Graph.zig");
const Model = @import("../taskjuggler/Model.zig");
const Time = @import("../planning/Time.zig");
const Work = @import("../planning/Work.zig");
const day = @import("../planning/day.zig");

const Error = std.mem.Allocator.Error;

/// The file of bookings, beside `.skein/resources.tji`: Skein's plan records in one place
pub const bookings_file = ".skein/bookings.tji";

pub const Logged = union(enum) {
    refused: []const u8,
    wrote: struct { file: []const u8, line: []const u8 },
};

/// Books `hours` of the person `by` (a resource's login or ID) to the task
/// at `task` of the plan on `on`
pub fn log(io: Io, arena: std.mem.Allocator, root: Io.Dir, plan: *const Graph.Plan, task: u32, by: []const u8, on: day.Day, hours: f64, note: ?[]const u8) !Logged {
    const m = &plan.model;
    const r = resourceOf(m, by) orelse return .{ .refused = try arena.print("'{s}' is no resource of the plan {s} (its ID, or its Login)", .{ by, plan.file }) };
    const t = &m.tasks[task];
    const intervals = try fill(arena, m, r, on, @intFromFloat(@round(hours * 60))) orelse
        return .{ .refused = try arena.print("{s} has no working hours left on {s} for {d} hours", .{ r.id, &day.format(on), hours }) };
    var line: std.ArrayList(u8) = .empty;
    if (note) |n| try line.print(arena, "# {s}\n", .{n});
    try line.print(arena, "supplement task {s} {{ booking {s} {s} }}\n", .{ t.id, r.id, intervals });

    const file = bookings_file;
    const before = try file_reads.readOrEmpty(io, arena, root, file, .limited(1 << 26));
    const sep = if (before.len > 0 and before[before.len - 1] != '\n') "\n" else "";
    try root.createDirPath(io, ".skein");
    try root.writeFile(io, .{ .sub_path = file, .data = try std.mem.concat(arena, u8, &.{ before, sep, line.items }) });
    try include(io, arena, root, plan.file);
    return .{ .wrote = .{ .file = file, .line = line.items } };
}

/// Adds `include ".skein/bookings.tji"` at the end of the plan, where it
/// has none: the path from the plan's folder
fn include(io: Io, arena: std.mem.Allocator, root: Io.Dir, plan_file: []const u8) !void {
    const text = try root.readFileAlloc(io, plan_file, arena, .limited(1 << 26));
    const statement = try arena.print("include \"{s}\"", .{try fromPlan(arena, plan_file, bookings_file)});
    if (std.mem.find(u8, text, statement) != null) return;
    const crlf = if (std.mem.findScalar(u8, text, '\n')) |i| i > 0 and text[i - 1] == '\r' else false;
    const nl = if (crlf) "\r\n" else "\n";
    const sep = if (text.len > 0 and text[text.len - 1] != '\n') nl else "";
    try root.writeFile(io, .{ .sub_path = plan_file, .data = try std.mem.concat(arena, u8, &.{ text, sep, statement, nl }) });
}

/// `path`, from the project's root, as the plan at `plan_file` names it:
/// from its folder
pub fn fromPlan(arena: std.mem.Allocator, plan_file: []const u8, path: []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    if (Io.Dir.path.dirnamePosix(plan_file)) |d| {
        var parts = std.mem.splitScalar(u8, d, '/');
        while (parts.next()) |part| if (part.len > 0 and !std.mem.eql(u8, part, ".")) try out.appendSlice(arena, "../");
    }
    try out.appendSlice(arena, path);
    return out.items;
}

/// The resource whose login or ID is `by`
fn resourceOf(m: *const Model, by: []const u8) ?*const Model.Resource {
    for (m.resources) |*r| if (std.mem.eql(u8, m.handle(r.id), by) or std.mem.eql(u8, r.id, by)) return r;
    return null;
}

/// The intervals of `minutes` of `r`'s working hours on `d`, from the
/// first not booked: `2027-03-01-09:00 +3h, 2027-03-01-13:00 +1h`; null
/// when the day has too few
fn fill(arena: std.mem.Allocator, m: *const Model, r: *const Model.Resource, d: day.Day, minutes: u32) Error!?[]const u8 {
    const week = r.week orelse m.week;
    const start: i64 = @as(i64, d) * 24 * 60;
    var out: std.ArrayList(u8) = .empty;
    var left: i64 = minutes;
    for (week.days[day.weekday(d)]) |s| {
        var at = start + s.from;
        const end = start + s.to;
        while (left > 0 and at < end) {
            if (bookedAt(m, r.id, at)) |until| {
                at = until;
                continue;
            }
            const free_to = @min(end, nextBooked(m, r.id, at, end));
            const take = @min(left, free_to - at);
            if (out.items.len > 0) try out.appendSlice(arena, ", ");
            const minute: u32 = @intCast(@mod(at, 1440));
            try out.print(arena, "{s}-{d:0>2}:{d:0>2} ", .{ &day.format(d), minute / 60, minute % 60 });
            if (@mod(take, 60) == 0) try out.print(arena, "+{d}h", .{@divExact(take, 60)}) else try out.print(arena, "+{d}min", .{take});
            at += take;
            left -= take;
        }
    }
    return if (left > 0) null else out.items;
}

/// The end of a booking of the resource `id` that `at` is in
fn bookedAt(m: *const Model, id: []const u8, at: i64) ?i64 {
    for (m.tasks) |t| for (t.bookings) |b| {
        if (std.mem.eql(u8, b.resource, id) and at >= b.from and at < b.to) return b.to;
    };
    return null;
}

/// The start of the first booking of the resource `id` after `at`, before `end`
fn nextBooked(m: *const Model, id: []const u8, at: i64, end: i64) i64 {
    var first = end;
    for (m.tasks) |t| for (t.bookings) |b| {
        if (std.mem.eql(u8, b.resource, id) and b.from > at and b.from < first) first = b.from;
    };
    return first;
}

/// The plan's bookings as time logged, for the summary of `skein time`
pub fn logged(arena: std.mem.Allocator, works: []const Work) Error![]const Time.Entry {
    var out: std.ArrayList(Time.Entry) = .empty;
    for (works) |w| for (w.bookings) |b| {
        const d: day.Day = @intCast(@divFloor(b.from, 24 * 60));
        try out.append(arena, .{ .item = w.item.id, .by = b.handle, .on = try arena.dupe(u8, &day.format(d)), .hours = @as(f64, @floatFromInt(b.to - b.from)) / 60, .file = b.file });
    };
    return out.items;
}
