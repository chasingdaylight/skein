//! Where each character comes from: a file, or a piece of a macro's
//! expansion (#471).

// req: planning.tj.language
const std = @import("std");
const testing = std.testing;

const Source = @import("../Source.zig");

fn at(s: *Source) []const u8 {
    const p = s.here();
    // zwanzig-disable-next-line swallowed-error -- a test's label
    return s.arena.print("{s}:{d}:{d}", .{ p.file, p.line, p.column }) catch "";
}

test "a file's characters, lines and columns" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var s: Source = try .init(arena.allocator(), "plan.tjp", "ab\ncé d");
    try testing.expectEqualStrings("plan.tjp:1:1", at(&s));
    s.skip(3);
    try testing.expectEqualStrings("plan.tjp:2:1", at(&s));
    s.skip(3);
    // a character of two bytes is one column
    try testing.expectEqualStrings("plan.tjp:2:3", at(&s));
    try testing.expectEqual(@as(?u8, ' '), s.next());
    try testing.expectEqual(@as(?u8, 'd'), s.next());
    try testing.expect(s.atFileEnd());
    try testing.expectEqual(@as(?u8, null), s.next());
    try testing.expectEqual(@as(?u8, null), s.peek());
    try testing.expect(!s.leaveFile());
}

test "an expansion's pieces, then the file again" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // `${who "ann"}` at plan.tjp:3:9; its body `a ${1}` at macros.tji:1:13
    var s: Source = try .init(a, "plan.tjp", " x");
    const call: Source.Call = .{ .name = "who", .at = .{ .file = "plan.tjp", .line = 3, .column = 9 }, .outer = null };
    try s.push(.expansion, "!", .{ .file = "macros.tji", .line = 1, .column = 18 }, &call);
    try s.push(.expansion, "ann", .{ .file = "plan.tjp", .line = 3, .column = 15 }, null);
    try s.push(.expansion, "a ", .{ .file = "macros.tji", .line = 1, .column = 13 }, &call);
    try testing.expectEqualStrings("macros.tji:1:13", at(&s));
    try testing.expectEqual(&call, s.current() orelse return error.TestUnexpectedNull);
    // reading goes on into the next piece, and past the expansion's end
    try testing.expectEqual(@as(?u8, 'n'), s.peekAt(3));
    try testing.expectEqual(@as(?u8, '!'), s.peekAt(5));
    try testing.expectEqual(@as(?u8, ' '), s.peekAt(6));
    s.skip(2);
    // the argument is written at the call, in the file's own text
    try testing.expectEqualStrings("plan.tjp:3:15", at(&s));
    try testing.expectEqual(@as(?*const Source.Call, null), s.current());
    s.skip(3);
    try testing.expectEqualStrings("macros.tji:1:18", at(&s));
    s.skip(1);
    try testing.expectEqualStrings("plan.tjp:1:1", at(&s));
}

test "an included file ends before the file that includes it goes on" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var s: Source = try .init(a, "plan.tjp", "b");
    try s.push(.file, "a", .{ .file = "inc.tji" }, null);
    try testing.expectEqual(2, (try s.files(a)).len);
    try testing.expectEqual(@as(?u8, null), s.peekAt(1));
    s.skip(1);
    try testing.expect(s.atFileEnd());
    try testing.expectEqual(@as(?u8, null), s.next());
    try testing.expect(s.leaveFile());
    try testing.expectEqual(@as(?u8, 'b'), s.next());
}

test "a call inside a macro's body knows the call in the file" {
    const outer: Source.Call = .{ .name = "a", .at = .{ .file = "plan.tjp", .line = 7, .column = 3 }, .outer = null };
    const inner: Source.Call = .{ .name = "b", .at = .{ .file = "plan.tjp", .line = 1, .column = 14 }, .outer = &outer };
    try testing.expectEqual(@as(u32, 7), inner.site().line);
    try testing.expectEqual(@as(u32, 2), inner.depth());
}
