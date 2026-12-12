//! Whether the forge lets a person who signed in through it push to the
//! project's repository, asked once at sign-in with Skein's own access to
//! the forge (its CLI or token), and kept with the session (#497;
//! emanspeaks, 2026-12-11).
//!
//! | Forge | Asked | Push |
//! | --- | --- | --- |
//! | GitHub, Forgejo | `repos/OWNER/REPO/collaborators/LOGIN/permission` | `write`, `maintain`, `admin` or `owner` |
//! | GitLab | `projects/ID/members/all/USER_ID` | access level 30 (Developer) or more |

const std = @import("std");
const Io = std.Io;

const Forge = @import("../forge/Forge.zig");
const People = @import("People.zig");
const adapter = @import("../forge/adapter.zig");
const github = @import("../forge/github.zig");

/// How the forge's API is asked: the forge itself, or recorded answers in tests
pub var call: *const fn (Io, std.mem.Allocator, *const Forge, []const u8) anyerror!github.Reply = adapter.api;

pub const Answer = union(enum) {
    yes,
    /// why not, to show the person
    no: []const u8,
};

/// Whether `user` may push to `forge`'s repository; a forge that cannot be
/// asked says no, with why
pub fn mayPush(io: Io, arena: std.mem.Allocator, forge: *const Forge, user: People.User) !Answer {
    const path = switch (forge.kind) {
        .github, .forgejo => blk: {
            if (!plain(user.login)) return .{ .no = try arena.print("the forge's login '{s}' cannot be asked about", .{user.login}) };
            break :blk try arena.print("repos/{s}/collaborators/{s}/permission", .{ forge.repository, user.login });
        },
        .gitlab => blk: {
            for (user.subject) |c| if (!std.ascii.isDigit(c)) return .{ .no = "GitLab gave no user id to ask about" };
            if (user.subject.len == 0) return .{ .no = "GitLab gave no user id to ask about" };
            const project = try std.mem.replaceOwned(u8, arena, forge.repository, "/", "%2F");
            break :blk try arena.print("projects/{s}/members/all/{s}", .{ project, user.subject });
        },
    };
    const body = switch (try call(io, arena, forge, path)) {
        .body => |b| b,
        .missing => return no(arena, forge, user),
        .unreachable_ => |why| return .{ .no = try arena.print("the forge could not say whether you may push to {s} ({s})", .{ forge.repository, why }) },
    };
    return if (pushes(arena, forge.kind, body)) .yes else no(arena, forge, user);
}

fn no(arena: std.mem.Allocator, forge: *const Forge, user: People.User) !Answer {
    return .{ .no = try arena.print("{s} may not push to {s}, the forge says", .{ user.login, forge.repository }) };
}

/// Whether the forge's answer grants push
pub fn pushes(arena: std.mem.Allocator, kind: Forge.Kind, body: []const u8) bool {
    const v = std.json.parseFromSliceLeaky(std.json.Value, arena, body, .{}) catch return false;
    if (v != .object) return false;
    switch (kind) {
        .gitlab => {
            const level = v.object.get("access_level") orelse return false;
            return level == .integer and level.integer >= 30;
        },
        .github, .forgejo => {
            const p = v.object.get("permission") orelse return false;
            if (p != .string) return false;
            for ([_][]const u8{ "write", "maintain", "admin", "owner" }) |granted| if (std.mem.eql(u8, p.string, granted)) return true;
            return false;
        },
    }
}

/// A login that goes into a path as it is
fn plain(login: []const u8) bool {
    if (login.len == 0) return false;
    for (login) |c| if (!(std.ascii.isAlphanumeric(c) or c == '-' or c == '_' or c == '.')) return false;
    return !std.mem.eql(u8, login, ".") and !std.mem.eql(u8, login, "..");
}

test pushes {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expect(pushes(a, .github, "{\"permission\":\"write\"}"));
    try std.testing.expect(pushes(a, .forgejo, "{\"permission\":\"owner\"}"));
    try std.testing.expect(!pushes(a, .github, "{\"permission\":\"read\"}"));
    try std.testing.expect(!pushes(a, .github, "{\"permission\":\"none\"}"));
    try std.testing.expect(pushes(a, .gitlab, "{\"access_level\":40}"));
    try std.testing.expect(!pushes(a, .gitlab, "{\"access_level\":20}"));
    try std.testing.expect(!pushes(a, .gitlab, "not json"));
}
