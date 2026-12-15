const std = @import("std");
const coverage = @import("../coverage.zig");

const report =
    \\<?xml version="1.0" ?>
    \\<coverage line-rate="0.5">
    \\  <sources><source>/home/runner/work/skein/skein/</source></sources>
    \\  <packages><package name="skein"><classes>
    \\    <class name="a" filename="src/a.zig">
    \\      <methods/>
    \\      <lines><line number="2" hits="1"/><line number="9" hits="0"/></lines>
    \\    </class>
    \\  </classes></package></packages>
    \\</coverage>
;

test "a report's lines, found by the project's path" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const r = try coverage.read(arena.allocator(), report);
    const lines = r.find("src/a.zig") orelse return error.TestUnexpectedNull;
    try std.testing.expectEqualSlices(u32, &.{ 2, 9 }, lines);
    try std.testing.expectEqual(null, r.find("b/a.zig"));
    try std.testing.expectEqual(null, r.find("src/b.zig"));
}

test "a function with no reported line, and a file with none" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const source =
        \\fn hit() void {
        \\    _ = 1;
        \\}
        \\fn missed() void {
        \\    _ = 1;
        \\}
        \\fn List(comptime T: type) type {
        \\    return []T;
        \\}
        \\fn zero() void {}
        \\
    ;
    const found = try coverage.gaps(a, source, &.{ 2, 10 });
    try std.testing.expectEqual(1, found.len);
    try std.testing.expectEqualStrings("missed", found[0].name);
    try std.testing.expectEqual(4, found[0].line);

    const whole = try coverage.gaps(a, source, null);
    try std.testing.expectEqual(1, whole.len);
    try std.testing.expectEqual(.file, whole[0].kind);

    const types =
        \\pub const Point = struct { x: i32, y: i32 };
        \\const table = [_]u8{ 1, 2 };
        \\fn List(comptime T: type) type {
        \\    return []T;
        \\}
        \\inline fn quoted(comptime s: []const u8) []const u8 {
        \\    return "\"" ++ s ++ "\"";
        \\}
        \\fn hours(comptime h: f64) f64 {
        \\    return h * 3600;
        \\}
        \\
    ;
    try std.testing.expectEqual(0, (try coverage.gaps(a, types, null)).len);
    // a function that takes a value at run time runs then, inline or not
    try std.testing.expectEqual(1, (try coverage.gaps(a, "inline fn twice(x: u8) u8 {\n    return x * 2;\n}\n", &.{})).len);
    try std.testing.expectEqual(1, (try coverage.gaps(a, "fn twice(comptime T: type, x: T) T {\n    return x * 2;\n}\n", &.{})).len);
    // and one of no parameters is never evaluated at compile time alone
    try std.testing.expectEqual(1, (try coverage.gaps(a, "fn one() u8 {\n    return 1;\n}\n", &.{})).len);
}
