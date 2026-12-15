//! A TaskJuggler project read into Skein's terms.

// req: planning.taskjuggler, planning.tj.import
// cspell:ignore alap onend
const std = @import("std");
const testing = std.testing;

const Model = @import("../Model.zig");
const day = @import("../../planning/day.zig");
const load = @import("../load.zig");
const Message = @import("../Message.zig");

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

/// What `text` means to Skein; a test fails on an error in it
pub fn readText(arena: std.mem.Allocator, text: []const u8) !Model {
    const loaded = try load.load(arena, "acme.tjp", text, .{}, .{});
    for (loaded.messages) |m| if (m.severity == .@"error") std.debug.print("acme.tjp:{d}: {s} ({s})\n", .{ m.at.line, m.text, m.id });
    try testing.expect(!loaded.failed);
    return loaded.model;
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
    try testing.expectEqual(@as(f64, 0), m.week.hours(5));
    try testing.expectEqual(@as(usize, 1), m.holidays.len);
    try testing.expectEqual(day.parse("2027-04-02"), m.holidays[0].last);

    try testing.expectEqual(@as(usize, 3), m.accounts.len);
    try testing.expectEqualStrings("cost", m.accounts[1].parent orelse return error.TestUnexpectedNull);
    try testing.expect(m.accounts[2].revenue);

    try testing.expectEqual(@as(usize, 3), m.resources.len);
    try testing.expect(m.isGroup("staff"));
    const ann = m.resource("ann") orelse return error.TestUnexpectedNull;
    try testing.expectEqual(@as(?f64, 640), ann.rate);
    try testing.expectEqual(@as(?f64, 6), ann.limits[0]);
    try testing.expectEqual(@as(?f64, 30), ann.limits[1]);
    try testing.expectEqual(day.parse("2027-03-12"), ann.absent[0].last);
    try testing.expectEqual(@as(f64, 0), ((m.resource("ben") orelse return error.TestUnexpectedNull).week orelse return error.TestUnexpectedNull).hours(4));

    try testing.expectEqual(@as(usize, 4), m.tasks.len);
    const design = m.tasks[1];
    try testing.expectEqualStrings("release.design", design.id);
    try testing.expectEqualStrings("release", design.parent orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("5d", design.effort orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("ann", design.allocate[0]);
    try testing.expectEqual(@as(?u32, 700), design.priority);
    const build = m.tasks[2];
    try testing.expectEqualStrings("release.design", build.depends[0].target);
    try testing.expectEqual(@as(i32, 2), build.depends[0].gap);
    try testing.expectEqualStrings("ben|ann", build.allocate[0]);
    try testing.expectEqualStrings("3d", build.effort orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("4h", build.daily orelse return error.TestUnexpectedNull);
    const ship = m.tasks[3];
    try testing.expect(ship.milestone and ship.late);
    try testing.expectEqual(@as(?f64, 5000), ship.end_charge);
    try testing.expectEqualStrings("income", ship.account orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("dev", m.tasks[0].account orelse return error.TestUnexpectedNull);

    // what is not taken is listed
    var skipped: std.ArrayList(u8) = .empty;
    for (m.skipped) |s| try skipped.print(arena.allocator(), "{s} ({d}, line {d}); ", .{ s.what, s.count, s.line });
    try testing.expectEqualStrings("scenarios other than the first (1, line 7); values of scenarios other than the first (1, line 45); task complete (1, line 47); reports (1, line 58); ", skipped.items);
}

test "the Skein ID an export kept, as written now and before #536" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    for ([_][]const u8{ "Skein", "skein" }) |id| {
        const text = try arena.allocator().print("project p \"P\" 2027-03-01 - 2027-04-01\nextend task {{ text {s} \"Skein ID\" }}\ntask a \"A\" {{ {s} \"REQ-1\" }}\n", .{ id, id });
        const m = try readText(arena.allocator(), text);
        try testing.expectEqualStrings("REQ-1", m.tasks[0].skein_id orelse return error.TestUnexpectedNull);
        try testing.expectEqual(@as(usize, 0), m.skipped.len);
    }
}

test "a plan Skein exported before #536 and #540: read, with warnings" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const text =
        \\project p "P" 2027-03-01 - 2027-04-01 {
        \\  balance cost income
        \\}
        \\account cost "Cost"
        \\account income "Income"
        \\extend task { text skein "Skein ID" }
        \\task a "A" { skein "REQ-1" }
    ;
    const loaded = try load.load(arena.allocator(), "old.tjp", text, .{}, .{});
    try testing.expect(!loaded.failed);
    var lines: [3]u32 = undefined;
    for (loaded.messages, 0..) |m, i| {
        try testing.expectEqualStrings("skein_old_export", m.id);
        try testing.expectEqual(Message.Severity.warning, m.severity);
        lines[i] = m.at.line;
    }
    try testing.expectEqual(@as(usize, 3), loaded.messages.len);
    try testing.expectEqualSlices(u32, &.{ 2, 6, 6 }, &lines);
    try testing.expect(loaded.model.accounts[1].revenue);
    try testing.expectEqualStrings("REQ-1", loaded.model.tasks[0].skein_id orelse return error.TestUnexpectedNull);
}

test "a property's own values: not those it inherits, the first scenario's, working hours added up" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const m = try readText(arena.allocator(),
        \\project p "P" 2027-03-01 - 2027-04-01 {
        \\  scenario plan "Plan" { scenario late "Late" }
        \\}
        \\account dev "Dev"
        \\resource ann "Ann" {
        \\  workinghours mon - fri 9:00 - 13:00
        \\  workinghours wed off
        \\}
        \\task top "Top" {
        \\  chargeset dev
        \\  priority 900
        \\  task sub "Sub" {
        \\    late:effort 9d
        \\    late:allocate ann
        \\    effort 2d
        \\  }
        \\}
    );
    const ann = (m.resource("ann") orelse return error.TestUnexpectedNull).week orelse return error.TestUnexpectedNull;
    try testing.expectEqual(@as(f64, 4), ann.hours(0));
    try testing.expectEqual(@as(f64, 0), ann.hours(2));
    try testing.expectEqual(@as(f64, 0), ann.hours(5));
    const sub = m.tasks[1];
    try testing.expectEqual(@as(?[]const u8, null), sub.account);
    try testing.expectEqual(@as(?u32, null), sub.priority);
    try testing.expectEqualStrings("2d", sub.effort orelse return error.TestUnexpectedNull);
    try testing.expectEqual(@as(usize, 0), sub.allocate.len);
    try testing.expectEqualStrings("dev", m.tasks[0].account orelse return error.TestUnexpectedNull);
    var skipped: std.ArrayList(u8) = .empty;
    for (m.skipped) |s| try skipped.print(arena.allocator(), "{s} ({d}, line {d}); ", .{ s.what, s.count, s.line });
    try testing.expectEqualStrings("scenarios other than the first (1, line 2); values of scenarios other than the first (1, line 14); ", skipped.items);
}
