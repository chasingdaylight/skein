//! Test results on a project made for the test: tests that cite rules, a
//! procedure run by a person, results kept in the project and given on
//! the command line.

// req: results.import, results.mapping, results.verdicts, results.kept, results.unmatched
const std = @import("std");
const testing = std.testing;

const check_command = @import("../../commands/check.zig");
const coverage_command = @import("../../commands/coverage.zig");
const result_command = @import("../../commands/result.zig");
const render_command = @import("../../commands/render.zig");
const Results = @import("../Results.zig");
const trace_command = @import("../../commands/trace.zig");
const git_program = @import("../../git.zig");
const approve = @import("../../commands/approve.zig");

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

    fn init(self: *Fixture) !void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
        const dir = self.tmp.dir;
        try write(dir, ".skein/config.toml",
            \\[[sources]]
            \\path = "spec"
            \\
            \\[[citations]]
            \\name = "test"
            \\path = "tests"
            \\files = [".zig"]
            \\marker = "// spec:"
            \\to = ["rule"]
            \\expected = true
            \\
            \\[results]
            \\paths = ["verification/results"]
            \\
        );
        try write(dir, ".skein/types/rule.toml", "");
        try write(dir, ".skein/types/procedure.toml", "");
        try write(dir, ".skein/links/verifies.toml", "from = [\"procedure\"]\nto = [\"rule\"]\n");
        try write(dir, "spec/lex.md",
            \\%rule[lex.a] First.
            \\
            \\%rule[lex.b] Second.
            \\
            \\%rule[lex.c] Third, inspected by hand.
            \\
            \\%rule[lex.d] Fourth, with no test.
            \\
            \\%procedure[tp.inspect verifies=lex.c] Look at the listing.
            \\
        );
        try write(dir, "tests/one.zig", "// spec: lex.a\ntest \"a\" {}\n");
        try write(dir, "tests/two.zig", "// spec: lex.a, lex.b\ntest \"b\" {}\n");
        try write(dir, "verification/results/run.toml",
            \\[[result]]
            \\test = "a"
            \\file = "tests/one.zig"
            \\result = "pass"
            \\implementation = "cesium0"
            \\version = "0.3.1"
            \\
            \\[[result]]
            \\test = "b"
            \\file = "tests/two.zig"
            \\result = "fail"
            \\implementation = "cesium0"
            \\
            \\[[result]]
            \\item = "tp.inspect"
            \\result = "pass"
            \\implementation = "cesium0"
            \\note = "Checked by hand."
            \\
            \\[[result]]
            \\test = "lost"
            \\file = "tests/gone.zig"
            \\result = "pass"
            \\implementation = "cesium0"
            \\
        );
        self.root = try dir.realPathFileAlloc(testing.io, ".", self.arena.allocator());
    }

    fn deinit(self: *Fixture) void {
        self.tmp.cleanup();
        self.arena.deinit();
    }
};

test "results kept in the project: verdicts per item, and what belongs to none" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    const out = (try coverage_command.run(a, testing.io, .{ .common = .{ .root = f.root } })).text;
    // lex.a: a pass and a fail (two.zig cites it too); lex.b fails; lex.c by the procedure
    try expectContains(out, "results (cesium0 0.3.1): 2 of 5 passed, 2 failed, 1 untested\n  failed:\n    lex.a\n    lex.b\n  untested:\n    lex.d\n");
    try expectContains(out, "1 result that belongs to no item:\n  lost  (verification/results/run.toml, result 4)\n");
    try expectContains((try check_command.run(a, testing.io, .{ .root = f.root })).text, "verification/results/run.toml: warning: result 4 (lost) belongs to no item");

    const traced = (try trace_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "lex.c" })).text;
    try expectContains(traced, "\nResults:\n  cesium0 0.3.1: passed\n    pass  tp.inspect  (verification/results/run.toml, result 3)\n");
}

// req: results.rendered
test "a generated coverage page shows the results" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    try write(f.tmp.dir, "spec/status.md", "# Status\n\n```skein\ncoverage\n```\n");
    const out_dir = try std.Io.Dir.path.join(a, &.{ f.root, "out" });
    const rendered = try render_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .out = out_dir });
    try testing.expectEqual(.ok, rendered.status);
    const page = try f.tmp.dir.readFileAlloc(testing.io, "out/spec/status.md", a, .limited(1 << 16));
    try expectContains(page, "| Results | Passed | Failed | Untested |\n| --- | ---: | ---: | ---: |\n| cesium0 0.3.1 | 2 of 5 | 2 | 1 |\n");
    try expectContains(page, "Failed in cesium0 0.3.1: [`lex.a`](lex.md#lex.a), [`lex.b`](lex.md#lex.b).");
}

