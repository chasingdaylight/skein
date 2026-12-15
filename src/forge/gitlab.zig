//! What GitLab says of an issue or a merge request. skein asks the `glab`
//! program when it is installed, so that its sign-in is used; otherwise it
//! calls GitLab's API itself, with a token from `GITLAB_TOKEN` when one is
//! set (public projects need none). The answers are the same types as
//! GitHub's: `github.Issue`, `github.Answer`.

// cspell:ignore Fproject Fsub
const std = @import("std");
const Io = std.Io;

const Forge = @import("Forge.zig");
const github = @import("github.zig");
const pulls = @import("pulls.zig");
const token = @import("token.zig");
const tool = @import("tool.zig");

/// `group/project` as one path segment: `group%2Fproject`
fn project(arena: std.mem.Allocator, repository: []const u8) ![]const u8 {
    return std.mem.replaceOwned(u8, arena, repository, "/", "%2F");
}

/// What the forge says of issue `r`
pub fn lookup(arena: std.mem.Allocator, io: Io, forge: *const Forge, r: Forge.Ref) !github.Answer {
    return switch (try api(arena, io, forge, try arena.print("projects/{s}/issues/{d}", .{ try project(arena, r.repository), r.number }))) {
        .body => |json| if (parse(arena, json)) |issue| .{ .found = issue } else .{ .unreachable_ = "the forge gave an answer skein cannot read" },
        .missing => .missing,
        .unreachable_ => |why| .{ .unreachable_ = why },
    };
}

/// The server `glab` is sent to, always named (`GITLAB_HOST`): else it
/// goes to its own default host, whichever server it last signed in to
/// (#403)
pub fn glabHost(forge: *const Forge) []const u8 {
    return forge.url orelse "https://gitlab.com";
}

const token_names: []const []const u8 = &.{"GITLAB_TOKEN"};

/// What `glab` runs with: the server named, and the tokens held back where they may not go
fn child(forge: *const Forge) tool.Child {
    return .{ .gitlab_host = glabHost(forge), .withhold = token.heldFromProgram(forge) };
}

/// GET `path` (`projects/...`) of the forge's REST API: through `glab api`
/// when it is installed, else over HTTPS
pub fn api(arena: std.mem.Allocator, io: Io, forge: *const Forge, path: []const u8) !github.Reply {
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(arena, &.{ "glab", "api", path });
    if (try tool.cli(arena, io, argv.items, child(forge))) |reply| return reply;
    const base = forge.url orelse try arena.print("https://{s}", .{forge.host()});
    var headers: std.ArrayList(std.http.Header) = .empty;
    try headers.append(arena, .{ .name = "User-Agent", .value = "skein" });
    if (token.get(forge, token_names)) |t| try headers.append(arena, .{ .name = "PRIVATE-TOKEN", .value = t });
    return tool.https(arena, io, try arena.print("{s}/api/v4/{s}", .{ base, path }), headers.items, forge.host(), "GitLab");
}

/// An issue as GitLab's API gives it. `opened` is open; `assignees` are
/// usernames; a milestone has a `title` and a `due_date` (`2027-03-12`).
pub fn parse(arena: std.mem.Allocator, json: []const u8) ?github.Issue {
    const v = std.json.parseFromSliceLeaky(std.json.Value, arena, json, .{}) catch return null;
    if (v != .object) return null;
    const title = v.object.get("title") orelse return null;
    const state = v.object.get("state") orelse return null;
    if (title != .string or state != .string) return null;
    var out: github.Issue = .{ .title = title.string, .open = std.mem.eql(u8, state.string, "opened"), .pull = false, .other = github.otherOf(v) };
    if (v.object.get("assignees")) |list| if (list == .array) {
        var logins: std.ArrayList([]const u8) = .empty;
        for (list.array.items) |a| {
            const login = if (a == .object) a.object.get("username") else null;
            if (login != null and login.? == .string) logins.append(arena, login.?.string) catch return null;
        }
        out.assignees = logins.items;
    };
    if (v.object.get("milestone")) |m| if (m == .object) {
        if (m.object.get("title")) |t| if (t == .string) {
            out.milestone = t.string;
        };
        if (m.object.get("due_date")) |d| if (d == .string and d.string.len >= 10) {
            out.due = d.string[0..10];
        };
    };
    return out;
}

