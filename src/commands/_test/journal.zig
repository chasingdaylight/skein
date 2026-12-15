//! `skein journal take` and `post` (#601): a task's issue's comments
//! written into the plan as entries of its journal, its entries posted as
//! comments, each linked in `.skein/journal.toml` so that neither is
//! written twice; the journal view shows each once.

// req: planning.tj.journal-forge
const std = @import("std");
const testing = std.testing;

const Forge = @import("../../forge/Forge.zig");
const git_program = @import("../../git.zig");
const github = @import("../../forge/github.zig");
const journal_command = @import("../journal.zig");
const journal_post = @import("../journal_post.zig");
const plan_time = @import("../../planning/_test/plan_time.zig");
const render_command = @import("../render.zig");
const cli = @import("../../cli.zig");

const Run = plan_time.Run;

const plan =
    \\project p "P" 2027-03-01 - 2027-06-30 {
    \\  extend task { text Issue "Issue" }
    \\  extend resource { text Login "Login" }
    \\}
    \\resource ann "Ann" { Login "ann-gh" }
    \\task design "Design" {
    \\  effort 5d allocate ann Issue "#12"
    \\  journalentry 2027-03-03-14:00 "Started" { alert red author ann summary "Later than planned." }
    \\}
    \\task build "Build" { effort 2d allocate ann depends design }
    \\statussheet ann 2027-03-01 - 2027-03-08 { task design { status yellow "Waiting" } }
    \\
;

const issue =
    \\number = 12
    \\title = "Design the parser"
    \\state = "open"
    \\author = "bob"
    \\created = "2027-03-02T09:00:00Z"
    \\body = "What it reads."
    \\
    \\[[comments]]
    \\author = "ann-gh"
    \\created = "2027-03-04T10:30:00Z"
    \\body = "## First draft\n\nThe parser reads **tasks**.\n\nNext: resources."
    \\
    \\[[comments]]
    \\author = "carol"
    \\created = "2027-03-05T08:15:00Z"
    \\body = "Looks good"
    \\
    \\[[comments]]
    \\author = "dave"
    \\created = "2027-03-06T00:00:00Z"
    \\body = "Starts ${projectstart}"
    \\
;

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

/// The comments the stand-in forge was sent, each its path and JSON
var sent: std.ArrayList([2][]const u8) = .empty;

fn fakeSend(arena: std.mem.Allocator, _: std.Io, _: *const Forge, method: []const u8, path: []const u8, json: []const u8, _: []const u8) anyerror!github.Reply {
    if (!std.mem.eql(u8, method, "POST")) return .missing;
    try sent.append(arena, .{ try arena.dupe(u8, path), try arena.dupe(u8, json) });
    return .{ .body = try arena.print("{{\"user\": {{\"login\": \"skein-bot\"}}, \"created_at\": \"2027-03-10T12:00:0{d}Z\", \"body\": \"x\"}}", .{sent.items.len}) };
}

fn journal(r: *Run, direction: cli.Journal.Direction, dry_run: bool) !struct { text: []const u8, ok: bool } {
    const a = r.arena.allocator();
    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const o = try journal_command.run(a, testing.io, .{ .common = .{ .root = root }, .direction = direction, .dry_run = dry_run });
    return .{ .text = o.text, .ok = o.status == .ok };
}

fn read(r: *Run, path: []const u8) ![]const u8 {
    return r.tmp.dir.readFileAlloc(testing.io, path, r.arena.allocator(), .limited(1 << 20));
}

