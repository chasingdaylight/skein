//! What the fuzz tests share (#494). Each runs its corpus and an empty
//! input in `zig build test`; `zig build fuzz --fuzz` feeds them the
//! fuzzer's inputs.

const std = @import("std");

/// The most bytes of one input the fuzzer makes
pub const most = 1 << 14;

/// The input: a corpus entry as it is, or the fuzzer's bytes in `buf`
pub fn input(smith: *std.testing.Smith, buf: *[most]u8) []const u8 {
    if (smith.in) |in| return in;
    return buf[0..smith.slice(buf)];
}