/// Writes `changes` to issue `r`, through `glab` (which holds the sign-in);
/// null when it was written, else why not. `body_path` is a file skein may
/// write the request in.
pub fn update(arena: std.mem.Allocator, io: Io, forge: *const Forge, r: Forge.Ref, changes: github.Changes, body_path: []const u8) !?[]const u8 {
    const proj = try project(arena, r.repository);
    var body: std.ArrayList(u8) = .empty;
    try body.append(arena, '{');
    var first = true;
    if (changes.assignees) |logins| {
        try body.appendSlice(arena, "\"assignee_ids\":[");
        for (logins, 0..) |l, i| {
            const id = try userId(arena, io, forge, l) orelse return try arena.print("the forge has no user '{s}'", .{l});
            try body.print(arena, "{s}{d}", .{ if (i > 0) "," else "", id });
        }
        try body.append(arena, ']');
        first = false;
    }
    if (changes.milestone) |title| {
        if (!first) try body.append(arena, ',');
        first = false;
        if (title.len == 0) {
            try body.appendSlice(arena, "\"milestone_id\":0");
        } else {
            const id = try milestoneId(arena, io, forge, proj, title) orelse
                return try arena.print("the forge has no milestone '{s}' in {s}", .{ title, r.repository });
            try body.print(arena, "\"milestone_id\":{d}", .{id});
        }
    }
    if (changes.state) |state| {
        if (!first) try body.append(arena, ',');
        try body.print(arena, "\"state_event\":\"{s}\"", .{if (std.mem.eql(u8, state, "closed")) "close" else "reopen"});
    }
    try body.append(arena, '}');
    const reply = try send(arena, io, forge, "PUT", try arena.print("projects/{s}/issues/{d}", .{ proj, r.number }), body.items, body_path);
    return switch (reply) {
        .body => null,
        .missing => "the forge has no such issue",
        .unreachable_ => |why| why,
    };
}

/// Sends the GraphQL request `json` (`{"query": ..., "variables": ...}`):
/// through `glab` when it is installed, else over HTTPS with `GITLAB_TOKEN`
pub fn graphql(arena: std.mem.Allocator, io: Io, forge: *const Forge, json: []const u8, body_path: []const u8) anyerror!github.Reply {
    const base = forge.url orelse try arena.print("https://{s}", .{forge.host()});
    var headers: std.ArrayList(std.http.Header) = .empty;
    try headers.append(arena, .{ .name = "User-Agent", .value = "skein" });
    // GraphQL takes the token as a bearer
    const t = token.get(forge, token_names);
    if (t) |v| try headers.append(arena, .{ .name = "Authorization", .value = try arena.print("Bearer {s}", .{v}) });
    return tool.sendOrHttps(arena, io, "glab", null, child(forge), &.{"Content-Type: application/json"}, "POST", "graphql", json, body_path, .{
        .url = try arena.print("{s}/api/graphql", .{base}),
        .headers = headers.items,
        .has_token = t != null,
        .token_names = "GITLAB_TOKEN",
        .withheld = try token.withheld(arena, forge, token_names),
        .host = forge.host(),
        .name = "GitLab",
    });
}

/// Sends `json` to `path` of the forge's REST API: through `glab` when it is
/// installed, else over HTTPS with `GITLAB_TOKEN`
pub fn send(arena: std.mem.Allocator, io: Io, forge: *const Forge, method: []const u8, path: []const u8, json: []const u8, body_path: []const u8) !github.Reply {
    const base = forge.url orelse try arena.print("https://{s}", .{forge.host()});
    var headers: std.ArrayList(std.http.Header) = .empty;
    try headers.append(arena, .{ .name = "User-Agent", .value = "skein" });
    const t = token.get(forge, token_names);
    if (t) |v| try headers.append(arena, .{ .name = "PRIVATE-TOKEN", .value = v });
    return tool.sendOrHttps(arena, io, "glab", null, child(forge), &.{"Content-Type: application/json"}, method, path, json, body_path, .{
        .url = try arena.print("{s}/api/v4/{s}", .{ base, path }),
        .headers = headers.items,
        .has_token = t != null,
        .token_names = "GITLAB_TOKEN",
        .withheld = try token.withheld(arena, forge, token_names),
        .host = forge.host(),
        .name = "GitLab",
    });
}

/// The id of the user `username`
fn userId(arena: std.mem.Allocator, io: Io, forge: *const Forge, username: []const u8) !?u64 {
    return firstId(try api(arena, io, forge, try arena.print("users?username={s}", .{username})));
}

/// The id of the milestone titled `title` of the project `proj`
fn milestoneId(arena: std.mem.Allocator, io: Io, forge: *const Forge, proj: []const u8, title: []const u8) !?u64 {
    const encoded = try std.mem.replaceOwned(u8, arena, title, " ", "%20");
    return firstId(try api(arena, io, forge, try arena.print("projects/{s}/milestones?title={s}", .{ proj, encoded })));
}

