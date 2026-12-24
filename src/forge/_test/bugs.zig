//! Bugs read from a forge the test stands in for, kept in the cache, read
//! from the mirror, and what their issues say they are against.

// req: forge.bugs
const std = @import("std");
const testing = std.testing;

const Forge = @import("../Forge.zig");
const bug_text = @import("../bug_text.zig");
const bugs = @import("../bugs.zig");
const check_command = @import("../../commands/check.zig");
const git_program = @import("../../git.zig");
const github = @import("../github.zig");
const mirror_fetch = @import("../mirror_fetch.zig");

fn expectIds(want: []const []const u8, got: bug_text.Trace) !void {
    try testing.expectEqual(want.len, got.ids.len);
    for (want, got.ids) |w, g| try testing.expectEqualStrings(w, g);
}

test "what a bug's issue says it is against" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectIds(&.{ "lex.a", "lex.b", "lex.c" }, try bug_text.parse(a, "It fails.\n\nRequirements: lex.a, `lex.b`; %[lex.c]\n"));
    try expectIds(&.{"lex.g"}, try bug_text.parse(a, "- Requirements: #12, lex.g\n"));
    const none = try bug_text.parse(a, "**Requirements:** none\n");
    try testing.expect(none.none);
    try expectIds(&.{}, none);
    // as an issue form writes it: only the section of that name
    try expectIds(&.{"forge.check"}, try bug_text.parse(a, "### What happened\n\nlex.x broke\n\n### Requirements\n\nforge.check\n\n### Severity\n\n3\n"));
    try expectIds(&.{}, try bug_text.parse(a, "### Requirements\n\n_No response_\n"));
    // references, but none in code
    try expectIds(&.{"lex.d"}, try bug_text.parse(a, "See %[lex.d words] and `%[lex.e]`, and %[#4].\n```\n%[lex.f]\nRequirements: lex.h\n```\n"));
    try testing.expectEqualStrings("3", (bugs.Bug{ .number = 1, .title = "", .open = true, .labels = &.{ "bug", "severity: 3" } }).severity() orelse "");
}

var reachable = true;
var pages_asked: usize = 0;

/// GitHub's API as the test has it: #3 and #7 labeled bug, pull request #4
/// too, and #3 and #9 labeled `severity: 3`
fn fakeApi(arena: std.mem.Allocator, _: std.Io, _: *const Forge, path: []const u8) anyerror!github.Reply {
    pages_asked += 1;
    if (!reachable) return .{ .unreachable_ = "no network" };
    if (std.mem.eql(u8, path, "repos/o/r/issues?state=all&labels=bug&per_page=100&page=1")) return .{ .body =
    \\[{"number": 3, "title": "Wrong count", "state": "open", "labels": [{"name": "bug"}, {"name": "severity: 3"}], "body": "Requirements: lex.a"},
    \\ {"number": 4, "title": "Fix it", "state": "closed", "labels": [{"name": "bug"}], "pull_request": {}, "body": "Requirements: lex.a"},
    \\ {"number": 7, "title": "Missing rule", "state": "closed", "labels": [{"name": "bug"}], "body": "### Requirements\n\nnone\n"}]
    };
    if (std.mem.eql(u8, path, "repos/o/r/issues?state=all&labels=severity%3A%203&per_page=100&page=1")) return .{ .body =
    \\[{"number": 9, "title": "Slow", "state": "open", "labels": [{"name": "severity: 3"}], "body": "%[lex.b]"},
    \\ {"number": 3, "title": "Wrong count", "state": "open", "labels": [{"name": "bug"}, {"name": "severity: 3"}], "body": "Requirements: lex.a"}]
    };
    return .{ .body = try arena.dupe(u8, "[]") };
}

fn numbers(a: std.mem.Allocator, b: bugs.Bugs) ![]const u64 {
    var out: std.ArrayList(u64) = .empty;
    for (b.all) |t| try out.append(a, t.bug.number);
    return out.items;
}

