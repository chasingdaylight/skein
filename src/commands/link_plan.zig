//! `skein link` from a work item that is a task of the plan alone (#478):
//! the link is the task's attribute of the link type (`Delivers "REQ-3"`,
//! declared with `extend task`), its targets one string, comma-separated,
//! as the plan's tasks are read (graph/tasks.zig).

const std = @import("std");
const Io = std.Io;

const Files = @import("../taskjuggler/Files.zig");
const Item = @import("../graph/Item.zig");
const Workspace = @import("Workspace.zig");
const edit = @import("../taskjuggler/edit/edit.zig");

pub const Added = union(enum) { file: []const u8, refused: []const u8 };

/// Whether the item is written in the plan's files only
pub fn inPlan(item: *const Item) bool {
    return item.task != null and (std.mem.endsWith(u8, item.file, ".tjp") or std.mem.endsWith(u8, item.file, ".tji"));
}

/// The attribute of tasks that holds links of `link_type`: `Delivers` for `delivers`
pub fn attributeOf(arena: std.mem.Allocator, link_type: []const u8) ![]const u8 {
    const out = try arena.dupe(u8, link_type);
    for (out) |*c| if (c.* == '-') {
        c.* = '_';
    };
    if (out.len > 0) out[0] = std.ascii.toUpper(out[0]);
    return out;
}

/// Adds a link to `target` of `link_type` to the item's task
pub fn add(io: Io, arena: std.mem.Allocator, ws: *Workspace, item: *const Item, link_type: []const u8, target: []const u8) !Added {
    const plan = &ws.graph.plan.?;
    const task_id = plan.model.tasks[item.task.?].id;
    var files: Files = .{ .io = io, .root = ws.root, .project = &ws.project };
    const opened = try files.open(arena, plan.file) orelse return .{ .refused = try arena.print("cannot read the plan {s}", .{plan.file}) };
    const name = try attributeOf(arena, link_type);
    if (!opened.plan.extendsTask(name)) return .{ .refused = try arena.print("the plan declares no attribute {s} of tasks; declare it with: extend task {{ text {s} \"{s}\" }}", .{ name, name, name }) };
    const p = opened.plan.get(opened.plan.find(.task, task_id) orelse return .{ .refused = try arena.print("the plan has no task {s}", .{task_id}) });
    const own = for (p.attrs.items) |a| {
        if (std.mem.eql(u8, a.keyword.word, name) and !a.inherited and (a.scenario == null or a.scenario.? == 0)) break a.nodes[0];
    } else null;
    const result = if (own) |n|
        try edit.setValue(arena, &opened.texts, n, try arena.print("\"{s}, {s}\"", .{ n.values[0].token.text, target }), false)
    else
        try edit.addAttribute(arena, &opened.texts, p.node.?, try arena.print("{s} \"{s}\"", .{ name, target }));
    const change = switch (result) {
        .change => |c| c,
        .refused => |r| return .{ .refused = try edit.why(arena, r) },
    };
    if (ws.project.readOnlySource(change.file)) |s| return .{ .refused = try arena.print("{s} is in the read-only source '{s}'", .{ change.file, s.path }) };
    try ws.root.writeFile(io, .{ .sub_path = change.file, .data = try edit.apply(arena, opened.texts.get(change.file).?, &.{change}) });
    return .{ .file = change.file };
}
