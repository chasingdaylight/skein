//! Writing to a forge: through its program when it is installed, else over
//! HTTPS with a token.

// req: forge.write.fallback
const std = @import("std");
const testing = std.testing;

const tool = @import("../tool.zig");

const no_such_program = "skein-no-such-forge-program";

test "without the program or a token, the reason says what would do" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const reply = try tool.sendOrHttps(testing.io, a, no_such_program, null, null, &.{}, "PATCH", "repos/o/r/issues/1", "{}", "unused/body.json", .{
        .url = "http://127.0.0.1:1/never",
        .headers = &.{},
        .has_token = false,
        .token_names = "GH_TOKEN or GITHUB_TOKEN",
        .host = "github.com",
        .name = "GitHub",
    });
    try testing.expectEqualStrings("writing to GitHub needs " ++ no_such_program ++ ", signed in, or a token in GH_TOKEN or GITHUB_TOKEN", reply.unreachable_);
}

test "without the program, with a token, the write goes over HTTPS" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // nothing listens at port 1: that the host could not be reached shows the request was made
    const reply = try tool.sendOrHttps(testing.io, a, no_such_program, null, null, &.{}, "PUT", "projects/o%2Fr/issues/1", "{}", "unused/body.json", .{
        .url = "http://127.0.0.1:1/api/v4/projects/o%2Fr/issues/1",
        .headers = &.{.{ .name = "PRIVATE-TOKEN", .value = "x" }},
        .has_token = true,
        .token_names = "GITLAB_TOKEN",
        .host = "gitlab.example",
        .name = "GitLab",
    });
    try testing.expect(std.mem.find(u8, reply.unreachable_, "gitlab.example could not be reached") != null);
}
