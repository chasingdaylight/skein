//! The adapter for the forge a project is on: what it says of an issue, and
//! writing to one: GitHub's, GitLab's and Forgejo's.

const std = @import("std");
const Io = std.Io;

const Forge = @import("Forge.zig");
const github = @import("github.zig");
const forgejo = @import("forgejo.zig");
const gitlab = @import("gitlab.zig");
const token = @import("token.zig");

/// What the forge says of `r`. A forge answers "not found" for everything
/// of a private project to one who is not signed in, so a missing issue is
/// missing only when its repository can be seen.
pub fn lookup(io: Io, arena: std.mem.Allocator, forge: *const Forge, r: Forge.Ref) !github.Answer {
    const answer = try switch (forge.kind) {
        .github => github.lookup(io, arena, forge, r),
        .gitlab => gitlab.lookup(io, arena, forge, r),
        .forgejo => forgejo.lookup(io, arena, forge, r),
    };
    if (answer != .missing) return answer;
    const path = switch (forge.kind) {
        .github, .forgejo => try arena.print("repos/{s}", .{r.repository}),
        .gitlab => try arena.print("projects/{s}", .{try std.mem.replaceOwned(u8, arena, r.repository, "/", "%2F")}),
    };
    return settle(arena, forge, r.repository, try api(io, arena, forge, path));
}

/// What a missing issue means, by what the forge said of its repository
fn settle(arena: std.mem.Allocator, forge: *const Forge, repository: []const u8, repo: github.Reply) !github.Answer {
    return switch (repo) {
        .body => .missing,
        .missing => if (try token.withheld(arena, forge, token.variables(forge.kind))) |why|
            .{ .unreachable_ = try arena.print("{s} cannot be seen from here: {s}", .{ repository, why }) }
        else
            .{ .unreachable_ = try arena.print("{s} cannot be seen from here: a private project needs a token in {s}", .{ repository, tokens(forge.kind) }) },
        .unreachable_ => |why| .{ .unreachable_ = why },
    };
}

/// The variables a token for the forge is read from
fn tokens(kind: Forge.Kind) []const u8 {
    return switch (kind) {
        .github => "GH_TOKEN or GITHUB_TOKEN",
        .gitlab => "GITLAB_TOKEN",
        .forgejo => "FORGEJO_TOKEN",
    };
}

// req: forge.check
test "a missing issue is missing only when its repository can be seen" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const lab: Forge = .{ .kind = .gitlab, .repository = "group/plan" };
    try std.testing.expect(try settle(a, &lab, "group/plan", .{ .body = "{}" }) == .missing);
    const hidden = try settle(a, &lab, "group/plan", .missing);
    try std.testing.expectEqualStrings("group/plan cannot be seen from here: a private project needs a token in GITLAB_TOKEN", hidden.unreachable_);
    const hub: Forge = .{ .repository = "o/r" };
    try std.testing.expectEqualStrings("no network", (try settle(a, &hub, "o/r", .{ .unreachable_ = "no network" })).unreachable_);
}

/// Writes `changes` to `r`; null when it was written, else why not
pub fn update(io: Io, arena: std.mem.Allocator, forge: *const Forge, r: Forge.Ref, changes: github.Changes, body_path: []const u8) !?[]const u8 {
    return switch (forge.kind) {
        .github => github.update(io, arena, forge, r, changes, body_path),
        .gitlab => gitlab.update(io, arena, forge, r, changes, body_path),
        .forgejo => forgejo.update(io, arena, forge, r, changes, body_path),
    };
}

/// GET `path` of the forge's REST API (`repos/...` for GitHub and Forgejo, `projects/...`
/// for GitLab)
pub fn api(io: Io, arena: std.mem.Allocator, forge: *const Forge, path: []const u8) !github.Reply {
    return switch (forge.kind) {
        .github => github.api(io, arena, forge, path),
        .gitlab => gitlab.api(io, arena, forge, path),
        .forgejo => forgejo.api(io, arena, forge, path),
    };
}

/// Sends `json` with `method` to `path` of the forge's REST API
pub fn send(io: Io, arena: std.mem.Allocator, forge: *const Forge, method: []const u8, path: []const u8, json: []const u8, body_path: []const u8) !github.Reply {
    return switch (forge.kind) {
        .github => github.send(io, arena, forge, method, path, json, body_path),
        .gitlab => gitlab.send(io, arena, forge, method, path, json, body_path),
        .forgejo => forgejo.send(io, arena, forge, method, path, json, body_path),
    };
}
