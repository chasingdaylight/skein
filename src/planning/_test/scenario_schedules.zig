//! Every active scenario of the plan scheduled (#481): stored beside the
//! first in each format, and checked, what is wrong in one alone said of it.

// req: planning.tj.scenarios, planning.stored
const std = @import("std");
const testing = std.testing;

const plan_time = @import("plan_time.zig");

const Run = plan_time.Run;

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.log.err("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

fn read(r: *Run, path: []const u8) ![]const u8 {
    return r.tmp.dir.readFileAlloc(testing.io, path, r.arena.allocator(), .limited(1 << 20));
}

test "each active scenario is stored beside the first, and checked" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-03-31 {
        \\  scenario plan "Plan" {
        \\    scenario late "Late"
        \\    scenario off "Off" { active no }
        \\  }
        \\}
        \\resource ann "Ann"
        \\task a "A" { effort 2d late:effort 5d allocate ann }
        \\
    );
    try r.tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = "[schedule]\nfile = \"plan.tjp\"\nalso = [\"json\", \"csv\"]\n\n[[sources]]\npath = \"docs\"\n" });
    const stored = try r.schedule();
    try expectContains(stored, "\n[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-02\n");
    try expectContains(stored, "\n[scenarios.late.items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-05\n");
    try testing.expect(std.mem.find(u8, stored, "off") == null);
    const csv = try read(&r, ".skein/schedule.csv");
    try testing.expect(std.mem.startsWith(u8, csv, "id,start,finish,mode,source,slack,critical,hours,wanted,cost,start_time,end_time,scenario\na,2027-03-01,2027-03-02,"));
    try expectContains(csv, ",plan\na,2027-03-01,2027-03-05,");
    try testing.expect(std.mem.endsWith(u8, csv, ",late\n"));
    const json = try read(&r, ".skein/schedule.json");
    try expectContains(json, "\"scenarios\"");
    try expectContains(json, "\"late\"");
    // what is stored is what the plan gives
    try testing.expect(std.mem.find(u8, try r.check(), "stored schedule") == null);
}

test "what is wrong in another scenario alone is said of it" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-03-31 {
        \\  scenario plan "Plan" { scenario late "Late" }
        \\}
        \\resource ann "Ann"
        \\task a "A" { effort 2d late:effort 30d allocate ann }
        \\
    );
    _ = try r.schedule();
    const said = try r.check();
    try expectContains(said, "in the scenario late: a: its 240.0 hours of effort do not fit in the plan's time, whose last day is 2027-03-30 (runaway)");
    try testing.expect(std.mem.find(u8, said, "stored schedule") == null);
}
