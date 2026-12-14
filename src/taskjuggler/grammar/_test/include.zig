//! Included files, read where they are included, each a body of its own
//! (#471; the fourth reading on #457, questions 4 and 14).

// req: planning.tj.language
const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;

const Parser = @import("../Parser.zig");
const dump = @import("dump.zig");

const parsed = dump.parsed;
const has = dump.has;

const files = [_][2][]const u8{
    .{ "r.tji", "resource r \"R\"\n" },
    .{ "h.tji", "timeformat \"%d.%m.%Y\"\n" },
    .{ "open.tji", "task o \"O\" {\n" },
    .{ "m.tji", "macro late [ task late \"Late\" ]\n" },
    .{ "self.tji", "include \"self.tji\"\n" },
    .{ "nest.tji", "task n \"N\"\ninclude \"r.tji\"\n" },
};

fn read(_: ?*anyopaque, _: Allocator, _: []const u8, name: []const u8) Parser.Error!?Parser.Loader.Loaded {
    for (files) |f| if (std.mem.eql(u8, f[0], name)) return .{ .path = f[0], .text = f[1] };
    return null;
}

test "an included file's keywords where it is included" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m { include "h.tji" }
        \\include "r.tji" { taskprefix a }
        \\include "none.tji"
        \\include "r.tjp"
        \\task a "A"
    , .{ .loader = .{ .read = read } });
    try testing.expectEqualStrings("project ( p ) P _ ( 2027-03-01 + ( 3 m ) ) { include.project h.tji { timeformat %d.%m.%Y; }; }; " ++
        "include.properties r.tji { taskprefix a; } { resource ( r ) R _; }; include.properties none.tji _ _; include.properties r.tjp _ _; task ( a ) A _; " ++
        "| bad_include@3: cannot read the included file 'none.tji' | bad_include_suffix@4: an included file's name ends in .tji: 'r.tjp' ", got);
}

test "no block spans two files, and include before the header" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\include "r.tji"
        \\project p "P" 2027-03-01 +3m
        \\include "open.tji"
        \\task a "A"
        \\include "self.tji"
    , .{ .loader = .{ .read = read } });
    try has(got, "include.macro r.tji _; project ( p ) P _ ( 2027-03-01 + ( 3 m ) ) _; include.properties open.tji _ { task ( o ) O { }; }; task ( a ) A _; ");
    try has(got, "| include_before_project@1: a file is included before the project header ");
    try has(got, "| no_reduce@2: Unexpected token '<END>' found.");
    try has(got, "| include_recursion@1: 'self.tji' includes itself ");
}

test "an include that ends its file, the first or an included one" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m
        \\include "nest.tji"
    , .{ .loader = .{ .read = read } });
    try testing.expectEqualStrings("project ( p ) P _ ( 2027-03-01 + ( 3 m ) ) _; include.properties nest.tji _ { task ( n ) N _; include.properties r.tji _ { resource ( r ) R _; }; }; ", got);
}

test "the token after an include is read before the included file, as tj3 does" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m
        \\include "m.tji"
        \\${late}
        \\include "m.tji" {}
        \\${late}
    , .{ .loader = .{ .read = read } });
    try has(got, "| undefined_macro@3:");
    try has(got, "include.properties m.tji { } { macro late  task late \"Late\" ; }; task ( late ) Late _; ");
}
