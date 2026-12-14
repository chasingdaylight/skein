//! A zip archive written in memory, its files stored as they are (no
//! compression), each dated 1980-01-01 so that the same files make the same
//! archive: what an `.xlsx` is (#463). std.zip reads them.

const std = @import("std");

const Zip = @This();

arena: std.mem.Allocator,
out: std.ArrayList(u8) = .empty,
central: std.ArrayList(u8) = .empty,
count: u16 = 0,

const Error = std.mem.Allocator.Error;

/// 1980-01-01, as MS-DOS dates a file
const dos_date: u16 = (1 << 5) | 1;
/// the file names are UTF-8
const utf8_flag: u16 = 1 << 11;

pub fn add(self: *Zip, name: []const u8, data: []const u8) Error!void {
    const a = self.arena;
    const crc = std.hash.Crc32.hash(data);
    const offset: u32 = @intCast(self.out.items.len);
    const size: u32 = @intCast(data.len);
    try self.int(&self.out, u32, 0x04034b50);
    try self.common(&self.out, crc, size, name);
    try self.int(&self.out, u16, 0); // extra
    try self.out.appendSlice(a, name);
    try self.out.appendSlice(a, data);

    try self.int(&self.central, u32, 0x02014b50);
    try self.int(&self.central, u16, 20); // made by
    try self.common(&self.central, crc, size, name);
    for ([_]u16{ 0, 0, 0, 0 }) |v| try self.int(&self.central, u16, v); // extra, comment, disk, internal
    try self.int(&self.central, u32, 0); // external
    try self.int(&self.central, u32, offset);
    try self.central.appendSlice(a, name);
    self.count += 1;
}

/// The archive, its central directory after the files
pub fn finish(self: *Zip) Error![]const u8 {
    const at: u32 = @intCast(self.out.items.len);
    const size: u32 = @intCast(self.central.items.len);
    try self.out.appendSlice(self.arena, self.central.items);
    try self.int(&self.out, u32, 0x06054b50);
    for ([_]u16{ 0, 0, self.count, self.count }) |v| try self.int(&self.out, u16, v);
    try self.int(&self.out, u32, size);
    try self.int(&self.out, u32, at);
    try self.int(&self.out, u16, 0); // comment
    return self.out.items;
}

/// From the version needed to the name's length, as both headers have them
fn common(self: *Zip, to: *std.ArrayList(u8), crc: u32, size: u32, name: []const u8) Error!void {
    for ([_]u16{ 20, utf8_flag, 0, 0, dos_date }) |v| try self.int(to, u16, v); // version, flags, stored, time, date
    for ([_]u32{ crc, size, size }) |v| try self.int(to, u32, v);
    try self.int(to, u16, @intCast(name.len));
}

fn int(self: *Zip, to: *std.ArrayList(u8), comptime T: type, v: T) Error!void {
    var b: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &b, v, .little);
    try to.appendSlice(self.arena, &b);
}

test {
    _ = @import("_test/zip.zig");
}
