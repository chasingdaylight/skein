//! A zip written in memory, read back by std.zip: the files as they were.

// req: export.xlsx
const std = @import("std");
const testing = std.testing;

const Zip = @import("../Zip.zig");
const unzip = @import("unzip.zig");

test "a zip of stored files reads back, the same each time" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var z: Zip = .{ .arena = a };
    try z.add("[Content_Types].xml", "<Types/>");
    try z.add("xl/worksheets/sheet1.xml", "<worksheet>é</worksheet>");
    const bytes = try z.finish();
    var again: Zip = .{ .arena = a };
    try again.add("[Content_Types].xml", "<Types/>");
    try again.add("xl/worksheets/sheet1.xml", "<worksheet>é</worksheet>");
    try testing.expectEqualSlices(u8, bytes, try again.finish());

    try testing.expectEqualStrings("<Types/>", try unzip.read(a, bytes, "[Content_Types].xml"));
    try testing.expectEqualStrings("<worksheet>é</worksheet>", try unzip.read(a, bytes, "xl/worksheets/sheet1.xml"));
}
