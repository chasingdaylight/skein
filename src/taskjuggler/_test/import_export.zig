//! `skein import taskjuggler` and `skein export tjp`: a project imported,
//! and a plan exported and imported again, with the same work.

// req: planning.taskjuggler, planning.tj.import
const std = @import("std");
const testing = std.testing;

const export_command = @import("../../commands/export.zig");
const import_command = @import("../../commands/import_taskjuggler.zig");
const schedule_command = @import("../../commands/schedule.zig");
const sample = @import("read.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

fn read(a: std.mem.Allocator, dir: std.Io.Dir, path: []const u8) ![]const u8 {
    return dir.readFileAlloc(testing.io, path, a, .limited(1 << 20));
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

fn importInto(a: std.mem.Allocator, dir: std.Io.Dir, file: []const u8) ![]const u8 {
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    const said = try import_command.run(testing.io, a, .{ .common = .{ .root = root }, .format = .taskjuggler, .paths = &.{file}, .item_type = "task", .to = "plan" });
    try testing.expectEqual(.ok, said.status);
    return said.text;
}

fn schedule(a: std.mem.Allocator, dir: std.Io.Dir) ![]const u8 {
    const root = try dir.realPathFileAlloc(testing.io, ".", a);
    try testing.expectEqual(.ok, (try schedule_command.run(testing.io, a, .{ .common = .{ .root = root } })).status);
    return read(a, dir, ".skein/schedule.toml");
}

test "import taskjuggler: tasks as work items, resources, accounts, and what is not taken" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, "acme.tjp", sample.project);
    const said = try importInto(a, tmp.dir, "acme.tjp");
    try expectContains(said, "imported 4 tasks of acme.tjp as items of type task into plan\n       made the item type task\n       made the link type follows\n       made the link type part_of\n       wrote .skein/resources.toml\n");
    try expectContains(said, "Not taken, as Skein has no place for it:\n  acme.tjp:7: scenarios other than the first\n");
    try expectContains(said, "  acme.tjp:47: task complete\n");

    try testing.expectEqualStrings("+++\nid = \"release.build\"\nestimate = \"3d\"\nassignees = [\"ben|ann\"]\ndaily = \"4h\"\nlag = 2\nfollows = [\"release.design\"]\npart_of = [\"release\"]\n+++\n\nBuild\n", try read(a, tmp.dir, "plan/release.build.md"));
    try expectContains(try read(a, tmp.dir, "plan/release.ship.md"), "duration = \"0d\"\nmode = \"late\"\naccount = \"income\"\nfinish_charge = \"5000\"\n");
    const resources = try read(a, tmp.dir, ".skein/resources.toml");
    try expectContains(resources, "[calendar]\nworkdays = [\"mon\", \"tue\", \"wed\", \"thu\", \"fri\"]\nhours = 8\nholidays = [2027-04-02]\n\n[cost]\ncurrency = \"EUR\"\n");
    try expectContains(resources, "[people.ann]\nname = \"Ann\"\nday_rate = 640\nlimits = { day = 6, week = 30 }\nabsent = [[2027-03-08, 2027-03-12]]\n");
    try expectContains(resources, "[people.ben]\nname = \"Ben\"\nworkdays = [\"mon\", \"tue\", \"wed\", \"thu\"]\nefficiency = 1.5\n");
    try expectContains(resources, "[teams.staff]\nmembers = [\"ann\", \"ben\"]\n");
    try expectContains(resources, "[accounts.income]\nname = \"Income\"\nrevenue = true\n");
    try expectContains(try read(a, tmp.dir, ".skein/config.toml"), "[schedule]\nstart = 2027-03-01\nas_of = 2027-03-10\n");

    // the parent spans its parts, the late milestone among them, which ends
    // the plan when the build ends; the build starts two working days after
    // the design ends, at a time of day (#472)
    const stored = try schedule(a, tmp.dir);
    try expectContains(stored, "[items.\"release.design\"]\nstart = 2027-03-01\nfinish = 2027-03-23\nend_time = \"13:00\"\nmode = \"fixed\"\n");
    // ben, and ann where he is off or has given his four hours, slot by slot (#475)
    try expectContains(stored, "[items.\"release.build\"]\nstart = 2027-03-25\nstart_time = \"13:00\"\nfinish = 2027-03-30\nend_time = \"12:00\"\n");
    try expectContains(stored, "booked = { \"ann\" = 8.0, \"ben\" = 11.0 }\n");
    try expectContains(stored, "[items.\"release\"]\nstart = 2027-03-01\nfinish = 2027-03-30\nend_time = \"12:00\"\n");
}

const plan_type =
    \\[attributes.begin]
    \\type = "date"
    \\[attributes.days]
    \\type = "integer"
    \\[attributes.effort]
    \\type = "integer"
    \\[attributes.rank]
    \\type = "integer"
    \\[attributes.wait]
    \\type = "integer"
    \\[attributes.mode]
    \\[attributes.owner]
    \\list = true
    \\[attributes.account]
    \\[attributes.paid]
    \\
    \\[planning]
    \\start = "begin"
    \\duration = "days"
    \\estimate = "effort"
    \\priority = "rank"
    \\lag = "wait"
    \\mode = "mode"
    \\assignees = "owner"
    \\account = "account"
    \\finish_charge = "paid"
    \\
