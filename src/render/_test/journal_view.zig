//! The journal a document asks for (#482): the plan's entries under what
//! each is of, a task's issue and its comments from the mirror among them.

// req: planning.tj.journal
const std = @import("std");
const testing = std.testing;

const plan_time = @import("../../planning/_test/plan_time.zig");
const render_command = @import("../../commands/render.zig");

const Run = plan_time.Run;

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

test "the journal by task, with the task's issue and its comments" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  journalentry 2027-03-01 "Kickoff"
        \\  extend task { text Issue "Issue" }
        \\}
        \\resource ann "Ann" { journalentry 2027-03-02 "Away" }
        \\task design "Design" {
        \\  effort 5d allocate ann Issue "#12"
        \\  journalentry 2027-03-03-14:00 "Started" { alert red author ann summary "Later than planned." }
        \\}
        \\task build "Build" { effort 2d allocate ann depends design }
        \\statussheet ann 2027-03-01 - 2027-03-08 { task design { status yellow "Waiting" } }
        \\
    );
    const dir = r.tmp.dir;
    try dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = "[schedule]\nfile = \"plan.tjp\"\n\n[forge]\nrepository = \"example/spec\"\n\n[[sources]]\npath = \"docs\"\n" });
    try dir.createDirPath(testing.io, ".skein/mirror/issues");
    try dir.writeFile(testing.io, .{ .sub_path = ".skein/mirror/mirror.toml", .data = "kind = \"github\"\nrepository = \"example/spec\"\n" });
    try dir.writeFile(testing.io, .{ .sub_path = ".skein/mirror/issues/12.toml", .data = "number = 12\ntitle = \"Design the parser\"\nstate = \"open\"\nauthor = \"bob\"\ncreated = \"2027-03-02T09:00:00Z\"\nbody = \"What it reads.\"\n\n[[comments]]\nauthor = \"ann\"\ncreated = \"2027-03-04T10:30:00Z\"\nbody = \"First draft.\\n\\nSecond paragraph.\"\n" });
    try dir.writeFile(testing.io, .{ .sub_path = "docs/journal.md", .data = "# Journal\n\n```skein\njournal\n```\n\n```skein\njournal task=build\n```\n\n```skein\njournal resource=nobody\n```\n" });

    const a = r.arena.allocator();
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(a, testing.io, .{ .common = .{ .root = root, .offline = true }, .out = out })).status);
    const page = try dir.readFileAlloc(testing.io, "out/docs/journal.md", a, .limited(1 << 16));
    const parts = [_][]const u8{
        "**P**\n\n- **2027-03-01: Kickoff**\n",
        // the task's entries and the status sheet's, its issue and the comment, by date
        "](",
        "- **2027-03-02 09:00: #12 opened: Design the parser** (by bob)\n\n  What it reads.\n",
        "- **2027-03-03 14:00: Started** (red; by ann)\n\n  Later than planned.\n",
        "- **2027-03-04 10:30: a comment on #12** (by ann)\n\n  First draft.\n\n  Second paragraph.\n",
        "- **2027-03-07: Waiting** (yellow; by ann; status sheet)\n",
        "**Ann** (resource ann)\n\n- **2027-03-02: Away**\n",
        // a task asked for with no entries, and a resource the plan does not have
        "_No entries._",
        "> **skein:** the plan has no resource 'nobody'",
    };
    var at: usize = 0;
    for (parts) |p| {
        try expectContains(page[at..], p);
        at += (std.mem.find(u8, page[at..], p) orelse return error.TestUnexpectedNull) + p.len;
    }
    try expectContains(page, "**[Design](../plan.tjp#design)**\n\n- **2027-03-02 09:00");
}