// req: verification.records, verification.coverage
test "items are verified as their method requires: by a test, or by a record" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    try write(f.tmp.dir, ".skein/types/rule.toml", "verification = [\"test\", \"inspection\", \"analysis\"]\n");
    try write(f.tmp.dir, "spec/lex.md",
        \\%rule[lex.a verification=test] Tested, and one of its tests fails.
        \\
        \\%rule[lex.b verification=test] Tested.
        \\
        \\%rule[lex.c verification=inspection] Inspected by hand.
        \\
        \\%rule[lex.d verification=analysis] Not analyzed yet.
        \\
        \\%procedure[tp.inspect verifies=lex.c] Look at the listing.
        \\
    );
    try write(f.tmp.dir, "tests/two.zig", "// spec: lex.b\ntest \"b\" {}\n");
    try write(f.tmp.dir, "reports/listing.txt", "Looked at it.\n");
    const recorded = try result_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "tp.inspect", .outcome = .pass, .by = "A. Tester", .on = "2026-11-22", .evidence = &.{ "reports/listing.txt", "reports/missing.txt" } });
    try testing.expectEqual(.ok, recorded.status);
    try expectContains(try f.tmp.dir.readFileAlloc(testing.io, "verification/results/recorded.toml", a, .limited(1 << 16)), "evidence = [\"reports/listing.txt\", \"reports/missing.txt\"]\n");

    const out = (try coverage_command.run(a, testing.io, .{ .common = .{ .root = f.root } })).text;
    // tests/one.zig cites lex.a and passes; tests/two.zig now cites lex.b alone, and fails
    try expectContains(out, "verified as their method requires:\n  test: 1 of 2 (50%)\n    not verified:\n      lex.b\n  inspection: 1 of 1 (100%)\n  analysis: 0 of 1 (0%)\n    not verified:\n      lex.d\n");
    try expectContains((try check_command.run(a, testing.io, .{ .root = f.root })).text, "verification/results/recorded.toml: warning: result 1 (tp.inspect): its evidence 'reports/missing.txt' is not in the project");
}

// req: results.recorded, results.stale
test "a result a person records, which is stale once what it verified changes" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    try write(f.tmp.dir, "spec/more.md", "%procedure[tp.two verifies=lex.d] Read it out loud.\n");
    const recorded = try result_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "tp.two", .outcome = .pass, .by = "A. Tester", .on = "2026-11-22", .note = "Fine.", .implementation = "cesium0" });
    try testing.expectEqualStrings("skein: recorded that tp.two passed, by A. Tester, in verification/results/recorded.toml\n", recorded.text);
    const text = try f.tmp.dir.readFileAlloc(testing.io, "verification/results/recorded.toml", a, .limited(1 << 16));
    try expectContains(text, "[[result]]\nitem = \"tp.two\"\nresult = \"pass\"\nby = \"A. Tester\"\ndate = 2026-11-22\n");
    // the commit, when the project is in a git repository, comes between
    try expectContains(text, "implementation = \"cesium0\"\nnote = \"Fine.\"\nfingerprints = [\"tp.two=");
    try expectContains(text, "\", \"lex.d=");
    try expectContains((try coverage_command.run(a, testing.io, .{ .common = .{ .root = f.root } })).text, "results (cesium0 0.3.1): 4 of 6 passed, 2 failed, 0 untested\n");

    // lex.d changes: the result no longer says anything of it
    try write(f.tmp.dir, "spec/lex.md", try std.mem.replaceOwned(u8, a, try f.tmp.dir.readFileAlloc(testing.io, "spec/lex.md", a, .limited(1 << 16)), "Fourth, with no test.", "Fourth, changed."));
    try expectContains((try check_command.run(a, testing.io, .{ .root = f.root })).text, "verification/results/recorded.toml: warning: result 1 (tp.two) is stale: 'lex.d' has changed since it was recorded");
    try expectContains((try coverage_command.run(a, testing.io, .{ .common = .{ .root = f.root } })).text, "untested:\n    lex.d\n");
}

