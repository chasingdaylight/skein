//! `textDocument/prepareRename` and `rename` of an item, as `skein move`
//! does. Those in a TaskJuggler file are plan_rename.zig's.

const std = @import("std");
const Allocator = std.mem.Allocator;
const json = std.json;

const Server = @import("Server.zig");
const move = @import("../commands/move.zig");
const plan_rename = @import("plan_rename.zig");
const protocol = @import("protocol.zig");
const query = @import("query.zig");

const Error = Server.Error;

/// The ID under the cursor, with where it is in its line; null when the
/// cursor is on no ID of an item
fn idAt(s: *Server, a: Allocator, params: json.Value) Allocator.Error!?struct { id: []const u8, range: protocol.Range } {
    const p = Server.parse(protocol.PositionParams, a, params) orelse return null;
    var found = try s.find(a, params) orelse return null;
    defer found.ws.close();
    const text = s.docs.get(p.textDocument.uri) orelse return .{ .id = try a.dupe(u8, found.item.id), .range = .{ .start = p.position, .end = p.position } };
    const line = query.lineOf(text, p.position.line) orelse return null;
    const word = query.wordAt(line, p.position.character) orelse return .{ .id = try a.dupe(u8, found.item.id), .range = .{ .start = p.position, .end = p.position } };
    const start = @intFromPtr(word.ptr) - @intFromPtr(line.ptr);
    return .{
        .id = try a.dupe(u8, found.item.id),
        .range = .{ .start = .{ .line = p.position.line, .character = start }, .end = .{ .line = p.position.line, .character = start + word.len } },
    };
}

pub fn prepareRename(s: *Server, a: Allocator, id: json.Value, params: json.Value) Error!void {
    if (try plan_rename.prepareRename(s, a, id, params)) return;
    const at = try idAt(s, a, params) orelse return s.respond(a, id, null);
    try s.respond(a, id, protocol.PrepareRename{ .range = at.range, .placeholder = at.id });
}

/// Renames the item under the cursor everywhere, on disk, as `skein move`
/// does. The open documents must be saved first: the rename is made in
/// the files, and the editor shows them again from there.
pub fn rename(s: *Server, a: Allocator, id: json.Value, params: json.Value) Error!void {
    if (try plan_rename.rename(s, a, id, params)) return;
    const p = Server.parse(protocol.RenameParams, a, params) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, "rename: no new name");
    var ws = s.open(a, params) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, "skein: no project");
    defer ws.close();
    var docs = s.docs.iterator();
    while (docs.next()) |doc| {
        const file = try s.fileOf(a, &ws, doc.key_ptr.*) orelse continue;
        // zwanzig-disable-next-line swallowed-error -- a file not on disk has nothing to rename
        const on_disk = ws.root.readFileAlloc(s.io, file, a, .limited(1 << 26)) catch continue;
        if (!std.mem.eql(u8, on_disk, doc.value_ptr.*)) {
            return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: save {s} first: the rename is made in the files", .{file}));
        }
    }
    const at = try idAt(s, a, params) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, "skein: the cursor is on no item");
    const outcome = move.run(a, s.io, .{ .common = .{ .root = ws.root_path }, .old = at.id, .new = p.newName }) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: the rename failed ({t})", .{e})),
    };
    if (outcome.status != .ok) {
        return s.respondError(a, id, protocol.error_codes.invalid_params, std.mem.trimEnd(u8, outcome.text, "\n"));
    }
    try s.respond(a, id, protocol.WorkspaceEdit{});
    try s.publishAll(a);
}
