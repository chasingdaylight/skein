//! TaskJuggler's language parsed by the table of keywords (#471).

// cspell:ignore efort isleaf

// req: planning.tj.language
const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;

const Parser = @import("../Parser.zig");
const Tree = @import("../Tree.zig");

/// The tree as text: each keyword's name, then its values
fn dump(a: Allocator, out: *std.ArrayList(u8), nodes: []const Tree.Node) Allocator.Error!void {
    for (nodes) |n| {
        try out.appendSlice(a, n.keyword.name());
        if (n.scenario) |s| try out.print(a, "@{s}", .{s.text});
        for (n.values) |v| try value(a, out, v);
        try out.appendSlice(a, "; ");
    }
}

fn value(a: Allocator, out: *std.ArrayList(u8), v: Tree.Value) Allocator.Error!void {
    switch (v) {
        .token => |t| try out.print(a, " {s}", .{t.text}),
        .absent => try out.appendSlice(a, " _"),
        .group => |g| {
            try out.appendSlice(a, " (");
            for (g) |x| try value(a, out, x);
            try out.appendSlice(a, " )");
        },
        .list => |l| {
            try out.appendSlice(a, " [");
            for (l) |x| try value(a, out, x);
            try out.appendSlice(a, " ]");
        },
        .block => |b| {
            try out.appendSlice(a, " { ");
            try dump(a, out, b);
            try out.appendSlice(a, "}");
        },
        .expression => |e| {
            try out.appendSlice(a, " <");
            try expr(a, out, e);
            try out.appendSlice(a, " >");
        },
    }
}

fn expr(a: Allocator, out: *std.ArrayList(u8), e: *const Tree.Expr) Allocator.Error!void {
    switch (e.*) {
        .all => try out.appendSlice(a, " @all"),
        .none => try out.appendSlice(a, " @none"),
        .binary => |b| {
            try out.appendSlice(a, " (");
            try expr(a, out, b.left);
            try out.print(a, " {s}", .{b.op.text});
            try expr(a, out, b.right);
            try out.appendSlice(a, " )");
        },
        .not => |n| {
            try out.appendSlice(a, " ~");
            try expr(a, out, n.operand);
        },
        .operand => |v| try value(a, out, v),
        .function => |f| {
            try out.print(a, " {s}(", .{f.name.text});
            for (f.args) |x| try value(a, out, x);
            try out.appendSlice(a, " )");
        },
    }
}

fn parsed(a: Allocator, text: []const u8, loader: Parser.Loader) ![]const u8 {
    const p = try Parser.parse(a, "p.tjp", text, loader, .{});
    var out: std.ArrayList(u8) = .empty;
    try dump(a, &out, p.nodes);
    for (p.messages) |m| try out.print(a, "| {s}@{d}: {s} ", .{ m.id, m.at.line, m.text });
    return out.items;
}

test "a project, its keywords and their parts" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 - 2027-06-30 {
        \\  timezone "Europe/Berlin"
        \\  scenario plan "Plan" { scenario delayed "Delayed" }
        \\  extend task { text Phase "Phase" }
        \\}
        \\macro who [ allocate ann ]
        \\resource ann "Ann" { workinghours mon - fri 9:00 - 12:00, 13:00 - 17:00 }
        \\task a "A" {
        \\  effort 5d
        \\  ${who}
        \\  delayed:effort 7d
        \\  depends !b { gaplength 2d }, c
        \\  Phase "one"
        \\}
        \\task b "B" { start %{2027-03-01 + 2d} }
        \\taskreport r "R" { hidetask ~(isleaf() & a.b > 3) columns name, start { title "S" } }
    , .{});
    try testing.expectEqualStrings("project ( p ) P _ ( 2027-03-01 - 2027-06-30 ) { timezone Europe/Berlin; scenario plan Plan { scenario delayed Delayed _; }; extend task { text.extend Phase Phase _; }; }; " ++
        "macro who  allocate ann ; resource ( ann ) Ann { workinghours.resource [ ( mon ( - fri ) ) ] ( [ ( 9:00 - 12:00 ) ( 13:00 - 17:00 ) ] ); }; " ++
        "task ( a ) A { effort ( 5 d ); allocate [ ( ann _ ) ]; effort@delayed ( 7 d ); depends [ ( !b { gaplength ( 2 d ); } ) ( c _ ) ]; text.extend one; }; " ++
        "task ( b ) B { start ( % 2027-03-01 + ( 2 d ) ); }; " ++
        "taskreport ( r ) R { hidetask < ~ ( ( isleaf( ) & a.b ) > 3 ) >; columns [ ( name _ ) ( start { title.column S; } ) ]; }; ", got);
}

fn has(got: []const u8, want: []const u8) !void {
    if (std.mem.find(u8, got, want) == null) {
        std.debug.print("\n{s}\nhas no\n{s}\n", .{ got, want });
        return error.TestExpectedText;
    }
}

test "errors, as tj3 gives them, and reading goes on" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const got = try parsed(a,
        \\task t "T"
        \\project p "P" 2027-03-01 +3m
        \\task a "A" { efort 5d
        \\  foo:effort 5d
        \\  effort 5 parsecs
        \\  length 2d }
    , .{});
    try testing.expectStringStartsWith(got, "project ( p ) P _ ( 2027-03-01 + ( 3 m ) ) _; task ( a ) A { effort@foo ( 5 d ); length ( 2 d ); }; ");
    try has(got, "| no_reduce@1: Unexpected token 'task' found. Expecting one of 'include', 'macro', 'project' ");
    try has(got, "| no_reduce@3: Unexpected token 'efort' found. Expecting one of '}', 'adopt', 'allocate', 'booking',");
    try has(got, "'task', 'warn', :ID_WITH_COLON | unknown_scenario_id@4: there is no scenario 'foo' ");
    try testing.expectStringEndsWith(got, "| no_reduce@5: Unexpected token 'parsecs' found. Expecting one of 'min', 'h', 'd', 'w', 'm', 'y' ");
}

fn readInclude(_: ?*anyopaque, _: Allocator, _: []const u8, name: []const u8) Parser.Error!?Parser.Loader.Loaded {
    if (!std.mem.eql(u8, name, "r.tji")) return null;
    return .{ .path = "r.tji", .text = "resource r \"R\"\n" };
}

test "an included file's keywords where it is included" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m
        \\include "r.tji"
        \\include "none.tji"
        \\task a "A"
    , .{ .read = readInclude });
    try testing.expectEqualStrings("project ( p ) P _ ( 2027-03-01 + ( 3 m ) ) _; include.properties r.tji _; resource ( r ) R _; include.properties none.tji _; task ( a ) A _; " ++
        "| bad_include@3: cannot read the included file 'none.tji' ", got);
}
