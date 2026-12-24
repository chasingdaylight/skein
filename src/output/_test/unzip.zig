//! A file of a zip archive in memory, as std.zip extracts it.

const std = @import("std");
const testing = std.testing;

pub fn read(arena: std.mem.Allocator, bytes: []const u8, name: []const u8) ![]const u8 {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "archive.zip", .data = bytes });
    const file = try tmp.dir.openFile(testing.io, "archive.zip", .{});
    defer file.close(testing.io);
    var buf: [4096]u8 = undefined;
    var reader = file.reader(testing.io, &buf);
    try tmp.dir.createDirPath(testing.io, "out");
    var out = try tmp.dir.openDir(testing.io, "out", .{});
    defer out.close(testing.io);
    try std.zip.extract(out, &reader, .{});
    return out.readFileAlloc(testing.io, name, arena, .limited(1 << 24));
}
