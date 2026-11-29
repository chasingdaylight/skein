//! `skein rewrite-fingerprints`, and what `skein check` says of records
//! made before 0.2.1, on a project on disk.

// req: fingerprint.earlier-form, fingerprint.rewrite
const std = @import("std");
const testing = std.testing;

const Approvals = @import("../../graph/Approvals.zig");
const Reviews = @import("../../graph/Reviews.zig");
const Workspace = @import("../Workspace.zig");
const check_command = @import("../check.zig");
const fingerprint = @import("../../graph/fingerprint.zig");
const rewrite_command = @import("../rewrite_fingerprints.zig");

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

const Fixture = struct {
    arena: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    root: []const u8,
    /// the example's fingerprint, before 0.2.1 and now
    then: []const u8,
    now: []const u8,
    reviews: []const u8,
    approvals: []const u8,

    /// A tested example, reviewed, approved in two roles (one signed) and
    /// verified by a result, each recorded as Skein did before 0.2.1
    fn init(self: *Fixture) !void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
        const a = self.arena.allocator();
        const dir = self.tmp.dir;
        try write(dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n[results]\npaths = [\"results\"]\n");
        try write(dir, ".skein/types/rule.toml", "");
        try write(dir, ".skein/types/test.toml", "");
        try write(dir, ".skein/types/example.toml",
            \\categories = ["rejects"]
            \\
            \\[example]
            \\link = "shows"
            \\
            \\[approval]
            \\roles = ["ppc", "pm"]
            \\signed = ["pm"]
            \\
        );
        try write(dir, ".skein/links/shows.toml", "from = [\"example\"]\nto = [\"rule\"]\n");
        try write(dir, ".skein/links/verifies.toml", "from = [\"test\"]\nto = [\"example\"]\nreview = true\n");
        try write(dir, "spec/lex.md",
            \\%rule[lex.a] A rule.
            \\
            \\```cesium %example[ex.a rejects]
            \\x = ;
            \\```
            \\
            \\%test[t.a verifies=ex.a] Checks it.
            \\
        );
        self.root = try dir.realPathFileAlloc(testing.io, ".", a);

        var ws = switch (try Workspace.open(testing.io, a, .{ .root = self.root })) {
            .ok => |ws| ws,
            .failed => return error.TestUnexpectedResult,
        };
        defer ws.close();
        const example = ws.graph.find("ex.a").?;
        self.then = try a.dupe(u8, &try fingerprint.ofForm(a, &ws.graph, &ws.project.schema, example, .before_0_2_1));
        self.now = try a.dupe(u8, &try fingerprint.of(a, &ws.graph, &ws.project.schema, example));
        try testing.expect(!std.mem.eql(u8, self.then, self.now));
        self.reviews = try Reviews.fileOf(a, ws.graph.find("t.a").?);
        self.approvals = try Approvals.fileOf(a, example);
        try write(dir, self.reviews, try a.print("\"t.a\".verifies.\"ex.a\" = \"{s}\"\n", .{self.then}));
        try write(dir, self.approvals, try a.print(
            \\"ex.a"."A. Reviewer" = {{ on = 2026-11-01, fingerprint = "{s}", as = "ppc" }}
            \\"ex.a"."B. Manager" = {{ on = 2026-11-02, fingerprint = "{s}", as = "pm" }}
            \\
        , .{ self.then, self.then }));
        try write(dir, "results/recorded.toml", try a.print("[[result]]\nitem = \"t.a\"\nresult = \"pass\"\nfingerprints = [\"ex.a={s}\"]\n", .{self.then}));
    }

    fn deinit(self: *Fixture) void {
        self.tmp.cleanup();
        self.arena.deinit();
    }

    fn check(self: *Fixture) ![]const u8 {
        return (try check_command.run(testing.io, self.arena.allocator(), .{ .root = self.root })).text;
    }

    fn rewrite(self: *Fixture, dry_run: bool) ![]const u8 {
        return (try rewrite_command.run(testing.io, self.arena.allocator(), .{ .common = .{ .root = self.root }, .dry_run = dry_run })).text;
    }

    fn file(self: *Fixture, path: []const u8) ![]const u8 {
        return self.tmp.dir.readFileAlloc(testing.io, path, self.arena.allocator(), .limited(1 << 20));
    }
};

test "records made before 0.2.1 are written in the current form, but for signed approvals" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();

    const said = try f.check();
    try expectContains(said, "before 0.2.1 (1 review of a link, 1 approval, 1 test result); 'skein rewrite-fingerprints'");
    try expectContains(said, "1 signed approval with fingerprints as Skein computed them before 0.2.1");

    // a dry run writes nothing
    try expectContains(try f.rewrite(true), "would write in the current form: 1 review of a link, 1 approval, 1 test result");
    try expectContains(try f.file(f.reviews), f.then);

    const out = try f.rewrite(false);
    try expectContains(out, "wrote in the current form: 1 review of a link, 1 approval, 1 test result");
    try expectContains(out, "left 1 signed approval as it is");
    const reviews = try f.file(f.reviews);
    try expectContains(reviews, f.now);
    try testing.expect(std.mem.find(u8, reviews, f.then) == null);
    try expectContains(try f.file("results/recorded.toml"), try f.arena.allocator().print("ex.a={s}", .{f.now}));
    // who approved and when are kept; the signed approval is as it was
    const approvals = try f.file(f.approvals);
    try expectContains(approvals, try f.arena.allocator().print("\"ex.a\".\"A. Reviewer\" = {{ on = 2026-11-01, fingerprint = \"{s}\", as = \"ppc\" }}", .{f.now}));
    try expectContains(approvals, try f.arena.allocator().print("\"ex.a\".\"B. Manager\" = {{ on = 2026-11-02, fingerprint = \"{s}\", as = \"pm\" }}", .{f.then}));

    // nothing is left to write but the signed approval
    const again = try f.check();
    try testing.expect(std.mem.find(u8, again, "rewrite-fingerprints") == null);
    try expectContains(again, "1 signed approval");
    try expectContains(try f.rewrite(false), "no record is in the form of before 0.2.1");
}
