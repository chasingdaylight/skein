//! TaskJuggler's account and trace reports written by `skein render`
//! (#482): the accounts of a balance with what is charged to them, month
//! by month, and the balance; a trace's line added to those its file had,
//! and its charts (#607).

// req: planning.tj.reports
// cspell:ignore nxychart
const std = @import("std");
const testing = std.testing;

const plan_time = @import("../../planning/_test/plan_time.zig");
const render_command = @import("../../commands/render.zig");

const Run = plan_time.Run;

const plan =
    \\project p "Pilot" 2027-03-01 - 2027-06-30 {
    \\  now 2027-03-03
    \\}
    \\account cost "Cost" {
    \\  account dev "Development"
    \\  account writing "Writing"
    \\}
    \\account income "Income"
    \\balance cost income
    \\resource ann "Ann" { rate 400 }
    \\resource bob "Bob" { rate 200 }
    \\task rel "Release" {
    \\  task design "Design" { effort 2d allocate ann chargeset dev }
    \\  task build "Build" { effort 1d allocate bob depends !design chargeset dev }
    \\  task ship "Ship" { depends !build chargeset income charge 5000 onend }
    \\}
    \\task docs "Docs" { effort 1d allocate ann priority 900 chargeset writing }
    \\accountreport money "Money" {
    \\  formats csv
    \\  columns name, turnover, monthly
    \\}
    \\tracereport progress "Progress" {
    \\  formats html
    \\  columns end { title -8<-
    \\<-query attribute="name"->
    \\->8- }, effort
    \\  hidetask ~isleaf()
    \\}
    \\
;

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

test "an account report with a balance, and a trace kept across renders" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(plan);
    _ = try r.schedule();
    const a = r.arena.allocator();
    const dir = r.tmp.dir;
    // the trace's file as an earlier render left it: a line of other titles, and one of today's
    try dir.createDirPath(testing.io, "out/reports");
    try dir.writeFile(testing.io, .{ .sub_path = "out/reports/Progress.csv", .data = "Date,Design,gone\n2027-03-01,2027-03-02,x\n2027-03-03,stale,y\n" });
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = out })).status);
    // the two accounts of the balance with those under them, then the balance
    try testing.expectEqualStrings(
        \\Name,Turnover,2027-03,2027-04,2027-05,2027-06
        \\Cost,1400.00,1400.00,,,
        \\Development,1000.00,1000.00,,,
        \\Writing,400.00,400.00,,,
        \\Income,5000.00,5000.00,,,
        \\Balance,3600.00,3600.00,,,
        \\
    , try dir.readFileAlloc(testing.io, "out/reports/Money.csv", a, .limited(1 << 16)));
    // each leaf task's end, titled by its name, and its effort in days; the earlier line under its titles
    const trace = try dir.readFileAlloc(testing.io, "out/reports/Progress.csv", a, .limited(1 << 16));
    try testing.expectEqualStrings(
        \\Date,Design,rel.design Effort,Build,rel.build Effort,Ship,rel.ship Effort,Docs,docs Effort
        \\2027-03-01,2027-03-02,,,,,,,
        \\2027-03-03,2027-03-03,2,2027-03-04,1,2027-03-04,0,2027-03-01,1
        \\
    , trace);
    const page = try dir.readFileAlloc(testing.io, "out/reports/Progress.md", a, .limited(1 << 16));
    try expectContains(page, "| Date | Design | rel.design Effort |");
    // a chart of each column of numbers, over the dates that have one; none of dates
    try expectContains(page, "```mermaid\nxychart-beta\n  title \"rel.design Effort\"\n  x-axis [\"2027-03-03\"]\n  line [2]\n```\n");
    try testing.expect(std.mem.find(u8, page, "title \"Design\"") == null);
}
