//! The requests of the editor's views, code lenses and quick fixes, on a
//! project on disk.

// req: lsp.items, lsp.views, lsp.lens, lsp.fixes
// cspell:ignore syntx tokn verifes
const std = @import("std");
const testing = std.testing;
const Io = std.Io;
const json = std.json;

const Server = @import("../Server.zig");
const jsonrpc = @import("../jsonrpc.zig");
const uri_paths = @import("../uri.zig");

fn write(dir: Io.Dir, path: []const u8, data: []const u8) !void {
    if (Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

const lex =
    \\# Lexical structure
    \\
    \\%rule[lex.token syntx] A token, the smallest unit.
    \\
    \\%rule[lex.keywords syntax] The keywords, see %[lex.tokn].
    \\
    \\%case[c.one verifies=lex.token] Checks.
    \\
    \\%case[c.two verifes=lex.keywords] Checks more.
    \\
    \\%case[c.three verifies=lex.old] Checks the renamed.
    \\
;

const Session = struct {
    arena: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    out: Io.Writer.Allocating,
    server: Server,
    root: []const u8,
    next_id: i64 = 1,

    fn init(self: *Session) !void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
        self.out = .init(testing.allocator);
        self.next_id = 1;
        const dir = self.tmp.dir;
        try write(dir, ".skein/config.toml", "[project]\nname = \"example\"\n[[sources]]\npath = \"spec\"\n");
        try write(dir, ".skein/types/rule.toml", "categories = [\"syntax\"]\n");
        try write(dir, ".skein/types/case.toml", "");
        try write(dir, ".skein/links/verifies.toml", "from = [\"case\"]\nto = [\"rule\"]\nexpected = true\n");
        try write(dir, "spec/lex.md", lex);
        try write(dir, "spec/old.md", "%rule[lex.renamed syntax aliases=lex.old] Renamed.\n");
        self.root = try dir.realPathFileAlloc(testing.io, ".", self.arena.allocator());
        self.server = .{ .gpa = testing.allocator, .io = testing.io, .out = &self.out.writer, .version = "test" };
        _ = try self.send("{{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{{\"rootUri\":\"{s}\"}}}}", .{try self.uri("")});
    }

    fn deinit(self: *Session) void {
        self.server.deinit();
        self.out.deinit();
        self.tmp.cleanup();
        self.arena.deinit();
    }

    fn uri(self: *Session, file: []const u8) ![]const u8 {
        const a = self.arena.allocator();
        return uri_paths.fromPath(a, try Io.Dir.path.join(a, &.{ self.root, file }), self.server.style);
    }

    fn send(self: *Session, comptime fmt: []const u8, args: anytype) ![]const json.Value {
        const a = self.arena.allocator();
        self.out.clearRetainingCapacity();
        try self.server.handle(a, try a.print(fmt, args));
        var reader: Io.Reader = .fixed(self.out.written());
        var messages: std.ArrayList(json.Value) = .empty;
        while (try jsonrpc.readMessage(a, &reader)) |body| {
            try messages.append(a, try json.parseFromSliceLeaky(json.Value, a, body, .{}));
        }
        return messages.items;
    }

    /// The result of the request `method` with `params` (JSON)
    fn request(self: *Session, method: []const u8, params: []const u8) !json.Value {
        self.next_id += 1;
        const answer = try self.send("{{\"jsonrpc\":\"2.0\",\"id\":{d},\"method\":\"{s}\",\"params\":{s}}}", .{ self.next_id, method, params });
        try testing.expectEqual(1, answer.len);
        return answer[0].object.get("result") orelse (answer[0].object.get("error") orelse return error.TestUnexpectedNull);
    }

    /// The diagnostics published for `spec/lex.md`
    fn diagnostics(self: *Session) ![]const json.Value {
        for (try self.send("{{\"jsonrpc\":\"2.0\",\"method\":\"initialized\",\"params\":{{}}}}", .{})) |m| {
            const params = (m.object.get("params") orelse return error.TestUnexpectedNull).object;
            if (std.mem.eql(u8, (params.get("uri") orelse return error.TestUnexpectedNull).string, try self.uri("spec/lex.md"))) return (params.get("diagnostics") orelse return error.TestUnexpectedNull).array.items;
        }
        return error.TestUnexpectedResult;
    }
};

fn get(v: json.Value, name: []const u8) !json.Value {
    return v.object.get(name) orelse return error.TestUnexpectedNull;
}

test "skein/items: every item with its place, for the tree" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    const result = try s.request("skein/items", "{}");
    try testing.expectEqualStrings("example", (try get(result, "project")).string);
    try testing.expectEqualStrings("spec", (try get(result, "sources")).array.items[0].string);
    const items = (try get(result, "items")).array.items;
    try testing.expectEqual(6, items.len);
    try testing.expectEqualStrings("lex.token", (try get(items[0], "id")).string);
    try testing.expectEqualStrings("rule", (try get(items[0], "type")).string);
    try testing.expectEqualStrings("spec/lex.md", (try get(items[0], "file")).string);
    try testing.expectEqual(2, (try get(items[0], "line")).integer);
    try testing.expectEqualStrings("A token, the smallest unit.", (try get(items[0], "title")).string);
    try testing.expectEqualStrings("spec", (try get(items[0], "source")).string);
    try testing.expectEqualStrings(try s.uri("spec/lex.md"), (try get(items[0], "uri")).string);
}

