//! A project whose plan is a TaskJuggler file: its work and people are
//! the plan's, and `skein schedule` schedules them.

// req: planning.tj.source, planning.tj.plan, planning.tj.milestones
const std = @import("std");
const testing = std.testing;

const Graph = @import("../../graph/Graph.zig");
const Project = @import("../../Project.zig");
const Report = @import("../../Report.zig");
const Resources = @import("../Resources.zig");
const Work = @import("../Work.zig");
const burn = @import("../burn.zig");
const check_command = @import("../../commands/check.zig");
const schedule_command = @import("../../commands/schedule.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.log.err("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

const plan =
    \\project farm "Farm" 2027-03-01 - 2027-06-30 {
    \\  extend task {
    \\    text Skein "Skein ID"
    \\    text Issue "Issue"
    \\  }
    \\  extend resource {
    \\    text Login "Login"
    \\  }
    \\}
    \\resource ann_x "Ann" { Login "ann-x" }
    \\resource ben "Ben"
    \\task t "Farm" {
    \\  task design "Design" { effort 3d allocate ann_x Issue "#12" }
    \\  task build "Build" {
    \\    Skein "t.build"
    \\    depends !design { gaplength 1d }
    \\    length 2d
    \\    allocate ben, ann_x { alternative ben }
    \\    priority 700
    \\    scheduling alap
    \\  }
    \\  task done "Done" { milestone depends !build }
    \\}
    \\
;

fn project(dir: std.Io.Dir, text: []const u8) !void {
    try write(dir, ".skein/config.toml", "[schedule]\nfile = \"plan.tjp\"\n\n[[sources]]\npath = \"docs\"\n");
    try write(dir, ".skein/types/task.toml", "[planning]\n");
    try write(dir, "docs/work.md", "%task[t.build]\nBuild the farm.\n\n%task[t.later]\nNot in the plan yet.\n");
    try write(dir, "plan.tjp", text);
}

test "the work and the people of a plan" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try project(tmp.dir, plan);

    var report: Report = .{ .arena = a };
    const p = try Project.load(a, testing.io, tmp.dir, &report);
    const graph = try Graph.load(a, testing.io, tmp.dir, &p, &report);
    const works = try Work.collect(a, &p.schema, &graph);
    // the work item with no task is not scheduled
    try testing.expectEqual(4, works.len);
    const design = Work.find(works, "t.design") orelse return error.TestUnexpectedNull;
    try testing.expectEqual(3, (design.estimate orelse return error.TestUnexpectedNull).wholeDays(&.every_day));
    try testing.expectEqualStrings("ann-x", design.assignees[0]);
    try testing.expectEqualStrings("#12", design.issue orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("t", design.parents[0]);
    const build = Work.find(works, "t.build") orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("Build the farm.", build.item.text);
    try testing.expectEqualStrings("t.design", build.after[0]);
    try testing.expectEqual(1, build.gapTo("t.design").lag.wholeDays(&.every_day));
    try testing.expectEqual(2, (build.duration orelse return error.TestUnexpectedNull).wholeDays(&.every_day));
    try testing.expectEqual(700, build.priority);
    try testing.expectEqualStrings("late", build.written_mode orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("ben", build.assignees[0]);
    try testing.expectEqualStrings("ann-x|ben", build.assignees[1]);
    try testing.expect((Work.find(works, "t.done") orelse return error.TestUnexpectedNull).isMilestone());

    const people = try Resources.fromPlan(a, &(graph.plan orelse return error.TestUnexpectedNull));
    try testing.expectEqual(2, people.people.len);
    const ann = people.person("ann-x") orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("Ann", ann.name);
    try testing.expectEqual(10, ann.line);
    try testing.expectEqual(8, people.calendar.hours);
}

test "a milestone's work is all it depends on, stopping at another milestone" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try project(tmp.dir,
        \\project farm "Farm" 2027-03-01 - 2027-06-30 {}
        \\task w "W" { length 1d }
        \\task m0 "M0" { milestone depends w }
        \\task z "Z" { length 1d depends m0 }
        \\task c "C" {
        \\  task x "X" { length 1d }
        \\  task y "Y" { length 1d depends c.x }
        \\}
        \\task alone "Alone" { length 1d }
        \\task m1 "M1" { milestone depends z, c }
        \\task m2 "M2" { milestone depends z, alone }
        \\
    );

    var report: Report = .{ .arena = a };
    const p = try Project.load(a, testing.io, tmp.dir, &report);
    const graph = try Graph.load(a, testing.io, tmp.dir, &p, &report);
    const works = try Work.collect(a, &p.schema, &graph);
    try testing.expectEqualStrings("m0", (Work.find(works, "w") orelse return error.TestUnexpectedNull).milestone orelse return error.TestUnexpectedNull);
    // a container brings in its children; the first milestone written takes the work
    for ([_][]const u8{ "z", "c", "c.x", "c.y" }) |id| try testing.expectEqualStrings("m1", (Work.find(works, id) orelse return error.TestUnexpectedNull).milestone orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("m2", (Work.find(works, "alone") orelse return error.TestUnexpectedNull).milestone orelse return error.TestUnexpectedNull);
    try testing.expectEqual(null, (Work.find(works, "m1") orelse return error.TestUnexpectedNull).milestone);
    try testing.expectEqual(4, burn.measure(works, "m1", .items).total);
}

test "skein schedule schedules the plan" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    // late work before other work is placed in TaskJuggler's order by #474
    try project(tmp.dir, try std.mem.replaceOwned(u8, a, plan, "    scheduling alap\n", ""));
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);

    const said = (try schedule_command.run(a, testing.io, .{ .common = .{ .root = root } })).text;
    try expectContains(said, "skein: 4 work items scheduled, 4 on the critical path; wrote .skein/schedule.toml\n");
    const stored = try tmp.dir.readFileAlloc(testing.io, ".skein/schedule.toml", a, .limited(1 << 20));
    // the design from the project's start, three days of Ann's; the build a working day after it
    try expectContains(stored, "[items.\"t.build\"]\nstart = 2027-03-05\nfinish = 2027-03-08\n");
    try expectContains(stored, "booked = { \"ann-x\" = 16.0, \"ben\" = 16.0 }\n");
    try expectContains(stored, "[items.\"t.design\"]\nstart = 2027-03-01\nfinish = 2027-03-03\n");
    try expectContains(stored, "booked = { \"ann-x\" = 24.0 }\n");
    try expectContains(stored, "[items.\"t.done\"]\nstart = 2027-03-08\nfinish = 2027-03-08\n");
    try expectContains(stored, "[items.\"t\"]\nstart = 2027-03-01\nfinish = 2027-03-08\n");
    try testing.expect(std.mem.find(u8, stored, "t.later") == null);
    // no mode is written into the documents
    try testing.expectEqualStrings("%task[t.build]\nBuild the farm.\n\n%task[t.later]\nNot in the plan yet.\n", try tmp.dir.readFileAlloc(testing.io, "docs/work.md", a, .limited(1 << 20)));
    const checked = (try check_command.run(a, testing.io, .{ .root = root })).text;
    try expectContains(checked, "docs/work.md:4:1: warning: t.later: no task of plan.tjp has its ID, so it is not scheduled\n");
    try expectContains(checked, "no problems, 1 warning");
}
