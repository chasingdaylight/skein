//! Completion and rename in TaskJuggler files: the keywords of the block
//! at the cursor, the IDs a keyword names, macros; a task's ID renamed in
//! every file, its Skein ID kept, refused where a macro writes it.

// req: lsp.taskjuggler
const std = @import("std");
const testing = std.testing;
const json = std.json;

const plan_session = @import("plan_session.zig");
const Session = plan_session.Session;
const get = plan_session.get;

const plan =
    \\project p "P" 2027-03-01 - 2027-06-01 {
    \\  extend task {
    \\    text Skein "Skein ID"
    \\  }
    \\}
    \\macro size [ effort 5d ]
    \\resource ann "Ann"
    \\resource bob "Bob"
    \\
    \\task t "The station" {
    \\  task sensors "Sensors" {
    \\    effort 5d
    \\    allocate ann
    \\  }
    \\  task radio "Radio" {
    \\    depends !sensors
    \\    effort 2d
    \\  }
    \\}
    \\include "more.tji"
    \\
;

const more =
    \\task manual "Manual" {
    \\  depends t.radio, t.sensors
    \\  length 2d
    \\}
    \\
;

const files = [_]plan_session.File{ .{ .path = "plan.tjp", .data = plan }, .{ .path = "more.tji", .data = more } };

/// The labels of the completions at the end of `line` of `text`, opened as `plan.tjp`
fn labels(s: *Session, text: []const u8, line: usize) ![]const []const u8 {
    try s.open("plan.tjp", text);
    var lines = std.mem.splitScalar(u8, text, '\n');
    var i: usize = 0;
    const at = while (lines.next()) |l| : (i += 1) {
        if (i == line) break l.len;
    } else unreachable;
    const a = s.arena.allocator();
    var out: std.ArrayList([]const u8) = .empty;
    for ((try s.at("completion", "plan.tjp", line, at)).array.items) |c| try out.append(a, (try get(c, "label")).string);
    return out.items;
}

fn has(list: []const []const u8, word: []const u8) bool {
    for (list) |w| if (std.mem.eql(u8, w, word)) return true;
    return false;
}

test "completion: keywords of the block, the attributes extend declares, IDs, macros" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    // in a task, a statement begun and the file not whole
    const in_task = try labels(&s, "project p \"P\" 2027-03-01 - 2027-06-01 { extend task { text Skein \"S\" } }\ntask t \"T\" {\n  eff", 2);
    try testing.expect(has(in_task, "effort") and has(in_task, "depends") and has(in_task, "Skein"));
    try testing.expect(!has(in_task, "timezone"));
    // the top level
    const top = try labels(&s, "project p \"P\" 2027-03-01 - 2027-06-01\n# a { in a comment\nres", 2);
    try testing.expect(has(top, "resource") and has(top, "task") and !has(top, "effort"));
    // after depends: tasks; after allocate: resources
    const deps = try labels(&s, plan ++ "task x \"X\" {\n  depends t.radio, ", 21);
    try testing.expect(has(deps, "t.sensors") and has(deps, "manual") and !has(deps, "ann"));
    const res = try labels(&s, plan ++ "task x \"X\" {\n  allocate ", 21);
    try testing.expect(has(res, "ann") and has(res, "bob") and !has(res, "t"));
    // a macro call: the plan's and tj3's own
    const macros = try labels(&s, plan ++ "task x \"X\" {\n  start ${", 21);
    try testing.expect(has(macros, "size") and has(macros, "projectstart"));
}

/// The rename at `line`, `character` of `file` to `new`
fn rename(s: *Session, file: []const u8, line: usize, character: usize, new: []const u8) !json.Value {
    const a = s.arena.allocator();
    return s.call("rename", file, try a.print(",\"position\":{{\"line\":{d},\"character\":{d}}},\"newName\":\"{s}\"", .{ line, character, new }));
}

test "rename: the ID in every file, the part of a longer ID, the Skein ID kept" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    // on the `t` of `t.radio` in the other file: the task t
    const a = s.arena.allocator();
    const prepared = try s.result("prepareRename", "more.tji", ",\"position\":{\"line\":1,\"character\":10}");
    try testing.expectEqualStrings("t", (try get(prepared, "placeholder")).string);
    try testing.expectEqual(11, (try get(try get(try get(prepared, "range"), "end"), "character")).integer);

    const edits = try get(try rename(&s, "plan.tjp", 14, 9, "wireless"), "result");
    var want = try std.mem.replaceOwned(u8, a, plan, "task radio", "task wireless");
    want = try std.mem.replaceOwned(u8, a, want, "    effort 2d\n", "    effort 2d\n    Skein \"t.radio\"\n");
    try testing.expectEqualStrings(want, try s.applied(edits, "plan.tjp", plan));
    try testing.expectEqualStrings(try std.mem.replaceOwned(u8, a, more, "t.radio", "t.wireless"), try s.applied(edits, "more.tji", more));

    // the parent: each part that names it, `!sensors` untouched
    const parent = try get(try rename(&s, "more.tji", 1, 10, "station"), "result");
    const moved = try s.applied(parent, "more.tji", more);
    try testing.expectEqualStrings("task manual \"Manual\" {\n  depends station.radio, station.sensors\n  length 2d\n}\n", moved);
    const plan_moved = try s.applied(parent, "plan.tjp", plan);
    try testing.expect(std.mem.find(u8, plan_moved, "task station \"The station\"") != null);
    try testing.expect(std.mem.find(u8, plan_moved, "depends !sensors") != null);
    try testing.expectEqual(3, std.mem.count(u8, plan_moved, "Skein \"t"));
}

test "rename refused: no ID, one taken, one a macro writes" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    try testing.expect(try get(try rename(&s, "plan.tjp", 14, 9, "9lives"), "error") == .object);
    try testing.expect(try get(try rename(&s, "plan.tjp", 14, 9, "sensors"), "error") == .object);
    try plan_session.write(s.tmp.dir, "more.tji", "macro dep [ depends t.radio ]\ntask manual \"Manual\" {\n  ${dep}\n  length 2d\n}\n");
    const refused = (try get(try get(try rename(&s, "plan.tjp", 14, 9, "wireless"), "error"), "message")).string;
    try testing.expect(std.mem.find(u8, refused, "macro dep") != null);
}
