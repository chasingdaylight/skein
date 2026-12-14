//! Definition, references and hover in TaskJuggler files: on the IDs of
//! tasks and resources, declared or named, on macro calls, and on the
//! file an include names.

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
    \\macro size [ effort 5d ]
    \\
    \\resource ann "Ann"
    \\
    \\task t "The station" {
    \\  task sensors "Sensors" {
    \\    ${size}
    \\    allocate ann
    \\  }
    \\  task radio "Radio" {
    \\    depends !sensors
    \\    effort 2d
    \\  }
    \\}
    \\include "plans/more.tji"
    \\
;

const more =
    \\task manual "Manual" {
    \\  depends t.radio
    \\  allocate ann
    \\  length 2d
    \\}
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
        try write(dir, "plans/more.tji", more);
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

    fn uri(self: *Session, file: []const u8) ![]const u8 {
        const a = self.arena.allocator();
        return uri_paths.fromPath(a, try Io.Dir.path.join(a, &.{ self.root, file }), self.server.style);
    }

    /// The result of `method` at the line and character given of `file`
    fn at(self: *Session, method: []const u8, file: []const u8, line: usize, character: usize) !json.Value {
        const a = self.arena.allocator();
        self.out.clearRetainingCapacity();
        try self.server.handle(a, try a.print("{{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"textDocument/{s}\",\"params\":{{\"textDocument\":{{\"uri\":\"{s}\"}},\"position\":{{\"line\":{d},\"character\":{d}}},\"context\":{{\"includeDeclaration\":true}}}}}}", .{ method, try self.uri(file), line, character }));
        var reader: Io.Reader = .fixed(self.out.written());
        const body = (try jsonrpc.readMessage(a, &reader)).?;
        return (try json.parseFromSliceLeaky(json.Value, a, body, .{})).object.get("result").?;
    }

    /// Whether `location` is in `file` and starts at `line` and `character`
    fn isAt(self: *Session, location: json.Value, file: []const u8, line: i64, character: i64) !bool {
        const start = get(get(location, "range"), "start");
        return std.mem.eql(u8, get(location, "uri").string, try self.uri(file)) and
            get(start, "line").integer == line and get(start, "character").integer == character;
    }
};

fn get(v: json.Value, name: []const u8) json.Value {
    return v.object.get(name).?;
}

test "go to definition: a task named with !, from the top, a resource, an included file" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    // `depends !sensors` in t.radio: the sibling
    try testing.expect(try s.isAt(try s.at("definition", "plan.tjp", 11, 14), "plan.tjp", 6, 7));
    // `depends t.radio` in the included file
    try testing.expect(try s.isAt(try s.at("definition", "plans/more.tji", 1, 12), "plan.tjp", 10, 7));
    // `allocate ann`
    try testing.expect(try s.isAt(try s.at("definition", "plan.tjp", 8, 14), "plan.tjp", 3, 9));
    // the include's file
    try testing.expect(try s.isAt(try s.at("definition", "plan.tjp", 15, 12), "plans/more.tji", 0, 0));
    // a macro call: the macro's ID
    try testing.expect(try s.isAt(try s.at("definition", "plan.tjp", 7, 6), "plan.tjp", 1, 6));
    // nothing there
    try testing.expect(try s.at("definition", "plan.tjp", 12, 4) == .null);
}

test "find references: every file of the plan, the declaration first" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    // on the declaration of ann
    const refs = (try s.at("references", "plan.tjp", 3, 10)).array.items;
    try testing.expectEqual(3, refs.len);
    try testing.expect(try s.isAt(refs[0], "plan.tjp", 3, 9));
    try testing.expect(try s.isAt(refs[1], "plan.tjp", 8, 13));
    try testing.expect(try s.isAt(refs[2], "plans/more.tji", 2, 11));
    // a macro: its definition and its call
    const calls = (try s.at("references", "plan.tjp", 1, 7)).array.items;
    try testing.expect(calls.len >= 1);
    var called = false;
    for (calls) |c| called = called or try s.isAt(c, "plan.tjp", 7, 6);
    try testing.expect(called);
}

test "hover: what is written for a task, and a macro's body" {
    var s: Session = undefined;
    try s.init();
    defer s.deinit();
    const task = get(get(try s.at("hover", "plan.tjp", 11, 14), "contents"), "value").string;
    try testing.expect(std.mem.startsWith(u8, task, "**task** `t.sensors` Sensors"));
    try testing.expect(std.mem.find(u8, task, "allocate ann") != null);
    const radio = get(get(try s.at("hover", "plan.tjp", 10, 9), "contents"), "value").string;
    try testing.expect(std.mem.find(u8, radio, "depends !sensors") != null);
    const macro = get(get(try s.at("hover", "plan.tjp", 7, 7), "contents"), "value").string;
    try testing.expect(std.mem.startsWith(u8, macro, "**macro** `size`"));
    try testing.expect(std.mem.find(u8, macro, "effort 5d") != null);
    // tj3's own macros say so
    try write(s.tmp.dir, "plan.tjp", plan ++ "task fin \"End\" { start ${projectend} }\n");
    const own = get(get(try s.at("hover", "plan.tjp", 16, 28), "contents"), "value").string;
    try testing.expect(std.mem.find(u8, own, "tj3's own") != null);
}
