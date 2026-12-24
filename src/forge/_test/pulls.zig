//! `skein approve --from-pull-request`, on a repository made for the test
//! and a forge the test stands in for.

// req: forge.approvals, forge.adapter, approval.e-signature
const std = @import("std");
const testing = std.testing;

const Forge = @import("../Forge.zig");
const approve_command = @import("../../commands/approve.zig");
const git_program = @import("../../git.zig");
const github = @import("../github.zig");
const pulls = @import("../pulls.zig");
const trace_command = @import("../../commands/trace.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

var base: []const u8 = "";
var merge: []const u8 = "";

fn fake(arena: std.mem.Allocator, _: std.Io, _: *const Forge, path: []const u8) anyerror!github.Reply {
    if (std.mem.endsWith(u8, path, "pulls/5")) return .{ .body = try arena.print("{{\"html_url\": \"https://github.com/example/spec/pull/5\", \"merged_at\": \"2026-11-21T20:15:00Z\", \"merge_commit_sha\": \"{s}\", \"base\": {{\"sha\": \"{s}\"}}}}", .{ merge, base }) };
    if (std.mem.endsWith(u8, path, "pulls/5/reviews?per_page=100")) return .{ .body = "[{\"user\": {\"login\": \"ann\"}, \"state\": \"APPROVED\"}, {\"user\": {\"login\": \"bob\"}, \"state\": \"COMMENTED\"}]" };
    // a forge's answer without the pull request's address
    if (std.mem.endsWith(u8, path, "pulls/10")) return .{ .body = try arena.print("{{\"merged_at\": \"2026-11-21T20:15:00Z\", \"merge_commit_sha\": \"{s}\", \"base\": {{\"sha\": \"{s}\"}}}}", .{ merge, base }) };
    if (std.mem.endsWith(u8, path, "pulls/10/reviews?per_page=100")) return .{ .body = "[{\"user\": {\"login\": \"ann\"}, \"state\": \"APPROVED\"}]" };
    if (std.mem.endsWith(u8, path, "pulls/6")) return .{ .body = "{\"merged_at\": null, \"merge_commit_sha\": null, \"base\": {\"sha\": \"x\"}}" };
    if (std.mem.endsWith(u8, path, "pulls/6/reviews?per_page=100")) return .{ .body = "[]" };
    return .missing;
}

fn commit(a: std.mem.Allocator, dir: std.Io.Dir) ![]const u8 {
    _ = try git_program.output(a, testing.io, dir, &.{ "add", "--all" });
    _ = try git_program.output(a, testing.io, dir, &.{ "-c", "user.name=Tester", "-c", "user.email=tester@example.invalid", "-c", "commit.gpgsign=false", "commit", "--quiet", "-m", "change" });
    return std.mem.trim(u8, (try git_program.output(a, testing.io, dir, &.{ "rev-parse", "HEAD" })) orelse return error.TestUnexpectedNull, " \r\n");
}

test "a merged pull request's approvals are recorded for what it changed" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    _ = try git_program.output(a, testing.io, tmp.dir, &.{ "init", "--quiet" });
    try write(tmp.dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n\n[forge]\nrepository = \"example/spec\"\n");
    try write(tmp.dir, ".skein/types/rule.toml", "");
    try write(tmp.dir, "spec/lex.md", "%rule[lex.a] First.\n\n%rule[lex.c] Unchanged.\n");
    base = try commit(a, tmp.dir);
    try write(tmp.dir, "spec/lex.md", "%rule[lex.a] First, changed.\n\n%rule[lex.b] Added.\n\n%rule[lex.c] Unchanged.\n");
    merge = try commit(a, tmp.dir);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);

    const saved = pulls.call;
    defer pulls.call = saved;
    pulls.call = fake;
    const out = try approve_command.run(a, testing.io, .{ .common = .{ .root = root }, .ids = &.{}, .from_pull_request = 5 });
    try testing.expectEqualStrings("skein: pull request 5, merged 2026-11-21: 2 items approved by ann\n", out.text);
    try expectContains((try trace_command.run(a, testing.io, .{ .common = .{ .root = root }, .id = "lex.b" })).text, "Approved by:\n  ann on 2026-11-21\n");
    const c = (try trace_command.run(a, testing.io, .{ .common = .{ .root = root }, .id = "lex.c" })).text;
    try testing.expect(std.mem.find(u8, c, "Approved by") == null);
    // each approval keeps the pull request's address (approval.e-signature)
    var records = try tmp.dir.openDir(testing.io, ".skein/approvals", .{ .iterate = true });
    defer records.close(testing.io);
    var walker = try records.walk(a);
    defer walker.deinit();
    var kept: usize = 0;
    while (try walker.next(testing.io)) |entry| {
        if (entry.kind != .file) continue;
        const text = try records.readFileAlloc(testing.io, entry.path, a, .limited(1 << 16));
        kept += std.mem.count(u8, text, "pull = \"https://github.com/example/spec/pull/5\", reauth = false");
    }
    try testing.expectEqual(2, kept);
    // and one the forge gives no address of is refused
    try expectContains((try approve_command.run(a, testing.io, .{ .common = .{ .root = root }, .ids = &.{}, .from_pull_request = 10 })).text, "the forge gave no address of pull request 10");

    const unmerged = try approve_command.run(a, testing.io, .{ .common = .{ .root = root }, .ids = &.{}, .from_pull_request = 6 });
    try testing.expectEqualStrings("skein: pull request 6 is not merged\n", unmerged.text);
    const missing = try approve_command.run(a, testing.io, .{ .common = .{ .root = root }, .ids = &.{}, .from_pull_request = 7 });
    try testing.expectEqualStrings("skein: example/spec has no pull request 7\n", missing.text);
}

