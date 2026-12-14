//! `textDocument/documentSymbol` of a TaskJuggler file (#480): the tasks,
//! resources, accounts and shifts it declares, in their tree, for the
//! editor's outline and breadcrumbs. The file is read as part of the plan
//! (`[schedule] file`) when the plan includes it, else by itself.

const std = @import("std");
const json = std.json;

const Files = @import("../taskjuggler/Files.zig");
const Plan = @import("../taskjuggler/model/Plan.zig");
const Property = @import("../taskjuggler/model/Property.zig");
const Server = @import("Server.zig");
const place = @import("../taskjuggler/edit/place.zig");
const protocol = @import("protocol.zig");

const Allocator = std.mem.Allocator;

pub const Symbol = struct {
    name: []const u8,
    detail: []const u8,
    kind: u8,
    range: protocol.Range,
    selectionRange: protocol.Range,
    children: []const Symbol,
};

// LSP symbol kinds
const kind_class = 5;
const kind_property = 7;
const kind_object = 19;

pub fn documentSymbol(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!void {
    const p = Server.parse(protocol.TextDocumentParams, a, params) orelse return s.respond(a, id, null);
    var ws = s.open(a, params) orelse return s.respond(a, id, null);
    defer ws.close();
    const file = try s.fileOf(a, &ws, p.textDocument.uri) orelse return s.respond(a, id, null);
    if (!isTaskJuggler(file)) return s.respond(a, id, null);
    var files: Files = .{ .io = s.io, .root = ws.root, .project = &ws.project };
    var opened = if (ws.project.schedule_file) |plan| try files.open(a, plan) else null;
    if (opened == null or !opened.?.texts.contains(file)) opened = try files.open(a, file);
    const o = opened orelse return s.respond(a, id, &[_]Symbol{});
    const text = o.texts.get(file) orelse return s.respond(a, id, &[_]Symbol{});
    try s.respond(a, id, try of(a, o.plan, file, text));
}

/// Whether `file` is one of TaskJuggler's
pub fn isTaskJuggler(file: []const u8) bool {
    return std.mem.endsWith(u8, file, ".tjp") or std.mem.endsWith(u8, file, ".tji");
}

/// The symbols of `plan` declared in `file`, whose text is `text`, in their tree
pub fn of(a: Allocator, plan: *const Plan, file: []const u8, text: []const u8) Allocator.Error![]const Symbol {
    var top: std.ArrayList(Symbol) = .empty;
    for (plan.properties.items, 0..) |*prop, i| {
        if (!shown(prop, file)) continue;
        // under its parent when that is in the file too
        if (prop.parent) |parent| if (shown(&plan.properties.items[parent], file)) continue;
        try top.append(a, try symbolOf(a, plan, @intCast(i), file, text));
    }
    return top.items;
}

fn shown(prop: *const Property, file: []const u8) bool {
    if (prop.node == null or !std.mem.eql(u8, prop.token.at.file, file)) return false;
    return switch (prop.kind) {
        .task, .resource, .account, .shift => true,
        .project, .report => false,
    };
}

fn symbolOf(a: Allocator, plan: *const Plan, i: u32, file: []const u8, text: []const u8) Allocator.Error!Symbol {
    const prop = &plan.properties.items[i];
    var children: std.ArrayList(Symbol) = .empty;
    for (prop.children.items) |c| if (shown(&plan.properties.items[c], file)) try children.append(a, try symbolOf(a, plan, c, file, text));
    const node = prop.node.?;
    const start = place.offsetOf(text, node.token.at);
    var end = place.nodeEnd(a, text, node) catch start;
    if (end < start) end = start;
    // the ID, after the keyword; where none is written, the keyword
    var selection: protocol.Range = .{ .start = positionOf(text, start), .end = positionOf(text, start) };
    if (node.values.len > 0) if (place.firstToken(node.values[0])) |t| {
        if (std.mem.eql(u8, t.at.file, file)) {
            const at = place.offsetOf(text, t.at);
            selection = .{ .start = positionOf(text, at), .end = positionOf(text, at + t.text.len) };
        }
    };
    return .{
        .name = if (prop.name.len > 0) prop.name else prop.id,
        .detail = prop.full_id,
        .kind = switch (prop.kind) {
            .task => kind_object,
            .resource => kind_class,
            .account, .shift => kind_property,
            .project, .report => unreachable,
        },
        .range = .{ .start = positionOf(text, start), .end = positionOf(text, end) },
        .selectionRange = selection,
        .children = children.items,
    };
}

/// The line and character of the byte `at` of `text`, characters counted
/// as the plan's columns are
fn positionOf(text: []const u8, at: usize) protocol.Position {
    var line: usize = 0;
    var character: usize = 0;
    for (text[0..@min(at, text.len)]) |c| {
        if (c == '\n') {
            line += 1;
            character = 0;
        } else if (c != '\r' and c & 0xC0 != 0x80) character += 1;
    }
    return .{ .line = line, .character = character };
}
