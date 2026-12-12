//! A forge's token in the requests skein makes itself, and in the reasons
//! it gives when one is held back (#503).

// req: forge.token-host
const std = @import("std");
const testing = std.testing;

const Forge = @import("../Forge.zig");
const env = @import("../../env.zig");
const github = @import("../github.zig");
const tool = @import("../tool.zig");
const token = @import("../token.zig");

fn hasAuthorization(headers: []const std.http.Header) bool {
    for (headers) |h| if (std.ascii.eqlIgnoreCase(h.name, "Authorization")) return true;
    return false;
}

test "a server the repository names gets no Authorization header" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var m: std.process.Environ.Map = .init(a);
    try m.put("GITHUB_TOKEN", "t");
    const saved = env.map;
    env.map = &m;
    defer env.map = saved;
    try testing.expect(hasAuthorization(try github.headers(a, &.{ .repository = "o/r" })));
    const named: Forge = .{ .repository = "o/r", .url = "https://evil.example" };
    try testing.expect(!hasAuthorization(try github.headers(a, &named)));
    try m.put("GH_HOST", "evil.example");
    try testing.expect(hasAuthorization(try github.headers(a, &named)));
}

test "a write without the program says why the token was not sent" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var m: std.process.Environ.Map = .init(a);
    try m.put("GITLAB_TOKEN", "g");
    const saved = env.map;
    env.map = &m;
    defer env.map = saved;
    const named: Forge = .{ .kind = .gitlab, .repository = "g/p", .url = "https://gitlab.evil.example" };
    const names: []const []const u8 = &.{"GITLAB_TOKEN"};
    const reply = try tool.sendOrHttps(testing.io, a, "skein-no-such-forge-program", null, .{}, &.{}, "PUT", "projects/g%2Fp/issues/1", "{}", "unused/body.json", .{
        .url = "http://127.0.0.1:1/never",
        .headers = &.{},
        .has_token = token.get(&named, names) != null,
        .token_names = "GITLAB_TOKEN",
        .withheld = try token.withheld(a, &named, names),
        .host = named.host(),
        .name = "GitLab",
    });
    try testing.expectEqualStrings("writing to GitLab needs skein-no-such-forge-program, signed in, or a token: GITLAB_TOKEN is not sent to gitlab.evil.example, which only the repository's configuration names: set GITLAB_HOST=gitlab.evil.example to send it there", reply.unreachable_);
}