fn fakeWithBot(arena: std.mem.Allocator, _: std.Io, _: *const Forge, path: []const u8) anyerror!github.Reply {
    if (std.mem.endsWith(u8, path, "pulls/8")) return .{ .body = try arena.print("{{\"html_url\": \"https://github.com/example/spec/pull/8\", \"merged_at\": \"2026-11-21T20:15:00Z\", \"merge_commit_sha\": \"{s}\", \"base\": {{\"sha\": \"{s}\"}}}}", .{ merge, base }) };
    if (std.mem.endsWith(u8, path, "pulls/8/reviews?per_page=100")) return .{ .body = "[{\"user\": {\"login\": \"ann\", \"type\": \"User\"}, \"state\": \"APPROVED\"}, {\"user\": {\"login\": \"lint[bot]\", \"type\": \"Bot\"}, \"state\": \"APPROVED\"}]" };
    if (std.mem.endsWith(u8, path, "pulls/9")) return .{ .body = try arena.print("{{\"html_url\": \"https://github.com/example/spec/pull/9\", \"merged_at\": \"2026-11-22T10:00:00Z\", \"merge_commit_sha\": \"{s}\", \"base\": {{\"sha\": \"{s}\"}}}}", .{ merge, base }) };
    if (std.mem.endsWith(u8, path, "pulls/9/reviews?per_page=100")) return .{ .body = "[{\"user\": {\"login\": \"lint[bot]\"}, \"state\": \"APPROVED\"}]" };
    return .missing;
}

// req: forge.bot-approvals
test "a bot's approval is taken only when the project allows it, and said" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    _ = try git_program.output(a, testing.io, tmp.dir, &.{ "init", "--quiet" });
    try write(tmp.dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n\n[forge]\nrepository = \"example/spec\"\n");
    try write(tmp.dir, ".skein/types/rule.toml", "");
    try write(tmp.dir, "spec/lex.md", "%rule[lex.a] First.\n");
    base = try commit(a, tmp.dir);
    try write(tmp.dir, "spec/lex.md", "%rule[lex.a] First, changed.\n");
    merge = try commit(a, tmp.dir);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);

    const saved = pulls.call;
    defer pulls.call = saved;
    pulls.call = fakeWithBot;
    // by default: the person's approval, and the bot's left out and said
    try testing.expectEqualStrings(
        "skein: pull request 8, merged 2026-11-21: 1 item approved by ann\nskein: not recorded, as the project takes no approvals of bots ([forge] bot_approvals = true would): lint[bot]\n",
        (try approve_command.run(a, testing.io, .{ .common = .{ .root = root }, .ids = &.{}, .from_pull_request = 8 })).text,
    );
    try testing.expectEqualStrings(
        "skein: not recorded, as the project takes no approvals of bots ([forge] bot_approvals = true would): lint[bot]\nskein: no one approved pull request 9 in review; nothing recorded\n",
        (try approve_command.run(a, testing.io, .{ .common = .{ .root = root }, .ids = &.{}, .from_pull_request = 9 })).text,
    );

    // allowed: a bot approves as anyone does, within what a type's approvers allow
    try write(tmp.dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n\n[forge]\nrepository = \"example/spec\"\nbot_approvals = true\n");
    try testing.expectEqualStrings(
        "skein: pull request 9, merged 2026-11-22: 1 item approved by lint[bot]\n",
        (try approve_command.run(a, testing.io, .{ .common = .{ .root = root }, .ids = &.{}, .from_pull_request = 9 })).text,
    );
    try expectContains((try trace_command.run(a, testing.io, .{ .common = .{ .root = root }, .id = "lex.a" })).text, "lint[bot] on 2026-11-22");
}
