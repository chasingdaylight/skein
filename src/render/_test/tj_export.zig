//! TaskJuggler's `export` written by `skein render` (#607): the whole plan
//! as scheduled, which schedules again to the same dates, a fragment of
//! a period's bookings alone, and the plan as Microsoft Project XML.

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
    \\export ms "Plan.xml" {
    \\  formats mspxml
    \\  sorttasks name.down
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
    try testing.expectEqual(.ok, (try render_command.run(a, testing.io, .{ .common = .{ .root = root }, .out = out })).status);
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

    // the breakdown's order, its sorting ignored; the group left out; who does what
    const xml = try dir.readFileAlloc(testing.io, "out/reports/Plan.xml", a, .limited(1 << 16));
    try expectContains(xml, "<Project xmlns=\"http://schemas.microsoft.com/project\">\n  <Name>Pilot</Name>\n  <StartDate>2027-03-01T00:00:00</StartDate>\n");
    try expectContains(xml, "      <UID>2</UID>\n      <ID>2</ID>\n      <Name>Design</Name>\n      <WBS>1.1</WBS>\n      <OutlineNumber>1.1</OutlineNumber>\n      <OutlineLevel>2</OutlineLevel>\n      <Priority>500</Priority>\n      <Start>2027-03-01T09:00:00</Start>\n      <Finish>2027-03-02T17:00:00</Finish>\n      <Duration>PT16H0M0S</Duration>\n      <DurationFormat>7</DurationFormat>\n      <Work>PT16H0M0S</Work>\n      <Milestone>0</Milestone>\n      <Summary>0</Summary>\n      <PercentComplete>100</PercentComplete>\n      <Notes>First</Notes>\n    </Task>\n");
    try expectContains(xml, "      <PredecessorLink>\n        <PredecessorUID>2</PredecessorUID>\n        <Type>1</Type>\n      </PredecessorLink>\n");
    try expectContains(xml, "  <Resources>\n    <Resource>\n      <UID>2</UID>\n      <ID>1</ID>\n      <Name>Ann</Name>\n      <Type>1</Type>\n      <StandardRate>50.00</StandardRate>\n");
    try expectContains(xml, "    <Assignment>\n      <UID>1</UID>\n      <TaskUID>2</TaskUID>\n      <ResourceUID>2</ResourceUID>\n      <Finish>2027-03-02T17:00:00</Finish>\n      <Start>2027-03-01T09:00:00</Start>\n      <Units>1</Units>\n      <Work>PT16H0M0S</Work>\n");
    try testing.expect(std.mem.find(u8, xml, "<Name>Team</Name>") == null);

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
