//! Definition, references and hover in TaskJuggler files: on the IDs of
//! tasks and resources, declared or named, on macro calls, and on the
//! file an include names.

// req: lsp.taskjuggler
const std = @import("std");
const testing = std.testing;

const plan_session = @import("plan_session.zig");
const Session = plan_session.Session;
const get = plan_session.get;
const write = plan_session.write;

const plan =
    \\project p "P" 2027-03-01 - 2027-06-01
    \\macro size [ effort 5d ]
    \\
    \\resource ann "Ann"
    \\
    \\task t "The station" {
    \\  task sensors "Sensors" {
    \\    ${size}
    \\    allocate ann
    \\  }
    \\  task radio "Radio" {
    \\    depends !sensors
    \\    effort 2d
    \\  }
    \\}
    \\include "plans/more.tji"
    \\
;

const more =
    \\task manual "Manual" {
    \\  depends t.radio
    \\  allocate ann
    \\  length 2d
    \\}
    \\
;

const files = [_]plan_session.File{ .{ .path = "plan.tjp", .data = plan }, .{ .path = "plans/more.tji", .data = more } };

test "go to definition: a task named with !, from the top, a resource, an included file" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    // `depends !sensors` in t.radio: the sibling
    try testing.expect(try s.isAt(try s.at("definition", "plan.tjp", 11, 14), "plan.tjp", 6, 7));
    // `depends t.radio` in the included file
    try testing.expect(try s.isAt(try s.at("definition", "plans/more.tji", 1, 12), "plan.tjp", 10, 7));
    // `allocate ann`
    try testing.expect(try s.isAt(try s.at("definition", "plan.tjp", 8, 14), "plan.tjp", 3, 9));
    // the include's file
    try testing.expect(try s.isAt(try s.at("definition", "plan.tjp", 15, 12), "plans/more.tji", 0, 0));
    // a macro call: the macro's ID
    try testing.expect(try s.isAt(try s.at("definition", "plan.tjp", 7, 6), "plan.tjp", 1, 6));
    // nothing there
    try testing.expect(try s.at("definition", "plan.tjp", 12, 4) == .null);
}

test "find references: every file of the plan, the declaration first" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    // on the declaration of ann
    const refs = (try s.at("references", "plan.tjp", 3, 10)).array.items;
    try testing.expectEqual(3, refs.len);
    try testing.expect(try s.isAt(refs[0], "plan.tjp", 3, 9));
    try testing.expect(try s.isAt(refs[1], "plan.tjp", 8, 13));
    try testing.expect(try s.isAt(refs[2], "plans/more.tji", 2, 11));
    // a macro: its definition and its call
    const calls = (try s.at("references", "plan.tjp", 1, 7)).array.items;
    try testing.expect(calls.len >= 1);
    var called = false;
    for (calls) |c| called = called or try s.isAt(c, "plan.tjp", 7, 6);
    try testing.expect(called);
}

test "hover: what is written for a task, and a macro's body" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    const task = (try get(try get(try s.at("hover", "plan.tjp", 11, 14), "contents"), "value")).string;
    try testing.expect(std.mem.startsWith(u8, task, "**task** `t.sensors` Sensors"));
    try testing.expect(std.mem.find(u8, task, "allocate ann") != null);
    const radio = (try get(try get(try s.at("hover", "plan.tjp", 10, 9), "contents"), "value")).string;
    try testing.expect(std.mem.find(u8, radio, "depends !sensors") != null);
    const macro = (try get(try get(try s.at("hover", "plan.tjp", 7, 7), "contents"), "value")).string;
    try testing.expect(std.mem.startsWith(u8, macro, "**macro** `size`"));
    try testing.expect(std.mem.find(u8, macro, "effort 5d") != null);
    // tj3's own macros say so
    try write(s.tmp.dir, "plan.tjp", plan ++ "task fin \"End\" { start ${projectend} }\n");
    const own = (try get(try get(try s.at("hover", "plan.tjp", 16, 28), "contents"), "value")).string;
    try testing.expect(std.mem.find(u8, own, "tj3's own") != null);
}
