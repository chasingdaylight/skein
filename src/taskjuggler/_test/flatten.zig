//! A plan in one file: macros expanded, included files inlined, what the
//! parser keeps written back as tj3 reads it.

// req: planning.tj.export
const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;

const Parser = @import("../grammar/Parser.zig");
const build = @import("../model/build.zig");
const flatten = @import("../flatten.zig");

const files = [_][2][]const u8{
    .{ "parts.tji", "# the parts\r\ntask c \"C\" { duration 1d }\r\n" },
    .{ "under.tji", "task d \"D\"\n" },
};

fn read(_: ?*anyopaque, _: Allocator, _: []const u8, name: []const u8) Parser.Error!?Parser.Loader.Loaded {
    for (files) |f| if (std.mem.eql(u8, f[0], name)) return .{ .path = f[0], .text = f[1] };
    return null;
}

fn flat(a: Allocator, text: []const u8) ![]const u8 {
    const parsed = try Parser.parse(a, "p.tjp", text, .{ .loader = .{ .read = read } });
    for (parsed.messages) |m| if (m.severity == .@"error") {
        std.debug.print("{s}:{d}: {s}\n", .{ m.at.file, m.at.line, m.text });
        return error.TestUnexpectedResult;
    };
    const built = try build.build(a, parsed);
    return flatten.plan(a, parsed.nodes, built.prefixed.items);
}

const plan_text =
    \\project p "P" 2027-03-01 - 2027-06-30 {
    \\  timezone "UTC"
    \\  scenario plan "Plan" { scenario alt "Alt" }
    \\}
    \\macro size [${1}d]
    \\flags hot
    \\# a comment
    \\include "parts.tji"
    \\task a "A \"quoted\" C:\dir" {
    \\    effort ${size "3"}
    \\    alt:effort 4d
    \\    start %{2027-03-01 + 5d}
    \\    flags hot
    \\    note "two
    \\lines"
    \\}
    \\task b "B" {
    \\    depends !a { gaplength 2d }, c
    \\    length 1w
    \\}
    \\taskreport r "r" {
    \\    hidetask ~isleaf() & (hot | isleaf())
    \\}
    \\
;

test "macros are expanded, included files inlined, the rest written as the parser read it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const out = try flat(a, plan_text);
    try testing.expectEqualStrings(
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  timezone "UTC"
        \\  scenario plan "Plan" {
        \\    scenario alt "Alt"
        \\  }
        \\}
        \\flags hot
        \\task c "C" {
        \\  duration 1d
        \\}
        \\task a "A \"quoted\" C:\dir" {
        \\  effort 3d
        \\  alt:effort 4d
        \\  start %{2027-03-01 + 5d}
        \\  flags hot
        \\  note "two
        \\lines"
        \\}
        \\task b "B" {
        \\  depends !a {
        \\    gaplength 2d
        \\  }, c
        \\  length 1w
        \\}
        \\taskreport r "r" {
        \\  hidetask ~isleaf() & (hot | isleaf())
        \\}
        \\
    , out);
    // read again, it is written the same
    try testing.expectEqualStrings(out, try flat(a, out));
}

test "a file included with a prefix: its properties under the prefix's" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = try flat(a, "project p \"P\" 2027-03-01 - 2027-06-30\ntask t \"T\"\ninclude \"under.tji\" { taskprefix t }\n");
    try testing.expectEqualStrings("project p \"P\" 2027-03-01 - 2027-06-30\ntask t \"T\"\nsupplement task t {\n  task d \"D\"\n}\n", text);
}
