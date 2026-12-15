//! TaskJuggler's report columns and rows written by `skein render` (#482):
//! calendar columns by week and by month, the resources under each task
//! and the tasks under each resource, a column's `celltext`, and a chart.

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
    \\resource ann "Ann"
    \\resource bob "Bob"
    \\task rel "Release" {
    \\  task design "Design" { effort 2d allocate ann }
    \\  task build "Build" { effort 1d allocate bob depends !design flags key }
    \\}
    \\task docs "Docs" { effort 1d allocate ann priority 900 }
    \\taskreport weeks "Weeks" {
    \\  formats csv
    \\  columns name, weekly, monthly { timeformat1 "%b" }
    \\  period 2027-03-01 - 2027-03-15
    \\  hideresource @none
    \\}
    \\resourcereport duties "Duties" {
    \\  formats csv
    \\  columns name, effort
    \\  hidetask @none
    \\}
    \\taskreport marked "Marked" {
    \\  formats html
    \\  columns name { celltext key -8<-
    \\'''<-query attribute="name"->'''
    \\->8- }, chart
    \\}
    \\
;

test "calendar columns, nested rows, celltext and a chart" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(plan);
    _ = try r.schedule();
    const a = r.arena.allocator();
    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(a, testing.io, .{ .common = .{ .root = root }, .out = out })).status);
    const dir = r.tmp.dir;
    // a column a week and one a month, in the period; each task's resources under it
    try testing.expectEqualStrings(
        \\Name,2027-W09,2027-W10,Mar
        \\Release,3d,,3d
        \\Ann,2d,,2d
        \\Bob,1d,,1d
        \\Design,2d,,2d
        \\Ann,2d,,2d
        \\Build,1d,,1d
        \\Bob,1d,,1d
        \\Docs,1d,,1d
        \\Ann,1d,,1d
        \\
    , try dir.readFileAlloc(testing.io, "out/reports/Weeks.csv", a, .limited(1 << 16)));
    // each resource's tasks under it, the effort of the one in the other
    try testing.expectEqualStrings(
        \\Name,Effort
        \\Ann,3d
        \\Design,2d
        \\Docs,1d
        \\Bob,1d
        \\Build,1d
        \\
    , try dir.readFileAlloc(testing.io, "out/reports/Duties.csv", a, .limited(1 << 16)));
    // the flagged task's name by its celltext; the chart under the table
    const marked = try dir.readFileAlloc(testing.io, "out/reports/Marked.md", a, .limited(1 << 16));
    const expected = "| Name |\n| --- |\n| Release |\n| \u{a0}\u{a0}\u{a0}Design |\n| \u{a0}\u{a0}\u{a0}**Build** |\n| Docs |\n\n" ++
        \\```mermaid
        \\gantt
        \\  dateFormat YYYY-MM-DD
        \\  Release :t1, 2027-03-02, 2027-03-05
        \\  Design :t2, 2027-03-02, 2027-03-04
        \\  Build :t3, 2027-03-04, 2027-03-05
        \\  Docs :t4, 2027-03-01, 2027-03-02
        \\```
        \\
    ;
    if (std.mem.find(u8, marked, expected) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ expected, marked });
        return error.TestExpectedContains;
    }
}
