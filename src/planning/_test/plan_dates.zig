//! A plan's dates as TaskJuggler checks them after scheduling: `minstart`,
//! `maxstart`, `minend` and `maxend` warn, and move nothing.

// req: planning.tj.checks
const std = @import("std");

const availability = @import("availability.zig");
const plan_time = @import("plan_time.zig");

const Run = plan_time.Run;
const expectContains = availability.expectContains;

test "minstart, maxstart, minend and maxend: warned of after scheduling, moving nothing" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(
        \\project p "P" 2027-03-01 - 2027-06-30
        \\task a "A" { length 2d minstart 2027-03-02 maxend 2027-03-03 }
        \\task b "B" { length 2d maxstart 2027-02-26 minend 2027-03-05 }
        \\task c "C" { length 2d minstart 2027-03-01 maxstart 2027-03-01 minend 2027-03-02 maxend 2027-03-03 }
        \\
    );
    const out = try r.schedule();
    try expectContains(out, "[items.\"a\"]\nstart = 2027-03-01\nfinish = 2027-03-02\n");
    const said = try r.check();
    try expectContains(said, "a: it starts on 2027-03-01, before its minstart, 2027-03-02 (minstart)");
    try expectContains(said, "b: it starts on 2027-03-01, after its maxstart, 2027-02-26 (maxstart)");
    try expectContains(said, "b: it ends on 2027-03-02, before its minend, 2027-03-04 (minend)");
    try std.testing.expect(std.mem.find(u8, said, "a: it ends") == null);
    try std.testing.expect(std.mem.find(u8, said, "c: it") == null);
}
