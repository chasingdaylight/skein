//! The outline of a TaskJuggler file: its tasks, resources and accounts in
//! their tree, with where each is declared.

// req: lsp.taskjuggler
const std = @import("std");
const testing = std.testing;
const json = std.json;

const plan_session = @import("plan_session.zig");
const Session = plan_session.Session;
const get = plan_session.get;

const plan =
    \\project p "P" 2027-03-01 - 2027-06-01
    \\
    \\resource ann "Ann"
    \\account dev "Development"
    \\
    \\task t "The station" {
    \\  task sensors "Sensors" {
    \\    effort 5d
    \\    allocate ann
    \\  }
    \\  task radio "Radio" {
    \\    effort 2d
    \\  }
    \\}
    \\include "more.tji"
    \\
;

const files = [_]plan_session.File{ .{ .path = "plan.tjp", .data = plan }, .{ .path = "more.tji", .data = "task manual \"Manual\" {\n  length 2d\n}\n" } };

/// The outline of `file`
fn symbols(s: *Session, file: []const u8) !json.Value {
    return s.result("documentSymbol", file, "");
}

fn line(range: json.Value, end: []const u8) !i64 {
    return (try get(try get(range, end), "line")).integer;
}

test "the outline of the plan: resources, accounts, and tasks with their children" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    const top = (try symbols(&s, "plan.tjp")).array.items;
    try testing.expectEqual(3, top.len);
    try testing.expectEqualStrings("Ann", (try get(top[0], "name")).string);
    try testing.expectEqual(5, (try get(top[0], "kind")).integer);
    try testing.expectEqualStrings("Development", (try get(top[1], "name")).string);
    const t = top[2];
    try testing.expectEqualStrings("The station", (try get(t, "name")).string);
    try testing.expectEqualStrings("t", (try get(t, "detail")).string);
    // from its keyword to its closing brace, the ID selected
    try testing.expectEqual(5, try line(try get(t, "range"), "start"));
    try testing.expectEqual(13, try line(try get(t, "range"), "end"));
    try testing.expectEqual(5, (try get(try get(try get(t, "selectionRange"), "start"), "character")).integer);
    const children = (try get(t, "children")).array.items;
    try testing.expectEqual(2, children.len);
    try testing.expectEqualStrings("t.sensors", (try get(children[0], "detail")).string);
    try testing.expectEqual(6, try line(try get(children[0], "range"), "start"));
    try testing.expectEqual(9, try line(try get(children[0], "range"), "end"));
}

test "a file the plan includes has the tasks declared there, with their full IDs" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    const top = (try symbols(&s, "more.tji")).array.items;
    try testing.expectEqual(1, top.len);
    try testing.expectEqualStrings("Manual", (try get(top[0], "name")).string);
    try testing.expectEqualStrings("manual", (try get(top[0], "detail")).string);
    // a Markdown file has no outline from here
    try testing.expect(try symbols(&s, "docs/plan.md") == .null);
}