fn firstId(reply: github.Reply) ?u64 {
    const text = switch (reply) {
        .body => |t| t,
        else => return null,
    };
    var buffer: [1 << 16]u8 = undefined;
    var fba: std.heap.FixedBufferAllocator = .init(&buffer);
    const v = std.json.parseFromSliceLeaky(std.json.Value, fba.allocator(), text, .{}) catch return null;
    if (v != .array or v.array.items.len == 0) return null;
    const first = v.array.items[0];
    if (first != .object) return null;
    const id = first.object.get("id") orelse return null;
    return if (id == .integer and id.integer >= 0) @intCast(id.integer) else null;
}

/// What the forge says of merge request `number` of the project's
/// repository, with who approved it
pub fn pull(arena: std.mem.Allocator, io: Io, forge: *const Forge, number: u64) !pulls.Got {
    const proj = try project(arena, forge.repository);
    const json = switch (try api(arena, io, forge, try arena.print("projects/{s}/merge_requests/{d}", .{ proj, number }))) {
        .body => |b| b,
        .missing => return .missing,
        .unreachable_ => |why| return .{ .unreachable_ = why },
    };
    const approvals = switch (try api(arena, io, forge, try arena.print("projects/{s}/merge_requests/{d}/approvals", .{ proj, number }))) {
        .body => |b| b,
        .missing => "{}",
        .unreachable_ => |why| return .{ .unreachable_ = why },
    };
    var got = parsePull(arena, json, approvals) orelse return .{ .unreachable_ = "the forge gave an answer skein cannot read" };
    // an approver's user says whether it is a bot or a service account (#410)
    var bots: std.ArrayList([]const u8) = .empty;
    for (approverIds(arena, approvals)) |a| switch (try api(arena, io, forge, try arena.print("users/{d}", .{a.id}))) {
        .body => |b| if (isBotUser(arena, b)) try bots.append(arena, a.username),
        .missing => {},
        .unreachable_ => |why| return .{ .unreachable_ = why },
    };
    got.bots = bots.items;
    // whether the project asks a reviewer to sign in again to approve
    switch (try api(arena, io, forge, try arena.print("projects/{s}/approvals", .{proj}))) {
        .body => |b| got.reauth = asksReauth(arena, b),
        .missing, .unreachable_ => {},
    }
    return .{ .pull = got };
}

const Approver = struct { id: u64, username: []const u8 };

/// The approvers of a merge request, with their user ids
fn approverIds(arena: std.mem.Allocator, approvals_json: []const u8) []const Approver {
    var out: std.ArrayList(Approver) = .empty;
    const a = std.json.parseFromSliceLeaky(std.json.Value, arena, approvals_json, .{}) catch return &.{};
    const list = if (a == .object) a.object.get("approved_by") orelse return &.{} else return &.{};
    if (list != .array) return &.{};
    for (list.array.items) |entry| {
        const user = if (entry == .object) entry.object.get("user") orelse continue else continue;
        if (user != .object) continue;
        const id = user.object.get("id") orelse continue;
        const name = user.object.get("username") orelse continue;
        if (id != .integer or id.integer <= 0 or name != .string) continue;
        out.append(arena, .{ .id = @intCast(id.integer), .username = name.string }) catch return &.{};
    }
    return out.items;
}

/// Whether a user, as `GET /users/:id` gives one, is a bot or a service
/// account: `"bot": true`
fn isBotUser(arena: std.mem.Allocator, json: []const u8) bool {
    const v = std.json.parseFromSliceLeaky(std.json.Value, arena, json, .{}) catch return false;
    const bot = if (v == .object) v.object.get("bot") orelse return false else return false;
    return bot == .bool and bot.bool;
}

/// A merge request and its approvals as GitLab's API gives them
pub fn parsePull(arena: std.mem.Allocator, pull_json: []const u8, approvals_json: []const u8) ?pulls.Pull {
    const p = std.json.parseFromSliceLeaky(std.json.Value, arena, pull_json, .{}) catch return null;
    if (p != .object) return null;
    const refs = p.object.get("diff_refs") orelse return null;
    if (refs != .object) return null;
    const base = refs.object.get("base_sha") orelse return null;
    if (base != .string) return null;
    const merged = p.object.get("merged_at");
    const merged_on: ?[]const u8 = if (merged) |m| (if (m == .string and m.string.len >= 10) m.string[0..10] else null) else null;
    const merge = p.object.get("merge_commit_sha");

    const a = std.json.parseFromSliceLeaky(std.json.Value, arena, approvals_json, .{}) catch return null;
    var approvers: std.ArrayList([]const u8) = .empty;
    if (a == .object) if (a.object.get("approved_by")) |list| if (list == .array) {
        for (list.array.items) |entry| {
            const user = if (entry == .object) entry.object.get("user") else null;
            const name = if (user != null and user.? == .object) user.?.object.get("username") else null;
            if (name != null and name.? == .string) approvers.append(arena, name.?.string) catch return null;
        }
    };
    std.mem.sort([]const u8, approvers.items, {}, struct {
        fn lt(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.lessThan(u8, x, y);
        }
    }.lt);
    const url = p.object.get("web_url");
    return .{
        .url = if (url) |u| (if (u == .string) u.string else null) else null,
        .merged_on = merged_on,
        .base = base.string,
        .merge = if (merge) |m| (if (m == .string) m.string else null) else null,
        .approvers = approvers.items,
    };
}

