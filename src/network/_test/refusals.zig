//! What a project's declarations of other repositories, and `skein pin`,
//! refuse: on projects and repositories made for the test.

// req: network.declared, pin.refusals, network.reached, network.record, network.fetched
const std = @import("std");
const testing = std.testing;

const check_command = @import("../../commands/check.zig");
const git_program = @import("../../git.zig");
const history = @import("../../history.zig");
const pin_command = @import("../../commands/pin.zig");
const Workspace = @import("../../commands/Workspace.zig");

const Repos = struct {
    arena: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,

    fn init(self: *Repos) void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
    }

    fn deinit(self: *Repos) void {
        self.tmp.cleanup();
        self.arena.deinit();
    }

    fn write(self: *Repos, path: []const u8, data: []const u8) !void {
        if (std.Io.Dir.path.dirname(path)) |parent| try self.tmp.dir.createDirPath(testing.io, parent);
        try self.tmp.dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
    }

    fn git(self: *Repos, repo: []const u8, args: []const []const u8) ![]const u8 {
        try self.tmp.dir.createDirPath(testing.io, repo);
        var dir = try self.tmp.dir.openDir(testing.io, repo, .{});
        defer dir.close(testing.io);
        const out = try git_program.output(testing.io, self.arena.allocator(), dir, args) orelse return error.GitFailed;
        return std.mem.trim(u8, out, " \r\n");
    }

    /// Commits everything in `repo`; its commit
    fn commit(self: *Repos, repo: []const u8) ![]const u8 {
        _ = try self.git(repo, &.{ "add", "--all" });
        _ = try self.git(repo, &.{ "-c", "user.name=Tester", "-c", "user.email=tester@example.invalid", "-c", "commit.gpgsign=false", "commit", "--quiet", "-m", "change" });
        return self.git(repo, &.{ "rev-parse", "HEAD" });
    }

    fn rootOf(self: *Repos, repo: []const u8) ![]const u8 {
        return self.tmp.dir.realPathFileAlloc(testing.io, repo, self.arena.allocator());
    }

    fn pin(self: *Repos, repo: []const u8, name: ?[]const u8, revision: ?[]const u8) !Workspace.Outcome {
        return pin_command.run(testing.io, self.arena.allocator(), .{ .common = .{ .root = try self.rootOf(repo) }, .name = name, .revision = revision });
    }

    /// `other`, a project known as example/other, at two commits
    fn other(self: *Repos) ![2][]const u8 {
        _ = try self.git("other", &.{ "init", "--quiet" });
        try self.write("other/.skein/config.toml", "[project]\nid = \"example/other\"\n\n[[sources]]\npath = \"spec\"\n");
        try self.write("other/.skein/types/rule.toml", "");
        try self.write("other/spec/lex.md", "%rule[lex.token] A token.\n");
        const first = try self.commit("other");
        try self.write("other/spec/lex.md", "%rule[lex.token] A token, changed.\n");
        return .{ first, try self.commit("other") };
    }
};

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

test "a repository declared twice, with both a path and a url or neither, or with a path not from the root" {
    var r: Repos = undefined;
    r.init();
    defer r.deinit();
    try r.write("site/.skein/config.toml",
        \\[[sources]]
        \\path = "pages"
        \\
        \\[[repositories]]
        \\name = "one"
        \\path = "../one"
        \\
        \\[[repositories]]
        \\name = "one"
        \\path = "../again"
        \\
        \\[[repositories]]
        \\name = "both"
        \\path = "../both"
        \\url = "https://example.invalid/both.git"
        \\
        \\[[repositories]]
        \\name = "neither"
        \\
        \\[[repositories]]
        \\name = "absolute"
        \\path = "/srv/absolute"
        \\
        \\[[repositories]]
        \\name = "backslashes"
        \\path = "..\\backslashes"
        \\
    );
    const out = (try check_command.run(testing.io, r.arena.allocator(), .{ .root = try r.rootOf("site") })).text;
    try expectContains(out, "'one' is the name of another repository too");
    try testing.expectEqual(2, std.mem.count(u8, out, "a repository has a path (a checkout on disk) or a url, one of the two"));
    try testing.expectEqual(2, std.mem.count(u8, out, "a path is written from the project's root, with forward slashes"));
}

