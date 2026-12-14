//! TaskJuggler's language parsed by the table of keywords (#471).

// cspell:ignore colums efort isleaf unexpctd

// req: planning.tj.language
const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;

const Parser = @import("../Parser.zig");
const dump = @import("dump.zig");

const parsed = dump.parsed;
const has = dump.has;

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
        "task ( a ) A { effort ( 5 d ); allocate [ ( ann _ ) ]; effort@delayed ( 7 d ); depends [ ( !b { gaplength ( 2 d ); } ) ( c _ ) ]; Phase one; }; " ++
        "task ( b ) B { start ( % 2027-03-01 + ( 2 d ) ); }; " ++
        "taskreport ( r ) R { hidetask < ~ ( ( isleaf( ) & a.b ) > 3 ) >; columns [ ( name _ ) ( start { title.column S; } ) ]; }; ", got);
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
    try has(got, "| unexpctd_token@1: Unexpected token 'task' found. Expecting one of 'include', 'macro', 'project' ");
    try has(got, "| no_reduce@3: Unexpected token 'efort' found. Expecting one of 'adopt', 'journalentry', 'note', 'purge', 'supplement', 'task', 'account',");
    try has(got, "'start', 'warn', :ID_WITH_COLON, '}' | unknown_scenario_id@4: there is no scenario 'foo' ");
    try testing.expectStringEndsWith(got, "| no_reduce@5: Unexpected token 'parsecs' found. Expecting one of 'min', 'h', 'd', 'w', 'm', 'y' ");
}

test "a report's keywords in tj3's order: rawhtmlhead after purge, and before the nested reports" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m
        \\taskreport r "R" { colums name }
    , .{});
    try has(got, "'prolog', 'purge', 'rawhtmlhead', 'accountreport', 'export', 'resourcereport', 'taskreport', 'textreport', 'tracereport', 'right',");
}
test {
    _ = @import("include.zig");
    _ = @import("keywords.zig");
    _ = @import("predefined.zig");
}
