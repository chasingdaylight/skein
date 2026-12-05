//! Rates, the cost of work and the accounts it is charged to.

// req: planning.cost
const std = @import("std");
const testing = std.testing;

const availability = @import("availability.zig");
const cost_command = @import("../../commands/cost.zig");
const git_program = @import("../../git.zig");
const load_command = @import("../../commands/load.zig");
const render_command = @import("../../commands/render.zig");
const time_command = @import("../../commands/time.zig");

const Run = availability.Run;
const expectContains = availability.expectContains;
const write = availability.write;
const start = availability.start;

const cost_type =
    \\[attributes.days]
    \\type = "integer"
    \\[attributes.effort]
    \\type = "integer"
    \\[attributes.owner]
    \\list = true
    \\[attributes.account]
    \\[attributes.paid]
    \\[attributes.fee]
    \\type = "integer"
    \\
    \\[planning]
    \\duration = "days"
    \\estimate = "effort"
    \\assignees = "owner"
    \\account = "account"
    \\finish_charge = "paid"
    \\start_charge = "fee"
    \\
;

const resources =
    \\[calendar]
    \\workdays = ["mon", "tue", "wed", "thu", "fri"]
    \\
    \\[cost]
    \\currency = "EUR"
    \\rate = 10
    \\
    \\[people.ann]
    \\rate = 80
    \\
    \\[people.ben]
    \\day_rate = 400
    \\
    \\[people.cy]
    \\
    \\[accounts.dev]
    \\name = "Development"
    \\[accounts.web]
    \\parent = "dev"
    \\[accounts.sales]
    \\revenue = true
    \\
;

const plan =
    \\%task[t.a effort=2 owner=ann account=web] Hers: 16 hours at 80.
    \\
    \\%task[t.b effort=1 owner=ben account=dev follows=t.a] His: 8 hours at 400 a day.
    \\
    \\%task[t.m days=1 account=sales paid=5000.50 follows=t.b] Paid when it is done.
    \\
    \\%task[t.p effort=1 owner=cy fee=100] No account: the default rate, and a fee.
    \\
;

fn setUp(r: *Run) !void {
    try r.init(plan, "rank", start);
    try write(r.tmp.dir, ".skein/types/task.toml", cost_type);
    try write(r.tmp.dir, ".skein/resources.toml", resources);
}

test "the cost of work: its booked hours at its people's rates, in the schedule and the reports" {
    var r: Run = undefined;
    try setUp(&r);
    defer r.deinit();
    const a = r.arena.allocator();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-02\n");
    try expectContains(out, "hours = 16.0\ncost = 1280.00\n");
    try expectContains(out, "hours = 8.0\ncost = 400.00\n");
    try expectContains(out, "hours = 8.0\ncost = 80.00\n");
    try expectContains(try r.check(), "no problems");

    const load = (try load_command.run(testing.io, a, .{ .common = .{ .root = r.root } })).text;
    try expectContains(load, "ann\n  2027-W09  2027-03-01    16.0 h of  40.0 h  1280.00 EUR\n");

    // what was spent, against what is planned
    const logged = try time_command.run(testing.io, a, .{ .common = .{ .root = r.root }, .id = "t.a", .hours = "3", .by = "ann", .on = "2027-03-01" });
    try testing.expectEqual(.ok, logged.status);
    const spent = (try time_command.run(testing.io, a, .{ .common = .{ .root = r.root } })).text;
    try expectContains(spent, "t.a  estimate 16.0 h  spent 3.0 h  (-13.0 h)  by ann 3.0  cost planned 1280.00 EUR, spent 240.00 EUR\n");
    try expectContains(spent, "; cost planned 1760.00 EUR, spent 240.00 EUR\n");
}

test "accounts: a tree, charges on a work's first and last day, and income on revenue accounts" {
    var r: Run = undefined;
    try setUp(&r);
    defer r.deinit();
    const a = r.arena.allocator();
    const said = (try cost_command.run(testing.io, a, .{ .common = .{ .root = r.root } })).text;
    try expectContains(said, "dev (Development)\n  2027-03  cost 1680.00 EUR\n\n  web\n    2027-03  cost 1280.00 EUR\n");
    try expectContains(said, "sales\n  2027-03  cost 0.00 EUR, revenue 5000.50 EUR\n");
    // the fee and cy's hours at the default rate
    try expectContains(said, "no account\n  2027-03  cost 180.00 EUR\n");
    try expectContains(said, "In all: cost 1860.00 EUR, revenue 5000.50 EUR, balance 3140.50 EUR\n");
    const json = (try cost_command.run(testing.io, a, .{ .common = .{ .root = r.root }, .json = true })).text;
    try expectContains(json, "\"account\": \"web\",\n      \"parent\": \"dev\",\n      \"cost\": 1280.00,\n      \"revenue\": 0.00,\n      \"months\": [\n        {\n          \"month\": \"2027-03\",\n          \"cost\": 1280.00,\n");
    try expectContains(json, "\"account\": null,\n      \"parent\": null,\n      \"cost\": 180.00,\n");
}

test "the cost in the table under a Gantt chart" {
    var r: Run = undefined;
    try setUp(&r);
    defer r.deinit();
    const a = r.arena.allocator();
    _ = try git_program.output(testing.io, a, r.tmp.dir, &.{ "init", "--quiet" });
    try write(r.tmp.dir, "plan/chart.md", "# Chart\n\n```skein\ngantt task\n```\n");
    const out_dir = try std.Io.Dir.path.join(a, &.{ r.root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = r.root }, .out = out_dir })).status);
    const chart = try r.tmp.dir.readFileAlloc(testing.io, "out/plan/chart.md", a, .limited(1 << 16));
    try expectContains(chart, "| Item | Start | Finish | Slack | After | Cost EUR |\n| --- | --- | --- | ---: | --- | ---: |\n");
    try expectContains(chart, "| 2027-03-01 | 2027-03-02 | **critical** 0 |  | 1280.00 |\n");
    // nothing booked, no cost
    try expectContains(chart, "| **critical** 0 | [`t.b`](plan.md#t.b) |  |\n");
}

test "what is wrong with rates, accounts and charges" {
    var r: Run = undefined;
    try setUp(&r);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/resources.toml",
        \\[people.ann]
        \\rate = 80
        \\day_rate = 640
        \\
        \\[accounts.web]
        \\parent = "nowhere"
        \\
    );
    var said = try r.check();
    try expectContains(said, "give a rate an hour or a day, not both");
    try expectContains(said, "there is no account 'nowhere'");
    try write(r.tmp.dir, ".skein/resources.toml", "[people.ann]\n[people.ben]\n[people.cy]\n[accounts.web]\n");
    try write(r.tmp.dir, "plan/plan.md", "%task[t.a effort=1 owner=ann account=dev paid=lots] Wrong.\n");
    said = try r.check();
    try expectContains(said, "t.a: 'dev' is not among the accounts of .skein/resources.toml");
    try expectContains(said, "t.a: finish_charge: 'lots' is no amount of money: a number, like 1250 or 1250.50");
}
