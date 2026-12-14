//! TaskJuggler's reports written by `skein render` (#482): a text report
//! with a task report in its text, the task report's table as CSV too, and
//! a resource report as CSV; as Markdown, and as pages of the site.

// req: planning.tj.reports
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

const plan =
    \\project p "Pilot" 2027-03-01 - 2027-06-30 {
    \\  now 2027-03-03
    \\}
    \\flags key
    \\resource ann "Ann" { rate 400 }
    \\resource bob "Bob"
    \\task rel "Release" {
    \\  task design "Design" { effort 2d allocate ann }
    \\  task build "Build" { effort 1d allocate bob depends !design flags key }
    \\}
    \\task docs "Docs" { effort 1d allocate ann priority 900 }
    \\textreport frame "" {
    \\  header "== Frame =="
    \\  footer "''Made by Skein''"
    \\  textreport index "Overview" {
    \\    formats html
    \\    center -8<-
    \\Project <-query attribute="name"->, as of <-query attribute="now"->.
    \\
    \\<[report id="tasks"]>
    \\->8-
    \\  }
    \\}
    \\taskreport tasks "Tasks" {
    \\  formats html, csv
    \\  columns bsi, name, start, end, effort { title "Work" }, resources, complete
    \\  hidetask key
    \\  caption "All the '''work'''"
    \\}
    \\resourcereport people "People" {
    \\  formats csv
    \\  columns name, effort, duties, cost
    \\  sortresources name.down
    \\}
    \\taskreport "../out" { formats csv }
    \\
;

test "reports written as pages and CSV" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(plan);
    _ = try r.schedule();
    const a = r.arena.allocator();
    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = out })).status);
    const dir = r.tmp.dir;
    const index = try dir.readFileAlloc(testing.io, "out/reports/Overview.md", a, .limited(1 << 16));
    const tasks = try dir.readFileAlloc(testing.io, "out/reports/Tasks.md", a, .limited(1 << 16));
    const csv = try dir.readFileAlloc(testing.io, "out/reports/Tasks.csv", a, .limited(1 << 16));
    const people = try dir.readFileAlloc(testing.io, "out/reports/People.csv", a, .limited(1 << 16));
    // the frame's header and footer, the query answered, the task report in its place
    try expectContains(index, "# Overview\n\n## Frame\n\nProject Pilot, as of 2027-03-03.\n\n| WBS | Name | Start | End | Work | Resources | Complete |\n");
    try expectContains(index, "*Made by Skein*\n");
    // the tree: Build hidden by its flag, the container first, Docs after it
    const table =
        \\| WBS | Name | Start | End | Work | Resources | Complete |
        \\| --- | --- | --- | --- | --- | --- | --- |
        \\| 1 | Release | 2027-03-02 | 2027-03-04 | 3d | Ann, Bob | 33% |
    ++ "\n| 1.1 | \u{a0}\u{a0}\u{a0}Design | 2027-03-02 | 2027-03-03 | 2d | Ann | 50% |\n" ++
        \\| 2 | Docs | 2027-03-01 | 2027-03-01 | 1d | Ann | 100% |
        \\
        \\*All the **work***
        \\
    ;
    try expectContains(tasks, "# Tasks\n\n" ++ table);
    try testing.expectEqualStrings(
        \\WBS,Name,Start,End,Work,Resources,Complete
        \\1,Release,2027-03-02,2027-03-04,3d,"Ann, Bob",33%
        \\1.1,Design,2027-03-02,2027-03-03,2d,Ann,50%
        \\2,Docs,2027-03-01,2027-03-01,1d,Ann,100%
        \\
    , csv);
    // by name, down; the cost of those with a rate
    try testing.expectEqualStrings(
        \\Name,Effort,Duties,Cost
        \\Bob,1d,Build,
        \\Ann,3d,"Design, Docs",1200.00
        \\
    , people);
    // a report named out of reports/ is not written, and check says so
    try expectContains(try r.check(), "skein_report_name");

    // as a site: the pages among the others, the CSV beside them
    const site = try std.Io.Dir.path.join(a, &.{ root, "site" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = site, .format = .html })).status);
    const page = try dir.readFileAlloc(testing.io, "site/reports/Tasks.html", a, .limited(1 << 18));
    try expectContains(page, "<td>Release</td>");
    _ = try dir.readFileAlloc(testing.io, "site/reports/Tasks.csv", a, .limited(1 << 16));
    try expectContains(try dir.readFileAlloc(testing.io, "site/index.html", a, .limited(1 << 18)), "reports/Overview.html");
}
