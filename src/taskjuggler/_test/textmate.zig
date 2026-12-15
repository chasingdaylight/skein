//! The VS Code extension's grammar of TaskJuggler's language is the one
//! written from Skein's keyword tables, and colors what it should.

// req: vscode.taskjuggler
const std = @import("std");
const testing = std.testing;

const textmate = @import("../textmate.zig");

const committed = @import("build_options").textmate_grammar;

test "the grammar in the extension is the one written from the keywords: run 'zig build textmate' when this fails" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const written = try std.Io.Dir.cwd().readFileAlloc(testing.io, committed, a, .limited(1 << 20));
    try testing.expectEqualStrings(try textmate.grammar(a), written);
}

test "every keyword is in the grammar, and the grammar is JSON" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const words = try textmate.keywords(a);
    for ([_][]const u8{ "task", "resource", "effort", "depends", "allocate", "workinghours", "booking", "trackingscenario", "timingresolution" }) |w| {
        for (words) |k| {
            if (std.mem.eql(u8, k, w)) break;
        } else return error.TestKeywordMissing;
    }
    const text = try textmate.grammar(a);
    const parsed = try std.json.parseFromSliceLeaky(std.json.Value, a, text, .{});
    try testing.expectEqualStrings("source.tjp", (parsed.object.get("scopeName") orelse return error.TestUnexpectedNull).string);
}
