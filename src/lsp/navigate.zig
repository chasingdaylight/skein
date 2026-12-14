//! Definition, references and hover in a TaskJuggler file (#480): on the
//! ID of a task, resource, account or shift, where it is declared, where
//! it is named, and what is written for it; on a macro call, the macro;
//! on the file an include names, that file. References are those the plan
//! resolved as it was read (`Plan.uses`).

const std = @import("std");
const json = std.json;
const Io = std.Io;

const Property = @import("../taskjuggler/model/Property.zig");
const Token = @import("../taskjuggler/Token.zig");
const Tree = @import("../taskjuggler/grammar/Tree.zig");
const place = @import("../taskjuggler/edit/place.zig");
const Server = @import("Server.zig");
const plan_file = @import("plan_file.zig");
const protocol = @import("protocol.zig");

const Allocator = std.mem.Allocator;
const eql = std.mem.eql;

/// What the cursor is on
const Target = union(enum) {
    property: u32,
    macro: []const u8,
    /// a file an include names, its path from the project's root
    file: []const u8,
};

const At = struct { o: plan_file.Opened, target: ?Target, p: protocol.PositionParams };

/// The TaskJuggler file of the request and what the cursor is on; null
/// when the request is about no TaskJuggler file
fn at(s: *Server, a: Allocator, params: json.Value) Server.Error!?At {
    const p = Server.parse(protocol.PositionParams, a, params) orelse return null;
    if (!plan_file.isTaskJuggler(p.textDocument.uri)) return null;
    var o = try plan_file.open(s, a, params, p.textDocument.uri) orelse return null;
    errdefer o.close();
    return .{ .o = o, .target = try targetAt(a, &o, p.position), .p = p };
}

fn targetAt(a: Allocator, o: *const plan_file.Opened, pos: protocol.Position) Allocator.Error!?Target {
    const plan = o.plan.plan;
    for (plan.uses.items) |u| if (plan_file.covers(u.token, o.file, pos)) return .{ .property = u.property };
    for (plan.properties.items, 0..) |*prop, i| if (idToken(prop)) |t| {
        if (plan_file.covers(t, o.file, pos)) return .{ .property = @intCast(i) };
    };
    for (plan.others.items) |n| if (macroId(n)) |t| {
        if (plan_file.covers(t, o.file, pos)) return .{ .macro = t.text };
    };
    const offset = place.offsetOf(o.text, .{ .file = o.file, .line = @intCast(pos.line + 1), .column = @intCast(pos.character + 1) });
    if (macroAt(o.text, offset)) |name| return .{ .macro = name };
    if (try includeAt(a, o.plan.nodes, o.file, pos)) |f| return .{ .file = f };
    return null;
}

/// The token of the ID a property is declared with; null when none is written
fn idToken(prop: *const Property) ?Token {
    const n = prop.node orelse return null;
    if (n.values.len == 0) return null;
    return switch (n.values[0]) {
        .group => |g| g[0].token,
        else => null,
    };
}

/// The name of the macro called at the byte `offset`: on `${name`, `$?{name`
fn macroAt(text: []const u8, offset: usize) ?[]const u8 {
    var i = place.lineStart(text, offset);
    while (i < text.len and text[i] != '\n') : (i += 1) {
        if (text[i] != '$') continue;
        var j = i + 1;
        if (j < text.len and text[j] == '?') j += 1;
        if (j >= text.len or text[j] != '{') continue;
        j += 1;
        const start = j;
        while (j < text.len and isNameChar(text[j])) j += 1;
        if (j > start and offset >= i and offset <= j) return text[start..j];
    }
    return null;
}

fn isNameChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

/// The file the include on the cursor's line names, read from beside the file it is in
fn includeAt(a: Allocator, nodes: []const Tree.Node, file: []const u8, pos: protocol.Position) Allocator.Error!?[]const u8 {
    for (nodes) |*n| {
        if (std.mem.startsWith(u8, n.keyword.name(), "include") and n.token.call == null and eql(u8, n.token.at.file, file) and n.token.at.line == pos.line + 1) {
            const named = place.firstToken(n.values[0]) orelse continue;
            if (Io.Dir.path.dirnamePosix(file)) |d| return try a.print("{s}/{s}", .{ d, named.text });
            return named.text;
        }
        for (n.values) |v| if (v == .block) if (try includeAt(a, v.block, file, pos)) |f| return f;
    }
    return null;
}

