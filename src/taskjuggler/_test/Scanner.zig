//! TaskJuggler's files as tokens, as tj3 divides them, from the second
//! clean-room reading on #457 (#471).

// req: planning.tj.language
const std = @import("std");
const testing = std.testing;

const Scanner = @import("../Scanner.zig");
const Token = @import("../Token.zig");

/// The tokens of `text` as `kind:text`, then its messages as `id@line`; a
/// macro defined as the parser defines it
fn scanned(a: std.mem.Allocator, text: []const u8, env: Scanner.Env) ![]const u8 {
    var s: Scanner = try .init(a, "p.tjp", text, env);
    var out: std.ArrayList(u8) = .empty;
    var last: [2]?Token = .{ null, null };
    while (true) {
        const t = try s.next();
        if (t.kind == .end_of_text) break;
        if (t.kind == .macro_body) if (last[0]) |m| if (last[1]) |name| if (m.is(.id, "macro")) try s.define(name, t);
        try out.print(a, "{t}:{s} ", .{ t.kind, t.text });
        last = .{ last[1], t };
    }
    for (s.messages.items) |m| try out.print(a, "| {s}@{d} ", .{ m.id, m.at.line });
    return out.items;
}

fn noEnv() Scanner.Env {
    return .{};
}

test "each kind of token, the first form that fits" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings(
        "id:task id:a string:A \"one\" literal:{ id:effort float:2.5 id:d id_with_colon:plan id:effort integer:5 id:d id:depends literal:! id:b literal:, absolute_id:a.c id:start date:2027-03-01-09:00 time:9:00 time:24:00 float:.5 integer:5 literal:. literal:<= literal:!= literal:; literal:é literal:} ",
        try scanned(a,
            \\task a "A \"one\"" { # a comment
            \\  effort 2.5d plan:effort 5 d // another
            \\  depends !b, a.c
            \\  start 2027-03-01-09:00 /* over
            \\  lines */ 9:00 24:00 .5 5. <= != ; é }
        , noEnv()),
    );
    // one comment from the first /* to the last */ on its line
    try testing.expectEqualStrings("id:d ", try scanned(a, "/* a */ b /* c */ d", noEnv()));
    try testing.expectEqualStrings("date:2027-3-1-9:00:30--0500 date:2027-03-01 integer:9 ", try scanned(a, "2027-3-1-9:00:30--0500 2027-03-01 9", noEnv()));
}

test "a macro, its call, its arguments, and what is written before it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings(
        "id:macro id:who macro_body: allocate ${1}  id:task id:t literal:{ id:allocate id:ann literal:} ",
        try scanned(a, "macro who [ allocate ${1} ]\ntask t { ${who \"ann\"} }\n", noEnv()),
    );
    // what is written right before is joined, and what follows read on
    try testing.expectEqualStrings("id:macro id:s macro_body:x id:axb ", try scanned(a, "macro s [x]\na${s}b", noEnv()));
    try testing.expectEqualStrings("id:macro id:n macro_body:12 integer:123 date:2027-12-01 ", try scanned(a, "macro n [12]\n${n}3 2027-${n}-01", noEnv()));
    try testing.expectEqualStrings("id:macro id:q macro_body:\"a  string:a b ", try scanned(a, "macro q [\"a ]\n${q}b\"", noEnv()));
    // `]` closes a body only at the end of its line
    try testing.expectEqualStrings("id:macro id:m macro_body: a ] # c\n b  ", try scanned(a, "macro m [ a ] # c\n b ]\n", noEnv()));
    // an undefined name with `?` is nothing, and what was before it is dropped
    try testing.expectEqualStrings("id:q | skein_empty_expansion@1 ", try scanned(a, "pre${?nope} q", noEnv()));
    try testing.expectEqualStrings("id:macro id:m macro_body:X string:a X b string:it's ", try scanned(a, "macro m [X]\n\"a ${m} b\" 'it\\'s'", noEnv()));
}

test "strings between cut marks" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqualStrings("id:note string:Line one\n  two\nthree\n id:next ", try scanned(arena.allocator(),
        \\note -8<-
        \\  Line one
        \\    two
        \\three
        \\  ->8- next
    , noEnv()));
}

fn envHome(_: ?*anyopaque, name: []const u8) ?[]const u8 {
    return if (std.mem.eql(u8, name, "HOME_DIR")) "_home" else null;
}

test "what is wrong is reported, and reading goes on" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings("id:a | undefined_macro@1 ", try scanned(a, "${nope} a", noEnv()));
    try testing.expectStringEndsWith(try scanned(a, "macro m [x]\n${m \"a\" b} a", noEnv()), "id:a | junk_at_eom@2 ");
    try testing.expectEqualStrings("string:x\n | runaway_token@1 ", try scanned(a, "\"x\n", noEnv()));
    try testing.expectEqualStrings("string:x | no_token_match@1 ", try scanned(a, "\"x", noEnv()));
    try testing.expectEqualStrings("id:a | unknown_env_var@1 ", try scanned(a, "$(HOME_DIR) a", noEnv()));
    try testing.expectEqualStrings("id:at_home | skein_environment@1 ", try scanned(a, "at$(HOME_DIR)", .{ .get = envHome }));
    try testing.expectEqualStrings(
        "date:2027-02-30 date:2027-03-01-09:00-0100 time:25:00 time:9:75 time:24:30 | time_error@1 | time_error@1 | time_bad_hour@1 | skein_time_minutes@1 | time_bad_time@1 ",
        try scanned(a, "2027-02-30 2027-03-01-09:00-0100 25:00 9:75 24:30", noEnv()),
    );
    try testing.expectStringEndsWith(try scanned(a, "macro m [a]\nmacro m [b]\n", noEnv()), "| marco_redefinition@2 ");
    try testing.expectStringEndsWith(try scanned(a, "macro r [${r}]\n${r}", noEnv()), "| macro_stack_overflow@1 ");
}

test "an included file is read where it is included" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var s: Scanner = try .init(arena.allocator(), "p.tjp", "include \"r.tji\" b", .{});
    try testing.expect((try s.next()).is(.id, "include"));
    try testing.expect((try s.next()).is(.string, "r.tji"));
    try s.include("r.tji", "resource r \"R\"\r\n");
    const r = try s.next();
    try testing.expectEqualStrings("r.tji", r.at.file);
    try testing.expect(r.is(.id, "resource"));
    _ = try s.next();
    _ = try s.next();
    const end = try s.next();
    try testing.expectEqual(Token.Kind.end_of_file, end.kind);
    try testing.expectEqual(@as(u32, 2), end.at.line);
    const b = try s.next();
    try testing.expect(b.is(.id, "b"));
    try testing.expectEqual(@as(u32, 17), b.at.column);
    try testing.expectEqual(Token.Kind.end_of_text, (try s.next()).kind);
    try testing.expectEqual(Token.Kind.end_of_text, (try s.next()).kind);
}
