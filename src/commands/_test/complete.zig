//! Shell completion: `skein __complete` on a project on disk, and the
//! scripts of `skein completion SHELL`.

// req: cli.completion
const std = @import("std");
const testing = std.testing;

const cli = @import("../../cli.zig");
const complete = @import("../../cli/complete.zig");
const completing = @import("../complete.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

fn project(dir: std.Io.Dir) !void {
    try write(dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n");
    try write(dir, ".skein/types/rule.toml", "");
    try write(dir, ".skein/types/case.toml", "");
    try write(dir, ".skein/links/verifies.toml", "");
    try write(dir, ".skein/profiles/core.toml", "types = [\"rule\"]\n");
    try write(dir, "spec/lex.md", "%rule[lex.token]\nA token.\n\n%rule[lex.comment]\nA comment.\n\n%case[c.comment verifies=lex.comment]\nChecks it.\n");
}

/// The lines `__complete` prints for `line`, on the project at `root`
/// (`--root` right after the command)
fn ask(a: std.mem.Allocator, root: []const u8, line: []const []const u8) ![]const []const u8 {
    var words: std.ArrayList([]const u8) = .empty;
    try words.appendSlice(a, &.{ line[0], "--root", root });
    try words.appendSlice(a, line[1..]);
    const out = try completing.run(testing.io, a, words.items);
    try testing.expectEqual(.ok, out.status);
    return completing.wordsOf(a, out.text);
}

fn expectWords(expected: []const []const u8, got: []const []const u8) !void {
    try testing.expectEqual(expected.len, got.len);
    for (expected, got) |e, g| try testing.expectEqualStrings(e, g);
}

test "commands, by what is typed" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const all = (try complete.plan(a, &.{""})).words;
    for ([_][]const u8{ "check", "trace", "approve", "render", "completion", "help", "version" }) |name| {
        for (all) |c| {
            if (std.mem.eql(u8, c, name)) break;
        } else return error.TestExpectedCommand;
    }
    // each once, though the usage has several lines of template and import
    var templates: usize = 0;
    for (all) |c| templates += @intFromBool(std.mem.eql(u8, c, "template"));
    try testing.expectEqual(1, templates);
    try expectWords(&.{ "approve", "apply", "api" }, try complete.matching(a, all, "ap"));
}

test "a command's options are those its parser allows" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectWords(&.{ "--root", "--by", "--on", "--from-pull-request", "--as", "--sign", "--help" }, (try complete.plan(a, &.{ "approve", "SWE-013", "--" })).words);
    // import's options depend on its format
    const csv = (try complete.plan(a, &.{ "import", "csv", "-" })).words;
    var has_id_column = false;
    for (csv) |o| {
        has_id_column = has_id_column or std.mem.eql(u8, o, "--id-column");
        try testing.expect(!std.mem.eql(u8, o, "--headings-as-text"));
    }
    try testing.expect(has_id_column);
    // every option offered is one the command takes
    for ((try complete.plan(a, &.{ "render", "--" })).words) |o| {
        if (std.mem.eql(u8, o, "--help")) continue;
        const parsed = try cli.parse(a, &.{ "render", o, "x", "--out", "dir" });
        if (parsed == .misuse) try testing.expect(std.mem.find(u8, parsed.misuse, "does not go with") == null);
    }
}

test "the values of an option, and a command's arguments" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectWords(&.{ "text", "github", "gitlab" }, (try complete.plan(a, &.{ "check", "--format", "" })).words);
    try expectWords(&.{ "markdown", "html", "document" }, (try complete.plan(a, &.{ "render", "--format", "" })).words);
    try testing.expectEqual(.files, (try complete.plan(a, &.{ "render", "--out", "" })).need);
    try testing.expectEqual(.profiles, (try complete.plan(a, &.{ "coverage", "--profile", "" })).need);
    try testing.expectEqual(.items, (try complete.plan(a, &.{ "approve", "a", "b", "" })).need);
    try testing.expectEqual(.link_types, (try complete.plan(a, &.{ "link", "a", "" })).need);
    try testing.expectEqual(.items, (try complete.plan(a, &.{ "link", "a", "verifies", "" })).need);
    try testing.expectEqual(.none, (try complete.plan(a, &.{ "link", "a", "verifies", "b", "" })).need);
    try expectWords(&.{ "pass", "fail", "skip" }, (try complete.plan(a, &.{ "result", "a", "" })).words);
    try testing.expectEqual(.templates, (try complete.plan(a, &.{ "template", "show", "" })).need);
    try expectWords(&.{ "bash", "zsh", "fish", "powershell" }, (try complete.plan(a, &.{ "completion", "" })).words);
    // an option's value is not an argument
    try testing.expectEqual(.items, (try complete.plan(a, &.{ "approve", "--by", "someone", "" })).need);
}

test "the project's IDs, types, link types and profiles" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try project(tmp.dir);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    try expectWords(&.{ "lex.token", "lex.comment" }, try ask(a, root, &.{ "approve", "lex." }));
    try expectWords(&.{"c.comment"}, try ask(a, root, &.{ "trace", "c" }));
    try expectWords(&.{ "case", "rule" }, try ask(a, root, &.{ "new", "" }));
    try expectWords(&.{"verifies"}, try ask(a, root, &.{ "link", "c.comment", "" }));
    try expectWords(&.{"core"}, try ask(a, root, &.{ "coverage", "--profile", "" }));
    try expectWords(&.{":files"}, try ask(a, root, &.{ "render", "--out", "" }));
    // no project: nothing, and no failure
    try expectWords(&.{""}, try ask(a, "no/such/place", &.{ "trace", "" }));
}

test "the words come one a line, from any shell" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectWords(&.{ "approve", "" }, try completing.wordsOf(a, "approve\n\n"));
    try expectWords(&.{ "approve", "TLR" }, try completing.wordsOf(a, "approve\r\nTLR\r\n"));
    // Windows PowerShell's byte order mark
    try expectWords(&.{ "approve", "" }, try completing.wordsOf(a, "\xEF\xBB\xBFapprove\r\n\r\n"));
}

test "a script for each shell, which asks __complete" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqual(.completion, std.meta.activeTag(try cli.parse(arena.allocator(), &.{ "completion", "zsh" })));
    try testing.expectEqual(.misuse, std.meta.activeTag(try cli.parse(arena.allocator(), &.{ "completion", "ksh" })));
    inline for (@typeInfo(cli.Shell).@"enum".field_names) |name| {
        const text = completing.script(@field(cli.Shell, name)).text;
        try testing.expect(std.mem.find(u8, text, "__complete") != null);
        try testing.expect(std.mem.find(u8, text, ":files") != null);
    }
}
