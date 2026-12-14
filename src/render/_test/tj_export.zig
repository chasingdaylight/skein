//! TaskJuggler's `export` written by `skein render` (#607): the whole plan
//! as scheduled, which schedules again to the same dates, and a fragment
//! of a period's bookings alone.

// req: planning.tj.reports
const std = @import("std");
const testing = std.testing;

const plan_time = @import("../../planning/_test/plan_time.zig");
const render_command = @import("../../commands/render.zig");

const Run = plan_time.Run;

const plan =
    \\project p "Pilot" 2027-03-01 - 2027-06-30 {
    \\  now 2027-03-03
    \\}
    \\flags key
    \\resource team "Team" {
    \\  resource ann "Ann" { rate 400 }
    \\}
    \\resource bob "Bob"
    \\task rel "Release" {
    \\  task design "Design" { effort 2d allocate ann note "First" }
    \\  task build "Build" { effort 1d allocate bob depends !design flags key priority 700 }
    \\  task ship "Ship" { depends !build }
    \\}
    \\export full "Full" {
    \\  hideresource 0
    \\}
    \\export week "Week.tji" {
    \\  definitions -
    \\  taskattributes booking
    \\  period 2027-03-01 - 2027-03-03
    \\}
    \\
;

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

/// The lines of a stored schedule that say when
fn dates(a: std.mem.Allocator, schedule: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, schedule, '\n');
    while (it.next()) |l| if (std.mem.startsWith(u8, l, "start") or std.mem.startsWith(u8, l, "finish") or std.mem.startsWith(u8, l, "[")) {
        try out.appendSlice(a, l);
        try out.append(a, '\n');
    };
    return out.items;
}

test "an export: the plan as scheduled, and a period's bookings" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(plan);
    const scheduled = try r.schedule();
    const a = r.arena.allocator();
    const dir = r.tmp.dir;
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = out })).status);
    const full = try dir.readFileAlloc(testing.io, "out/reports/Full.tjp", a, .limited(1 << 16));
    try expectContains(full, "project p \"Pilot\" 2027-03-01 - 2027-06-30 {\n  now 2027-03-03-00:00\n");
    try expectContains(full, "\nflags key\n");
    try expectContains(full, "\nresource team \"Team\" {\n  resource ann \"Ann\" {\n    rate 400\n");
    try expectContains(full, "\ntask rel \"Release\" {\n  task design \"Design\" {\n    start 2027-03-01-09:00\n    end 2027-03-02-17:00\n    note \"First\"\n    complete 100\n    booking ann 2027-03-01-09:00 +8h, 2027-03-02-09:00 +8h\n  }\n");
    try expectContains(full, "    depends rel.design\n    priority 700\n    flags key\n");
    try expectContains(full, "  task ship \"Ship\" {\n    milestone\n    start 2027-03-03-17:00\n");
    try expectContains(full, "\nresource bob \"Bob\"\n");

    // the export schedules to the same dates
    var again: Run = undefined;
    defer again.deinit();
    try again.init(full);
    const when = try dates(a, scheduled);
    try testing.expect(std.mem.count(u8, when, "2027-03-0") >= 6);
    try testing.expectEqualStrings(when, try dates(a, try again.schedule()));

    // bookings alone, of the period
    try testing.expectEqualStrings(
        \\# Written by Skein: the plan as scheduled, by its export 'week'
        \\
        \\supplement task rel.design {
        \\  booking ann 2027-03-01-09:00 +8h, 2027-03-02-09:00 +8h
        \\}
        \\
    , try dir.readFileAlloc(testing.io, "out/reports/Week.tji", a, .limited(1 << 16)));
}