/// Whether a project's approval settings ask a reviewer to sign in again
/// to approve: `require_reauthentication_to_approve`, formerly
/// `require_password_to_approve`
pub fn asksReauth(arena: std.mem.Allocator, settings_json: []const u8) bool {
    const v = std.json.parseFromSliceLeaky(std.json.Value, arena, settings_json, .{}) catch return false;
    if (v != .object) return false;
    for ([_][]const u8{ "require_reauthentication_to_approve", "require_password_to_approve" }) |k| {
        if (v.object.get(k)) |x| if (x == .bool and x.bool) return true;
    }
    return false;
}

test asksReauth {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expect(asksReauth(a, "{\"require_reauthentication_to_approve\": true}"));
    try std.testing.expect(asksReauth(a, "{\"require_password_to_approve\": true}"));
    try std.testing.expect(!asksReauth(a, "{\"require_password_to_approve\": false}"));
}

// req: forge.gitlab
test "an issue as GitLab's API gives it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const issue = parse(a, "{\"iid\": 4, \"title\": \"Parse\", \"state\": \"opened\", \"assignees\": [{\"username\": \"ann\"}, {\"username\": \"bob\"}], \"milestone\": {\"title\": \"v1\", \"due_date\": \"2027-03-12\"}}") orelse return error.TestUnexpectedNull;
    try std.testing.expectEqualStrings("Parse", issue.title);
    try std.testing.expect(issue.open);
    try std.testing.expect(!issue.pull);
    try std.testing.expectEqualStrings("bob", issue.assignees[1]);
    try std.testing.expectEqualStrings("v1", issue.milestone orelse return error.TestUnexpectedNull);
    try std.testing.expectEqualStrings("2027-03-12", issue.due orelse return error.TestUnexpectedNull);
    const closed = parse(a, "{\"title\": \"T\", \"state\": \"closed\", \"milestone\": null}") orelse return error.TestUnexpectedNull;
    try std.testing.expect(!closed.open);
    try std.testing.expectEqual(null, closed.milestone);
    try std.testing.expectEqual(null, parse(a, "not json"));
}

test "who approved a merge request" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const merged = parsePull(arena.allocator(),
        \\{"merged_at": "2026-11-21T20:15:00.000Z", "merge_commit_sha": "m1", "diff_refs": {"base_sha": "b1"}}
    ,
        \\{"approved_by": [{"user": {"username": "carol"}}, {"user": {"username": "ann"}}]}
    ) orelse return error.TestUnexpectedNull;
    try std.testing.expectEqualStrings("2026-11-21", merged.merged_on orelse return error.TestUnexpectedNull);
    try std.testing.expectEqualStrings("b1", merged.base);
    try std.testing.expectEqualStrings("m1", merged.merge orelse return error.TestUnexpectedNull);
    try std.testing.expectEqualStrings("ann", merged.approvers[0]);
    try std.testing.expectEqualStrings("carol", merged.approvers[1]);
}

// req: forge.bot-approvals
test "an approver's id, and whether the user is a bot, as GitLab gives them" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const ids = approverIds(a,
        \\{"approved_by": [{"user": {"id": 4481365, "username": "ann"}}, {"user": {"id": 21826781, "username": "GitLabDuo"}}]}
    );
    try std.testing.expectEqual(2, ids.len);
    try std.testing.expectEqual(21826781, ids[1].id);
    try std.testing.expectEqualStrings("GitLabDuo", ids[1].username);
    // as `GET /users/21826781` answers for GitLab Duo, and for a person
    try std.testing.expect(isBotUser(a, "{\"id\":21826781,\"username\":\"GitLabDuo\",\"bot\":true}"));
    try std.testing.expect(!isBotUser(a, "{\"id\":4481365,\"username\":\"ann\",\"bot\":false}"));
    try std.testing.expect(!isBotUser(a, "{\"id\":1,\"username\":\"old\"}"));
}

test "a project path as one segment" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("group%2Fsub%2Fproject", try project(arena.allocator(), "group/sub/project"));
}

test "glab is told the server: gitlab.com, or the forge's own" {
    try std.testing.expectEqualStrings("https://gitlab.com", glabHost(&.{ .kind = .gitlab, .repository = "g/p" }));
    try std.testing.expectEqualStrings("https://gitlab.example.com:8443", glabHost(&.{ .kind = .gitlab, .repository = "g/p", .url = "https://gitlab.example.com:8443" }));
}