test "skein/itemAt, skein/trace and skein/coverage" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    const a = s.arena.allocator();
    const at = try s.request("skein/itemAt", try a.print("{{\"textDocument\":{{\"uri\":\"{s}\"}},\"position\":{{\"line\":6,\"character\":3}}}}", .{try s.uri("spec/lex.md")}));
    try testing.expectEqualStrings("c.one", (try get(at, "id")).string);

    const traced = (try get(try s.request("skein/trace", "{\"id\":\"lex.token\"}"), "html")).string;
    try testing.expect(std.mem.find(u8, traced, "<h1") != null);
    try testing.expect(std.mem.find(u8, traced, "href=\"skein:item/c.one\"") != null);
    try testing.expect(std.mem.find(u8, traced, "href=\"skein:file/spec/lex.md#3\"") != null);
    // a former ID finds the item it names now
    try testing.expectEqualStrings("lex.renamed", (try get(try s.request("skein/trace", "{\"id\":\"lex.old\"}"), "id")).string);
    try testing.expect((try get(try s.request("skein/trace", "{\"id\":\"no.such\"}"), "message")).string.len > 0);

    const covered = try s.request("skein/coverage", "{}");
    // lex.token is verified, and lex.renamed by its former ID; lex.keywords
    // is not (its link is misspelled)
    try testing.expectEqual(2, (try get(covered, "covered")).integer);
    try testing.expectEqual(3, (try get(covered, "total")).integer);
    try testing.expect(std.mem.find(u8, (try get(covered, "html")).string, "href=\"skein:item/lex.keywords\"") != null);
}

// req: lsp.preview
test "skein/render: a document as skein render writes it, for the preview" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    const a = s.arena.allocator();
    const result = try s.request("skein/render", try a.print("{{\"uri\":\"{s}\"}}", .{try s.uri("spec/old.md")}));
    try testing.expectEqualStrings("%rule[lex.renamed syntax aliases=lex.old] Renamed.\n", (try get(result, "source")).string);
    try testing.expectEqualStrings("<a id=\"lex.renamed\"></a>**[lex.renamed](#lex.renamed)** *(syntax)* Renamed.\n", (try get(result, "rendered")).string);
    const page = (try get(try s.request("skein/render", try a.print("{{\"uri\":\"{s}\"}}", .{try s.uri("spec/lex.md")})), "rendered")).string;
    // a reference to an item there is not, marked as on the site
    try testing.expect(std.mem.find(u8, page, "<span class=\"skein-unresolved\" title=\"unresolved: lex.tokn\">lex.tokn</span>") != null);
    // a file that is no source's
    try testing.expect(try s.request("skein/render", try a.print("{{\"uri\":\"{s}\"}}", .{try s.uri(".skein/config.toml")})) == .null);
}