/// Where what the cursor is on is declared; false when the request is about no TaskJuggler file
pub fn definition(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!bool {
    var found = try at(s, a, params) orelse return false;
    defer found.o.close();
    const o = &found.o;
    const target = found.target orelse {
        try s.respond(a, id, null);
        return true;
    };
    switch (target) {
        .property => |i| try s.respond(a, id, try o.location(s, a, declaredAt(o.plan.plan.get(i)))),
        .macro => |name| if (macroToken(o, name)) |t| try s.respond(a, id, try o.location(s, a, t)) else try s.respond(a, id, null),
        .file => |f| try s.respond(a, id, protocol.Location{ .uri = try s.uriOf(a, &o.ws, f), .range = .{ .start = .{ .line = 0, .character = 0 }, .end = .{ .line = 0, .character = 0 } } }),
    }
    return true;
}

/// The ID a property is declared with, else its keyword
fn declaredAt(prop: *const Property) Token {
    return idToken(prop) orelse prop.token;
}

/// Where the macro `name` is defined: the ID of its `macro`, or, for one
/// of tj3's own, the header that defines it
fn macroToken(o: *const plan_file.Opened, name: []const u8) ?Token {
    var last: ?Token = null;
    for (o.plan.plan.others.items) |n| if (macroId(n)) |t| if (eql(u8, t.text, name)) {
        last = t;
    };
    if (last) |t| return t;
    if (o.plan.macros.get(name)) |m| return .{ .kind = .id, .text = "", .at = m.at };
    return null;
}

/// The ID of a `macro` node; null for another node
fn macroId(n: *const Tree.Node) ?Token {
    if (!eql(u8, n.keyword.word, "macro")) return null;
    return place.firstToken(n.values[0]);
}

/// Where what the cursor is on is named, in every file of the plan
pub fn references(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!bool {
    var found = try at(s, a, params) orelse return false;
    defer found.o.close();
    const o = &found.o;
    var out: std.ArrayList(protocol.Location) = .empty;
    if (found.target) |target| switch (target) {
        .property => |i| {
            if (found.p.context.includeDeclaration) try out.append(a, try o.location(s, a, declaredAt(o.plan.plan.get(i))));
            for (o.plan.plan.uses.items) |u| if (u.property == i and u.token.call == null) try out.append(a, try o.location(s, a, u.token));
        },
        .macro => |name| {
            if (found.p.context.includeDeclaration) if (macroToken(o, name)) |t| try out.append(a, try o.location(s, a, t));
            var texts = o.plan.texts.iterator();
            while (texts.next()) |e| try macroCalls(s, a, o, e.key_ptr.*, e.value_ptr.*, name, &out);
        },
        .file => {},
    };
    try s.respond(a, id, out.items);
    return true;
}

/// The calls of the macro `name` written in `text`
fn macroCalls(s: *Server, a: Allocator, o: *plan_file.Opened, file: []const u8, text: []const u8, name: []const u8, out: *std.ArrayList(protocol.Location)) Allocator.Error!void {
    var i: usize = 0;
    while (std.mem.findScalarPos(u8, text, i, '$')) |k| : (i = k + 1) {
        var j = k + 1;
        if (j < text.len and text[j] == '?') j += 1;
        if (j >= text.len or text[j] != '{') continue;
        j += 1;
        if (!std.mem.startsWith(u8, text[j..], name)) continue;
        const end = j + name.len;
        if (end < text.len and isNameChar(text[end])) continue;
        try out.append(a, .{ .uri = try s.uriOf(a, &o.ws, file), .range = .{ .start = plan_file.positionOf(text, j), .end = plan_file.positionOf(text, end) } });
    }
}

/// How many lines of what is written a hover shows at most
const hover_lines = 20;

/// What the cursor is on: a property's kind, ID and name, and what is
/// written for it; a macro's body
pub fn hover(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!bool {
    var found = try at(s, a, params) orelse return false;
    defer found.o.close();
    const o = &found.o;
    var text: std.ArrayList(u8) = .empty;
    if (found.target) |target| switch (target) {
        .property => |i| try describe(a, o, o.plan.plan.get(i), &text),
        .macro => |name| if (o.plan.macros.get(name)) |m| {
            // tj3's own are defined by no `macro`: their token has no text
            const own = macroToken(o, name).?.text.len > 0;
            try text.print(a, "**macro** `{s}`{s}\n\n", .{ name, if (own) "" else ", tj3's own" });
            try codeBlock(a, &text, std.mem.trim(u8, m.body, " \t\r\n"));
        },
        .file => {},
    };
    if (text.items.len == 0) {
        try s.respond(a, id, null);
    } else try s.respond(a, id, protocol.Hover{ .contents = .{ .value = text.items } });
    return true;
}

fn describe(a: Allocator, o: *const plan_file.Opened, prop: *Property, out: *std.ArrayList(u8)) Allocator.Error!void {
    try out.print(a, "**{t}** `{s}`", .{ prop.kind, prop.full_id });
    if (prop.name.len > 0) try out.print(a, " {s}", .{prop.name});
    if (prop.children.items.len > 0) try out.print(a, ", {d} under it", .{prop.children.items.len});
    try out.appendSlice(a, "\n\n");
    // what is written for it, as written, not what it inherits
    var written: std.ArrayList(u8) = .empty;
    var lines: usize = 0;
    for (prop.attrs.items) |attr| {
        if (attr.inherited) continue;
        for (attr.nodes) |n| {
            if (lines >= hover_lines) break;
            const t = if (n.scenario) |sc| sc else n.token;
            if (t.call != null) continue;
            const file_text = o.textOf(t.at.file) orelse continue;
            const start = place.offsetOf(file_text, t.at);
            const end = place.nodeEnd(a, file_text, n) catch start;
            if (end <= start) continue;
            const piece = file_text[start..end];
            if (written.items.len > 0) try written.append(a, '\n');
            try written.appendSlice(a, piece);
            lines += 1 + std.mem.count(u8, piece, "\n");
        }
    }
    if (written.items.len > 0) try codeBlock(a, out, written.items);
}

fn codeBlock(a: Allocator, out: *std.ArrayList(u8), body: []const u8) Allocator.Error!void {
    try out.print(a, "```taskjuggler\n{s}\n```", .{body});
}
