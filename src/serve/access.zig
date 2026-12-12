//! Who may change a project through `skein serve` (#497; emanspeaks,
//! 2026-12-11): someone signed in whom the forge lets push (asked at
//! sign-in, serve/permission.zig), narrowed by `[serve] editors` when the
//! project lists any; and who may merge, propose or abandon a change: the
//! person who started it, or one of `[serve] maintainers`. The lists are
//! read from the checkout that serves, never from a change, which its
//! author could edit. On this computer alone, nobody signs in and nothing
//! is refused.

const std = @import("std");
const Allocator = std.mem.Allocator;

const Context = @import("Context.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Workflow = @import("Workflow.zig");
const changes = @import("changes.zig");

/// Why the person may not change the project; null when they may
pub fn refusal(arena: Allocator, c: *const Context) !?[]const u8 {
    const u = c.user orelse return null;
    if (!u.may_change) return try arena.print("skein serve: you may not change this project: {s}", .{u.refused});
    const w = try workflowOf(arena, c);
    if (w.editors.len > 0 and !Workflow.lists(w.editors, u.login, u.email)) {
        return try arena.print("skein serve: {s} is not one of the project's editors ([serve] editors)", .{u.login});
    }
    return null;
}

/// Why the person may not merge, propose or abandon the change `name`;
/// null when they may. A change started before its starter was recorded
/// may be, by anyone who may change the project.
pub fn closing(arena: Allocator, c: *const Context, name: []const u8) !?[]const u8 {
    const u = c.user orelse return null;
    const owner = try changes.ownerOf(c.main.io, arena, c.main.root, name) orelse return null;
    if (std.mem.eql(u8, owner, u.login)) return null;
    if (Workflow.lists((try workflowOf(arena, c)).maintainers, u.login, u.email)) return null;
    return try arena.print("skein serve: {s} started the change {s}: only they or one of [serve] maintainers may merge, propose or abandon it", .{ owner, name });
}

fn workflowOf(arena: Allocator, c: *const Context) !Workflow {
    var report: Report = .{ .arena = arena };
    const project = try Project.load(c.main.io, arena, c.main.root, &report);
    return project.workflow;
}
