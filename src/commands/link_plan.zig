//! `skein link` from a work item that is a task of the plan alone (#478):
//! the link is the task's attribute of the link type (`Delivers "REQ-3"`,
//! declared with `extend task`), its targets one string, comma-separated,
//! as the plan's tasks are read (graph/tasks.zig).

const std = @import("std");
const Io = std.Io;

const Item = @import("../graph/Item.zig");
const Workspace = @import("Workspace.zig");
const plan_task = @import("../edit/plan_task.zig");

pub const Added = union(enum) { file: []const u8, refused: []const u8 };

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
pub fn add(arena: std.mem.Allocator, io: Io, ws: *Workspace, item: *const Item, link_type: []const u8, target: []const u8) !Added {
    const o = switch (try plan_task.open(arena, io, ws, item)) {
        .ok => |x| x,
        .refused => |why| return .{ .refused = why },
    };
    const name = try attributeOf(arena, link_type);
    const value = if (plan_task.own(o.task, name)) |n| try arena.print("{s}, {s}", .{ n.values[0].token.text, target }) else target;
    const files = switch (try plan_task.edits(arena, ws, o, &.{.{ .name = name, .text = try plan_task.quoted(arena, value) }})) {
        .ok => |f| f,
        .refused => |why| return .{ .refused = why },
    };
    if (try plan_task.write(arena, io, ws, files)) |why| return .{ .refused = why };
    return .{ .file = files[0].path };
}
