//! Any text read as a document or an item file gives items and problems:
//! never a panic or a leak (#494).

// req: principle.any-input
const std = @import("std");
const testing = std.testing;

const Fixture = @import("fixture.zig").Fixture;
const fuzz = @import("../../_test/fuzz.zig");
const markdown = @import("../../markdown.zig");

const corpus = [_][]const u8{
    "# Rules\n\n%rule[lex.a]{syntax} The text, see %[lex.b] and %[x:y].\n\n- %rule[lex.b] A part.\n  - nested\n    1. %term[t] deeper\n",
    "+++\nid = \"SRS-1\"\ntype = \"srs\"\npriority = \"low\"\nverification = \"test\"\nrefines = [\"SRS-2\"]\n+++\nThe text.\n",
    "---\ntitle: x\n---\n\n```c\n%rule[no] code\n```\n\n| a | b |\n| - | - |\n| x | y |\n\n> %term[q] quoted\n\n%test[t.1]{verifies=lex.a,stage=s0} **bold** text\n",
    "+++\nid = \"T\"\n",
    "%rule[a.b]{",
};

test "fuzz: documents and item files" {
    try testing.fuzz({}, one, .{ .corpus = &corpus });
}

fn one(_: void, smith: *testing.Smith) !void {
    var buf: [fuzz.most]u8 = undefined;
    const text = fuzz.input(smith, &buf);
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    try f.document("doc.md", text);
    try f.itemFile("item.md", text, "srs");
    try f.itemFile("plain.md", text, null);
    _ = try f.check();
    _ = try f.report.render(a);
    _ = try markdown.references.find(a, text);
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| _ = try markdown.Marker.parse(a, line);
}
