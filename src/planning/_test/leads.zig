//! Leads, negative gaps (#461): Skein's extension of TaskJuggler's
//! language, warned of; each link waits its own; never before the plan or
//! the parent starts; late work and the flattened export.

// req: planning.tj.leads
const std = @import("std");
const testing = std.testing;

const Run = @import("plan_time.zig").Run;
const flatten = @import("../../taskjuggler/flatten.zig");
const Parser = @import("../../taskjuggler/grammar/Parser.zig");

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.log.err("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

const plan =
    \\project farm "Farm" 2027-03-01 - 2027-06-30
    \\task a "A" { length 5d }
    \\task b "B" { length 2d depends a { gaplength -2d } }
    \\task c "C" { length 1d depends a { onstart gaplength -1d } }
    \\task e "E" { length 2d }
    \\task d "D" { length 1d depends a { gaplength -3d }, e }
    \\task p "P" {
    \\  start 2027-03-08
    \\  task q "Q" { length 1d }
    \\  task r "R" { length 1d depends !q { gaplength -3d } }
    \\}
    \\task g "G" { length 1d scheduling alap }
    \\task h "H" { length 1d start 2027-03-12 depends g { gapduration -1d } }
    \\
;

test "leads: work starts before what it depends on ends, each link its own" {
    var r: Run = undefined;
    try r.init(plan);
    defer r.deinit();
    const stored = try r.schedule();
    try expectContains(stored, "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-05\n");
    // two working days before a's last day ends
    try expectContains(stored, "[items.\"b\"]\nstart = 2027-03-04\nfinish = 2027-03-05\n");
    // three days before a ends, and after e, which has no gap
    try expectContains(stored, "[items.\"d\"]\nstart = 2027-03-03\nfinish = 2027-03-03\n");
    // a lead never starts work before the plan or its parent starts
    try expectContains(stored, "[items.\"c\"]\nstart = 2027-03-01\nfinish = 2027-03-01\n");
    try expectContains(stored, "[items.\"p.r\"]\nstart = 2027-03-08\n");
    // late work ends by the lead's moment: a calendar day after h starts
    try expectContains(stored, "[items.\"g\"]\nstart = 2027-03-12\nfinish = 2027-03-12\n");
}

test "leads: check warns of each, and of one that would start work too early" {
    var r: Run = undefined;
    try r.init(plan);
    defer r.deinit();
    _ = try r.schedule();
    const said = try r.check();
    try expectContains(said, "plan.tjp:3:36: warning: a negative gaplength is a lead, Skein's extension: tj3 cannot read this file (skein_lead)");
    try expectContains(said, "plan.tjp:13:53: warning: a negative gapduration is a lead");
    try expectContains(said, "c: its lead would start it on 2027-02-26, before the plan or its parent starts; it starts on 2027-03-01 at the earliest");
    try expectContains(said, "p.r: its lead would start it on 2027-03-04, before the plan or its parent starts; it starts on 2027-03-08 at the earliest");
    try testing.expect(std.mem.find(u8, said, "b: its lead") == null);
}

test "leads: none is still an error, as tj3's" {
    var r: Run = undefined;
    try r.init("project farm \"Farm\" 2027-03-01 - 2027-06-30\ntask a \"A\" { length 1d }\ntask b \"B\" { length 1d depends a { gaplength -0d } }\ntask c \"C\" { length 1d depends a { gapduration -0d } }\n");
    defer r.deinit();
    const said = try r.check();
    try expectContains(said, "plan.tjp:3:36: error: the gaplength comes to no slot of 60 minutes (working_duration_too_small)");
    try expectContains(said, "plan.tjp:4:36: error: a gapduration is more than none (zero_duration)");
}

test "leads: the flattened plan leaves them out and lists them" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const parsed = try Parser.parse(a, "plan.tjp", plan, .{});
    const text = try flatten.plan(a, parsed.nodes, &.{});
    try expectContains(text, "task b \"B\" {\n  length 2d\n  depends a {\n  }\n}\n");
    try expectContains(text, "# leads left out, which tj3 cannot read, so it schedules the work after what it depends on:\n#   plan.tjp:3: gaplength\n");
    try expectContains(text, "#   plan.tjp:13: gapduration\n");
}
