//! `textDocument/documentSymbol` of a TaskJuggler file (#480): the tasks,
//! resources, accounts and shifts it declares, in their tree, for the
//! editor's outline and breadcrumbs.

const std = @import("std");
const json = std.json;

const Plan = @import("../taskjuggler/model/Plan.zig");
const Property = @import("../taskjuggler/model/Property.zig");
const Server = @import("Server.zig");
const place = @import("../taskjuggler/edit/place.zig");
const plan_file = @import("plan_file.zig");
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
    var o = try plan_file.open(s, a, params, p.textDocument.uri) orelse return s.respond(a, id, null);
    defer o.close();
    try s.respond(a, id, try of(a, o.plan.plan, o.file, o.text));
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
    // zwanzig-disable-next-line optional-unwrap -- a property shown is declared by a node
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

const positionOf = plan_file.positionOf;
