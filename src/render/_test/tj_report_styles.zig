//! TaskJuggler's column attributes in `skein render` (#607): a cell's
//! color, font color, alignment and tooltip as a styled span, a column's
//! width on its title, and a list column's items bulleted, each written
//! by `listitem`; none of it in CSV.

// req: planning.tj.reports
// cspell:ignore cellcolor fontcolor halign listitem listtype
const std = @import("std");
const testing = std.testing;

const plan_time = @import("../../planning/_test/plan_time.zig");
const render_command = @import("../../commands/render.zig");

const Run = plan_time.Run;

const plan =
    \\project p "Pilot" 2027-03-01 - 2027-06-30 {
    \\  now 2027-03-03
    \\}
    \\flags key
    \\resource ann "Ann"
    \\resource bob "Bob"
    \\task design "Design" { effort 2d allocate ann, bob }
    \\task build "Build" { effort 1d allocate bob depends !design flags key }
    \\taskreport styled "Styled" {
    \\  formats html, csv
    \\  columns name {
    \\    cellcolor key "#ffcccc"
    \\    fontcolor key "red"
    \\    halign 1 right
    \\    tooltip key "Flagged"
    \\    width 200
    \\  }, resources {
    \\    listtype numbered
    \\    listitem -8<-
    \\''<-query attribute="id"->''
    \\->8-
    \\  }
    \\}
    \\
;

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

test "column colors, alignment, tooltips, widths and lists" {
    var r: Run = undefined;
    defer r.deinit();
    try r.init(plan);
    _ = try r.schedule();
    const a = r.arena.allocator();
    const dir = r.tmp.dir;
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const out = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = out })).status);
    const page = try dir.readFileAlloc(testing.io, "out/reports/Styled.md", a, .limited(1 << 16));
    try expectContains(page, "| <span style=\"display:inline-block;min-width:200px\">Name</span> | Resources |\n");
    try expectContains(page, "| <span style=\"display:block;text-align:right;\">Design</span> | 1. *ann*<br>2. *bob* |\n");
    try expectContains(page, "| <span style=\"background-color:#ffcccc;color:red;display:block;text-align:right;\" title=\"Flagged\">Build</span> | 1. *bob* |\n");
    // CSV as it was
    try testing.expectEqualStrings("Name,Resources\nDesign,\"Ann, Bob\"\nBuild,Bob\n", try dir.readFileAlloc(testing.io, "out/reports/Styled.csv", a, .limited(1 << 16)));
}
