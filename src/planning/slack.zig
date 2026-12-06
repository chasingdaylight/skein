//! Slack and the critical path: how many working days each item with
//! dates can finish later before an item after it, or the end of the plan,
//! moves. The items without slack are the critical path.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const day = @import("day.zig");
const schedule = @import("schedule.zig");

const Entry = schedule.Entry;
const Error = std.mem.Allocator.Error;

/// The slack of every item with dates: how many working days it can
/// finish later before an item after it, or the end of the plan, moves
pub fn compute(arena: std.mem.Allocator, entries: []Entry, calendar: *const Calendar) Error!void {
    var end: ?day.Day = null;
    for (entries) |e| if (e.finish) |f| {
        if (end == null or f > end.?) end = f;
    };
    const plan_end = end orelse return;
    // the latest finish of each, null until known, from the items after it
    const latest = try arena.alloc(?day.Day, entries.len);
    @memset(latest, null);
    const visiting = try arena.alloc(bool, entries.len);
    @memset(visiting, false);
    for (entries, 0..) |*e, i| {
        const finish = e.finish orelse continue;
        const lf = latestFinish(entries, latest, visiting, i, plan_end, calendar);
        e.slack = if (lf > finish) calendar.workingDays(calendar.next(finish), lf) else 0;
    }
}

fn latestFinish(entries: []Entry, latest: []?day.Day, visiting: []bool, i: usize, plan_end: day.Day, calendar: *const Calendar) day.Day {
    if (latest[i]) |l| return l;
    // in a loop of predecessors, the end of the plan
    if (visiting[i]) return plan_end;
    visiting[i] = true;
    defer visiting[i] = false;
    var out = plan_end;
    const id = entries[i].work.id;
    for (entries, 0..) |*after, j| {
        const follows = for (after.work.after) |p| {
            if (std.mem.eql(u8, p, id)) break true;
        } else false;
        if (!follows) continue;
        const start = after.start orelse continue;
        const finish = after.finish orelse continue;
        const length = calendar.workingDays(start, finish);
        const latest_start = calendar.back(latestFinish(entries, latest, visiting, j, plan_end, calendar), if (length > 0) length - 1 else 0);
        const must_finish = calendar.back(calendar.previous(latest_start), after.work.lag.wholeDays(calendar));
        out = @min(out, must_finish);
    }
    latest[i] = out;
    return out;
}