test "comments taken as entries and entries posted as comments, each once" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(plan);
    const a = r.arena.allocator();
    const dir = r.tmp.dir;
    _ = try git_program.output(a, testing.io, dir, &.{ "init", "--quiet" });
    try dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = "[schedule]\nfile = \"plan.tjp\"\n\n[forge]\nrepository = \"example/plan\"\n\n[[sources]]\npath = \"docs\"\n" });
    try dir.createDirPath(testing.io, ".skein/mirror/issues");
    try dir.writeFile(testing.io, .{ .sub_path = ".skein/mirror/mirror.toml", .data = "kind = \"github\"\nrepository = \"example/plan\"\n" });
    try dir.writeFile(testing.io, .{ .sub_path = ".skein/mirror/issues/12.toml", .data = issue });

    // a dry run says what it would take and writes nothing
    const dry = try journal(&r, .take, true);
    try expectContains(dry.text, "example/plan#12 the comment of 2027-03-04T10:30:00Z by ann-gh -> design 2027-03-04 10:30 First draft (dry run)\n");
    try expectContains(dry.text, "skein: 2 comments would be taken as entries of the journal, 1 not\n");
    try testing.expectEqualStrings(plan, try read(&r, "plan.tjp"));

    // each comment an entry of the task, its author's resource the entry's; one with a macro call left
    const took = try journal(&r, .take, false);
    try testing.expect(!took.ok);
    try expectContains(took.text, "by carol -> design 2027-03-05 08:15 Looks good (its author is no resource's Login)\n");
    try expectContains(took.text, "by dave: has '${' or '$(', which TaskJuggler would read as a macro; not taken\n");
    try expectContains(try read(&r, "plan.tjp"),
        \\  journalentry 2027-03-03-14:00 "Started" { alert red author ann summary "Later than planned." }
        \\  journalentry 2027-03-04-10:30 "First draft" {
        \\    author ann
        \\    summary -8<-
        \\      The parser reads **tasks**.
        \\
        \\      Next: resources.
        \\    ->8-
        \\  }
        \\  journalentry 2027-03-05-08:15 "Looks good"
        \\}
        \\task build
    );
    try expectContains((try journal(&r, .take, false)).text, "skein: 0 comments taken as entries of the journal, 1 not\n");

    // the entries not taken from a comment are posted, once
    const saved = journal_post.send;
    const saved_pause = journal_post.pause;
    defer journal_post.send = saved;
    defer journal_post.pause = saved_pause;
    journal_post.send = fakeSend;
    journal_post.pause = .zero;
    sent = .empty;
    try expectContains((try journal(&r, .post, true)).text, "skein: 2 entries would be posted as comments, 0 not\n");
    try testing.expectEqual(0, sent.items.len);
    const posted = try journal(&r, .post, false);
    try testing.expect(posted.ok);
    try expectContains(posted.text, "design 2027-03-03 14:00 Started -> example/plan#12\n");
    try testing.expectEqual(2, sent.items.len);
    try testing.expectEqualStrings("repos/example/plan/issues/12/comments", sent.items[0][0]);
    try testing.expectEqualStrings("{\"body\":\"**2027-03-03 14:00: Started** (red; by ann)\\n\\nLater than planned.\\n\"}", sent.items[0][1]);
    try testing.expectEqualStrings("{\"body\":\"**2027-03-07: Waiting** (yellow; by ann; status sheet)\\n\"}", sent.items[1][1]);
    try expectContains((try journal(&r, .post, false)).text, "skein: 0 entries posted as comments, 0 not\n");
    try testing.expectEqual(2, sent.items.len);
    try expectContains(try read(&r, ".skein/journal.toml"), "\"example/plan#12\".\"2027-03-04T10:30:00Z\" = { author = \"ann-gh\", task = \"design\", entry = \"2027-03-04 10:30 First draft\" }\n");

    // the journal shows the comments taken as entries, and the others
    try dir.writeFile(testing.io, .{ .sub_path = "docs/journal.md", .data = "# Journal\n\n```skein\njournal task=design\n```\n" });
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root, .offline = true }, .out = out })).status);
    const page = try read(&r, "out/docs/journal.md");
    try expectContains(page, "- **2027-03-04 10:30: First draft** (by ann)\n\n  The parser reads **tasks**.\n\n  Next: resources.\n");
    try expectContains(page, "a comment on #12** (by dave)");
    try testing.expect(std.mem.find(u8, page, "(by ann-gh)") == null);
    try testing.expect(std.mem.find(u8, page, "(by skein-bot)") == null);
}

test "naming a task the plan does not have, and a plan with no forge" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(plan);
    const a = r.arena.allocator();
    const root = try r.tmp.dir.realPathFileAlloc(testing.io, ".", a);
    try expectContains((try journal(&r, .take, false)).text, "skein: the project names no forge");
    try r.tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = "[schedule]\nfile = \"plan.tjp\"\n\n[forge]\nrepository = \"example/plan\"\n\n[[sources]]\npath = \"docs\"\n" });
    const o = try journal_command.run(a, testing.io, .{ .common = .{ .root = root }, .direction = .take, .tasks = &.{"nothing"} });
    try testing.expectEqual(.misuse, o.status);
    try testing.expectEqualStrings("skein: the plan has no task 'nothing'\n", o.text);
    // a task with no issue: nothing to take, and no mirror needed
    try expectContains((try journal_command.run(a, testing.io, .{ .common = .{ .root = root }, .direction = .take, .tasks = &.{"build"} })).text, "skein: 0 comments taken");
}
