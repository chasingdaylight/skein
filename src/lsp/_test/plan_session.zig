//! A language server over a project whose plan is in TaskJuggler's
//! language (`plan.tjp`), for the tests of its TaskJuggler files.

const std = @import("std");
const testing = std.testing;
const Io = std.Io;
const json = std.json;

const Server = @import("../Server.zig");
const jsonrpc = @import("../jsonrpc.zig");
const uri_paths = @import("../uri.zig");

pub const File = struct { path: []const u8, data: []const u8 };

pub fn write(dir: Io.Dir, path: []const u8, data: []const u8) !void {
    if (Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

pub fn get(v: json.Value, name: []const u8) !json.Value {
    return v.object.get(name) orelse return error.TestUnexpectedNull;
}

/// The byte of a position, characters counted as code points
fn offset(text: []const u8, position: json.Value) !usize {
    const line: usize = @intCast((try get(position, "line")).integer);
    const character: usize = @intCast((try get(position, "character")).integer);
    var l: usize = 0;
    var c: usize = 0;
    for (text, 0..) |b, i| {
        if (l == line and c == character) return i;
        if (b == '\n') {
            l += 1;
            c = 0;
        } else if (b & 0xC0 != 0x80) c += 1;
    }
    return text.len;
}

pub const Session = struct {
    arena: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    out: Io.Writer.Allocating,
    server: Server,
    root: []const u8,

    /// A project with `files`, `plan.tjp` among them its plan
    pub fn init(self: *Session, files: []const File) !void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
        self.out = .init(testing.allocator);
        const dir = self.tmp.dir;
        try write(dir, ".skein/config.toml", "[[sources]]\npath = \"docs\"\n\n[schedule]\nfile = \"plan.tjp\"\n");
        try write(dir, ".skein/types/task.toml", "[planning]\n");
        try write(dir, "docs/plan.md", "The plan.\n");
        for (files) |f| try write(dir, f.path, f.data);
        const a = self.arena.allocator();
        self.root = try dir.realPathFileAlloc(testing.io, ".", a);
        self.server = .{ .gpa = testing.allocator, .io = testing.io, .out = &self.out.writer, .version = "test" };
        const root_uri = try uri_paths.fromPath(a, try Io.Dir.path.join(a, &.{ self.root, "" }), self.server.style);
        try self.server.handle(a, try a.print("{{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{{\"rootUri\":\"{s}\"}}}}", .{root_uri}));
    }

    pub fn deinit(self: *Session) void {
        self.server.deinit();
        self.out.deinit();
        self.tmp.cleanup();
        self.arena.deinit();
    }

    pub fn uri(self: *Session, file: []const u8) ![]const u8 {
        const a = self.arena.allocator();
        return uri_paths.fromPath(a, try Io.Dir.path.join(a, &.{ self.root, file }), self.server.style);
    }

    /// The answer to `textDocument/METHOD` about `file`, `more` (`,"x":1`) added to its params
    pub fn call(self: *Session, method: []const u8, file: []const u8, more: []const u8) !json.Value {
        const a = self.arena.allocator();
        self.out.clearRetainingCapacity();
        try self.server.handle(a, try a.print("{{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"textDocument/{s}\",\"params\":{{\"textDocument\":{{\"uri\":\"{s}\"}}{s}}}}}", .{ method, try self.uri(file), more }));
        var reader: Io.Reader = .fixed(self.out.written());
        const body = (try jsonrpc.readMessage(a, &reader)) orelse return error.TestUnexpectedNull;
        return json.parseFromSliceLeaky(json.Value, a, body, .{});
    }

    /// The messages the server sends for the notification `method` with `params`
    pub fn notify(self: *Session, method: []const u8, params: []const u8) ![]json.Value {
        const a = self.arena.allocator();
        self.out.clearRetainingCapacity();
        try self.server.handle(a, try a.print("{{\"jsonrpc\":\"2.0\",\"method\":\"{s}\",\"params\":{s}}}", .{ method, params }));
        var reader: Io.Reader = .fixed(self.out.written());
        var messages: std.ArrayList(json.Value) = .empty;
        while (try jsonrpc.readMessage(a, &reader)) |body| try messages.append(a, try json.parseFromSliceLeaky(json.Value, a, body, .{}));
        return messages.items;
    }

    /// The result of `textDocument/METHOD` about `file`; null for an error
    pub fn result(self: *Session, method: []const u8, file: []const u8, more: []const u8) !json.Value {
        return (try self.call(method, file, more)).object.get("result") orelse .null;
    }

    /// The result of `method` at the line and character given of `file`
    pub fn at(self: *Session, method: []const u8, file: []const u8, line: usize, character: usize) !json.Value {
        const a = self.arena.allocator();
        return self.result(method, file, try a.print(",\"position\":{{\"line\":{d},\"character\":{d}}},\"context\":{{\"includeDeclaration\":true}}", .{ line, character }));
    }

    /// Opens `file` in the editor with `text`, not saved
    pub fn open(self: *Session, file: []const u8, text: []const u8) !void {
        const a = self.arena.allocator();
        try self.server.handle(a, try a.print("{{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{{\"textDocument\":{{\"uri\":\"{s}\",\"languageId\":\"taskjuggler\",\"version\":1,\"text\":{f}}}}}}}", .{ try self.uri(file), json.fmt(text, .{}) }));
    }

    /// `text` with the edits a rename answered for `file` made
    pub fn applied(self: *Session, edits: json.Value, file: []const u8, text: []const u8) ![]const u8 {
        const a = self.arena.allocator();
        const list = ((try get(edits, "changes")).object.get(try self.uri(file)) orelse return text).array.items;
        const Splice = struct { start: usize, end: usize, new: []const u8 };
        var splices: std.ArrayList(Splice) = .empty;
        for (list) |e| {
            const r = try get(e, "range");
            try splices.append(a, .{ .start = try offset(text, try get(r, "start")), .end = try offset(text, try get(r, "end")), .new = (try get(e, "newText")).string });
        }
        // from the last, so that the offsets before stay
        std.mem.sort(Splice, splices.items, {}, struct {
            fn later(_: void, x: Splice, y: Splice) bool {
                return x.start > y.start;
            }
        }.later);
        var out: []const u8 = text;
        for (splices.items) |sp| out = try std.mem.concat(a, u8, &.{ out[0..sp.start], sp.new, out[sp.end..] });
        return out;
    }

    /// Whether `location` is in `file` and starts at `line` and `character`
    pub fn isAt(self: *Session, location: json.Value, file: []const u8, line: i64, character: i64) !bool {
        const start = try get(try get(location, "range"), "start");
        return std.mem.eql(u8, (try get(location, "uri")).string, try self.uri(file)) and
            (try get(start, "line")).integer == line and (try get(start, "character")).integer == character;
    }
};
