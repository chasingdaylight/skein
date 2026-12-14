//! `--scenario NAME`: the views and the commands that schedule read the
//! plan's scenario NAME, not its first (#481).

// req: planning.tj.scenarios
const std = @import("std");
const testing = std.testing;

const plan_time = @import("../../planning/_test/plan_time.zig");
const load_command = @import("../load.zig");

const Run = plan_time.Run;

fn load(r: *Run, scenario: ?[]const u8) ![]const u8 {
    const a = r.arena.allocator();
    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    return (try load_command.run(testing.io, a, .{ .common = .{ .root = root, .scenario = scenario } })).text;
}

test "--scenario reads the plan's scenario of that name; one not there or not active is refused" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  scenario plan "Plan" {
        \\    scenario late "Late"
        \\    scenario off "Off" { active no }
        \\  }
        \\}
        \\resource ann "Ann"
        \\task a "A" { effort 2d late:effort 5d allocate ann }
        \\
    );
    try testing.expect(std.mem.find(u8, try load(&r, null), "2027-03-01    16.0 h of  40.0 h") != null);
    try testing.expect(std.mem.find(u8, try load(&r, "late"), "2027-03-01    40.0 h of  40.0 h") != null);
    try testing.expectEqualStrings("skein: --scenario: the plan has no scenario 'gone'; it has plan, late, off\n", try load(&r, "gone"));
    try testing.expectEqualStrings("skein: --scenario: the scenario 'off' is not active, so it is not scheduled\n", try load(&r, "off"));
}
