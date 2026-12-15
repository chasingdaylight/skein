//! TaskJuggler's scenarios (#481): a derived scenario takes its parent's
//! values and overrides some, scenario-specific attributes of one's own
//! among them; `active` is inherited; the tracking scenario and those under
//! it are projected; what tj3 checks of a task, in every active scenario.

// req: planning.tj.scenarios
const std = @import("std");
const testing = std.testing;

const load = @import("../load.zig");

const plan =
    \\project p "P" 2027-03-01 - 2027-04-01 {
    \\  scenario plan "Plan" {
    \\    scenario late "Late" {
    \\      scenario later "Later"
    \\    }
    \\    scenario off "Off" {
    \\      active no
    \\      scenario under "Under"
    \\    }
    \\  }
    \\  trackingscenario late
    \\  extend task {
    \\    text Note "Note" { scenariospecific }
    \\  }
    \\}
    \\task t "T" {
    \\  effort 2d
    \\  late:effort 5d
    \\  Note "on time"
    \\  late:Note "slipped"
    \\}
    \\
;

fn read(arena: std.mem.Allocator, scenario: ?[]const u8) !load.Loaded {
    const loaded = try load.load(arena, "plan.tjp", plan, .{}, .{ .taken = .inherited, .scenario = scenario });
    for (loaded.messages) |m| std.debug.print("plan.tjp:{d}: {s} ({s})\n", .{ m.at.line, m.text, m.id });
    try testing.expectEqual(0, loaded.messages.len);
    return loaded;
}

test "a derived scenario overrides its parent's values, and the one under it takes them" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const first = try read(a, null);
    try testing.expectEqualStrings("plan", first.model.scenario);
    try testing.expectEqualStrings("2d", first.model.tasks[0].effort orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("on time", (first.model.tasks[0].attribute("Note") orelse return error.TestUnexpectedNull).value);
    try testing.expect(!first.model.projection);
    // the plan's schedule takes every scenario: nothing is noted as not taken
    try testing.expectEqual(0, first.model.skipped.len);

    for ([_][]const u8{ "late", "later" }) |id| {
        const m = (try read(a, id)).model;
        try testing.expectEqualStrings(id, m.scenario);
        try testing.expectEqualStrings("5d", m.tasks[0].effort orelse return error.TestUnexpectedNull);
        try testing.expectEqualStrings("slipped", (m.tasks[0].attribute("Note") orelse return error.TestUnexpectedNull).value);
        // the tracking scenario and those under it are projected
        try testing.expect(m.projection);
    }
    // a scenario of no such ID reads the first
    try testing.expectEqualStrings("plan", (try read(a, "gone")).model.scenario);
}

test "a scenario not active, and those under it unless they say otherwise" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const scenarios = (try read(arena.allocator(), null)).scenarios;
    var active: [5]bool = undefined;
    for (scenarios, &active) |s, *x| x.* = s.active;
    try testing.expectEqualSlices(bool, &.{ true, true, true, false, false }, &active);
}

test "the import takes the first scenario, and notes the others as not taken" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const loaded = try load.load(arena.allocator(), "plan.tjp", plan, .{}, .{});
    var skipped: std.ArrayList(u8) = .empty;
    for (loaded.model.skipped) |s| try skipped.print(arena.allocator(), "{s}; ", .{s.what});
    try testing.expectEqualStrings("scenarios other than the first; values of scenarios other than the first; ", skipped.items);
}

test "what tj3 checks of a task, in each active scenario" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const loaded = try load.load(arena.allocator(), "plan.tjp",
        \\project p "P" 2027-03-01 - 2027-04-01 {
        \\  scenario plan "Plan" {
        \\    scenario late "Late"
        \\    scenario off "Off" { active no }
        \\  }
        \\}
        \\task t "T" {
        \\  late:effort 2d
        \\  off:effort 2d
        \\  task s "S" { effort 1d }
        \\}
        \\
    , .{}, .{ .taken = .inherited });
    try testing.expectEqual(1, loaded.messages.len);
    try testing.expectEqualStrings("container_duration", loaded.messages[0].id);
    try testing.expectEqual(8, loaded.messages[0].at.line);
}
