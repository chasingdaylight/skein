//! The problems of a plan in TaskJuggler's language, at their places (#480)

const std = @import("std");
const testing = std.testing;

const plan_session = @import("plan_session.zig");
const Session = plan_session.Session;
const get = plan_session.get;

const plan =
    \\project p "P" 2026-01-05 +1m
    \\macro who [allocate nobody]
    \\task a "A" {
    \\  effort 2d
    \\  ${who}
    \\}
    \\
;

// req: lsp.taskjuggler
// req: planning.tj.editors
test "a problem a macro brings is at the call, naming the macro" {
    var s: Session = undefined;
    try s.init(&.{.{ .path = "plan.tjp", .data = plan }});
    defer s.deinit();

    const published = try s.notify("initialized", "{}");
    const uri = try s.uri("plan.tjp");
    for (published) |m| {
        const params = try get(m, "params");
        if (!std.mem.eql(u8, (try get(params, "uri")).string, uri)) continue;
        const diagnostics = (try get(params, "diagnostics")).array.items;
        try testing.expectEqual(1, diagnostics.len);
        const d = diagnostics[0];
        const message = (try get(d, "message")).string;
        testing.expect(std.mem.find(u8, message, "through the macro 'who', at plan.tjp:2") != null) catch |e| {
            std.debug.print("{s}\n", .{message});
            return e;
        };
        try testing.expectEqual(4, (try get(try get(try get(d, "range"), "start"), "line")).integer);
        return;
    }
    return error.TestExpectedEqual;
}
