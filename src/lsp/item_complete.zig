//! `textDocument/completion` in Markdown and code: an item type, an ID, or
//! a word or value of a marker. That in a TaskJuggler file is
//! plan_complete.zig's.

const std = @import("std");
const Allocator = std.mem.Allocator;
const json = std.json;

const Schema = @import("../schema/Schema.zig");
const Workspace = @import("../commands/Workspace.zig");
const Server = @import("Server.zig");
const complete = @import("complete.zig");
const plan_complete = @import("plan_complete.zig");
const protocol = @import("protocol.zig");
const query = @import("query.zig");

const Error = Server.Error;

/// What can be written where the cursor is: an item type, an ID, or a
/// word or value of a marker
pub fn completion(s: *Server, a: Allocator, id: json.Value, params: json.Value) Error!void {
    if (try plan_complete.completion(s, a, id, params)) return;
    const p = Server.parse(protocol.PositionParams, a, params) orelse return s.respond(a, id, null);
    var ws = s.open(a, params) orelse return s.respond(a, id, null);
    defer ws.close();
    if (!ws.items_read) return s.respond(a, id, null);
    const file = try s.fileOf(a, &ws, p.textDocument.uri) orelse return s.respond(a, id, null);
    const text = s.docs.get(p.textDocument.uri) orelse ws.root.readFileAlloc(s.io, file, a, .limited(1 << 26)) catch return s.respond(a, id, null);
    const line = query.lineOf(text, p.position.line) orelse return s.respond(a, id, null);
    const before = line[0..@min(p.position.character, line.len)];

    var list: Completions = .{ .a = a, .line = p.position.line, .end = before.len };
    const schema = &ws.project.schema;
    switch (complete.context(before)) {
        .none => {
            // in code and tests: the IDs after a citation marker
            for (ws.project.citations) |set| {
                const word = complete.citation(before, set.marker) orelse continue;
                try list.ids(&ws, word, set.to);
                break;
            }
        },
        .item_type => |word| {
            for (schema.types) |t| try list.add(word, try a.print("{s}[", .{t.name}), t.name, 7, null);
        },
        .id => |word| try list.ids(&ws, word, &.{}),
        .word => |w| if (schema.itemType(w.type_name)) |t| {
            for (t.categories) |c| try list.add(w.at, c, c, 20, "category");
            for (t.statuses) |status| try list.add(w.at, status, status, 20, "status");
            for (t.attributes) |attr| try list.add(w.at, try a.print("{s}=", .{attr.name}), attr.name, 5, "attribute");
            for (schema.links) |link| {
                if (link.from.len > 0 and !Schema.names.contains(link.from, t.name)) continue;
                try list.add(w.at, try a.print("{s}=", .{link.name}), link.name, 5, "link");
            }
            if (t.verification.len > 0) try list.add(w.at, "verification=", "verification", 5, null);
        },
        .value => |v| if (schema.itemType(v.type_name)) |t| {
            if (schema.linkType(v.key)) |link| {
                try list.ids(&ws, v.at, link.to);
            } else if (std.mem.eql(u8, v.key, "status")) {
                for (t.statuses) |status| try list.add(v.at, status, status, 20, null);
            } else if (std.mem.eql(u8, v.key, "verification")) {
                for (t.verification) |method| try list.add(v.at, method, method, 20, null);
            } else if (t.attribute(v.key)) |attr| {
                for (attr.values) |value| try list.add(v.at, value, value, 20, null);
            }
        },
    }
    try s.respond(a, id, list.items.items);
}

/// The completions of one request: each replaces the word being written
const Completions = struct {
    a: Allocator,
    line: usize,
    /// where the cursor is in the line
    end: usize,
    items: std.ArrayList(protocol.CompletionItem) = .empty,

    fn add(self: *Completions, word: complete.Context.Word, text: []const u8, label: []const u8, kind: u8, detail: ?[]const u8) Allocator.Error!void {
        try self.items.append(self.a, .{
            .label = label,
            .kind = kind,
            .detail = detail,
            .textEdit = .{
                .range = .{ .start = .{ .line = self.line, .character = word.start }, .end = .{ .line = self.line, .character = self.end } },
                .newText = text,
            },
        });
    }

    /// The items that are not removed, of the types `of` when it names any
    fn ids(self: *Completions, ws: *const Workspace, word: complete.Context.Word, of: []const []const u8) Allocator.Error!void {
        for (ws.graph.items) |*item| {
            if (of.len > 0 and !Schema.names.contains(of, item.type_name)) continue;
            const item_type = ws.project.schema.itemType(item.type_name) orelse continue;
            if (item.isTombstone(item_type)) continue;
            const detail = if (item.category) |c| try self.a.print("{s}, {s}", .{ item.type_name, c }) else item.type_name;
            try self.add(word, item.id, item.id, 18, detail);
        }
    }
};
