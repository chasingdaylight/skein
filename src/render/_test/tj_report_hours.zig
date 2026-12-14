//! TaskJuggler's `hourly` report column written by `skein render` (#607):
//! a column an hour, each the hours booked in it.

// req: planning.tj.reports
const std = @import("std");
const testing = std.testing;

const plan_time = @import("../../planning/_test/plan_time.zig");
const render_command = @import("../../commands/render.zig");

const Run = plan_time.Run;

const plan =
    \\project p "Pilot" 2027-03-01 - 2027-06-30 {
    \\  now 2027-03-01
    \\}
    \\resource ann "Ann"
    \\task design "Design" { effort 4h allocate ann }
    \\taskreport hours "Hours" {
    \\  formats csv
    \\  columns name, hourly { timeformat1 "%H" }
    \\  period 2027-03-01 - 2027-03-02
    \\  loadunit hours
    \\  hideresource @all
    \\}
    \\
;

test "an hourly column: the hours booked in each hour" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(plan);
    _ = try r.schedule();
    const a = r.arena.allocator();
    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = out })).status);
    try testing.expectEqualStrings(
        \\Name,00,01,02,03,04,05,06,07,08,09,10,11,12,13,14,15,16,17,18,19,20,21,22,23
        \\Design,,,,,,,,,,1h,1h,1h,1h,,,,,,,,,,,
        \\
    , try r.tmp.dir.readFileAlloc(testing.io, "out/reports/Hours.csv", a, .limited(1 << 16)));
}
