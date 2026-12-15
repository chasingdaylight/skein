//! Where a forge's token from the environment may go (#503): over https, to
//! the forge's public server or to the one the environment names (`GH_HOST`,
//! `GITLAB_HOST`, `FORGEJO_HOST`); never to a server that only a repository's
//! configuration names, whose writer would get the token of whoever runs
//! skein on it.

const std = @import("std");

const Forge = @import("Forge.zig");
const env = @import("../env.zig");

/// The variable that names the forge's own server, as `gh` and `glab` read it
pub fn hostVariable(kind: Forge.Kind) []const u8 {
    return switch (kind) {
        .github => "GH_HOST",
        .gitlab => "GITLAB_HOST",
        .forgejo => "FORGEJO_HOST",
    };
}

/// The variables the forge's program (`gh`, `glab`) takes a token from
pub fn variables(kind: Forge.Kind) []const []const u8 {
    return switch (kind) {
        .github => &.{ "GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN" },
        .gitlab => &.{ "GITLAB_TOKEN", "GITLAB_ACCESS_TOKEN", "OAUTH_TOKEN" },
        .forgejo => &.{"FORGEJO_TOKEN"},
    };
}

/// Whether a token from the environment may go to `forge`
pub fn allowed(forge: *const Forge) bool {
    const url = forge.url orelse return true;
    if (!std.ascii.startsWithIgnoreCase(url, "https://")) return false;
    const public: Forge = .{ .kind = forge.kind, .repository = forge.repository };
    if (std.ascii.eqlIgnoreCase(forge.host(), public.host())) return true;
    const named = env.get(hostVariable(forge.kind)) orelse return false;
    return std.ascii.eqlIgnoreCase(Forge.hostOf(named), forge.host());
}

/// The first of `names` that is set, when a token may go to `forge`
pub fn get(forge: *const Forge, names: []const []const u8) ?[]const u8 {
    if (!allowed(forge)) return null;
    for (names) |n| if (env.get(n)) |t| return t;
    return null;
}

/// Why the token set in one of `names` is not sent to `forge`; null when
/// none is held back
pub fn withheld(arena: std.mem.Allocator, forge: *const Forge, names: []const []const u8) !?[]const u8 {
    if (allowed(forge)) return null;
    const name = for (names) |n| {
        if (env.get(n) != null) break n;
    } else return null;
    const url = forge.url orelse return null;
    if (!std.ascii.startsWithIgnoreCase(url, "https://")) return try arena.print("{s} is not sent to {s}: a token goes over https only", .{ name, url });
    return try arena.print("{s} is not sent to {s}, which only the repository's configuration names: set {s}={s} to send it there", .{ name, forge.host(), hostVariable(forge.kind), forge.host() });
}

/// The variables left out of the environment of the forge's program: its
/// tokens, when they may not go to the server it is sent to
pub fn heldFromProgram(forge: *const Forge) []const []const u8 {
    return if (allowed(forge)) &.{} else variables(forge.kind);
}

// req: forge.token-host
test "a token goes only to the forge's own server (#503)" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var m: std.process.Environ.Map = .init(a);
    try m.put("GH_TOKEN", "t");
    try m.put("GITLAB_TOKEN", "g");
    const saved = env.map;
    env.map = &m;
    defer env.map = saved;

    const public: Forge = .{ .repository = "o/r" };
    try std.testing.expectEqualStrings("t", get(&public, &.{"GH_TOKEN"}) orelse return error.TestUnexpectedNull);
    try std.testing.expectEqual(0, heldFromProgram(&public).len);

    // a server only the repository names gets no token, and the reason says what would send it
    const named: Forge = .{ .repository = "o/r", .url = "https://ghe.example.com" };
    try std.testing.expect(get(&named, &.{"GH_TOKEN"}) == null);
    try std.testing.expectEqualStrings(
        "GH_TOKEN is not sent to ghe.example.com, which only the repository's configuration names: set GH_HOST=ghe.example.com to send it there",
        (try withheld(a, &named, &.{"GH_TOKEN"})) orelse return error.TestUnexpectedNull,
    );
    try std.testing.expectEqual(4, heldFromProgram(&named).len);
    try std.testing.expect(try withheld(a, &named, &.{"GITHUB_TOKEN"}) == null);
    try m.put("GH_HOST", "GHE.example.com");
    try std.testing.expectEqualStrings("t", get(&named, &.{"GH_TOKEN"}) orelse return error.TestUnexpectedNull);
    try std.testing.expectEqual(0, heldFromProgram(&named).len);

    // never over http, whatever the environment names
    const plain: Forge = .{ .repository = "o/r", .url = "http://ghe.example.com" };
    try std.testing.expect(get(&plain, &.{"GH_TOKEN"}) == null);
    try std.testing.expectEqualStrings("GH_TOKEN is not sent to http://ghe.example.com: a token goes over https only", (try withheld(a, &plain, &.{"GH_TOKEN"})) orelse return error.TestUnexpectedNull);

    // a host with a port, named as an address; and the public server written out
    const lab: Forge = .{ .kind = .gitlab, .repository = "g/p", .url = "https://gitlab.example.com:8443" };
    try std.testing.expect(get(&lab, &.{"GITLAB_TOKEN"}) == null);
    try m.put("GITLAB_HOST", "https://gitlab.example.com:8443/");
    try std.testing.expectEqualStrings("g", get(&lab, &.{"GITLAB_TOKEN"}) orelse return error.TestUnexpectedNull);
    const dot_com: Forge = .{ .kind = .gitlab, .repository = "g/p", .url = "https://gitlab.com" };
    try m.put("GITLAB_HOST", "gitlab.example.com:8443");
    try std.testing.expectEqualStrings("g", get(&dot_com, &.{"GITLAB_TOKEN"}) orelse return error.TestUnexpectedNull);
    const jo: Forge = .{ .kind = .forgejo, .repository = "o/r", .url = "https://git.example.org" };
    try std.testing.expectEqual(1, heldFromProgram(&jo).len);
}
