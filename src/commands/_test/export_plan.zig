//! `skein export tjp` of a project with a plan: the plan in one file, which
//! schedules as the plan does, files included with a prefix too (#582).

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
}

const prefixed =
    \\project p "P" 2027-03-01 - 2027-06-30 {
    \\  timezone "UTC"
    \\  workinghours mon - fri 9:00 - 17:00
    \\}
    \\resource staff "Staff"
    \\task t "T" {
    \\  task a "A" { length 2d }
    \\}
    \\include "sub.tji" { taskprefix t }
    \\include "people.tji" { resourceprefix staff }
    \\task f "F" { effort 1d allocate r2 depends t.d.e }
    \\
;

test "files included with a prefix: their properties under it, its references in full" {
    var r: plan_time.Run = undefined;
    try r.init(prefixed);
    defer r.deinit();
    const a = r.arena.allocator();
    const dir = r.tmp.dir;
    // an absolute dependency, a nested include under the prefix, and a supplement of a task under it
    try dir.writeFile(testing.io, .{ .sub_path = "sub.tji", .data = "task d \"D\" {\n  depends t.a\n  length 1d\n}\ninclude \"deeper.tji\" { taskprefix d }\nsupplement task d { priority 600 }\n" });
    try dir.writeFile(testing.io, .{ .sub_path = "deeper.tji", .data = "task e \"E\" { depends !!a length 1d }\n" });
    try dir.writeFile(testing.io, .{ .sub_path = "people.tji", .data = "resource r2 \"R2\"\n" });
    const before = try r.schedule();
    try testing.expect(std.mem.find(u8, before, "t.d.e") != null);

    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const out = (try export_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .tjp })).text;
    try testing.expect(std.mem.endsWith(u8, out,
        \\supplement task t {
        \\  task d "D" {
        \\    depends t.a
        \\    length 1d
        \\  }
        \\}
        \\supplement task t.d {
        \\  task e "E" {
        \\    depends !!a
        \\    length 1d
        \\  }
        \\}
        \\supplement task t.d {
        \\  priority 600
        \\}
        \\supplement resource staff {
        \\  resource r2 "R2"
        \\}
        \\task f "F" {
        \\  effort 1d
        \\  allocate r2
        \\  depends t.d.e
        \\}
        \\
    ));
    try dir.writeFile(testing.io, .{ .sub_path = "plan.tjp", .data = out });
    for ([_][]const u8{ "sub.tji", "deeper.tji", "people.tji" }) |f| try dir.deleteFile(testing.io, f);
    try testing.expectEqualStrings(before, try r.schedule());
}
