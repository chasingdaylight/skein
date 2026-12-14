//! `skein move` of work items that are tasks of the plan alone (#478): a
//! task keeps its TaskJuggler ID, so that what depends on it still does;
//! its Skein ID is its attribute `Skein`, renamed where it is written, else
//! added once the rest is written. Links to it in other tasks' attributes
//! are renamed on their lines, as in documents.

const std = @import("std");
const Io = std.Io;

const Files = @import("../taskjuggler/Files.zig");
const Item = @import("../graph/Item.zig");
const Workspace = @import("Workspace.zig");
const edit = @import("../taskjuggler/edit/edit.zig");
const link_plan = @import("link_plan.zig");
const rename = @import("../edit/rename.zig");

/// A task to give the attribute `Skein` with its new ID, by its full TaskJuggler ID
pub const Added = struct { task: []const u8, id: []const u8 };

/// The line where the item writes its own ID, for the renaming of lines:
/// a task's `Skein` attribute; null where it has none (it is added)
pub fn ownLine(ws: *const Workspace, item: *const Item) ?u32 {
    const t = &ws.graph.plan.?.model.tasks[item.task.?];
    return if (t.skein_id != null) t.skein_line else null;
}

/// The tasks renamed that have no `Skein` attribute, to be given one; a
/// refusal when the plan does not declare it
pub fn toAdd(io: Io, arena: std.mem.Allocator, ws: *Workspace, renames: *const rename.Renames) !union(enum) { tasks: []const Added, refused: []const u8 } {
    var out: std.ArrayList(Added) = .empty;
    for (ws.graph.items) |*item| {
        if (!link_plan.inPlan(item)) continue;
        const new_id = renames.get(item.id) orelse continue;
        if (ownLine(ws, item) != null) continue;
        try out.append(arena, .{ .task = ws.graph.plan.?.model.tasks[item.task.?].id, .id = new_id });
    }
    if (out.items.len == 0) return .{ .tasks = &.{} };
    const plan = &ws.graph.plan.?;
    var files: Files = .{ .io = io, .root = ws.root, .project = &ws.project };
    const opened = try files.open(arena, plan.file) orelse return .{ .refused = try arena.print("cannot read the plan {s}", .{plan.file}) };
    if (!opened.plan.extendsTask("Skein")) return .{ .refused = try arena.print("the task {s} keeps its ID in the attribute Skein, which the plan does not declare; declare it with: extend task {{ text Skein \"Skein ID\" }}", .{out.items[0].task}) };
    return .{ .tasks = out.items };
}

/// Gives each task its `Skein` attribute, the plan read anew; a refusal, if any
pub fn add(io: Io, arena: std.mem.Allocator, ws: *Workspace, tasks: []const Added) !?[]const u8 {
    if (tasks.len == 0) return null;
    const plan = &ws.graph.plan.?;
    for (tasks) |x| {
        var files: Files = .{ .io = io, .root = ws.root };
        const opened = try files.open(arena, plan.file) orelse return try arena.print("cannot read the plan {s}", .{plan.file});
        const p = opened.plan.get(opened.plan.find(.task, x.task) orelse continue);
        const change = switch (try edit.addAttribute(arena, &opened.texts, p.node.?, try arena.print("Skein \"{s}\"", .{x.id}))) {
            .change => |c| c,
            .refused => |r| return try edit.why(arena, r),
        };
        try ws.root.writeFile(io, .{ .sub_path = change.file, .data = try edit.apply(arena, opened.texts.get(change.file).?, &.{change}) });
    }
    return null;
}
