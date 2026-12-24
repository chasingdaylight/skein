//! The Model Context Protocol server, given messages as an agent sends
//! them, on a project on disk.

// req: mcp.protocol, mcp.tools, coverage.json
const std = @import("std");
const testing = std.testing;
const Io = std.Io;
const json = std.json;

const Server = @import("../Server.zig");

fn write(dir: Io.Dir, path: []const u8, data: []const u8) !void {
    if (Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

const Session = struct {
    arena: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    out: Io.Writer.Allocating,
    server: Server,
    next_id: i64 = 1,

    fn init(self: *Session) !void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
        self.out = .init(testing.allocator);
        self.next_id = 1;
        const dir = self.tmp.dir;
        try write(dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n");
        try write(dir, ".skein/types/rule.toml", "description = \"A rule\"\n");
        try write(dir, ".skein/types/case.toml", "");
        try write(dir, ".skein/links/verifies.toml", "from = [\"case\"]\nto = [\"rule\"]\nexpected = true\n");
        try write(dir, "spec/lex.md", "%rule[lex.token] A token.\n\n%rule[lex.space] White space.\n\n%case[c.one verifies=lex.token] Checks.\n");
        const root = try dir.realPathFileAlloc(testing.io, ".", self.arena.allocator());
        self.server = .{ .io = testing.io, .out = &self.out.writer, .version = "test", .root = root };
    }

    fn deinit(self: *Session) void {
        self.out.deinit();
        self.tmp.cleanup();
        self.arena.deinit();
    }

    /// The lines the server wrote for a message, parsed
    fn send(self: *Session, line: []const u8) ![]const json.Value {
        const a = self.arena.allocator();
        self.out.clearRetainingCapacity();
        try self.server.handle(a, line);
        var out: std.ArrayList(json.Value) = .empty;
        var lines = std.mem.tokenizeScalar(u8, self.out.written(), '\n');
        while (lines.next()) |l| try out.append(a, try json.parseFromSliceLeaky(json.Value, a, try a.dupe(u8, l), .{}));
        return out.items;
    }

    fn call(self: *Session, tool: []const u8, args: []const u8) !json.Value {
        const a = self.arena.allocator();
        self.next_id += 1;
        const answer = try self.send(try a.print("{{\"jsonrpc\":\"2.0\",\"id\":{d},\"method\":\"tools/call\",\"params\":{{\"name\":\"{s}\",\"arguments\":{s}}}}}", .{ self.next_id, tool, args }));
        try testing.expectEqual(1, answer.len);
        return answer[0].object.get("result") orelse return error.TestUnexpectedNull;
    }
};

fn get(v: json.Value, name: []const u8) !json.Value {
    return v.object.get(name) orelse return error.TestUnexpectedNull;
}

/// The JSON a tool answered with, parsed
fn content(s: *Session, result: json.Value) !json.Value {
    const text = (try get((try get(result, "content")).array.items[0], "text")).string;
    return json.parseFromSliceLeaky(json.Value, s.arena.allocator(), text, .{});
}

test "initialize, the tools, notifications and what is not known" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    const init = (try s.send("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-03-26\",\"capabilities\":{}}}"))[0];
    const result = try get(init, "result");
    try testing.expectEqualStrings("2025-03-26", (try get(result, "protocolVersion")).string);
    try testing.expectEqualStrings("skein", (try get(try get(result, "serverInfo"), "name")).string);
    try testing.expect(try get(try get(result, "capabilities"), "tools") == .object);
    // a version skein does not know: its newest
    try testing.expectEqualStrings("2025-06-18", (try get(try get((try s.send("{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"1999-01-01\"}}"))[0], "result"), "protocolVersion")).string);
    try testing.expectEqual(0, (try s.send("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}")).len);

    const tools = (try get(try get((try s.send("{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/list\"}"))[0], "result"), "tools")).array.items;
    try testing.expectEqual(9, tools.len);
    try testing.expectEqualStrings("items", (try get(tools[0], "name")).string);
    // approvals are people's: no tool records one
    for (tools) |t| try testing.expect(!std.mem.eql(u8, (try get(t, "name")).string, "approve"));
    try testing.expectEqualStrings("object", (try get(try get(tools[1], "inputSchema"), "type")).string);

    try testing.expectEqual(-32601, (try get(try get((try s.send("{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"resources/list\"}"))[0], "error"), "code")).integer);
    try testing.expectEqual(-32700, (try get(try get((try s.send("not json"))[0], "error"), "code")).integer);
}

test "the tools: items, trace, check, coverage, and an edit" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    const found = try content(&s, try s.call("items", "{\"query\":\"white\"}"));
    try testing.expectEqual(1, found.array.items.len);
    try testing.expectEqualStrings("lex.space", (try get(found.array.items[0], "id")).string);

    const traced = try content(&s, try s.call("trace", "{\"id\":\"lex.token\"}"));
    try testing.expectEqualStrings("lex.token", (try get(try get(traced, "item"), "id")).string);

    const checked = try content(&s, try s.call("check", "{}"));
    try testing.expect((try get(checked, "ok")).bool);

    const covered = try content(&s, try s.call("coverage", "{}"));
    try testing.expect(try get(covered, "expectations") == .array);

    // an edit, and then check sees it
    const linked = try s.call("link", "{\"from\":\"c.one\",\"type\":\"verifies\",\"to\":\"lex.space\"}");
    try testing.expect(!(try get(linked, "isError")).bool);
    try testing.expect(std.mem.find(u8, try s.tmp.dir.readFileAlloc(testing.io, "spec/lex.md", s.arena.allocator(), .limited(1 << 16)), "verifies=lex.token,lex.space") != null);

    // what is refused, and what is missing, is an error the agent reads
    const refused = try s.call("link", "{\"from\":\"c.one\",\"type\":\"verifies\",\"to\":\"no.such\"}");
    try testing.expect((try get(refused, "isError")).bool);
    try testing.expect(std.mem.find(u8, (try get(try content(&s, refused), "output")).string, "there is no item 'no.such'") != null);
    try testing.expect((try get(try s.call("trace", "{}"), "isError")).bool);
}

test "a result an agent records says it is an agent's, whatever it names (#505)" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    try write(s.tmp.dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n[results]\npaths = [\"results\"]\n");
    const recorded = try s.call("result", "{\"id\":\"c.one\",\"outcome\":\"pass\",\"by\":\"Ada Lovelace\"}");
    try testing.expect(!(try get(recorded, "isError")).bool);
    const kept = try s.tmp.dir.readFileAlloc(testing.io, "results/recorded.toml", s.arena.allocator(), .limited(1 << 16));
    try testing.expect(std.mem.find(u8, kept, "by = \"agent for Ada Lovelace\"") != null);
}
