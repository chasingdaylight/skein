//! A TaskJuggler project read into Skein's terms.

// req: planning.taskjuggler
// cspell:ignore alap onend
const std = @import("std");
const testing = std.testing;

const Model = @import("../Model.zig");
const day = @import("../../planning/day.zig");
const parse = @import("../parse.zig");
const read = @import("../read.zig");

pub const project =
    \\project acme "Acme" 2027-03-01 - 2027-06-01 {
    \\  currency "EUR"
    \\  dailyworkinghours 8
    \\  workinghours sat, sun off
    \\  now 2027-03-10
    \\  timezone "Europe/Berlin"
    \\  scenario plan "Plan" { scenario late "Late" }
    \\  extend task { text Skein "Skein ID" }
    \\}
    \\
    \\macro owner [ allocate ${1} ]
    \\
    \\leaves holiday "Spring" 2027-04-02 - 2027-04-03
    \\
    \\account cost "Cost" {
    \\  account dev "Development"
    \\}
    \\account income "Income"
    \\balance cost income
    \\
    \\resource staff "Staff" {
    \\  resource ann "Ann" {
    \\    rate 640
    \\    limits { dailymax 6h weeklymax 30h }
    \\    leaves annual 2027-03-08 - 2027-03-13
    \\  }
    \\  resource ben "Ben" {
    \\    workinghours fri off
    \\    efficiency 1.5
    \\  }
    \\}
    \\
    \\task release "Release" {
    \\  chargeset dev
    \\  task design "Design" {
    \\    effort 5d
    \\    ${owner "ann"}
    \\    start 2027-03-01
    \\    priority 700
    \\  }
    \\  task build "Build" {
    \\    depends !design { gaplength 2d }
    \\    effort 3d
    \\    allocate ben { alternative ann }
    \\    late:effort 9d
    \\    limits { dailymax 4h }
    \\    complete 20
    \\  }
    \\  task ship "Ship" {
    \\    milestone
    \\    depends !build
    \\    chargeset income
    \\    charge 5000 onend
    \\    scheduling alap
    \\  }
    \\}
    \\
    \\taskreport plan "plan" {
    \\  formats html
    \\}
;

fn noFiles(_: *anyopaque, _: std.mem.Allocator, _: []const u8, _: []const u8) std.mem.Allocator.Error!?parse.Loader.Loaded {
    return null;
}

pub fn readText(arena: std.mem.Allocator, text: []const u8) !Model {
    var dummy: u8 = 0;
    const parsed = try parse.parse(arena, "acme.tjp", text, .{ .ctx = &dummy, .read = noFiles });
    return read.read(arena, parsed.statements);
}

test "a project: its interval, calendar, accounts, resources and tasks" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const m = try readText(arena.allocator(), project);
    try testing.expectEqualStrings("Acme", m.name);
    try testing.expectEqual(day.parse("2027-03-01"), m.start);
    try testing.expectEqual(day.parse("2027-05-31"), m.last);
    try testing.expectEqual(day.parse("2027-03-10"), m.now);
    try testing.expectEqualStrings("EUR", m.currency);
    try testing.expectEqual(@as(f64, 0), m.week[5]);
    try testing.expectEqual(@as(usize, 1), m.holidays.len);
    try testing.expectEqual(day.parse("2027-04-02"), m.holidays[0].last);

    try testing.expectEqual(@as(usize, 3), m.accounts.len);
    try testing.expectEqualStrings("cost", m.accounts[1].parent.?);
    try testing.expect(m.accounts[2].revenue);

    try testing.expectEqual(@as(usize, 3), m.resources.len);
    try testing.expect(m.isGroup("staff"));
    const ann = m.resource("ann").?;
    try testing.expectEqual(@as(?f64, 640), ann.rate);
    try testing.expectEqual(@as(?f64, 6), ann.limits[0]);
    try testing.expectEqual(@as(?f64, 30), ann.limits[1]);
    try testing.expectEqual(day.parse("2027-03-12"), ann.absent[0].last);
    try testing.expectEqual(@as(f64, 0), m.resource("ben").?.week.?[4]);

    try testing.expectEqual(@as(usize, 4), m.tasks.len);
    const design = m.tasks[1];
    try testing.expectEqualStrings("release.design", design.id);
    try testing.expectEqualStrings("release", design.parent.?);
    try testing.expectEqualStrings("5d", design.effort.?);
    try testing.expectEqualStrings("ann", design.allocate[0]);
    try testing.expectEqual(@as(?u32, 700), design.priority);
    const build = m.tasks[2];
    try testing.expectEqualStrings("release.design", build.depends[0].target);
    try testing.expectEqual(@as(u32, 2), build.depends[0].gap);
    try testing.expectEqualStrings("ben|ann", build.allocate[0]);
    try testing.expectEqualStrings("3d", build.effort.?);
    try testing.expectEqualStrings("4h", build.daily.?);
    const ship = m.tasks[3];
    try testing.expect(ship.milestone and ship.late);
    try testing.expectEqual(@as(?f64, 5000), ship.end_charge);
    try testing.expectEqualStrings("income", ship.account.?);
    try testing.expectEqualStrings("dev", m.tasks[0].account.?);

    // what is not taken is listed
    var skipped: std.ArrayList(u8) = .empty;
    for (m.skipped) |s| try skipped.print(arena.allocator(), "{s} ({d}, line {d}); ", .{ s.what, s.count, s.line });
    try testing.expectEqualStrings("project timezone (1, line 6); scenarios other than the first (1, line 7); values of scenarios other than the first (1, line 45); task complete (1, line 47); reports (1, line 58); ", skipped.items);
}

test "the Skein ID an export kept, as written now and before #536" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    for ([_][]const u8{ "Skein", "skein" }) |id| {
        const text = try arena.allocator().print("project p \"P\" 2027-03-01 - 2027-04-01\nextend task {{ text {s} \"Skein ID\" }}\ntask a \"A\" {{ {s} \"REQ-1\" }}\n", .{ id, id });
        const m = try readText(arena.allocator(), text);
        try testing.expectEqualStrings("REQ-1", m.tasks[0].skein_id.?);
        try testing.expectEqual(@as(usize, 0), m.skipped.len);
    }
}
