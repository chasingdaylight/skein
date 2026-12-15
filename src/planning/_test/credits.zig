//! An account's credits: amounts booked to it on their days, whatever the
//! schedule, in a plan (TaskJuggler's `credits`) and in the resources file.

// req: planning.cost, planning.tj.reports
const std = @import("std");
const testing = std.testing;

const availability = @import("availability.zig");
const cost_command = @import("../../commands/cost.zig");
const exporter = @import("../../commands/export.zig");
const plan_time = @import("plan_time.zig");
const render_command = @import("../../commands/render.zig");

const expectContains = availability.expectContains;
const write = availability.write;

const plan =
    \\project p "Pilot" 2027-03-01 - 2027-06-30 {
    \\  currency "USD"
    \\}
    \\account tools "Tools" {
    \\  credits 2027-03-01 "March" 200, 2027-04-01 "April" 200
    \\  account signing "Signing" {
    \\    credits 2027-03-15 "A year" 99
    \\  }
    \\}
    \\account income "Income" {
    \\  credits 2027-04-10 "A grant" 1000
    \\}
    \\balance tools income
    \\resource ann "Ann" { rate 400 }
    \\task t "Work" { effort 1d allocate ann chargeset tools }
    \\accountreport money "Money" {
    \\  formats csv
    \\  columns name, turnover, monthly
    \\}
    \\
;

test "a plan's credits: in the cost, the account report, and not warned of" {
    var r: plan_time.Run = undefined;
    defer r.deinit();
    try r.init(plan);
    _ = try r.schedule();
    const a = r.arena.allocator();
    const dir = r.tmp.dir;
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const said = (try cost_command.run(a, testing.io, .{ .common = .{ .root = root } })).text;
    // a day of Ann's at 400, and the credits on their days
    try expectContains(said, "  2027-03  cost 699.00 USD\n  2027-04  cost 200.00 USD\n");
    try expectContains(said, "    2027-03  cost 99.00 USD\n");
    try expectContains(said, "  2027-04  cost 0.00 USD, revenue 1000.00 USD\n");
    try testing.expect(std.mem.find(u8, try r.check(), "credits") == null);

    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(a, testing.io, .{ .common = .{ .root = root }, .out = out })).status);
    try testing.expectEqualStrings(
        \\Name,Turnover,2027-03,2027-04,2027-05,2027-06
        \\Tools,899.00,699.00,200.00,,
        \\Signing,99.00,99.00,,,
        \\Income,1000.00,,1000.00,,
        \\Balance,101.00,-699.00,800.00,,
        \\
    , try dir.readFileAlloc(testing.io, "out/reports/Money.csv", a, .limited(1 << 16)));
}

const work_type =
    \\[attributes.effort]
    \\type = "integer"
    \\[attributes.owner]
    \\list = true
    \\
    \\[planning]
    \\estimate = "effort"
    \\assignees = "owner"
    \\
;

const resources =
    \\[people.ann]
    \\rate = 50
    \\
    \\[accounts.tools]
    \\name = "Tools"
    \\credits = [{ on = 2027-03-01, text = "March", amount = 200 }, { on = 2027-04-01, amount = 200.5 }]
    \\
;

test "the resources file's credits: in the cost and the export" {
    var r: availability.Run = undefined;
    try r.init("%task[t.a effort=1 owner=ann] Work.\n", "rank", availability.start);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/types/task.toml", work_type);
    try write(r.tmp.dir, ".skein/resources.toml", resources);
    const a = r.arena.allocator();
    _ = try r.stored();
    try expectContains(try r.check(), "no problems");
    const said = (try cost_command.run(a, testing.io, .{ .common = .{ .root = r.root } })).text;
    try expectContains(said, "tools (Tools)\n  2027-03  cost 200.00\n  2027-04  cost 200.50\n");
    const tjp = (try exporter.run(a, testing.io, .{ .common = .{ .root = r.root }, .what = .tjp })).text;
    try expectContains(tjp, "\naccount tools \"Tools\" {\n  credits 2027-03-01 \"March\" 200, 2027-04-01 \"\" 200.5\n}\n");
}

test "a credit with no day or no amount" {
    var r: availability.Run = undefined;
    try r.init("%task[t.a effort=1 owner=ann] Work.\n", "rank", availability.start);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/types/task.toml", work_type);
    try write(r.tmp.dir, ".skein/resources.toml", "[people.ann]\n\n[accounts.tools]\ncredits = [{ amount = 1 }, { on = 2027-03-01 }]\n");
    const said = try r.check();
    try expectContains(said, "a credit needs its day: on = 2027-03-01");
    try expectContains(said, "a credit needs its amount: amount = 200");
}
