//! A template's standards, which skein provides and never writes into the
//! project (#495); the copies an earlier skein wrote; and the copies a
//! project asks for (`[project] standards`).

// req: templates.standards-provided
const std = @import("std");
const testing = std.testing;

const check_command = @import("../../commands/check.zig");
const coverage_command = @import("../../commands/coverage.zig");
const init_command = @import("../../commands/init.zig");
const render_command = @import("../../commands/render.zig");
const Template = @import("../Template.zig");

/// what an earlier skein wrote beside the copies it kept out of git
const old_ignore = "# Written by skein from a template it carries, and kept out of git: skein provides this standard.\n*\n";

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

fn rootOf(a: std.mem.Allocator, tmp: anytype) ![]const u8 {
    return tmp.dir.realPathFileAlloc(testing.io, ".", a);
}

/// The text the template `name` provides at `path`, which is not in the
/// project's directory
pub fn provided(tmp: anytype, name: []const u8, path: []const u8) ![]const u8 {
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, path, .{}));
    return Template.dataOf(name, "project/", path) orelse error.TestUnexpectedNull;
}

/// Writes the template `name`'s standards into the project as an earlier
/// skein did, or plain copies when `ignore` is null
fn writeCopies(a: std.mem.Allocator, tmp: anytype, name: []const u8, ignore: ?[]const u8) !void {
    for (try Template.filesOf(a, name, "project/standards/")) |f| {
        const path = f.path["project/".len..];
        if (std.Io.Dir.path.dirnamePosix(path)) |parent| try tmp.dir.createDirPath(testing.io, parent);
        try tmp.dir.writeFile(testing.io, .{ .sub_path = path, .data = f.data });
    }
    if (ignore) |text| try tmp.dir.writeFile(testing.io, .{ .sub_path = try a.print("standards/{s}/.gitignore", .{name}), .data = text });
}

test "a template's standards come from skein, and nothing is written for them" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    try testing.expectEqual(.ok, (try init_command.run(a, testing.io, .{ .root = root, .templates = &.{"npr7123.1d"} })).status);
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    try testing.expect(std.mem.find(u8, config, "standards/") == null);
    // read as a read-only source, though the configuration names none, and still not written
    try expectContains((try check_command.run(a, testing.io, .{ .root = root })).text, "no problems");
    try expectContains((try coverage_command.run(a, testing.io, .{ .common = .{ .root = root } })).text, "complies-se links to se items: 0 of 62");
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "standards", .{}));
    // rendered, so that the links of the project's documents land
    const out_dir = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(a, testing.io, .{ .common = .{ .root = root }, .out = out_dir })).status);
    try expectContains(try tmp.dir.readFileAlloc(testing.io, "out/standards/npr7123.1d/requirements.md", a, .limited(1 << 20)), "SE-");
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "standards", .{}));

    // a project that named the source itself keeps its copy, and is told when it is unchanged
    try writeCopies(a, tmp, "npr7123.1d", null);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = try a.print("{s}\n[[sources]]\npath = \"standards/npr7123.1d\"\nread_only = true\n", .{config}) });
    try expectContains((try check_command.run(a, testing.io, .{ .root = root })).text, "standards/npr7123.1d is the template npr7123.1d's own text, unchanged: skein provides it, so the directory and its [[sources]] can go");
    const req = try tmp.dir.readFileAlloc(testing.io, "standards/npr7123.1d/requirements.md", a, .limited(1 << 20));
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "standards/npr7123.1d/requirements.md", .data = try a.print("{s}\nA note of the project's.\n", .{req}) });
    try testing.expect(std.mem.find(u8, (try check_command.run(a, testing.io, .{ .root = root })).text, "can go") == null);
}

test "the copy an earlier skein wrote is removed, once; one holding the project's files is kept" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);
    try testing.expectEqual(.ok, (try init_command.run(a, testing.io, .{ .root = root, .templates = &.{"npr7123.1d"} })).status);

    // as an earlier skein wrote it, one file in an older skein's text
    try writeCopies(a, tmp, "npr7123.1d", old_ignore);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "standards/npr7123.1d/requirements.md", .data = "# An older text\n" });
    try expectContains((try check_command.run(a, testing.io, .{ .root = root })).text, "removed standards/npr7123.1d, the copy an earlier skein wrote");
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "standards", .{}));
    const again = (try check_command.run(a, testing.io, .{ .root = root })).text;
    try expectContains(again, "no problems");
    try testing.expect(std.mem.find(u8, again, "removed") == null);

    // with a file of the project's in it: kept, and said to be unread
    try writeCopies(a, tmp, "npr7123.1d", old_ignore);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "standards/npr7123.1d/notes.md", .data = "Notes of the project's.\n" });
    try expectContains((try check_command.run(a, testing.io, .{ .root = root })).text, "skein provides this standard and does not read standards/npr7123.1d");
    _ = try tmp.dir.readFileAlloc(testing.io, "standards/npr7123.1d/notes.md", a, .limited(1 << 16));
    _ = try tmp.dir.readFileAlloc(testing.io, "standards/npr7123.1d/requirements.md", a, .limited(1 << 20));
}

test "copies where [project] standards says, kept up to date and read from there" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);
    try testing.expectEqual(.ok, (try init_command.run(a, testing.io, .{ .root = root, .templates = &.{"npr7123.1d"} })).status);
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = try std.mem.replaceOwned(u8, a, config, "[project]\n", "[project]\nstandards = \"docs/standards\"\n") });

    try expectContains((try check_command.run(a, testing.io, .{ .root = root })).text, "no problems");
    try expectContains((try coverage_command.run(a, testing.io, .{ .common = .{ .root = root } })).text, "complies-se links to se items: 0 of 62");
    const want = Template.dataOf("npr7123.1d", "project/", "standards/npr7123.1d/requirements.md") orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings(want, try tmp.dir.readFileAlloc(testing.io, "docs/standards/npr7123.1d/requirements.md", a, .limited(1 << 20)));
    // the project's to commit: no .gitignore keeps them out
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "docs/standards/npr7123.1d/.gitignore", .{}));
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "standards", .{}));
    // a copy changed or lost is written again
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "docs/standards/npr7123.1d/requirements.md", .data = "# Changed\n" });
    try expectContains((try check_command.run(a, testing.io, .{ .root = root })).text, "no problems");
    try testing.expectEqualStrings(want, try tmp.dir.readFileAlloc(testing.io, "docs/standards/npr7123.1d/requirements.md", a, .limited(1 << 20)));
}
