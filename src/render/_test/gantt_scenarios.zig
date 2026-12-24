//! The Gantt of a plan with several scenarios (#481): one scenario drawn,
//! or two compared, each bar of the second under the first's.

// req: planning.tj.scenario-views, render.gantt
const std = @import("std");
const testing = std.testing;

const plan_time = @import("../../planning/_test/plan_time.zig");
const render_command = @import("../../commands/render.zig");

const Run = plan_time.Run;

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

/// The chart page rendered, the plan read as `scenario`
fn chart(r: *Run, scenario: ?[]const u8) ![]const u8 {
    const a = r.arena.allocator();
    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(a, testing.io, .{ .common = .{ .root = root, .scenario = scenario }, .out = out })).status);
    return r.tmp.dir.readFileAlloc(testing.io, "out/docs/chart.md", a, .limited(1 << 16));
}

test "a Gantt of one scenario, or of two compared" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  scenario plan "Plan" {
        \\    scenario late "Late"
        \\    scenario off "Off" { active no }
        \\  }
        \\}
        \\task a "A" { length 2d late:length 5d }
        \\
    );
    try r.tmp.dir.writeFile(testing.io, .{ .sub_path = "docs/chart.md", .data = "# Chart\n\n```skein\ngantt task\n```\n\n```skein\ngantt task scenario=late\n```\n\n```skein\ngantt task scenarios=plan,late\n```\n\n```skein\ngantt task scenario=off\n```\n\n```skein\ngantt task scenarios=plan\n```\n\n```skein\ngantt task scenarios=plan,late baseline=b1\n```\n" });
    _ = try r.schedule();

    const first = try chart(&r, null);
    const blocks = [_][]const u8{
        // the first scenario, then late, then late's bars under the first's
        "  a :crit, t1, 2027-03-01, 2027-03-03\n```",
        "  a :crit, t1, 2027-03-01, 2027-03-06\n```",
        "  a :crit, t1, 2027-03-01, 2027-03-03\n  a in late :done, t2, 2027-03-01, 2027-03-06\n```",
        "> **skein:** the plan has no active scenario 'off'",
        "> **skein:** scenarios= takes two, as scenarios=plan,late",
        "> **skein:** give baseline= or scenarios=, not both",
    };
    var at: usize = 0;
    for (blocks) |b| {
        try expectContains(first[at..], b);
        at += (std.mem.find(u8, first[at..], b) orelse return error.TestUnexpectedNull) + b.len;
    }
    // read as late, the chart is late's, and the first is drawn from it
    const late = try chart(&r, "late");
    try expectContains(late, "  a :crit, t1, 2027-03-01, 2027-03-06\n```");
    try expectContains(late, "  a :crit, t1, 2027-03-01, 2027-03-03\n  a in late :done, t2, 2027-03-01, 2027-03-06\n```");
}
