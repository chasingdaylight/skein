//! A requirement's bugs, as `skein trace` and the editor's trace view show
//! them, from the mirror.

// req: forge.bugs.shown
const std = @import("std");
const testing = std.testing;
const Io = std.Io;

const Server = @import("../../lsp/Server.zig");
const jsonrpc = @import("../../lsp/jsonrpc.zig");
const trace = @import("../../commands/trace.zig");
const uri_paths = @import("../../lsp/uri.zig");

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

fn write(dir: Io.Dir, path: []const u8, data: []const u8) !void {
    if (Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

/// A project whose mirror holds bug #3, against `lex.a` and the former ID of
/// `lex.renamed`, a closed bug #7 against `lex.a`, and #8, which is no bug
fn project(dir: Io.Dir) !void {
    try write(dir, ".skein/config.toml", "[project]\nname = \"example\"\n[[sources]]\npath = \"spec\"\n\n[forge]\nrepository = \"o/r\"\n");
    try write(dir, ".skein/types/rule.toml", "");
    try write(dir, "spec/lex.md", "%rule[lex.a] A.\n\n%rule[lex.renamed aliases=lex.old] Renamed.\n\n%rule[lex.c] Sound.\n");
    try write(dir, ".skein/mirror/mirror.toml", "kind = \"github\"\nrepository = \"o/r\"\n");
    try write(dir, ".skein/mirror/issues/3.toml", "number = 3\ntitle = \"Wrong count\"\nstate = \"open\"\nlabels = [\"bug\", \"severity: 3\"]\nbody = \"Requirements: lex.a, lex.old\"\n");
    try write(dir, ".skein/mirror/issues/7.toml", "number = 7\ntitle = \"Was wrong\"\nstate = \"closed\"\nlabels = [\"bug\"]\nbody = \"%[lex.a] broke.\"\n");
    try write(dir, ".skein/mirror/issues/8.toml", "number = 8\ntitle = \"A plan\"\nstate = \"open\"\nlabels = [\"feature\"]\nbody = \"Requirements: lex.c\"\n");
}

test "skein trace lists the bugs against an item" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try project(tmp.dir);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);

    const text = (try trace.run(a, testing.io, .{ .common = .{ .root = root, .offline = true }, .id = "lex.a" })).text;
    try expectContains(text, "Bugs:\n  #3 (open, severity 3): Wrong count  https://github.com/o/r/issues/3\n  #7 (closed): Was wrong  https://github.com/o/r/issues/7\n");
    try expectContains((try trace.run(a, testing.io, .{ .common = .{ .root = root, .offline = true }, .id = "lex.renamed" })).text, "#3 (open, severity 3)");
    try testing.expect(std.mem.find(u8, (try trace.run(a, testing.io, .{ .common = .{ .root = root, .offline = true }, .id = "lex.c" })).text, "Bugs:") == null);

    const j = (try trace.run(a, testing.io, .{ .common = .{ .root = root, .offline = true }, .id = "lex.renamed", .json = true })).text;
    const v = try std.json.parseFromSliceLeaky(std.json.Value, a, j, .{});
    const list = (v.object.get("bugs") orelse return error.TestUnexpectedNull).array.items;
    try testing.expectEqual(1, list.len);
    try testing.expectEqual(3, (list[0].object.get("number") orelse return error.TestUnexpectedNull).integer);
    try testing.expectEqualStrings("3", (list[0].object.get("severity") orelse return error.TestUnexpectedNull).string);
}

test "the editor's trace view lists the bugs against an item" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try project(tmp.dir);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    var server: Server = .{ .gpa = testing.allocator, .io = testing.io, .out = &out.writer, .version = "test" };
    defer server.deinit();
    try server.handle(a, try a.print("{{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{{\"rootUri\":\"{s}\"}}}}", .{try uri_paths.fromPath(a, root, server.style)}));
    out.clearRetainingCapacity();
    try server.handle(a, "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"skein/trace\",\"params\":{\"id\":\"lex.a\"}}");
    var reader: Io.Reader = .fixed(out.written());
    const body = try jsonrpc.readMessage(a, &reader) orelse return error.TestUnexpectedNull;
    const v = try std.json.parseFromSliceLeaky(std.json.Value, a, body, .{});
    const result = v.object.get("result") orelse return error.TestUnexpectedNull;
    const html = (result.object.get("html") orelse return error.TestUnexpectedNull).string;
    try expectContains(html, "Bugs</h2>");
    try expectContains(html, "href=\"https://github.com/o/r/issues/3\"");
    try expectContains(html, "open, severity 3");
    try expectContains(html, "Was wrong");
}
