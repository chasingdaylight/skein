//! A form's text added to a file: a file that cannot be read or written
//! refuses the save, rather than being taken for an empty one (#450).

// req: serve.edit, principle.no-silent-mistakes
const std = @import("std");
const testing = std.testing;

const item_form = @import("../item_form.zig");

test "text is added after what the file holds, as a paragraph in a document" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "item.md", .data = "---\nid: X-1\n---\n" });
    try testing.expectEqual(null, try item_form.append(a, testing.io, tmp.dir, "item.md", "The text.\n", false));
    try testing.expectEqualStrings("---\nid: X-1\n---\nThe text.\n", try tmp.dir.readFileAlloc(testing.io, "item.md", a, .limited(1 << 10)));
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "doc.md", .data = "# Doc\n" });
    try testing.expectEqual(null, try item_form.append(a, testing.io, tmp.dir, "doc.md", "%req[R-1] New.\n", true));
    try testing.expectEqualStrings("# Doc\n\n%req[R-1] New.\n", try tmp.dir.readFileAlloc(testing.io, "doc.md", a, .limited(1 << 10)));
}

test "a file that cannot be read is refused, and left as it is" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    // a directory in the file's place: it cannot be read as one
    try tmp.dir.createDirPath(testing.io, "item.md");
    const why = (try item_form.append(a, testing.io, tmp.dir, "item.md", "The text.\n", false)) orelse return error.TestUnexpectedNull;
    try testing.expect(std.mem.startsWith(u8, why, "item.md cannot be read ("));
    // nor can one that is not there
    try testing.expect(std.mem.startsWith(u8, (try item_form.append(a, testing.io, tmp.dir, "gone.md", "x\n", false)) orelse return error.TestUnexpectedNull, "gone.md cannot be read ("));
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "gone.md", .{}));
}
