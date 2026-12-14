//! TaskJuggler's `fail` and `warn` on a plan's tasks and resources,
//! evaluated after scheduling.

// req: planning.tj.fail-warn
// cspell:ignore isvalid isleaf isdutyof treelevel ischildof isdependencyof hasalert isactive isfeatureof
const std = @import("std");

const availability = @import("availability.zig");
const plan_time = @import("plan_time.zig");

const Run = plan_time.Run;
const expectContains = availability.expectContains;

test "fail and warn: each true one reported under tj3's ID, the false ones not" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\flags important
        \\resource ann "Ann" { fail plan.efficiency < 2 }
        \\resource ben "Ben" { warn isactive(plan) }
        \\task a "A" {
        \\  effort 2d allocate ann flags important
        \\  warn important & isleaf()
        \\  fail plan.end > 2027-03-10
        \\  fail plan.end < 2027-03-10
        \\  fail isvalid(plan.maxend) & (plan.end > plan.maxend)
        \\  fail plan.end > plan.maxend
        \\  warn plan.start = 5
        \\  warn hasalert(0)
        \\  warn isdutyof(ann, plan) & treelevel() = 1
        \\  warn isdutyof(ann, plan) & (treelevel() = 1) & ~ischildof(x)
        \\}
        \\task b "B" { depends !a length 1d fail isdependencyof(a, plan, 1) | important warn isfeatureof(a, plan) }
        \\task c "C" { depends !b length 1d warn isdependencyof(a, plan, 1) warn isdependencyof(a, plan, 2) warn isfeatureof(a, plan) }
        \\
    );
    _ = try r.schedule();
    const said = try r.check();
    try std.testing.expectEqualStrings(
        \\plan.tjp:3:1: error: ann: its fail check is true: plan.efficiency < 2 (resource_fail_check)
        \\plan.tjp:7:1: warning: a: its warn check is true: important & isleaf() (task_warn_check)
        \\plan.tjp:9:1: error: a: its fail check is true: plan.end < 2027-03-10 (task_fail_check)
        \\plan.tjp:11:17: error: a: its fail check compares a value that is not set with '>': test it with isvalid() first
        \\plan.tjp:12:19: error: a: its warn check compares values of two kinds with '='
        \\plan.tjp:13:8: warning: Skein does not act on this yet: 'hasalert' in a warn check
        \\plan.tjp:14:42: error: a: its warn check compares values of two kinds with '='
        \\plan.tjp:15:1: warning: a: its warn check is true: isdutyof(ann, plan) & (treelevel() = 1) & ~ischildof(x) (task_warn_check)
        \\plan.tjp:17:1: error: b: its fail check is true: isdependencyof(a, plan, 1) | important (task_fail_check)
        \\plan.tjp:17:1: warning: b: its warn check is true: isfeatureof(a, plan) (task_warn_check)
        \\plan.tjp:18:1: warning: c: its warn check is true: isdependencyof(a, plan, 2) (task_warn_check)
        \\
    , said[0..std.mem.findLast(u8, said, "skein:").?]);
}
