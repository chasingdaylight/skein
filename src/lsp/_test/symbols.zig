//! The outline of a TaskJuggler file: its tasks, resources and accounts in
//! their tree, with where each is declared.

// req: lsp.taskjuggler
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

const plan =
    \\project p "P" 2027-03-01 - 2027-06-01
    \\
    \\resource ann "Ann"
    \\account dev "Development"
    \\
    \\task t "The station" {
    \\  task sensors "Sensors" {
    \\    effort 5d
    \\    allocate ann
    \\  }
    \\  task radio "Radio" {
    \\    effort 2d
    \\  }
    \\}
    \\include "more.tji"
    \\
;

const Session = struct {
    arena: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    out: Io.Writer.Allocating,
    server: Server,
    root: []const u8,

    fn init(self: *Session) !void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
        self.out = .init(testing.allocator);
        const dir = self.tmp.dir;
        try write(dir, ".skein/config.toml", "[[sources]]\npath = \"docs\"\n\n[schedule]\nfile = \"plan.tjp\"\n");
        try write(dir, ".skein/types/task.toml", "[planning]\n");
        try write(dir, "docs/plan.md", "The plan.\n");
        try write(dir, "plan.tjp", plan);
        try write(dir, "more.tji", "task manual \"Manual\" {\n  length 2d\n}\n");
        const a = self.arena.allocator();
        self.root = try dir.realPathFileAlloc(testing.io, ".", a);
        self.server = .{ .gpa = testing.allocator, .io = testing.io, .out = &self.out.writer, .version = "test" };
        const root_uri = try uri_paths.fromPath(a, try Io.Dir.path.join(a, &.{ self.root, "" }), self.server.style);
        try self.server.handle(a, try a.print("{{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{{\"rootUri\":\"{s}\"}}}}", .{root_uri}));
    }

    fn deinit(self: *Session) void {
        self.server.deinit();
        self.out.deinit();
        self.tmp.cleanup();
        self.arena.deinit();
    }

    /// The outline of `file`
    fn symbols(self: *Session, file: []const u8) !json.Value {
        const a = self.arena.allocator();
        const uri = try uri_paths.fromPath(a, try Io.Dir.path.join(a, &.{ self.root, file }), self.server.style);
        self.out.clearRetainingCapacity();
        try self.server.handle(a, try a.print("{{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"textDocument/documentSymbol\",\"params\":{{\"textDocument\":{{\"uri\":\"{s}\"}}}}}}", .{uri}));
        var reader: Io.Reader = .fixed(self.out.written());
        const body = (try jsonrpc.readMessage(a, &reader)).?;
        return (try json.parseFromSliceLeaky(json.Value, a, body, .{})).object.get("result").?;
    }
};

fn get(v: json.Value, name: []const u8) json.Value {
    return v.object.get(name).?;
}

fn line(range: json.Value, end: []const u8) i64 {
    return get(get(range, end), "line").integer;
}

test "the outline of the plan: resources, accounts, and tasks with their children" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    const top = (try s.symbols("plan.tjp")).array.items;
    try testing.expectEqual(3, top.len);
    try testing.expectEqualStrings("Ann", get(top[0], "name").string);
    try testing.expectEqual(5, get(top[0], "kind").integer);
    try testing.expectEqualStrings("Development", get(top[1], "name").string);
    const t = top[2];
    try testing.expectEqualStrings("The station", get(t, "name").string);
    try testing.expectEqualStrings("t", get(t, "detail").string);
    // from its keyword to its closing brace, the ID selected
    try testing.expectEqual(5, line(get(t, "range"), "start"));
    try testing.expectEqual(13, line(get(t, "range"), "end"));
    try testing.expectEqual(5, get(get(get(t, "selectionRange"), "start"), "character").integer);
    const children = get(t, "children").array.items;
    try testing.expectEqual(2, children.len);
    try testing.expectEqualStrings("t.sensors", get(children[0], "detail").string);
    try testing.expectEqual(6, line(get(children[0], "range"), "start"));
    try testing.expectEqual(9, line(get(children[0], "range"), "end"));
}

test "a file the plan includes has the tasks declared there, with their full IDs" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    const top = (try s.symbols("more.tji")).array.items;
    try testing.expectEqual(1, top.len);
    try testing.expectEqualStrings("Manual", get(top[0], "name").string);
    try testing.expectEqualStrings("manual", get(top[0], "detail").string);
    // a Markdown file has no outline from here
    try testing.expect(try s.symbols("docs/plan.md") == .null);
}
