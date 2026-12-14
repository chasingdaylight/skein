//! Times as tj3 writes them (#471).

const std = @import("std");
const testing = std.testing;

const timeformat = @import("../timeformat.zig");

test "the default format, and timeformat's directives" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const at = timeformat.seconds(.{ .year = 2027, .month = 3, .day = 1, .hour = 9 }, 0);
    try testing.expectEqualStrings("2027-03-01-09:00-+0000", try timeformat.default(a, at, 0));
    try testing.expectEqualStrings("2027-03-01-09:00:05-+0000", try timeformat.default(a, at + 5, 0));
    try testing.expectEqualStrings("2027-03-01-10:30-+0130", try timeformat.default(a, at, 90));
    try testing.expectEqualStrings("2027-02-28-23:00--1000", try timeformat.default(a, at, -600));
    // 2027-03-01 is a Monday, the 60th day of the year
    try testing.expectEqualStrings("Mon Monday 1 1 Mar March 060 Q1 09AM 27 %k", try timeformat.format(a, "%a %A %u %w %b %B %j Q%Q %I%p %y %k", at, 0));
    const zoned = timeformat.seconds(.{ .year = 2027, .month = 3, .day = 1, .hour = 9, .zone = 60 }, 0);
    try testing.expectEqual(at - 3600, zoned);
}
