//! TaskJuggler's time sheets (#482): a resource's `work` on its tasks in the
//! sheet's period, read as bookings, unless the resource has bookings in
//! that period already, as the manual says. Skein's own rules until #457
//! says what tj3 does: the work is booked in the resource's working hours
//! of the period (its own week, else the project's; not its shifts'), from
//! the start, the tasks by `priority` (500 where none is given), the
//! greater first, then as written; `%` is a share of those hours and `d`
//! the plan's working day; in the scenario `trackingscenario` names and
//! those under it, else the first.

const std = @import("std");

const Model = @import("Model.zig");
const Tree = @import("grammar/Tree.zig");
const day = @import("../planning/day.zig");
const read = @import("read.zig");
const values = @import("values.zig");

const Error = std.mem.Allocator.Error;
const eql = values.eql;
const Reader = read.Reader;

const Moments = values.Moments;

/// A task of the sheet and the hours worked on it
const Worked = struct { task: []const u8, hours: f64, priority: f64, node: *const Tree.Node };

/// The bookings the time sheet `n` gives, put with the others of `r`
pub fn timesheet(r: *Reader, n: *const Tree.Node) Error!void {
    const who = n.values[0].token.text;
    const period = values.momentsOf(n.values[1]) orelse return;
    const res = for (r.resources.items) |*x| {
        if (eql(x.id, who)) break x;
    } else return;
    const spans = try working(r, res, period);
    var free: f64 = 0;
    for (spans) |s| free += @as(f64, @floatFromInt(s.to - s.from)) / 60;

    var worked: std.ArrayList(Worked) = .empty;
    var total: f64 = 0;
    if (n.values[2] == .block) for (n.values[2].block) |*t| {
        const k = t.keyword.word;
        if (eql(k, "newtask")) {
            try r.skip(t.token, "tasks asked for in time sheets (newtask)");
            continue;
        }
        if (eql(k, "shift")) try r.skip(t.token, "a time sheet's shift");
        if (!eql(k, "task") or t.values.len < 2 or t.values[1] != .block) continue;
        var w: Worked = .{ .task = t.values[0].token.text, .hours = 0, .priority = 500, .node = t };
        if (r.plan.find(.task, w.task) == null) {
            try r.note(t, "skein_sheet_task", "the time sheet of {s} names no task '{s}'", .{ who, w.task });
            continue;
        }
        for (t.values[1].block) |*x| {
            const a = x.keyword.word;
            if (eql(a, "work")) {
                const amount = values.amount(x.values[0]) orelse continue;
                w.hours = if (eql(amount.unit, "%")) free * amount.number / 100 else values.hoursOf(x.values[0], r.model.hours_a_day) orelse 0;
            } else if (eql(a, "priority")) {
                w.priority = values.number(x.values[0]) orelse w.priority;
            } else if (eql(a, "remaining") or eql(a, "end")) {
                try r.skip(x.token, try r.arena.print("a time sheet's {s}", .{a}));
            }
        }
        total += w.hours;
        try worked.append(r.arena, w);
    };
    if (!r.timeSheetsTaken()) return;
    if (booked(r, who, period)) {
        return r.note(n, "skein_timesheet_booked", "the time sheet of {s} books nothing: {s} has bookings in its period", .{ who, who });
    }
    if (@abs(total - free) > 0.01) {
        try r.note(n, "skein_timesheet_total", "the time sheet of {s} gives {d:.1} hours of work, and {s} has {d:.1} working hours in its period", .{ who, total, who, free });
    }
    std.mem.sort(Worked, worked.items, {}, greater);
    var at: usize = 0;
    var used: i64 = if (spans.len > 0) spans[0].from else 0;
    for (worked.items) |w| {
        var left: i64 = @intFromFloat(@round(w.hours * 60));
        while (left > 0 and at < spans.len) {
            const s = spans[at];
            const from = @max(used, s.from);
            const to = @min(s.to, from + left);
            if (to > from) try r.pending_bookings.append(r.arena, .{ .task = w.task, .booking = .{ .resource = who, .from = from, .to = to, .file = w.node.token.at.file, .line = w.node.token.at.line } });
            left -= to - from;
            used = to;
            if (to >= s.to) {
                at += 1;
                if (at < spans.len) used = spans[at].from;
            }
        }
    }
}

fn greater(_: void, a: Worked, b: Worked) bool {
    return a.priority > b.priority;
}

/// The resource's working hours in `period`, in order: its week's (else
/// the project's), less the plan's holidays and its own leave
fn working(r: *Reader, res: *const Model.Resource, period: Moments) Error![]const Moments {
    const week = res.week orelse r.model.week;
    var out: std.ArrayList(Moments) = .empty;
    var d: day.Day = @intCast(@divFloor(period.from, 24 * 60));
    const last: day.Day = @intCast(@divFloor(period.to - 1, 24 * 60));
    while (d <= last) : (d += 1) {
        if (within(r.holidays.items, d) or within(res.absent, d)) continue;
        const base: i64 = @as(i64, d) * 24 * 60;
        for (week.days[day.weekday(d)]) |s| {
            const from = @max(period.from, base + s.from);
            const to = @min(period.to, base + s.to);
            if (to > from) try out.append(r.arena, .{ .from = from, .to = to });
        }
    }
    return out.items;
}

fn within(ranges: []const values.Range, d: day.Day) bool {
    for (ranges) |x| if (d >= x.first and d <= x.last) return true;
    return false;
}

/// Whether the resource `who` has a booking in `period`, of any task
fn booked(r: *const Reader, who: []const u8, period: Moments) bool {
    for (r.pending_bookings.items) |x| if (eql(x.booking.resource, who) and x.booking.from < period.to and x.booking.to > period.from) return true;
    for (r.tasks.items) |t| for (t.bookings) |b| if (eql(b.resource, who) and b.from < period.to and b.to > period.from) return true;
    return false;
}
