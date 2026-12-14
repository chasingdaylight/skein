//! A macro's call expanded as tj3 expands it: `${0}` the name, `${n}` the
//! arguments, the same `${n}` twice in a row put in once, `$${` (#471).

// req: planning.tj.language
const std = @import("std");
const testing = std.testing;

const Macros = @import("../Macros.zig");
const Source = @import("../Source.zig");

fn expanded(a: std.mem.Allocator, body: []const u8, args: []const []const u8) !struct { text: []const u8, e: Macros.Expansion } {
    const call: *Source.Call = try a.create(Source.Call);
    call.* = .{ .name = "m", .at = .{ .file = "p.tjp", .line = 9 }, .outer = null };
    const list = try a.alloc(Macros.Arg, args.len);
    for (args, list, 0..) |t, *arg, i| arg.* = .{ .text = t, .at = .{ .file = "p.tjp", .line = 9, .column = @intCast(10 * (i + 1)) } };
    const e = try Macros.expand(a, .{ .body = body, .at = .{ .file = "m.tji", .line = 2, .column = 5 } }, call, list);
    var out: std.ArrayList(u8) = .empty;
    for (e.pieces) |p| try out.appendSlice(a, p.text);
    return .{ .text = out.items, .e = e };
}

test "the name and the arguments put in, others left" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const r = try expanded(a, "${0}: ${1} and ${2}, not ${3}", &.{ "?m", "x", "y" });
    try testing.expectEqualStrings("?m: x and y, not ${3}", r.text);
    // each piece is from where it is written
    try testing.expectEqual(@as(u32, 20), r.e.pieces[2].at.column);
    try testing.expectEqual(@as(?*const Source.Call, null), r.e.pieces[2].call);
    try testing.expectEqualStrings(" and ", r.e.pieces[3].text);
    try testing.expectEqual(@as(u32, 5 + 10), r.e.pieces[3].at.column);
    try testing.expect(r.e.pieces[3].call != null);
}

test "the same argument twice in a row, and $${" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const r = try expanded(a, " ${1}${1} ${1}${2} $${1}", &.{ "m", "a", "b" });
    try testing.expectEqualStrings(" a${1} ab ${1}", r.text);
    try testing.expectEqual(@as(u32, 1), r.e.skipped);
    try testing.expect(!r.e.backslash);
    const empty = try expanded(a, "${1}", &.{ "m", "" });
    try testing.expect(empty.e.isEmpty());
    try testing.expect((try expanded(a, "${1}", &.{ "m", "a\\1" })).e.backslash);
}
