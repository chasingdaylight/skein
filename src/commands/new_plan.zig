//! `skein new` of a type of work in a project with a plan (#478): the item
//! is a task added to the plan. It goes into the task whose ID is the new
//! one's up to its last dot, else after the plan's last task at the top
//! level, else at the end of the plan's file. Its TaskJuggler ID is the
//! last part of the ID, `_` for what TaskJuggler's IDs do not take; the
//! attribute `Skein` gives the ID where that does not, and `Type` the type
//! where the project has several types of work.

const std = @import("std");
const Io = std.Io;

const Files = @import("../taskjuggler/Files.zig");
const Schema = @import("../schema/Schema.zig");
const Workspace = @import("Workspace.zig");
const edit = @import("../taskjuggler/edit/edit.zig");
const write = @import("../taskjuggler/write.zig");

pub const Task = union(enum) {
    /// the plan's file written anew, and where the task is: `plan.tjp:12`
    added: struct { file: []const u8, data: []const u8, place: []const u8 },
    refused: []const u8,
    /// the type is no work, or the project has no plan
    none,
};

/// The task of the new item `id` of `item_type` in the plan; nothing written
pub fn task(arena: std.mem.Allocator, io: Io, ws: *Workspace, item_type: *const Schema.ItemType, id: []const u8) !Task {
    const graph_plan = &(ws.graph.plan orelse return .none);
    if (item_type.planning == null) return .none;
    var files: Files = .{ .io = io, .root = ws.root, .project = &ws.project };
    const opened = try files.open(arena, graph_plan.file) orelse return .{ .refused = try arena.print("cannot read the plan {s}", .{graph_plan.file}) };
    const plan = opened.plan;

    // the parent: the task of the item whose ID is this one's up to its last dot
    var parent: ?u32 = null;
    var own = id;
    if (item_type.id == .hierarchical) if (std.mem.findScalarLast(u8, id, '.')) |dot| {
        if (ws.graph.find(id[0..dot])) |up| if (up.task) |t| {
            parent = plan.find(.task, graph_plan.model.tasks[t].id);
            if (parent != null) own = id[dot + 1 ..];
        };
    };
    const local = try tjId(arena, own);
    const full = if (parent) |p| try arena.print("{s}.{s}", .{ plan.get(p).full_id, local }) else local;
    if (plan.find(.task, full) != null) return .{ .refused = try arena.print("the plan has a task {s} already", .{full}) };

    var attrs: std.ArrayList(u8) = .empty;
    if (!std.mem.eql(u8, full, id)) {
        const name = declared(plan, &.{ "Skein", "skein" }) orelse return .{ .refused = try arena.print("the task {s} needs the attribute Skein to keep the ID {s}, which the plan does not declare; declare it with: extend task {{ text Skein \"Skein ID\" }}", .{ full, id }) };
        try attrs.print(arena, " {s} {s}", .{ name, try write.quoted(arena, id) });
    }
    if (worksOf(&ws.project.schema) > 1) {
        if (!plan.extendsTask("Type")) return .{ .refused = try arena.print("the project has several types of work, and the plan does not declare the attribute Type that says which; declare it with: extend task {{ text Type \"Type\" }}", .{}) };
        try attrs.print(arena, " Type {s}", .{try write.quoted(arena, item_type.name)});
    }
    const line = if (attrs.items.len > 0) try arena.print("task {s} {s} {{{s} }}", .{ local, try write.quoted(arena, id), attrs.items }) else try arena.print("task {s} {s}", .{ local, try write.quoted(arena, id) });

    const result = if (parent) |p|
        // zwanzig-disable-next-line optional-unwrap -- a task is declared by a node: only the top level has none
        try edit.addChild(arena, &opened.texts, plan.get(p).node.?, line)
    else if (lastTop(plan)) |p|
        // zwanzig-disable-next-line optional-unwrap -- a task is declared by a node: only the top level has none
        try edit.addAfter(arena, &opened.texts, plan.get(p).node.?, line)
    else
        try edit.addAtEnd(arena, &opened.texts, graph_plan.file, line);
    const change = switch (result) {
        .change => |c| c,
        .refused => |r| return .{ .refused = try edit.why(arena, r) },
    };
    return .{
        .added = .{
            .file = change.file,
            // zwanzig-disable-next-line optional-unwrap -- an edit changes one of the texts it was given
            .data = try edit.apply(arena, opened.texts.get(change.file).?, &.{change}),
            .place = try arena.print("{s}:{d}", .{ change.file, edit.lineOf(&opened.texts, change) }),
        },
    };
}

/// `s` as a TaskJuggler ID: `_` for what is not a letter, digit or `_`, and
/// before a first digit
fn tjId(arena: std.mem.Allocator, s: []const u8) ![]const u8 {
    const out = try write.idOf(arena, s);
    return if (out.len > 0 and std.ascii.isDigit(out[0])) try arena.print("_{s}", .{out}) else out;
}

/// The first of `names` the plan declares for tasks
pub fn declared(plan: anytype, names: []const []const u8) ?[]const u8 {
    for (names) |n| if (plan.extendsTask(n)) return n;
    return null;
}

/// How many types of work the project has
fn worksOf(schema: *const Schema) usize {
    var n: usize = 0;
    for (schema.types) |ty| if (ty.planning != null) {
        n += 1;
    };
    return n;
}

/// The last task at the top level, by index
fn lastTop(plan: anytype) ?u32 {
    var found: ?u32 = null;
    for (plan.properties.items, 0..) |p, i| if (p.kind == .task and p.parent == null and p.node != null) {
        found = @intCast(i);
    };
    return found;
}
