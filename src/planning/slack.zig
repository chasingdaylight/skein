//! Slack and the critical path: how many working days each item with
//! dates can end later before an item after it, or the end of the plan,
//! moves; counted in working slots, in working days to the nearest, at
//! least one when it has any. The items without slack are the critical
//! path.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Clock = @import("Clock.zig");
const schedule = @import("schedule.zig");

const Entry = schedule.Entry;
const Error = std.mem.Allocator.Error;
const Moment = Clock.Moment;

const Walk = struct {
    entries: []Entry,
    clock: Clock,
    calendar: *const Calendar,
    plan_end: Moment,
    /// the latest end of each, null until known, from the items after it
    latest: []?Moment,
    visiting: []bool,

    fn latestEnd(self: *Walk, i: usize) Moment {
        if (self.latest[i]) |l| return l;
        // in a loop of predecessors, the end of the plan
        if (self.visiting[i]) return self.plan_end;
        self.visiting[i] = true;
        defer self.visiting[i] = false;
        const c = self.clock;
        var out = self.plan_end;
        const id = self.entries[i].work.id;
        for (self.entries, 0..) |*after, j| {
            const follows = for (after.work.after) |p| {
                if (std.mem.eql(u8, p, id)) break true;
            } else false;
            if (!follows) continue;
            const start = after.startMoment() orelse continue;
            const end = after.endMoment() orelse continue;
            const latest_start = if (after.work.elapsed != null) self.latestEnd(j) - (end - start) else c.beforeWorking(self.calendar, self.latestEnd(j), c.workingBetween(self.calendar, start, end));
            const must_end = after.work.beforeGap(c, self.calendar, id, latest_start);
            out = @min(out, must_end);
        }
        self.latest[i] = out;
        return out;
    }
};

/// `slots` of working time in working days of `per_day`: to the nearest,
/// at least one when there are any
fn days(slots: u32, per_day: u32) u32 {
    if (slots == 0) return 0;
    return @max(1, (slots + per_day / 2) / per_day);
}

/// The slack of every item with dates: how many working days it can end
/// later before an item after it, or the end of the plan, moves
pub fn compute(arena: std.mem.Allocator, entries: []Entry, clock: Clock, calendar: *const Calendar) Error!void {
    var end: ?Moment = null;
    for (entries) |*e| if (e.endMoment()) |m| {
        if (if (end) |had| m > had else true) end = m;
    };
    var walk: Walk = .{
        .entries = entries,
        .clock = clock,
        .calendar = calendar,
        .plan_end = end orelse return,
        .latest = try arena.alloc(?Moment, entries.len),
        .visiting = try arena.alloc(bool, entries.len),
    };
    @memset(walk.latest, null);
    @memset(walk.visiting, false);
    const per_day = clock.workingDay(calendar);
    for (entries, 0..) |*e, i| {
        const ends = e.endMoment() orelse continue;
        const latest = walk.latestEnd(i);
        e.slack = if (latest > ends) days(clock.workingBetween(calendar, ends, latest), per_day) else 0;
    }
}