// req: results.recorded
test "a result is refused for an item that is not there, a project that keeps no results, and a first path that is not TOML" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    const none = try result_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "no.such", .outcome = .pass, .by = "A. Tester" });
    try testing.expectEqual(.misuse, none.status);
    try expectContains(none.text, "there is no item 'no.such'");

    // the first path is a JSON file: results are recorded in TOML
    const config = try f.tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    try write(f.tmp.dir, ".skein/config.toml", try std.mem.replaceOwned(u8, a, config, "verification/results", "verification/results.json"));
    const json = try result_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "tp.inspect", .outcome = .pass, .by = "A. Tester" });
    try testing.expectEqual(.misuse, json.status);
    try expectContains(json.text, "results are recorded in TOML");

    // no [results] paths at all
    try write(f.tmp.dir, ".skein/config.toml", try std.mem.replaceOwned(u8, a, config, "[results]\npaths = [\"verification/results\"]\n", ""));
    const unkept = try result_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "tp.inspect", .outcome = .pass, .by = "A. Tester" });
    try testing.expectEqual(.misuse, unkept.status);
    try expectContains(unkept.text, "the project keeps no results");
}

// req: results.recorded
test "a recorded result: by git's user, today, at the commit; fail and skip; a first path that is a TOML file" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    _ = try git_program.output(a, testing.io, f.tmp.dir, &.{ "init", "--quiet" });
    _ = try git_program.output(a, testing.io, f.tmp.dir, &.{ "config", "user.name", "Default Tester" });
    _ = try git_program.output(a, testing.io, f.tmp.dir, &.{ "add", "--all" });
    _ = try git_program.output(a, testing.io, f.tmp.dir, &.{ "-c", "user.email=tester@example.invalid", "-c", "commit.gpgsign=false", "commit", "--quiet", "-m", "start" });
    const head = std.mem.trim(u8, (try git_program.output(a, testing.io, f.tmp.dir, &.{ "rev-parse", "HEAD" })) orelse return error.TestUnexpectedNull, " \r\n");
    // the first path a TOML file of its own
    const config = try f.tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    try write(f.tmp.dir, ".skein/config.toml", try std.mem.replaceOwned(u8, a, config, "paths = [\"verification/results\"]", "paths = [\"verification/mine.toml\", \"verification/results\"]"));

    _ = try result_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "tp.inspect", .outcome = .fail });
    _ = try result_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "tp.inspect", .outcome = .skip });
    const text = try f.tmp.dir.readFileAlloc(testing.io, "verification/mine.toml", a, .limited(1 << 16));
    const today = approve.today(testing.io);
    try expectContains(text, try a.print("item = \"tp.inspect\"\nresult = \"fail\"\nby = \"Default Tester\"\ndate = {d:0>4}-{d:0>2}-{d:0>2}\ncommit = \"{s}\"\n", .{ today.year, today.month, today.day, head }));
    try expectContains(text, "result = \"skip\"\n");
}

// req: results.mapping
test "a result that names an item by a former ID belongs to it" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    try write(f.tmp.dir, "spec/more.md", "%rule[lex.renamed aliases=lex.former] Renamed.\n");
    try write(f.tmp.dir, "verification/results/former.toml", "[[result]]\nitem = \"lex.former\"\nresult = \"pass\"\nimplementation = \"cesium0\"\n");
    const traced = (try trace_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "lex.renamed" })).text;
    try expectContains(traced, "\nResults:\n  cesium0 0.3.1: passed\n");
}

test "results given on the command line, of another implementation, in JSON and YAML" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    try write(f.tmp.dir, "run2.json", "[{\"file\": \"tests/one.zig\", \"result\": \"pass\", \"implementation\": \"cesium1\"}]");
    try write(f.tmp.dir, "run3.yaml", "result:\n  - items:\n      - lex.b\n      - lex.d\n    result: pass\n    implementation: cesium1\n");
    const files = [_][]const u8{ try std.Io.Dir.path.join(a, &.{ f.root, "run2.json" }), try std.Io.Dir.path.join(a, &.{ f.root, "run3.yaml" }) };
    const out = (try coverage_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .results = .{ .files = &files } })).text;
    try expectContains(out, "results (cesium0 0.3.1): 2 of 5 passed");
    try expectContains(out, "results (cesium1): 3 of 5 passed, 0 failed, 2 untested\n  untested:\n    lex.c\n    tp.inspect\n");

    try write(f.tmp.dir, "bad.toml", "[[result]]\ntest = \"x\"\nresult = \"maybe\"\n");
    const bad = [_][]const u8{try std.Io.Dir.path.join(a, &.{ f.root, "bad.toml" })};
    const refused = try coverage_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .results = .{ .files = &bad } });
    try testing.expectEqual(.problems, refused.status);
    try expectContains(refused.text, "result 1: 'maybe' is not pass, fail or skip");
}