;

const plan_resources =
    \\[calendar]
    \\holidays = [2027-03-10]
    \\
    \\[cost]
    \\currency = "EUR"
    \\
    \\[people.ann]
    \\share = 0.5
    \\rate = 80
    \\
    \\[people.ben]
    \\absent = [[2027-03-15, 2027-03-16]]
    \\efficiency = 2
    \\
    \\[people.cy]
    \\workdays = ["mon", "tue", "wed", "thu"]
    \\
    \\[teams.web]
    \\members = ["ann", "ben"]
    \\
    \\[accounts.dev]
    \\[accounts.sales]
    \\revenue = true
    \\
;

const plan =
    \\%task[t.all] The release.
    \\
    \\%task[t.a begin=2027-03-01 effort=2 owner=ben part_of=t.all account=dev] Fixed, by effort.
    \\
    \\%task[t.b effort=1 owner=ann|cy follows=t.a wait=1 part_of=t.all] One of two, after a wait.
    \\
    \\%task[t.c days=2 owner=web follows=t.a rank=700 part_of=t.all] A span for a team.
    \\
    \\%task[t.d days=0 mode=late follows=t.b,t.c account=sales paid=1000 part_of=t.all] Paid when done.
    \\
;

/// The lines of the item `id` in a stored schedule, to its `mode`
fn datesOf(stored: []const u8, a: std.mem.Allocator, id: []const u8) ![]const u8 {
    const header = try std.fmt.allocPrint(a, "[items.\"{s}\"]\n", .{id});
    const at = std.mem.find(u8, stored, header) orelse return error.TestNoItem;
    const end = std.mem.findPos(u8, stored, at, "mode = ") orelse stored.len;
    return stored[at..end];
}

test "a plan exported to TaskJuggler and imported again has the same work" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var first = testing.tmpDir(.{});
    defer first.cleanup();
    try write(first.dir, ".skein/config.toml", "[[sources]]\npath = \"plan\"\n\n[schedule]\nstart = 2027-03-01\n");
    try write(first.dir, ".skein/types/task.toml", plan_type);
    try write(first.dir, ".skein/links/follows.toml", "[planning]\nrole = \"follows\"\n");
    try write(first.dir, ".skein/links/part_of.toml", "[planning]\nrole = \"parent\"\n");
    try write(first.dir, ".skein/resources.toml", plan_resources);
    try write(first.dir, "plan/plan.md", plan);
    const before = try schedule(a, first.dir);
    const root = try first.dir.realPathFileAlloc(testing.io, ".", a);
    const tjp = try export_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .tjp });
    try testing.expectEqual(.ok, tjp.status);
    // in the header, where tj3 takes it (#540)
    try expectContains(tjp.text, "  extend task {\n    text Skein \"Skein ID\"\n  }\n}\n");
    try expectContains(tjp.text, "  task t_b \"One of two, after a wait.\" {\n    Skein \"t.b\"\n    effort 8h\n    depends t_all.t_a { gaplength 1d }\n    allocate ann { alternative cy }\n");
    // half time as half days, which come back as hours a week
    try expectContains(tjp.text, "resource ann \"ann\" {\n  rate 640\n  workinghours mon, tue, wed, thu, fri 9:00 - 13:00\n  workinghours sat, sun off\n}\n");

    var second = testing.tmpDir(.{});
    defer second.cleanup();
    try write(second.dir, "plan.tjp", tjp.text);
    _ = try importInto(a, second.dir, "plan.tjp");
    const after = try schedule(a, second.dir);
    for ([_][]const u8{ "t.all", "t.a", "t.b", "t.c", "t.d" }) |id| try testing.expectEqualStrings(try datesOf(before, a, id), try datesOf(after, a, id));
    try expectContains(after, "booked = { \"ben\" = 8.0 }\n");
}

test "import taskjuggler: a file tj3 refuses is not imported, and its errors are listed" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, "bad.tjp", "project p \"P\" 2027-03-01 - 2027-04-01\ntask a \"A\" { priority 2000 }\ntask b \"B\" { allocate nobody }\n");
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    const said = try import_command.run(testing.io, a, .{ .common = .{ .root = root }, .format = .taskjuggler, .paths = &.{"bad.tjp"}, .item_type = "task", .to = "plan" });
    try testing.expectEqual(.misuse, said.status);
    // every error, where tj3 stops at the first
    try expectContains(said.text, "bad.tjp:2: error: 'priority' is from 0 to 1000 (task_priority)\n");
    try expectContains(said.text, "bad.tjp:3: error: there is no resource 'nobody' (resource_id_expected)\n");
    try expectContains(said.text, "has errors, so nothing is imported");
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "plan", .{}));
}
