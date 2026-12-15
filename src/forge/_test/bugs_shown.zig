//! A requirement's bugs, as `skein trace` and the editor's trace view show
//! them, from the mirror.

// req: forge.bugs.shown
const std = @import("std");
const testing = std.testing;
const Io = std.Io;

const Server = @import("../../lsp/Server.zig");
const jsonrpc = @import("../../lsp/jsonrpc.zig");
const coverage = @import("../../commands/coverage.zig");
const render = @import("../../commands/render.zig");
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
    try write(dir, "spec/bugs.md", "# Bugs\n\n```skein\nbugs\n```\n");
    try write(dir, ".skein/mirror/mirror.toml", "kind = \"github\"\nrepository = \"o/r\"\n");
    try write(dir, ".skein/mirror/issues/3.toml", "number = 3\ntitle = \"Wrong count\"\nstate = \"open\"\nlabels = [\"bug\", \"severity: 3\"]\nbody = \"Requirements: lex.a, lex.old\"\n");
    try write(dir, ".skein/mirror/issues/7.toml", "number = 7\ntitle = \"Was wrong\"\nstate = \"closed\"\nlabels = [\"bug\"]\nbody = \"%[lex.a] broke.\"\n");
    try write(dir, ".skein/mirror/issues/9.toml", "number = 9\ntitle = \"Missing\"\nstate = \"open\"\nlabels = [\"bug\"]\nbody = \"Requirements: none\"\n");
    try write(dir, ".skein/mirror/issues/10.toml", "number = 10\ntitle = \"Odd\"\nstate = \"open\"\nlabels = [\"bug\"]\nbody = \"Requirements: lex.zz\"\n");
    try write(dir, ".skein/mirror/issues/11.toml", "number = 11\ntitle = \"Unsaid\"\nstate = \"open\"\nlabels = [\"bug\"]\nbody = \"It fails.\"\n");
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

test "skein coverage counts the items with open bugs" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try project(tmp.dir);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const text = (try coverage.run(a, testing.io, .{ .common = .{ .root = root, .offline = true } })).text;
    try expectContains(text, "items with open bugs: 2\n    lex.a  #3\n    lex.renamed  #3\n");
    const j = (try coverage.run(a, testing.io, .{ .common = .{ .root = root, .offline = true }, .json = true })).text;
    const v = try std.json.parseFromSliceLeaky(std.json.Value, a, j, .{});
    const open = (v.object.get("open_bugs") orelse return error.TestUnexpectedNull).array.items;
    try testing.expectEqual(2, open.len);
    try testing.expectEqualStrings("lex.a", (open[0].object.get("item") orelse return error.TestUnexpectedNull).string);
    try expectContains((try coverage.run(a, testing.io, .{ .common = .{ .root = root, .offline = true }, .markdown = true })).text, "2 items with open bugs");
}

test "rendered, an item says its open bugs, and the page bugs lists them all" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try project(tmp.dir);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const out_dir = try Io.Dir.path.join(a, &.{ root, "out" });
    _ = try render.run(a, testing.io, .{ .common = .{ .root = root, .offline = true }, .out = out_dir });
    const lex = try tmp.dir.readFileAlloc(testing.io, "out/spec/lex.md", a, .limited(1 << 16));
    try expectContains(lex, "[lex.a](#lex.a)** *(open bug [#3](https://github.com/o/r/issues/3))* A.");
    try expectContains(lex, "[lex.c](#lex.c)** Sound.");
    const page = try tmp.dir.readFileAlloc(testing.io, "out/spec/bugs.md", a, .limited(1 << 16));
    try expectContains(page, "| [#3](https://github.com/o/r/issues/3) | open, severity 3 | Wrong count | [lex.a](lex.md#lex.a), [lex.renamed](lex.md#lex.renamed) |");
    try expectContains(page, "| [#7](https://github.com/o/r/issues/7) | closed | Was wrong | [lex.a](lex.md#lex.a) |");
    try expectContains(page, "| Missing | none: a missing requirement |");
    try expectContains(page, "| Odd | `lex.zz` *(no such item)* |");
    try expectContains(page, "| Unsaid | *names none* |");
    try testing.expect(std.mem.find(u8, page, "A plan") == null);
}