// req: results.junit-tap
test "JUnit XML and TAP given on the command line, with the implementation that produced them" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    try write(f.tmp.dir, "run.xml",
        \\<testsuites>
        \\  <testsuite name="lex" file=".\tests\one.zig">
        \\    <testcase name="a"/>
        \\  </testsuite>
        \\  <testsuite name="more">
        \\    <testcase name="b" file="tests/two.zig"><failure message="expected 2"/></testcase>
        \\  </testsuite>
        \\</testsuites>
        \\
    );
    try write(f.tmp.dir, "run.tap",
        \\TAP version 14
        \\1..2
        \\ok 1 - c by hand
        \\  ---
        \\  item: tp.inspect
        \\  ...
        \\ok 2 - d # SKIP not yet
        \\  ---
        \\  items: [lex.d]
        \\  ...
        \\
    );
    const files = [_][]const u8{ try std.Io.Dir.path.join(a, &.{ f.root, "run.xml" }), try std.Io.Dir.path.join(a, &.{ f.root, "run.tap" }) };
    const given: Results.Given = .{ .files = &files, .implementation = "cesium2", .version = "0.1.0" };
    const out = (try coverage_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .results = given })).text;
    try expectContains(out, "results (cesium2 0.1.0): 2 of 5 passed, 2 failed, 1 untested\n");
}

// req: verification.coverage, results.verdicts
test "a recorded result does not verify a tested item, and the latest recorded result wins" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const a = f.arena.allocator();
    try write(f.tmp.dir, ".skein/types/rule.toml", "verification = [\"test\", \"inspection\"]\n");
    try write(f.tmp.dir, "spec/lex.md",
        \\%rule[lex.a verification=test] Tested.
        \\
        \\%rule[lex.b] Second.
        \\
        \\%rule[lex.c verification=inspection] Inspected by hand.
        \\
        \\%rule[lex.d verification=test] To be tested, with no test yet.
        \\
        \\%procedure[tp.inspect verifies=lex.c] Look at the listing.
        \\
        \\%procedure[tp.again verifies=lex.c] Look at it again.
        \\
    );
    try write(f.tmp.dir, "tests/two.zig", "// spec: lex.b\ntest \"b\" {}\n");
    const record = struct {
        fn run(al: std.mem.Allocator, root: []const u8, id: []const u8, outcome: Results.Outcome, on: []const u8) !void {
            const said = try result_command.run(al, testing.io, .{ .common = .{ .root = root }, .id = id, .outcome = outcome, .by = "A. Tester", .on = on, .implementation = "cesium0" });
            try testing.expectEqual(.ok, said.status);
        }
    }.run;
    const coverage = struct {
        fn run(al: std.mem.Allocator, root: []const u8) ![]const u8 {
            return (try coverage_command.run(al, testing.io, .{ .common = .{ .root = root } })).text;
        }
    }.run;

    // a pass recorded by hand is no test run: lex.d stays unverified
    try record(a, f.root, "lex.d", .pass, "2026-11-22");
    try expectContains(try coverage(a, f.root), "  test: 1 of 2 (50%)\n    not verified:\n      lex.d\n");

    // an inspection passes, then fails: the fail undoes the pass
    try record(a, f.root, "tp.inspect", .pass, "2026-11-22");
    try expectContains(try coverage(a, f.root), "  inspection: 1 of 1 (100%)\n");
    try record(a, f.root, "tp.inspect", .fail, "2026-11-23");
    try expectContains(try coverage(a, f.root), "  inspection: 0 of 1 (0%)\n");
    try expectContains((try trace_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "lex.c" })).text, "cesium0 0.3.1: failed\n");

    // a pass of another procedure does not undo it
    try record(a, f.root, "tp.again", .pass, "2026-11-24");
    try expectContains(try coverage(a, f.root), "  inspection: 0 of 1 (0%)\n");

    // a skip takes no result's place; the same procedure passing again does
    try record(a, f.root, "tp.inspect", .skip, "2026-11-25");
    try expectContains(try coverage(a, f.root), "  inspection: 0 of 1 (0%)\n");
    try record(a, f.root, "tp.inspect", .pass, "2026-11-26");
    try expectContains(try coverage(a, f.root), "  inspection: 1 of 1 (100%)\n");
    try expectContains((try trace_command.run(a, testing.io, .{ .common = .{ .root = f.root }, .id = "lex.c" })).text, "cesium0 0.3.1: passed\n");
}
