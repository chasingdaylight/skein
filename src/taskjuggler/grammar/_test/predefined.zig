//! The macros tj3 defines itself (#471; the fourth reading on #457, question 8).

// req: planning.tj.language
const std = @import("std");
const testing = std.testing;

const timeformat = @import("../../timeformat.zig");
const dump = @import("dump.zig");

const parsed = dump.parsed;

test "projectstart, projectend, now and today, and what sets them again" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const now = timeformat.seconds(.{ .year = 2027, .month = 2, .day = 15, .hour = 10 }, 0);
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +2m {
        \\  currency "${projectstart} ${projectend} ${now} ${today}"
        \\  timeformat "%d.%m.%Y"
        \\  now 2027-03-10-12:00
        \\  currency "${now} ${today}"
        \\  markdate 2027-04-01
        \\  currency "${now} ${today}"
        \\}
    , .{ .now = now });
    try testing.expectEqualStrings("project ( p ) P _ ( 2027-03-01 + ( 2 m ) ) { " ++
        "currency 2027-03-01-00:00-+0000 2027-04-30-20:00-+0000 2027-02-15-10:00-+0000 2027-02-15; timeformat %d.%m.%Y; now 2027-03-10-12:00; " ++
        "currency 2027-03-10-12:00-+0000 10.03.2027; markdate 2027-04-01; currency 2027-03-10-12:00-+0000 01.04.2027; }; ", got);
}
