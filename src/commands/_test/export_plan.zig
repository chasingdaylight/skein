//! `skein export tjp` of a project with a plan: the plan in one file, which
//! schedules as the plan does.

// req: planning.tj.export
const std = @import("std");
const testing = std.testing;

const export_command = @import("../export.zig");
const plan_time = @import("../../planning/_test/plan_time.zig");

const plan =
    \\project p "P" 2027-03-01 - 2027-06-30 {
    \\  timezone "UTC"
    \\  workinghours mon - fri 9:00 - 17:00
    \\}
    \\macro size [${1}d]
    \\# the parts come first
    \\include "parts.tji"
    \\task t "T" {
    \\  task a "A" { length ${size "2"} }
    \\  task b "B" { depends !a length 1d }
    \\}
    \\
;

test "the plan in one file, macros expanded and included files inlined, schedules as the plan does" {
    var r: plan_time.Run = undefined;
    try r.init(plan);
    defer r.deinit();
    const a = r.arena.allocator();
    try r.tmp.dir.writeFile(testing.io, .{ .sub_path = "parts.tji", .data = "task c \"C\" {\n  depends t.b\n  length 3d\n}\n" });
    const before = try r.schedule();
    try testing.expect(std.mem.find(u8, before, "t.b") != null);

    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const out = (try export_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .tjp })).text;
    try testing.expect(std.mem.startsWith(u8, out, "# plan.tjp as tj3 reads it"));
    try testing.expect(std.mem.find(u8, out, "include \"") == null);
    try testing.expect(std.mem.find(u8, out, "macro ") == null);
    try testing.expect(std.mem.find(u8, out, "task a \"A\" {\n    length 2d\n  }") != null);

    try r.tmp.dir.writeFile(testing.io, .{ .sub_path = "plan.tjp", .data = out });
    try r.tmp.dir.deleteFile(testing.io, "parts.tji");
    try testing.expectEqualStrings(before, try r.schedule());

    // an include with a prefix is refused, and said where
    try r.tmp.dir.writeFile(testing.io, .{ .sub_path = "parts.tji", .data = "task d \"D\"\n" });
    try r.tmp.dir.writeFile(testing.io, .{ .sub_path = "plan.tjp", .data = plan ++ "include \"parts.tji\" { taskprefix t }\n" });
    const refused = try export_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .tjp });
    try testing.expectEqual(.misuse, refused.status);
    try testing.expect(std.mem.find(u8, refused.text, "plan.tjp:12") != null);
}
