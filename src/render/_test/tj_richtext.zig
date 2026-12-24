//! TaskJuggler's rich text as Markdown (#482).

// req: planning.tj.reports
const std = @import("std");
const testing = std.testing;

const richtext = @import("../tj_report/richtext.zig");

fn none(_: *const anyopaque, _: []const u8) richtext.Error!?[]const u8 {
    return null;
}

fn report(_: *const anyopaque, id: []const u8) richtext.Error!?[]const u8 {
    return if (std.mem.eql(u8, id, "t")) "| A |\n| --- |\n" else null;
}

test "rich text as Markdown" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const g: richtext.Generators = .{ .ctx = undefined, .report = report, .query = none, .link = none };
    const md = try richtext.markdown(arena.allocator(),
        \\=== Plan ===
        \\Some ''italic'', '''bold''' and ''''code'''' text, <fcol:red>red</fcol>.
        \\
        \\* one
        \\** two
        \\# first
        \\----
        \\ kept as it is
        \\See [https://example.com the site] and [[Other|the other]].
        \\<[report id="t" ]>
        \\<[navigator id="menu"]>
    , g);
    try testing.expectEqualStrings(
        \\### Plan
        \\
        \\Some *italic*, **bold** and `code` text, red.
        \\
        \\- one
        \\   - two
        \\1. first
        \\
        \\---
        \\
        \\```text
        \\kept as it is
        \\```
        \\
        \\See [the site](https://example.com) and [the other](Other.md).
        \\| A |
        \\| --- |
        \\
        \\
    , md);
}
