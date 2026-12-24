//! What a plan's tasks inherit from their containers, as TaskJuggler
//! copies it to each child when it is declared.

// req: planning.tj.inheritance
const std = @import("std");

const availability = @import("availability.zig");
const plan_time = @import("plan_time.zig");

const Run = plan_time.Run;
const expectContains = availability.expectContains;

test "a container's depends and allocate: inherited by the children declared after them" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\resource ann "Ann"
        \\task x "X" { length 3d }
        \\task c "C" {
        \\  task early "Early" { length 1d }
        \\  depends !x
        \\  allocate ann
        \\  responsible ann
        \\  task late "Late" { effort 1d }
        \\}
        \\
    );
    const out = try r.schedule();
    try expectContains(out, "[items.\"c.late\"]\nstart = 2027-03-04\n");
    try expectContains(out, "booked = { \"ann\" = 8.0 }");
    const said = try r.check();
    try expectContains(said, "plan.tjp:8:1: warning: Skein does not act on this yet: task responsible\n");
    try std.testing.expect(std.mem.find(u8, said, "times") == null);
}