test "a url or ref that git would read as an option, and a pin that is not a hash, are refused without running git" {
    var r: Repos = undefined;
    r.init();
    defer r.deinit();
    _ = try r.git("site", &.{ "init", "--quiet" });
    try r.write("site/.skein/config.toml",
        \\[[sources]]
        \\path = "pages"
        \\
        \\[[repositories]]
        \\name = "option"
        \\url = "--upload-pack=touch ran"
        \\
        \\[[repositories]]
        \\name = "transport"
        \\url = "ext::sh -c touch% ran"
        \\
        \\[[repositories]]
        \\name = "branch"
        \\url = "https://example.invalid/branch.git"
        \\ref = "--upload-pack=touch ran"
        \\
    );
    const out = (try check_command.run(testing.io, r.arena.allocator(), .{ .root = try r.rootOf("site") })).text;
    try expectContains(out, "'--upload-pack=touch ran' is not an address Skein fetches from");
    try expectContains(out, "'ext::sh -c touch% ran' is not an address Skein fetches from");
    try expectContains(out, "'--upload-pack=touch ran' is not the name of a branch or tag");
    try testing.expectError(error.FileNotFound, r.tmp.dir.access(testing.io, "site/ran", .{}));

    _ = try r.other();
    try r.write("site/pages/a.md", "Nothing.\n");
    try r.write("site/.skein/config.toml", "[[sources]]\npath = \"pages\"\n\n[[repositories]]\nname = \"other\"\npath = \"../other\"\n");
    try r.write("site/.skein/network.toml", "[repositories.other]\ncommit = \"--upload-pack=touch ran\"\nfingerprint = \"0\"\n");
    const pinned = (try check_command.run(testing.io, r.arena.allocator(), .{ .root = try r.rootOf("site") })).text;
    try expectContains(pinned, "'--upload-pack=touch ran' is not a whole commit hash");
}

test "a revision that git would read as an option is unknown" {
    var r: Repos = undefined;
    r.init();
    defer r.deinit();
    _ = try r.other();
    var dir = try r.tmp.dir.openDir(testing.io, "other", .{});
    defer dir.close(testing.io);
    try testing.expectError(error.UnknownRevision, history.snapshot(testing.io, r.arena.allocator(), dir, "--output=ran"));
    try testing.expectError(error.FileNotFound, dir.access(testing.io, "ran", .{}));
}

test "pin refuses a project with no repositories, and a checkout that is not there, writing nothing" {
    var r: Repos = undefined;
    r.init();
    defer r.deinit();
    _ = try r.git("site", &.{ "init", "--quiet" });
    try r.write("site/.skein/config.toml", "[[sources]]\npath = \"pages\"\n");
    const none = try r.pin("site", null, null);
    try testing.expectEqual(.misuse, none.status);
    try expectContains(none.text, "the project declares no other repositories");

    try r.write("site/.skein/config.toml", "[[sources]]\npath = \"pages\"\n\n[[repositories]]\nname = \"gone\"\npath = \"../gone\"\n");
    const gone = try r.pin("site", null, null);
    try testing.expectEqual(.problems, gone.status);
    try expectContains(gone.text, "there is no checkout at '../gone'");
    try testing.expectError(error.FileNotFound, r.tmp.dir.access(testing.io, "site/.skein/network.toml", .{}));
}

