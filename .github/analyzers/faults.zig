//! Code with faults the analyzers are to find, for their validation
//! (docs/swe/sdp.md, tools): CI runs each one on this file and checks that it
//! reports every rule `expected.txt` lists for it. Never built.

const std = @import("std");
const builtin = @import("builtin");

pub fn emptyCatch(dir: std.Io.Dir, io: std.Io) void {
    dir.deleteTree(io, "x") catch {};
}

pub fn swallowed(s: []const u8) ?u64 {
    return std.fmt.parseInt(u64, s, 10) catch null;
}

pub fn unwrapped(x: ?u8) u8 {
    const v = x;
    const y = v.?;
    return y;
}

pub fn deprecated(a: std.mem.Allocator) ![]u8 {
    return std.fmt.allocPrint(a, "{d}", .{1});
}

pub fn inlineImport() usize {
    const mem = @import("std").mem;
    return mem.page_size;
}

pub fn panics(a: std.mem.Allocator) []u8 {
    return a.alloc(u8, 1) catch @panic("OOM");
}

pub fn allocatorLast(n: usize, a: std.mem.Allocator) ![]u8 {
    return a.alloc(u8, n);
}

pub fn manyPointer(p: [*]const u8, n: usize) u8 {
    return if (n > 0) p[0] else 0;
}

pub fn prongs(x: enum { a, b, c }) u8 {
    return switch (x) {
        .a => 1,
        .b => 2,
        .c => 1,
    };
}

// a dash of the wrong kind: one — two
pub fn suppressed(x: ?u8) u8 {
    // zwanzig-disable-next-line optional-unwrap
    return x.?;
}

pub fn notSet() u8 {
    var x: u8 = undefined;
    x = 1;
    return x;
}

pub fn sysinfo() bool {
    return builtin.is_test;
}
