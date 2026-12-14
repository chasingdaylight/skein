//! TaskJuggler's iCalendar report written by `skein render` (#482): each
//! task a to-do and an event, its journal entries related to it, lines
//! folded and text escaped.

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
    \\flags secret, off
    \\resource ann "Ann"
    \\resource bob "Bob" { flags off }
    \\task design "Design, first; then build" {
    \\  effort 2d allocate ann
    \\  note "A note"
    \\  journalentry 2027-03-02 "Started" { summary "Going well" }
    \\  journalentry 2027-03-02 "Hidden" { flags secret }
    \\}
    \\task build "Build" { effort 1d allocate bob depends !design flags off note "Build every part of the release, then check each of them twice, on every platform" }
    \\icalreport cal "Calendar" {
    \\  hidetask off
    \\  hideresource off
    \\  hidejournalentry secret
    \\}
    \\icalreport todos "Todos" {
    \\  novevents
    \\  hidetask ~off
    \\}
    \\
;

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

test "an iCalendar report: to-dos, events and journal entries" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(plan);
    _ = try r.schedule();
    const a = r.arena.allocator();
    const dir = r.tmp.dir;
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = out })).status);
    const cal = try dir.readFileAlloc(testing.io, "out/reports/Calendar.ics", a, .limited(1 << 16));
    try expectContains(cal, "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Skein//TaskJuggler report//EN\r\nX-WR-CALNAME:Pilot\r\n");
    // the to-do: escaped, its description with who is booked, how much is done as of now
    try expectContains(cal, "BEGIN:VTODO\r\nUID:design@p\r\nDTSTAMP:20270303T000000Z\r\nSUMMARY:Design\\, first\\; then build\r\nDTSTART:20270301T");
    try expectContains(cal, "DUE:20270302T170000\r\nPERCENT-COMPLETE:100\r\nDESCRIPTION:A note\\n\\nResources: Ann\r\nEND:VTODO\r\nBEGIN:VEVENT\r\nUID:design.event@p\r\n");
    // the journal entry not hidden, related to its task
    try expectContains(cal, "BEGIN:VJOURNAL\r\nUID:design.journal1@p\r\nDTSTAMP:20270303T000000Z\r\nDTSTART;VALUE=DATE:20270302\r\nSUMMARY:Started\r\nDESCRIPTION:Going well\r\nRELATED-TO:design@p\r\nEND:VJOURNAL\r\n");
    try testing.expect(std.mem.find(u8, cal, "Hidden") == null);
    try testing.expect(std.mem.find(u8, cal, "UID:build") == null);
    try testing.expect(std.mem.endsWith(u8, cal, "END:VCALENDAR\r\n"));
    // to-dos alone
    const todos = try dir.readFileAlloc(testing.io, "out/reports/Todos.ics", a, .limited(1 << 16));
    try expectContains(todos, "UID:build@p\r\n");
    // a line longer than 75 octets folded
    try expectContains(todos, "DESCRIPTION:Build every part of the release\\, then check each of them twice\r\n \\, on every platform\\n\\nResources: Bob\r\n");
    try testing.expect(std.mem.find(u8, todos, "VEVENT") == null);
}