test "pin takes a checkout with changes when the commit is named" {
    var r: Repos = undefined;
    r.init();
    defer r.deinit();
    const commits = try r.other();
    try r.write("other/spec/draft.md", "%rule[lex.draft] Not committed.\n");
    _ = try r.git("site", &.{ "init", "--quiet" });
    try r.write("site/.skein/config.toml", "[[sources]]\npath = \"pages\"\n\n[[repositories]]\nname = \"other\"\npath = \"../other\"\n");
    try testing.expectEqual(.problems, (try r.pin("site", "other", null)).status);
    const named = try r.pin("site", "other", commits[0]);
    try testing.expectEqual(.ok, named.status);
    try expectContains(try r.tmp.dir.readFileAlloc(testing.io, "site/.skein/network.toml", r.arena.allocator(), .limited(1 << 16)), commits[0]);
}

test "a repository reached through two others at different commits is refused, naming them" {
    var r: Repos = undefined;
    r.init();
    defer r.deinit();
    const commits = try r.other();
    // left and right each declare other, pinned at a commit of their own
    for ([_][]const u8{ "left", "right" }, commits) |member, at| {
        _ = try r.git(member, &.{ "init", "--quiet" });
        try r.write(try r.arena.allocator().print("{s}/.skein/config.toml", .{member}), try r.arena.allocator().print("[project]\nid = \"example/{s}\"\n\n[[sources]]\npath = \"notes\"\n\n[[repositories]]\nname = \"spec\"\npath = \"../other\"\n", .{member}));
        try r.write(try r.arena.allocator().print("{s}/.skein/types/note.toml", .{member}), "");
        try r.write(try r.arena.allocator().print("{s}/notes/a.md", .{member}), "%note[a.one] About %[spec:lex.token].\n");
        try testing.expectEqual(.ok, (try r.pin(member, "spec", at)).status);
        _ = try r.commit(member);
    }
    _ = try r.git("site", &.{ "init", "--quiet" });
    try r.write("site/.skein/config.toml", "[[sources]]\npath = \"pages\"\n\n[[repositories]]\nname = \"left\"\npath = \"../left\"\n\n[[repositories]]\nname = \"right\"\npath = \"../right\"\n");
    const refused = try r.pin("site", null, null);
    try testing.expectEqual(.problems, refused.status);
    try expectContains(refused.text, "repositories: left and right record example/other at different commits");
}

test "a repository reached through two others at one commit is recorded once, through both" {
    var r: Repos = undefined;
    r.init();
    defer r.deinit();
    const commits = try r.other();
    for ([_][]const u8{ "left", "right" }) |member| {
        _ = try r.git(member, &.{ "init", "--quiet" });
        try r.write(try r.arena.allocator().print("{s}/.skein/config.toml", .{member}), try r.arena.allocator().print("[project]\nid = \"example/{s}\"\n\n[[sources]]\npath = \"notes\"\n\n[[repositories]]\nname = \"spec\"\npath = \"../other\"\n", .{member}));
        try r.write(try r.arena.allocator().print("{s}/.skein/types/note.toml", .{member}), "");
        try r.write(try r.arena.allocator().print("{s}/notes/a.md", .{member}), "%note[a.one] About %[spec:lex.token].\n");
        try testing.expectEqual(.ok, (try r.pin(member, "spec", commits[1])).status);
        _ = try r.commit(member);
    }
    _ = try r.git("site", &.{ "init", "--quiet" });
    try r.write("site/.skein/config.toml", "[[sources]]\npath = \"pages\"\n\n[[repositories]]\nname = \"left\"\npath = \"../left\"\n\n[[repositories]]\nname = \"right\"\npath = \"../right\"\n");
    try testing.expectEqual(.ok, (try r.pin("site", null, null)).status);
    const text = try r.tmp.dir.readFileAlloc(testing.io, "site/.skein/network.toml", r.arena.allocator(), .limited(1 << 16));
    try testing.expectEqual(1, std.mem.count(u8, text, "[reached.\"example/other\"]"));
    try expectContains(text, try r.arena.allocator().print("[reached.\"example/other\"]\ncommit = \"{s}\"", .{commits[1]}));
    try expectContains(text, "through = [\"left\", \"right\"]");
}