test "bugs are read from the forge, kept in the cache, and read from the mirror" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    _ = try git_program.output(a, testing.io, tmp.dir, &.{ "init", "--quiet" });
    const saved_fetch = bugs.fetch;
    const saved_call = mirror_fetch.call;
    defer {
        bugs.fetch = saved_fetch;
        mirror_fetch.call = saved_call;
        reachable = true;
    }
    bugs.fetch = bugs.fromForge;
    mirror_fetch.call = fakeApi;
    const forge: Forge = .{ .repository = "o/r", .bug_labels = &.{ "bug", "severity: 3" } };

    // each bug once, whichever labels found it, and no pull request
    const online = (try bugs.read(a, testing.io, tmp.dir, forge, false)) orelse return error.TestUnexpectedNull;
    try testing.expectEqualSlices(u64, &.{ 3, 7, 9 }, try numbers(a, online));
    try testing.expect(online.why == null);
    try testing.expectEqualStrings("https://github.com/o/r/issues/3", online.all[0].url);
    try testing.expect(online.all[1].trace.none);

    // offline, and when the forge cannot be reached, from the cache
    pages_asked = 0;
    const offline = (try bugs.read(a, testing.io, tmp.dir, forge, true)) orelse return error.TestUnexpectedNull;
    try testing.expectEqual(0, pages_asked);
    try testing.expectEqualSlices(u64, &.{ 3, 7, 9 }, try numbers(a, offline));
    try testing.expectEqualStrings("lex.b", offline.all[2].trace.ids[0]);
    reachable = false;
    const cached = (try bugs.read(a, testing.io, tmp.dir, forge, false)) orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("no network", cached.why orelse "");
    try testing.expectEqual(3, cached.all.len);

    // without the cache, from the mirror; without either, unknown
    try tmp.dir.deleteTree(testing.io, ".git/skein");
    try tmp.dir.createDirPath(testing.io, ".skein/mirror/issues");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/mirror/mirror.toml", .data = "kind = \"github\"\nrepository = \"o/r\"\n" });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/mirror/issues/5.toml", .data = "number = 5\ntitle = \"Mirrored\"\nstate = \"open\"\nlabels = [\"bug\"]\nbody = \"Requirements: lex.a\"\n" });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/mirror/issues/6.toml", .data = "number = 6\ntitle = \"A plan\"\nstate = \"open\"\nlabels = [\"feature\"]\n" });
    const mirrored = (try bugs.read(a, testing.io, tmp.dir, forge, true)) orelse return error.TestUnexpectedNull;
    try testing.expectEqualSlices(u64, &.{5}, try numbers(a, mirrored));
    try tmp.dir.deleteTree(testing.io, ".skein/mirror");
    const unknown = (try bugs.read(a, testing.io, tmp.dir, forge, true)) orelse return error.TestUnexpectedNull;
    try testing.expect(!unknown.known);

    // no forge, or no bug label: no bugs to read
    try testing.expect(try bugs.read(a, testing.io, tmp.dir, null, false) == null);
    try testing.expect(try bugs.read(a, testing.io, tmp.dir, .{ .repository = "o/r", .bug_labels = &.{} }, false) == null);
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

/// The project's bugs as the test has them
fn fakeBugs(_: std.mem.Allocator, _: std.Io, _: *const Forge) anyerror!bugs.Fetched {
    if (!reachable) return .{ .failed = "no network" };
    return .{ .bugs = &.{
        .{ .number = 3, .title = "Wrong count", .open = true, .labels = &.{ "bug", "severity: 3" }, .body = "Requirements: lex.a, lex.old" },
        .{ .number = 7, .title = "Gone", .open = false, .labels = &.{"bug"}, .body = "Requirements: lex.zz" },
    } };
}

test "skein check reports an ID a bug names that is no item" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    _ = try git_program.output(a, testing.io, tmp.dir, &.{ "init", "--quiet" });
    try tmp.dir.createDirPath(testing.io, ".skein/types");
    try tmp.dir.createDirPath(testing.io, "spec");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = "[[sources]]\npath = \"spec\"\n\n[forge]\nrepository = \"o/r\"\n" });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/types/rule.toml", .data = "" });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "spec/lex.md", .data = "%rule[lex.a] A.\n\n%rule[lex.renamed aliases=lex.old] Renamed.\n" });
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const saved = bugs.fetch;
    defer {
        bugs.fetch = saved;
        reachable = true;
    }
    bugs.fetch = fakeBugs;

    const out = (try check_command.run(a, testing.io, .{ .root = root })).text;
    try expectContains(out, "https://github.com/o/r/issues/7: error: bug #7 names 'lex.zz', and there is no such item");
    try expectContains(out, "skein: 1 problem");
    // what nothing can say is a warning
    reachable = false;
    try tmp.dir.deleteTree(testing.io, ".git/skein");
    try expectContains((try check_command.run(a, testing.io, .{ .root = root })).text, "warning: forge: the bugs are not traced to the requirements: no network");
}
