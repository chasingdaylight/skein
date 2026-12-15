//! Earned value of a plan (#462): `skein schedule --baseline NAME`
//! against a scenario of the plan, its bookings the hours spent; as JSON;
//! a name that is no baseline; and the block a document asks for.

// req: planning.earned-value, render.earned-value
const std = @import("std");
const testing = std.testing;

const Run = @import("plan_time.zig").Run;
const Workspace = @import("../../commands/Workspace.zig");
const render_command = @import("../../commands/render.zig");
const schedule_command = @import("../../commands/schedule.zig");

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.log.err("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

const plan =
    \\project p "P" 2027-03-01 - 2027-03-31 {
    \\  now 2027-03-03
    \\  scenario plan "Plan" { scenario base "Base" }
    \\}
    \\resource ann "Ann" { rate 100 }
    \\task m "M" { milestone depends b }
    \\task a "A" { effort 2d allocate ann booking ann 2027-03-01-09:00 +8h, 2027-03-02-09:00 +8h }
    \\task b "B" { effort 4d base:effort 2d depends a allocate ann }
    \\
;

fn run(r: *Run, baseline: ?[]const u8, json: bool) !Workspace.Outcome {
    const a = r.arena.allocator();
    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    return schedule_command.run(a, testing.io, .{ .common = .{ .root = root }, .baseline = baseline, .json = json });
}

test "earned value against a scenario of the plan" {
    var r: Run = undefined;
    try r.init(plan);
    defer r.deinit();
    const said = (try run(&r, "base", false)).text;
    try expectContains(said, "skein: earned value as of 2027-03-03, against the baseline base, in money:\n");
    // a rate of 100 a day: a is done in the baseline's days, its bookings the cost; b not begun
    try expectContains(said, "  the plan: BAC 400.00, PV 200.00, EV 200.00, AC 200.00; SV 0.00, CV 0.00; SPI 1.00, CPI 1.00; EAC 400.00, ETC 200.00, VAC 0.00\n");
    try expectContains(said, "  milestone m: BAC 400.00");
    const json = (try run(&r, "base", true)).text;
    try expectContains(json, "\"baseline\": \"base\",\n  \"as_of\": \"2027-03-03\",\n  \"unit\": \"money\",");
    try expectContains(json, "\"id\": \"b\",\n      \"bac\": 200.00,\n      \"pv\": 0.00,\n      \"ev\": 0.00,\n      \"ac\": 0.00,");
    // a milestone costs nothing and has no row
    try testing.expect(std.mem.find(u8, json, "\"kind\": \"task\",\n      \"id\": \"m\"") == null);
}

test "earned value: the S-curve and the table a document asks for" {
    var r: Run = undefined;
    try r.init(plan);
    defer r.deinit();
    const dir = r.tmp.dir;
    try dir.writeFile(testing.io, .{ .sub_path = "docs/ev.md", .data = "# EV\n\n```skein\nearned-value base tasks\n```\n\n```skein\nearned-value v9\n```\n" });
    const a = r.arena.allocator();
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(a, testing.io, .{ .common = .{ .root = root, .offline = true }, .out = out })).status);
    const page = try dir.readFileAlloc(testing.io, "out/docs/ev.md", a, .limited(1 << 16));
    // before the 2nd and the 3rd: a's two days planned, earned and spent in step
    try expectContains(page, "```mermaid\nxychart-beta\n  title \"Earned value against base\"\n  x-axis [\"03-02\", \"03-03\"]\n  y-axis \"money\" 0 --> 200\n  line [100.00, 200.00]\n  line [100.00, 200.00]\n  line [100.00, 200.00]\n```\n");
    try expectContains(page, "Earned value as of 2027-03-03, against the baseline base, in money.\n\n| | BAC | PV | EV | AC | SV | CV | SPI | CPI | EAC | ETC | VAC |\n| --- | ---: |");
    try expectContains(page, "| The plan | 400.00 | 200.00 | 200.00 | 200.00 | 0.00 | 0.00 | 1.00 | 1.00 | 400.00 | 200.00 | 0.00 |\n| milestone `m` | 400.00 |");
    try expectContains(page, "| task `b` | 200.00 | 0.00 | 0.00 | 0.00 | 0.00 | 0.00 | - | - | - | - | - |\n");
    try expectContains(page, "> **skein:** 'v9' is no baseline");
}

test "earned value: a name that is no baseline, and JSON without one" {
    var r: Run = undefined;
    try r.init(plan);
    defer r.deinit();
    const none = try run(&r, "v9", false);
    try testing.expectEqual(.misuse, none.status);
    try expectContains(none.text, "'v9' is no baseline");
    try testing.expectEqual(.misuse, (try run(&r, null, true)).status);
}
