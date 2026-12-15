//! The requests on the item under the cursor in Markdown and code:
//! `textDocument/definition`, `references` and `hover`. Those in a
//! TaskJuggler file are navigate.zig's.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const json = std.json;

const Network = @import("../network/Network.zig");
const Workspace = @import("../commands/Workspace.zig");
const Server = @import("Server.zig");
const navigate = @import("navigate.zig");
const protocol = @import("protocol.zig");
const query = @import("query.zig");
const uri_paths = @import("uri.zig");

const Error = Server.Error;

/// Where the item of another repository under the cursor (`name:id`) is
/// declared, in that repository's checkout; null when the word is no such
/// item, or its repository has no checkout on disk
fn otherDefinition(s: *Server, a: Allocator, params: json.Value) Allocator.Error!?protocol.Location {
    const p = Server.parse(protocol.PositionParams, a, params) orelse return null;
    var ws = s.open(a, params) orelse return null;
    defer ws.close();
    const file = try s.fileOf(a, &ws, p.textDocument.uri) orelse return null;
    const text = s.docs.get(p.textDocument.uri) orelse ws.root.readFileAlloc(s.io, file, a, .limited(1 << 26)) catch return null;
    const line = query.lineOf(text, p.position.line) orelse return null;
    const word = query.wordAt(line, p.position.character) orelse return null;
    if (Network.split(word) == null) return null;
    const n = ws.graph.others orelse return null;
    const f = switch (n.resolve(word)) {
        .item => |f| f,
        else => return null,
    };
    const checkout = f.member.repository.path orelse return null;
    const path = try Io.Dir.path.resolveAlloc(a, &.{ ws.root_path, checkout, f.item.file });
    const l: usize = if (f.item.line > 0) f.item.line - 1 else 0;
    return .{ .uri = try uri_paths.fromPath(a, path, s.style), .range = .{ .start = .{ .line = l, .character = 0 }, .end = .{ .line = l, .character = 0 } } };
}

fn locationOf(s: *Server, a: Allocator, ws: *const Workspace, file: []const u8, line: u32, column: u32) Allocator.Error!protocol.Location {
    const l: usize = if (line > 0) line - 1 else 0;
    const c: usize = if (column > 0) column - 1 else 0;
    return .{ .uri = try s.uriOf(a, ws, file), .range = .{ .start = .{ .line = l, .character = c }, .end = .{ .line = l, .character = c } } };
}

pub fn definition(s: *Server, a: Allocator, id: json.Value, params: json.Value) Error!void {
    if (try navigate.definition(s, a, id, params)) return;
    if (try otherDefinition(s, a, params)) |location| return s.respond(a, id, location);
    var found = try s.find(a, params) orelse return s.respond(a, id, null);
    defer found.ws.close();
    try s.respond(a, id, try locationOf(s, a, &found.ws, found.item.file, found.item.line, 1));
}

pub fn references(s: *Server, a: Allocator, id: json.Value, params: json.Value) Error!void {
    if (try navigate.references(s, a, id, params)) return;
    var found = try s.find(a, params) orelse return s.respond(a, id, null);
    defer found.ws.close();
    const ws = &found.ws;
    const target = found.item.id;
    const declared = (Server.parse(protocol.PositionParams, a, params) orelse return s.respond(a, id, null)).context.includeDeclaration;

    var out: std.ArrayList(protocol.Location) = .empty;
    if (declared) try out.append(a, try locationOf(s, a, ws, found.item.file, found.item.line, 1));
    for (ws.graph.items) |*item| {
        for (item.links) |link| {
            if (std.mem.eql(u8, link.target, target)) try out.append(a, try locationOf(s, a, ws, item.file, if (link.line > 0) link.line else item.line, 1));
        }
        for (item.references) |r| {
            if (std.mem.eql(u8, r.target, target)) try out.append(a, try locationOf(s, a, ws, item.file, r.line, r.column));
        }
    }
    for (ws.graph.mentions) |m| {
        if (std.mem.eql(u8, m.target, target)) try out.append(a, try locationOf(s, a, ws, m.file, m.line, m.column));
    }
    for (ws.citations.all) |c| {
        if (std.mem.eql(u8, c.target, target)) try out.append(a, try locationOf(s, a, ws, c.file, c.line, c.column));
    }
    try s.respond(a, id, out.items);
}

pub fn hover(s: *Server, a: Allocator, id: json.Value, params: json.Value) Error!void {
    if (try navigate.hover(s, a, id, params)) return;
    var found = try s.find(a, params) orelse return s.respond(a, id, null);
    defer found.ws.close();
    const item = found.item;
    var text: std.ArrayList(u8) = .empty;
    try text.print(a, "**{s}** ({s}", .{ item.id, item.type_name });
    if (item.category) |c| try text.print(a, ", {s}", .{c});
    if (found.ws.project.schema.itemType(item.type_name)) |t| try text.print(a, ", {s}", .{item.effectiveStatus(t)});
    try text.print(a, ")\n\n{s}", .{item.text});
    if (item.parts.len > 0) {
        try text.appendSlice(a, "\n\nParts:");
        for (item.parts) |part| try text.print(a, " `{s}`", .{part});
    }
    try s.respond(a, id, protocol.Hover{ .contents = .{ .value = text.items } });
}
