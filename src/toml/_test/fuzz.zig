//! Any text read as TOML is a table or `error.InvalidToml` with where and
//! why: never a panic or a leak (#494).

// req: principle.any-input, project.toml.diagnostics
const std = @import("std");
const testing = std.testing;

const fuzz = @import("../../_test/fuzz.zig");
const toml = @import("../../toml.zig");

const corpus = [_][]const u8{
    "template = \"langspec\"\n\n[project]\nname = \"x\"\n\n[[sources]]\npath = \"spec\"\nkind = \"items\"\n",
    "a = [1, 2.5, -inf, nan, 0x1F, 0o7, 0b1, 1_000]\nb = { c = true, d = 1979-05-27T07:32:00Z }\n'e' = '''\nlit\n'''\n\"f\\u00e9\" = \"\"\"\nx\\\n  y\"\"\"\n",
    "[a.b.\"c\"]\n[[a.d]]\n[[a.d]]\ne = 07:32:00\nf = 1979-05-27\n",
    "a = [[[[[[[[[[[[[[[[[[[[",
    "a = {",
};

test "fuzz: TOML" {
    try testing.fuzz({}, one, .{ .corpus = &corpus });
}

fn one(_: void, smith: *testing.Smith) !void {
    var buf: [fuzz.most]u8 = undefined;
    const text = fuzz.input(smith, &buf);
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var diag: toml.Diagnostic = .{};
    _ = toml.parse(arena.allocator(), text, &diag) catch |e| switch (e) {
        error.OutOfMemory => return e,
        error.InvalidToml => try testing.expect(diag.message.len > 0 and diag.line > 0),
    };
}
