//! Rename of a task's, a resource's, an account's or a shift's ID in a
//! TaskJuggler file (#480): its declaration and every reference to it in
//! the plan's files, the part of a longer ID that names it (`t.radio`);
//! refused where a macro writes one. A task keeps its Skein ID: where it
//! has no attribute `Skein`, its old ID is written into one, if the plan
//! declares it; else the rename is refused when anything names that ID.

const std = @import("std");
const json = std.json;

const Plan = @import("../taskjuggler/model/Plan.zig");
const Token = @import("../taskjuggler/Token.zig");
const Workspace = @import("../commands/Workspace.zig");
const edit = @import("../taskjuggler/edit/edit.zig");
const Server = @import("Server.zig");
const navigate = @import("navigate.zig");
const plan_file = @import("plan_file.zig");
const plan_ids = @import("plan_ids.zig");
const protocol = @import("protocol.zig");

const Allocator = std.mem.Allocator;
const eql = std.mem.eql;

/// The part of the ID under the cursor, and the property's own ID; false
/// when the request is about no TaskJuggler file
pub fn prepareRename(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!bool {
    var found = try navigate.at(s, a, params) orelse return false;
    defer found.o.close();
    const i = propertyOf(found.target) orelse return respondNull(s, a, id);
    const plan = found.o.plan.plan;
    const pos = found.p.position;
    const range: protocol.Range = for ((try tokensOf(a, plan, i)).items) |t| {
        if (!plan_file.covers(t.token, found.o.file, pos)) continue;
        const span = plan_ids.segment(t.token.text, t.level) orelse continue;
        break rangeIn(t.token, span);
    } else .{ .start = pos, .end = pos };
    try s.respond(a, id, protocol.PrepareRename{ .range = range, .placeholder = plan.get(i).id });
    return true;
}

/// The edits of the rename; false when the request is about no TaskJuggler file
pub fn rename(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!bool {
    const p = Server.parse(protocol.RenameParams, a, params) orelse return false;
    var found = try navigate.at(s, a, params) orelse return false;
    defer found.o.close();
    const i = propertyOf(found.target) orelse {
        try s.respondError(a, id, protocol.error_codes.invalid_params, "skein: the cursor is on no ID of a task, resource, account or shift");
        return true;
    };
    switch (try editsOf(s, a, &found.o, i, p.newName)) {
        .edits => |e| try s.respond(a, id, protocol.Edits{ .changes = e }),
        .refused => |why| try s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: {s}", .{why})),
    }
    return true;
}

fn propertyOf(target: ?navigate.Target) ?u32 {
    return switch (target orelse return null) {
        .property => |i| i,
        else => null,
    };
}

fn respondNull(s: *Server, a: Allocator, id: json.Value) Server.Error!bool {
    try s.respond(a, id, null);
    return true;
}

/// A token that names the property: the part `level` levels above the one it resolves to
const Named = struct { token: Token, level: usize };

/// The declaration of the property `i` and the references to it and to those under it
fn tokensOf(a: Allocator, plan: *Plan, i: u32) Allocator.Error!std.ArrayList(Named) {
    var out: std.ArrayList(Named) = .empty;
    if (plan_ids.idToken(plan.get(i))) |t| try out.append(a, .{ .token = t, .level = 0 });
    for (plan.uses.items) |u| if (plan_ids.distance(plan, u.property, i)) |d| try out.append(a, .{ .token = u.token, .level = d });
    return out;
}

const Outcome = union(enum) { edits: json.ArrayHashMap([]const protocol.TextEdit), refused: []const u8 };

fn editsOf(s: *Server, a: Allocator, o: *plan_file.Opened, i: u32, new: []const u8) Server.Error!Outcome {
    const plan = o.plan.plan;
    const prop = plan.get(i);
    if (!isId(new)) return .{ .refused = try a.print("'{s}' is no ID: letters, digits and underscores, not first a digit", .{new}) };
    if (plan_ids.idToken(prop) == null) return .{ .refused = try a.print("the {t} {s} has no ID written", .{ prop.kind, prop.full_id }) };
    const full = if (if (plan_ids.nested(prop.kind)) prop.parent else null) |up| try a.print("{s}.{s}", .{ plan.get(up).full_id, new }) else new;
    if (plan.find(prop.kind, full) != null) return .{ .refused = try a.print("there is a {t} {s} already", .{ prop.kind, full }) };

    var by_file: std.array_hash_map.String(std.ArrayList(protocol.TextEdit)) = .empty;
    for ((try tokensOf(a, plan, i)).items) |t| {
        const span = plan_ids.segment(t.token.text, t.level) orelse continue;
        if (t.token.call) |c| return .{ .refused = try a.print("the macro {s} writes the {t} {s} ({s}:{d}); rename it there", .{ c.name, prop.kind, prop.full_id, c.site().file, c.site().line }) };
        try add(a, &by_file, t.token.at.file, rangeIn(t.token, span), new);
    }
    // the Skein IDs of the tasks whose IDs change
    if (prop.kind == .task) if (try keepSkeinIds(a, o, i, &by_file)) |why| return .{ .refused = why };

    var changes: json.ArrayHashMap([]const protocol.TextEdit) = .{};
    for (by_file.keys(), by_file.values()) |file, list| try changes.map.put(a, try s.uriOf(a, &o.ws, file), list.items);
    return .{ .edits = changes };
}

fn add(a: Allocator, by_file: *std.array_hash_map.String(std.ArrayList(protocol.TextEdit)), file: []const u8, range: protocol.Range, text: []const u8) Allocator.Error!void {
    const entry = try by_file.getOrPut(a, file);
    if (!entry.found_existing) entry.value_ptr.* = .empty;
    try entry.value_ptr.append(a, .{ .range = range, .newText = text });
}

/// Writes the old ID of the task `i` and of each under it with no
/// attribute `Skein` into one; the reason when it cannot
fn keepSkeinIds(a: Allocator, o: *plan_file.Opened, i: u32, by_file: *std.array_hash_map.String(std.ArrayList(protocol.TextEdit))) Allocator.Error!?[]const u8 {
    const plan = o.plan.plan;
    const prop = plan.get(i);
    const written = if (prop.value("Skein", null)) |v| !v.inherited else false;
    if (!written) {
        if (plan.extendsTask("Skein")) {
            // zwanzig-disable-next-line optional-unwrap -- a task is declared by a node: only the top level has none
            const change = switch (try edit.addAttribute(a, &o.plan.texts, prop.node.?, try a.print("Skein \"{s}\"", .{prop.full_id}))) {
                .change => |c| c,
                .refused => |r| return try edit.why(a, r),
            };
            // zwanzig-disable-next-line optional-unwrap -- an edit changes one of the texts it was given
            const text = o.plan.texts.get(change.file).?;
            try add(a, by_file, change.file, .{ .start = plan_file.positionOf(text, change.start), .end = plan_file.positionOf(text, change.end) }, change.text);
        } else if (isNamed(&o.ws, prop.full_id)) {
            return try a.print("{s} is the ID of a work item, which other items name; the task would take its new ID. Declare the attribute that keeps it (extend task {{ text Skein \"Skein ID\" }}) and rename again, or rename the work item with skein move", .{prop.full_id});
        }
    }
    for (prop.children.items) |c| if (try keepSkeinIds(a, o, c, by_file)) |why| return why;
    return null;
}

/// Whether the item `id` is written in a document or named by another
fn isNamed(ws: *const Workspace, id: []const u8) bool {
    for (ws.graph.items) |*item| {
        if (eql(u8, item.id, id) and !item.inPlan()) return true;
        for (item.links) |l| if (eql(u8, l.target, id)) return true;
        for (item.references) |r| if (eql(u8, r.target, id)) return true;
    }
    for (ws.graph.mentions) |m| if (eql(u8, m.target, id)) return true;
    for (ws.citations.all) |c| if (eql(u8, c.target, id)) return true;
    return false;
}

/// Whether `text` is an ID as TaskJuggler's are written
fn isId(text: []const u8) bool {
    if (text.len == 0 or std.ascii.isDigit(text[0])) return false;
    for (text) |c| if (!std.ascii.isAlphanumeric(c) and c != '_') return false;
    return true;
}

fn rangeIn(t: Token, span: plan_ids.Span) protocol.Range {
    const start = plan_file.fromSource(t.at);
    return .{
        .start = .{ .line = start.line, .character = start.character + span.start },
        .end = .{ .line = start.line, .character = start.character + span.end },
    };
}
