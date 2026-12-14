//! Keywords as the fourth reading on #457 found them (#471): retired ones,
//! tj3's check of a list's first item, `purge`'s scenario, the user's own
//! attributes, `opennodes`, and the header before `project`.

// req: planning.tj.language
// cspell:ignore hierarchindex niku nikureport

const std = @import("std");
const testing = std.testing;

const dump = @import("dump.zig");

const parsed = dump.parsed;
const has = dump.has;

test "retired keywords: deprecated ones warned of, removed ones refused" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m
        \\account c "C"
        \\task a "A" { startcredit 5 account c }
        \\taskreport r "R" { columns name, wbs }
    , .{});
    try testing.expectEqualStrings("project ( p ) P _ ( 2027-03-01 + ( 3 m ) ) _; account ( c ) C _; task ( a ) A { startcredit 5; }; taskreport ( r ) R { columns [ ( name _ ) ( wbs _ ) ]; }; " ++
        "| deprecated_keyword@3: the keyword 'startcredit' is deprecated | removed_keyword@3: the keyword 'account' has been removed from the language " ++
        "| deprecated_keyword@4: the column 'wbs' is deprecated ", got);
}

test "a list refuses its first item again, and only that one" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m
        \\flags x, y, x
        \\flags y, x, x
        \\task a "A" { depends b, b }
    , .{});
    try testing.expectStringEndsWith(got, "| duplicate_in_list@2: the list has its first item again ");
}

test "in tj3's order: a resource's supplement after the scenario prefix, the user's own attributes by kind" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m { extend resource { text Badge "Badge" number Grade "Grade" { scenariospecific } } }
        \\resource r "R" { bogus }
    , .{});
    try testing.expectStringEndsWith(got, "'warn', 'workinghours', 'Grade', :ID_WITH_COLON, 'supplement', 'Badge', '}' ");
}

test "the scenario purge gives ends with a new property, or an unprefixed purge" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m { scenario plan "Plan" { scenario late "Late" } }
        \\task a "A" { purge late:flags effort 5d }
        \\task b "B" { effort 4d purge late:flags purge effort effort 3d }
    , .{});
    try has(got, "task ( b ) B { effort ( 4 d ); purge ( late ) flags; purge _ effort; effort ( 3 d ); }; ");
}

test "a scenario purge gives stays in effect" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m { scenario plan "Plan" { scenario late "Late" } }
        \\task a "A" { purge late:flags effort 5d note "N" plan:effort 3d effort 4d }
    , .{});
    try has(got, "task ( a ) A { purge ( late ) flags; effort@late ( 5 d ); note.task N; effort@plan ( 3 d ); effort ( 4 d ); }; ");
    try testing.expectStringEndsWith(got, "| skein_purge_scenario@2: 'effort' is for the scenario 'late' that a purge before gave; tj3 keeps it in effect ");
}

test "attributes of the user's own, by kind" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\project p "P" 2027-03-01 +3m {
        \\  extend task { reference Spec "Spec" { inherit } date Due "Due" { scenariospecific } number Cost "Cost" }
        \\  extend resource { text Badge "Badge" text Badge "Again" richtext lower "Lower" }
        \\}
        \\task a "A" { Spec "https://example.org" { label "Spec" } plan:Due 2027-04-01 Cost 3.5 }
        \\resource r "R" { Badge "7" }
    , .{});
    try has(got, "task ( a ) A { Spec https://example.org { label.reference Spec; }; Due@plan 2027-04-01; Cost 3.5; }; resource ( r ) R { Badge 7; }; ");
    try has(got, "| extend_redefinition@3: the attribute 'Badge' is declared already ");
    try has(got, "| extend_id_cap@3: the ID of an attribute of your own starts with a capital letter: 'lower' ");
}

test "opennodes, the Niku report's block, and what may come before the header" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try parsed(arena.allocator(),
        \\macro m [ x ]
        \\task t "T"
        \\project p "P" 2027-03-01 +3m
        \\taskreport r "R" { opennodes a.b : ann, c }
        \\nikureport n "N.tji"
        \\task u "U"
    , .{});
    try has(got, "macro m  x ; project ( p ) P _ ( 2027-03-01 + ( 3 m ) ) _; taskreport ( r ) R { opennodes ( [ ( a.b ( : ann ) ) ( c _ ) ] ); }; ");
    try has(got, "| no_reduce@2: Unexpected token 'task' found. Expecting 'project' ");
    try has(got, "| no_reduce@6: Unexpected token 'task' found. Expecting '{' ");
}