// req: lsp.graph
test "skein/graph: the items and their links, for the graph view" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    try write(s.tmp.dir, "spec/lex.md", try std.mem.replaceOwned(u8, s.arena.allocator(), lex, "syntx", "syntax"));
    const result = try s.request("skein/graph", "{}");
    const nodes = (try get(result, "nodes")).array.items;
    try testing.expectEqual(6, nodes.len);
    try testing.expectEqualStrings("lex.token", (try get(nodes[0], "id")).string);
    try testing.expectEqualStrings("spec", (try get(nodes[0], "source")).string);
    const edges = (try get(result, "edges")).array.items;
    // c.one and c.three verify; c.three by a former ID, which leads to the item now
    try testing.expectEqual(2, edges.len);
    try testing.expectEqualStrings("c.one", (try get(edges[0], "from")).string);
    try testing.expectEqualStrings("lex.token", (try get(edges[0], "to")).string);
    try testing.expectEqualStrings("lex.renamed", (try get(edges[1], "to")).string);
    try testing.expectEqualStrings("verifies", (try get(edges[1], "type")).string);
    try testing.expectEqual(2, (try get(result, "types")).array.items.len);
}

test "code lenses: an item's links, and Trace" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    const a = s.arena.allocator();
    const lenses = (try s.request("textDocument/codeLens", try a.print("{{\"textDocument\":{{\"uri\":\"{s}\"}}}}", .{try s.uri("spec/lex.md")}))).array.items;
    // "Trace" for each of the five items of the file, and the links of the
    // three that have any (c.two's misspelled link is none)
    try testing.expectEqual(8, lenses.len);
    const links = try get(lenses[0], "command");
    try testing.expectEqualStrings("verifies from c.one", (try get(links, "title")).string);
    try testing.expectEqualStrings("skein.pickLinked", (try get(links, "command")).string);
    const choices = (try get(links, "arguments")).array.items[1].array.items;
    try testing.expectEqualStrings("c.one", (try get(choices[0], "id")).string);
    try testing.expectEqual(2, ((try get(try get(lenses[0], "range"), "start")).object.get("line") orelse return error.TestUnexpectedNull).integer);
    try testing.expectEqualStrings("Trace", (try get(try get(lenses[1], "command"), "title")).string);
    try testing.expectEqualStrings("lex.token", (try get(try get(lenses[1], "command"), "arguments")).array.items[0].string);
    // lex.keywords: Trace alone
    try testing.expectEqualStrings("lex.keywords", (try get(try get(lenses[2], "command"), "arguments")).array.items[0].string);
    try testing.expectEqualStrings("verifies lex.token", (try get(try get(lenses[3], "command"), "title")).string);
}

/// The quick fixes offered for the problems of `spec/lex.md`, as "title
/// line:character new text", sorted
fn quickFixes(s: *Session) ![]const []const u8 {
    const a = s.arena.allocator();
    const diagnostics = try s.diagnostics();
    var fixes: std.ArrayList([]const u8) = .empty;
    for (diagnostics) |d| {
        const params = try a.print("{{\"textDocument\":{{\"uri\":\"{s}\"}},\"range\":{f},\"context\":{{\"diagnostics\":[{f}]}}}}", .{ try s.uri("spec/lex.md"), json.fmt(try get(d, "range"), .{}), json.fmt(d, .{}) });
        for ((try s.request("textDocument/codeAction", params)).array.items) |action| {
            const edit = ((try get(try get(action, "edit"), "changes")).object.get(try s.uri("spec/lex.md")) orelse return error.TestUnexpectedNull).array.items[0];
            try fixes.append(a, try a.print("{s} {d}:{d} {s}", .{ (try get(action, "title")).string, (try get(try get(try get(edit, "range"), "start"), "line")).integer, (try get(try get(try get(edit, "range"), "start"), "character")).integer, (try get(edit, "newText")).string }));
        }
    }
    std.mem.sort([]const u8, fixes.items, {}, struct {
        fn lt(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.lessThan(u8, x, y);
        }
    }.lt);
    return fixes.items;
}

fn expectFixes(want: []const []const u8, got: []const []const u8) !void {
    try testing.expectEqual(want.len, got.len);
    for (want, got) |w, g| try testing.expectEqualStrings(w, g);
}

test "quick fixes: the word meant, and the ID an item has now" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    // a marker that cannot be read stops the rest being checked
    try expectFixes(&.{"Write 'syntax' for 'syntx' 2:16 syntax"}, try quickFixes(&s));
    try write(s.tmp.dir, "spec/lex.md", try std.mem.replaceOwned(u8, s.arena.allocator(), lex, "syntx", "syntax"));
    try expectFixes(&.{
        "Write 'lex.renamed' for 'lex.old' 10:23 lex.renamed",
        "Write 'lex.token' for 'lex.tokn' 4:47 lex.token",
        "Write 'verifies' for 'verifes' 8:12 verifies",
    }, try quickFixes(&s));
}
