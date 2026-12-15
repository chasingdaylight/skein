//! Work items and their tasks: from a work item written in a document a
//! lens goes to its task in the plan, and above the task one goes to the
//! work item; the hover on the task names the work item and its days.

// req: lsp.taskjuggler, planning.tj.editors
const std = @import("std");
const testing = std.testing;
const json = std.json;

const plan_session = @import("plan_session.zig");
const Session = plan_session.Session;
const get = plan_session.get;

const plan =
    \\project p "P" 2027-03-01 - 2027-06-01
    \\
    \\task t "The station" {
    \\  task radio "Radio" {
    \\    length 2d
    \\  }
    \\}
    \\
;

const files = [_]plan_session.File{ .{ .path = "plan.tjp", .data = plan }, .{ .path = "docs/work.md", .data = "%task[t.radio] The radio.\n" } };

/// The lens of `file` that runs `command`
fn lens(s: *Session, file: []const u8, command: []const u8) !?json.Value {
    for ((try s.result("codeLens", file, "")).array.items) |l| {
        if (std.mem.eql(u8, (try get(try get(l, "command"), "command")).string, command)) return l;
    }
    return null;
}

test "a lens from the work item to its task, and one back" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    const to_task = try get((try lens(&s, "docs/work.md", "skein.openAt")) orelse return error.TestUnexpectedNull, "command");
    try testing.expectEqualStrings("task t.radio", (try get(to_task, "title")).string);
    const args = (try get(to_task, "arguments")).array.items;
    try testing.expectEqualStrings(try s.uri("plan.tjp"), args[0].string);
    try testing.expectEqual(3, args[1].integer);

    const back = (try lens(&s, "plan.tjp", "skein.openItem")) orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("work item t.radio", (try get(try get(back, "command"), "title")).string);
    try testing.expectEqual(3, (try get(try get(try get(back, "range"), "start"), "line")).integer);
}

test "the hover on a task names its work item and the days it is scheduled" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    const text = (try get(try get(try s.at("hover", "plan.tjp", 3, 8), "contents"), "value")).string;
    try testing.expect(std.mem.find(u8, text, "Work item `t.radio` in docs/work.md (task, ") != null);
    try testing.expect(std.mem.find(u8, text, "Scheduled 2027-03-01") != null);
}

test "a drag on a work item written in a document moves its task, not the document" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    const a = s.arena.allocator();
    // the answer is not read: the files say what was written
    try s.server.handle(a, "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"skein/plan\",\"params\":{\"id\":\"t.radio\",\"start\":\"2027-03-08\"}}");
    const want = try std.mem.replaceOwned(u8, a, plan, "    length 2d\n", "    length 2d\n    start 2027-03-08\n");
    try testing.expectEqualStrings(want, try s.tmp.dir.readFileAlloc(testing.io, "plan.tjp", a, .limited(1 << 20)));
    try testing.expectEqualStrings("%task[t.radio] The radio.\n", try s.tmp.dir.readFileAlloc(testing.io, "docs/work.md", a, .limited(1 << 20)));
}
