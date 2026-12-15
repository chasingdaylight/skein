const std = @import("std");
const check = @import("../check.zig");

/// The rules found in `source`, a file named `stem`.zig, in order
fn rules(a: std.mem.Allocator, stem: []const u8, source: [:0]const u8) ![]check.Rule {
    var out: std.ArrayList(check.Rule) = .empty;
    for (try check.file(a, stem, source)) |f| try out.append(a, f.rule);
    return out.items;
}

fn expect(stem: []const u8, source: [:0]const u8, want: []const check.Rule) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualSlices(check.Rule, want, try rules(arena.allocator(), stem, source));
}

test "catch @panic, with or without a capture" {
    try expect("a",
        \\fn f(a: Allocator) !void {
        \\    _ = a.alloc(u8, 1) catch @panic("OOM");
        \\    _ = a.alloc(u8, 1) catch |e| @panic(@errorName(e));
        \\    _ = a.alloc(u8, 1) catch unreachable;
        \\}
        \\
    , &.{ .catch_panic, .catch_panic });
}

test "the builtin module as sysinfo" {
    try expect("a",
        \\const builtin = @import("builtin");
        \\const sysinfo = @import("builtin");
        \\const std = @import("std");
        \\
    , &.{.builtin_name});
}

test "the allocator first, after a receiver and comptime parameters" {
    try expect("People",
        \\fn a(gpa: Allocator, x: u8) void {}
        \\fn b(x: u8, gpa: std.mem.Allocator) void {}
        \\fn c(comptime T: type, gpa: Allocator, io: Io, x: T) void {}
        \\fn m(io: Io, gpa: Allocator) void {}
        \\fn d(p: *People, gpa: Allocator) void {}
        \\fn e(p: *const People, x: u8, gpa: Allocator) void {}
        \\const Inner = struct {
        \\    fn f(self: Inner, gpa: Allocator) void {}
        \\    fn g(p: People, gpa: Allocator) void {}
        \\    fn h(self: Other, gpa: Allocator) void {}
        \\    fn k(ctx: *anyopaque, gpa: Allocator) void {}
        \\    fn n(ctx: ?*anyopaque, gpa: Allocator) void {}
        \\};
        \\
    , &.{ .allocator_first, .allocator_first, .allocator_first, .allocator_first });
}

test "slices, not many-item pointers, except across a C boundary" {
    try expect("a",
        \\fn f(p: [*]const u8, n: usize) void {}
        \\fn g(p: [*:0]const u8) void {}
        \\export fn h(p: [*]const u8, n: usize) void {}
        \\fn k(p: [*]const u8) callconv(.c) void {}
        \\fn s(p: []const u8) void {}
        \\
    , &.{ .many_pointer, .many_pointer });
}

test "one prong per distinct value" {
    try expect("a",
        \\fn f(x: E) u8 {
        \\    return switch (x) {
        \\        .a => 1,
        \\        .b => 2,
        \\        .c => 1,
        \\        .d => |v| v,
        \\        else => 1,
        \\    };
        \\}
        \\fn g(x: E) []const u8 {
        \\    return switch (x) {
        \\        .a => "a",
        \\        .b => "b",
        \\    };
        \\}
        \\
    , &.{.switch_prong});
}

test "em dashes, in comments and strings" {
    try expect("a", "// one \u{2014} two\nconst s = \"x \u{2014} y\";\n", &.{ .em_dash, .em_dash });
}

test "a long file, and one too long" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var src: std.ArrayList(u8) = .empty;
    for (0..check.long_lines + 1) |_| try src.appendSlice(a, "const x = 1;\n");
    try std.testing.expectEqualSlices(check.Rule, &.{.file_long}, try rules(a, "a", try src.toOwnedSliceSentinel(a, 0)));
    var big: std.ArrayList(u8) = .empty;
    for (0..check.too_long_lines + 1) |_| try big.appendSlice(a, "\n");
    try std.testing.expectEqualSlices(check.Rule, &.{.file_too_long}, try rules(a, "a", try big.toOwnedSliceSentinel(a, 0)));
}

test "codestyle-ignore on the line or the one before" {
    try expect("a",
        \\const builtin = @import("builtin"); // codestyle-ignore: CS002 a reason
        \\// codestyle-ignore: CS004 a reason
        \\fn f(p: [*]const u8) void {}
        \\fn g(p: [*]const u8) void {} // codestyle-ignore: CS002 a reason
        \\
    , &.{.many_pointer});
}

test "a suppression names its rule and gives its reason" {
    try expect("a",
        \\// zwanzig-disable-next-line optional-unwrap -- a reason
        \\// zwanzig-disable-next-line optional-unwrap
        \\// zwanzig-disable-next-line: optional-unwrap -- a reason
        \\// zwanzig-disable-next-line -- a reason
        \\// ziglint-ignore: Z026 a reason
        \\// ziglint-ignore: Z026
        \\x(); // ziglint-ignore: a reason
        \\// codestyle-ignore: CS004
        \\// zlint-disable-next-line unused-decls -- a reason
        \\const s = "// zwanzig-disable-next-line";
        \\
    , &.{ .suppression, .suppression, .suppression, .suppression, .suppression, .suppression, .suppression });
}

test "a file that does not parse gets only the checks of its text" {
    try expect("a", "fn f( {\n// \u{2014}\n", &.{.em_dash});
}

test "the position of a finding" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try check.file(arena.allocator(), "a", "const std = @import(\"std\");\n    const builtin = @import(\"builtin\");\n");
    try std.testing.expectEqual(@as(usize, 1), found.len);
    try std.testing.expectEqual(@as(usize, 2), found[0].line);
    try std.testing.expectEqual(@as(usize, 11), found[0].column);
}
