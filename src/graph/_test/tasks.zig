//! The tasks of the plan as work items, and their Markdown halves.

// req: planning.tj.items
const std = @import("std");
const testing = std.testing;

const Graph = @import("../Graph.zig");
const Project = @import("../../Project.zig");
const Report = @import("../../Report.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

/// A project of requirements and work, its plan in `plan.tjp`
fn project(dir: std.Io.Dir) !void {
    try write(dir, ".skein/config.toml", "[schedule]\nfile = \"plan.tjp\"\n\n[[sources]]\npath = \"docs\"\n");
    try write(dir, ".skein/types/req.toml", "id = \"numbered\"\nprefix = \"REQ\"\n");
    try write(dir, ".skein/types/task.toml", "[attributes.start]\ntype = \"date\"\n\n[planning]\nstart = \"start\"\n");
    try write(dir, ".skein/links/delivers.toml", "from = [\"task\"]\nto = [\"req\"]\n");
    try write(dir, ".skein/links/derives-from.toml", "");
    try write(dir, "docs/reqs.md", "%req[REQ-001]\nOne.\n\n%req[REQ-002]\nTwo.\n");
}

const header =
    \\project p "P" 2027-03-01 - 2027-06-30 {
    \\  extend task {
    \\    text Skein "Skein ID"
    \\    text Status "Status"
    \\    text Type "Type"
    \\    text Delivers "Delivers"
    \\    text Derives_from "Derives from"
    \\    text Phase "Phase"
    \\  }
    \\}
    \\
;

fn load(a: std.mem.Allocator, dir: std.Io.Dir, report: *Report) !Graph {
    const p = try a.create(Project);
    p.* = try Project.load(a, testing.io, dir, report);
    const graph = try Graph.load(a, testing.io, dir, p, report);
    try Graph.checks.run(&graph, &p.schema, report);
    return graph;
}

test "each task is a work item; one of the documents with its ID is its other half" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try project(tmp.dir);
    try write(tmp.dir, "docs/work.md", "%task[t.radio delivers=REQ-001]\nGet a radio link to the gateway.\n");
    try write(tmp.dir, "plan.tjp", header ++
        \\task t "The farm" {
        \\  task radio "Radio" { Skein "t.radio" length 2d }
        \\  task fence "Fence" { Delivers "REQ-002, REQ-001" Status "approved" Derives_from "REQ-001" }
        \\}
        \\
    );

    var report: Report = .{ .arena = a };
    const graph = try load(a, tmp.dir, &report);
    try testing.expectEqualStrings("", try report.render(a));
    try testing.expectEqual(5, graph.items.len);

    // the Markdown half keeps its text and place, and takes the task
    const radio = graph.find("t.radio") orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("docs/work.md", radio.file);
    try testing.expectEqualStrings("Get a radio link to the gateway.", radio.text);
    try testing.expectEqual(1, radio.task orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("t.radio", (graph.plan orelse return error.TestUnexpectedNull).model.tasks[(radio.task orelse return error.TestUnexpectedNull)].skein_id orelse return error.TestUnexpectedNull);

    // a task alone: its full ID, the one type of work, its name as its text
    const fence = graph.find("t.fence") orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("task", fence.type_name);
    try testing.expectEqualStrings("plan.tjp", fence.file);
    try testing.expectEqual(13, fence.line);
    try testing.expectEqualStrings("Fence", fence.text);
    try testing.expectEqualStrings("approved", fence.status orelse return error.TestUnexpectedNull);
    try testing.expectEqual(3, fence.links.len);
    try testing.expectEqualStrings("delivers", fence.links[0].type_name);
    try testing.expectEqualStrings("REQ-002", fence.links[0].target);
    try testing.expectEqualStrings("REQ-001", fence.links[1].target);
    try testing.expectEqualStrings("derives-from", fence.links[2].type_name);
    try testing.expect(graph.find("t") != null);
    try testing.expectEqual(3, (graph.incoming.get("REQ-001") orelse return error.TestUnexpectedNull).items.len);
}

test "what is wrong with the two halves" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try project(tmp.dir);
    try write(tmp.dir, ".skein/types/chore.toml", "[planning]\n");
    try write(tmp.dir, "docs/work.md",
        \\%task[both delivers=REQ-001 approved]
        \\Links and status in both halves.
        \\
        \\%task[alone start=2027-03-02]
        \\No task.
        \\
        \\%task[a-b]
        \\One TaskJuggler ID with a_b.
        \\
    );
    try write(tmp.dir, "plan.tjp", header ++
        \\task both "Both" { Delivers "REQ-002" Status "draft" Type "chore" }
        \\task a_b "A B" { Skein "a_b" Type "task" }
        \\task untyped "No type" {}
        \\task req "Not work" { Skein "REQ-002" }
        \\task odd "Odd" { Type "req" }
        \\task more "More" { Type "task" Phase "one" complete 50 }
        \\task again "Again" { Type "task" Phase "two" complete 20 }
        \\
    );

    var report: Report = .{ .arena = a };
    _ = try load(a, tmp.dir, &report);
    try testing.expectEqualStrings(
        \\docs/work.md:1:1: error: both: its delivers links are written both here and in its task at plan.tjp:11: each has one place
        \\docs/work.md:1:1: error: both: its status is written both here and in its task at plan.tjp:11: it has one place
        \\docs/work.md:4:1: warning: alone: 'start' belongs in its task in plan.tjp: the plan holds what schedules work
        \\docs/work.md:4:1: warning: alone: no task of plan.tjp has its ID, so it is not scheduled
        \\docs/work.md:7:1: warning: a-b: no task of plan.tjp has its ID, so it is not scheduled
        \\plan.tjp:11:1: error: both: the task's Type is 'chore', and its item at docs/work.md:1 is of type task
        \\plan.tjp:12:1: error: a_b: in TaskJuggler it is 'a_b', as 'a-b' is
        \\plan.tjp:13:1: error: untyped: the task names no Type, and the project has several types of work
        \\plan.tjp:14:1: error: REQ-002: the task has the ID of the item at docs/reqs.md:4, which is no work
        \\plan.tjp:15:1: error: odd: 'req' is no type of work of the project
        \\plan.tjp:16:1: warning: Skein does not act on this yet: task complete (2 times, the first here)
        \\plan.tjp:16:1: warning: Skein does not act on this yet: the attribute Phase of tasks
        \\
    , try report.render(a));
}
