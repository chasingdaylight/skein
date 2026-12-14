//! `skein time` on a project whose plan is a TaskJuggler file: bookings in
//! `.skein/bookings.tji`, which the plan includes, filling the working day.

// req: planning.tj.time-spent
const std = @import("std");
const testing = std.testing;

const plan_time = @import("../../planning/_test/plan_time.zig");
const time_command = @import("../time.zig");
const time_plan = @import("../time_plan.zig");

const Run = plan_time.Run;

fn time(r: *Run, id: ?[]const u8, hours: ?[]const u8, by: ?[]const u8, on: ?[]const u8, note: ?[]const u8) ![]const u8 {
    const a = r.arena.allocator();
    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    return (try time_command.run(testing.io, a, .{ .common = .{ .root = root }, .id = id, .hours = hours, .by = by, .on = on, .note = note })).text;
}

fn read(r: *Run, path: []const u8) ![]const u8 {
    return r.tmp.dir.readFileAlloc(testing.io, path, r.arena.allocator(), .limited(1 << 20));
}

test "time spent is a booking in .skein/bookings.tji, after what the person has booked that day" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30 { workinghours mon - fri 9:00 - 12:00, 13:00 - 18:00 }
        \\resource ann "Ann"
        \\task a "A" { effort 3d allocate ann }
        \\task b "B" { effort 1d allocate ann }
        \\
    );
    try testing.expectEqualStrings("skein: booked 2 hours of ann to a on 2027-03-01, in .skein/bookings.tji\n", try time(&r, "a", "2", "ann", "2027-03-01", "set up"));
    // the next fills on from 11:00, over the lunch hour
    _ = try time(&r, "b", "3.5", "ann", "2027-03-01", null);
    try testing.expectEqualStrings(
        \\# set up
        \\supplement task a { booking ann 2027-03-01-09:00 +2h }
        \\supplement task b { booking ann 2027-03-01-11:00 +1h, 2027-03-01-13:00 +150min }
        \\
    , try read(&r, ".skein/bookings.tji"));
    const plan = try read(&r, "plan.tjp");
    try testing.expect(std.mem.endsWith(u8, plan, "task b \"B\" { effort 1d allocate ann }\ninclude \".skein/bookings.tji\"\n"));
    // the plan reads them, and its check finds nothing wrong
    _ = try r.schedule();
    const said = try r.check();
    try testing.expect(std.mem.find(u8, said, "booking") == null);
    // the summary is of the bookings
    try testing.expect(std.mem.find(u8, try time(&r, null, null, null, null, null), "3.5") != null);
    // a day too full is refused
    try testing.expectEqualStrings("skein: ann has no working hours left on 2027-03-01 for 4 hours\n", try time(&r, "a", "4", "ann", "2027-03-01", null));
}

test "a plan in a folder includes the bookings by the path from its folder" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const cases = [_][2][]const u8{ .{ "plan.tjp", ".skein/bookings.tji" }, .{ "plan/main.tjp", "../.skein/bookings.tji" }, .{ "a/b/p.tjp", "../../.skein/bookings.tji" } };
    for (cases) |c| {
        try testing.expectEqualStrings(c[1], try time_plan.fromPlan(a, c[0], ".skein/bookings.tji"));
    }
}
