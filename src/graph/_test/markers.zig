//! Markers read into items: where one is read, the words after its ID, and
//! the mistakes that make no item.

// req: items.marker.types-only, items.marker.words, items.marker.repeated, items.marker.mistakes, items.marker.inline
const std = @import("std");
const testing = std.testing;

const Fixture = @import("fixture.zig").Fixture;

fn ids(f: *Fixture) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (f.items.items) |item| try out.print(f.arena.allocator(), "{s} ", .{item.id});
    return out.items;
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

test "a marker at the start of a line or a list entry is read; elsewhere, indented or in code it is text" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.document("spec/where.md",
        \\Text before it.
        \\%rule[a.one syntax] On a line of its own after text: an item.
        \\
        \\Prose with 100%rule[a.two syntax] inside it.
        \\
        \\ %rule[a.three syntax] Indented, it is text.
        \\
        \\```text
        \\%rule[a.four syntax] In code, text.
        \\```
        \\
        \\- %rule[a.five syntax] A list entry.
        \\
        \\%rule[a.six syntax]
        \\
        \\Its text after a blank line.
        \\
    );
    try f.expectProblems("");
    try testing.expectEqualStrings("a.one a.five a.six ", try ids(&f));
    try testing.expectEqualStrings("Its text after a blank line.", f.items.items[2].text);
}

test "the words after the ID: status= and category= alone, links and attributes, keys given again" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.document("spec/words.md",
        \\%rule[a.one category=legality stage=s1 see=a.two see=a.three] Text.
        \\
        \\%test[t.one status=retired verifies=a.one] Text.
        \\
        \\%rule[a.two syntax see="a.three"] Text.
        \\
        \\%rule[a.three syntax aliases=old.x aliases=old.y] Text.
        \\
    );
    try f.expectProblems("");
    const one = f.items.items[0];
    try testing.expectEqualStrings("legality", one.category orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("s1", one.attribute("stage") orelse return error.TestUnexpectedNull);
    try testing.expectEqual(2, one.links.len);
    try testing.expectEqualStrings("retired", f.items.items[1].status orelse return error.TestUnexpectedNull);
    // a quoted value is one value
    try testing.expectEqual(1, f.items.items[2].links.len);
    try testing.expectEqualStrings("a.three", f.items.items[2].links[0].target);
    // aliases given twice are both kept
    const three = f.items.items[3];
    try testing.expectEqual(2, three.aliases.len);
    try testing.expectEqualStrings("old.y", three.aliases[1]);
}

test "a marker with a mistake is reported where it is and makes no item; a bad word still does" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.document("spec/bad.md",
        \\%rule[] No ID.
        \\
        \\%rule[a.b!c syntax] A character an ID cannot have.
        \\
        \\%rule[a.c =x] A word that starts with '='.
        \\
        \\%rule[a.d stage=] A key with no value.
        \\
        \\%rule[a.e see="a.f] A quote left open.
        \\
        \\%rule[a.g syntax wrong] A word that is neither.
        \\
        \\See %[a.g].
        \\
    );
    var graph = try f.check();
    _ = &graph;
    const said = try f.report.render(f.arena.allocator());
    try expectContains(said, "spec/bad.md:1:1: error: %rule[...]: the brackets hold no ID");
    try expectContains(said, "spec/bad.md:3:1: error: ");
    try expectContains(said, "an ID is letters, digits, '.', '-' and '_'");
    try expectContains(said, "spec/bad.md:5:1: error: %rule[a.c]: '=' needs a key before it");
    try expectContains(said, "spec/bad.md:7:1: error: %rule[a.d]: a value is missing after '=' or a comma");
    // the open quote takes the closing bracket in
    try expectContains(said, "spec/bad.md:9:1: error: %rule[...]: the marker is not closed by ']'");
    try expectContains(said, "spec/bad.md:11:1: error: a.g: 'wrong'");
    // only a.g is an item, and the reference to it is sound
    try testing.expectEqualStrings("a.g ", try ids(&f));
    try testing.expect(std.mem.find(u8, said, "spec/bad.md:13") == null);
}
