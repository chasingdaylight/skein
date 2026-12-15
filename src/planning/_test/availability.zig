//! The schedule by people's availability: effort placed where its people
//! have time, in the order of priority and of how contended the work is.

// req: planning.slots, planning.sizes, planning.booking, planning.order, planning.capacity
const std = @import("std");
const testing = std.testing;

const check_command = @import("../../commands/check.zig");
const cli = @import("../../cli.zig");
const load_command = @import("../../commands/load.zig");
const schedule_command = @import("../../commands/schedule.zig");

pub fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

pub fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

const task_type =
    \\[attributes.start]
    \\type = "date"
    \\[attributes.days]
    \\type = "integer"
    \\[attributes.effort]
    \\type = "integer"
    \\[attributes.rank]
    \\type = "integer"
    \\[attributes.urgency]
    \\values = ["low", "normal", "high"]
    \\[attributes.owner]
    \\list = true
    \\
    \\[planning]
    \\start = "start"
    \\duration = "days"
    \\estimate = "effort"
    \\assignees = "owner"
    \\priority = "PRIORITY"
    \\
;

const people =
    \\[calendar]
    \\workdays = ["mon", "tue", "wed", "thu", "fri"]
    \\
    \\[people.ann]
    \\share = 0.5
    \\
    \\[people.ben]
    \\
    \\[people.cy]
    \\share = 0
    \\
;

pub const Run = struct {
    arena: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    root: []const u8 = "",

    /// A plan that starts on Monday 2027-03-01, with `priority` as the
    /// attribute that holds the priority
    pub fn init(self: *Run, plan: []const u8, priority: []const u8, schedule: []const u8) !void {
        self.arena = .init(testing.allocator);
        self.tmp = testing.tmpDir(.{});
        const dir = self.tmp.dir;
        const a = self.arena.allocator();
        try write(dir, ".skein/config.toml", try a.print("[[sources]]\npath = \"plan\"\n\n[schedule]\n{s}\n", .{schedule}));
        try write(dir, ".skein/types/task.toml", try std.mem.replaceOwned(u8, a, task_type, "PRIORITY", priority));
        try write(dir, ".skein/links/follows.toml", "[planning]\nrole = \"follows\"\n");
        try write(dir, ".skein/resources.toml", people);
        try write(dir, "plan/plan.md", plan);
        self.root = try dir.realPathFileAlloc(testing.io, ".", a);
    }

    pub fn deinit(self: *Run) void {
        self.tmp.cleanup();
        self.arena.deinit();
    }

    /// The stored schedule, once `skein schedule` has written it
    pub fn stored(self: *Run) ![]const u8 {
        const said = try schedule_command.run(testing.io, self.arena.allocator(), .{ .common = .{ .root = self.root } });
        try testing.expectEqual(.ok, said.status);
        return self.tmp.dir.readFileAlloc(testing.io, ".skein/schedule.toml", self.arena.allocator(), .limited(1 << 20));
    }

    pub fn check(self: *Run) ![]const u8 {
        return (try check_command.run(self.arena.allocator(), testing.io, .{ .root = self.root })).text;
    }
};

pub const start = "start = 2027-03-01";

test "effort is finished when its people have put it in: half time takes twice as long" {
    var r: Run = undefined;
    // ann works half time: 4 hours a day; 5 days of effort are 40 hours, 10 working days
    try r.init("%task[t.a effort=5 owner=ann] Hers.\n\n%task[t.b follows=t.a effort=1 owner=ben] His, after.\n", "rank", start);
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-12\nend_time = \"13:00\"\nmode = \"float\"\nsource = \"computed\"\nslack = 0\ncritical = true\nhours = 40.0\n");
    try expectContains(out, "booked = { \"ann\" = 40.0 }\n");
    // what follows starts in the slot after it: ann's last half day ends at
    // 13:00, and ben works from then, then on Monday (#472)
    try expectContains(out, "[items.\"t.b\"]\nstart = 2027-03-12\nstart_time = \"13:00\"\nfinish = 2027-03-15\nend_time = \"13:00\"\n");
    try expectContains(try r.check(), "no problems");
    const load = (try load_command.run(testing.io, r.arena.allocator(), .{ .common = .{ .root = r.root } })).text;
    try expectContains(load, "ann\n  2027-W09  2027-03-01    20.0 h of  20.0 h\n  2027-W10  2027-03-08    20.0 h of  20.0 h\n");
}

test "the people of a task work on it together, each for the hours they have" {
    var r: Run = undefined;
    // 4 days are 32 hours: ann 4 and ben 8 a day, so 12, 12 and the last 8
    try r.init("%task[t.a effort=4 owner=ann,ben] Theirs.\n", "rank", start);
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "start = 2027-03-01\nfinish = 2027-03-03\n");
    try expectContains(out, "hours = 32.0\ncriticalness = 0.71\nbooked = { \"ann\" = 12.0, \"ben\" = 20.0 }\n");
}

test "a slot is booked once: the more contended work first, then the order of the plan" {
    var r: Run = undefined;
    // both ask for ben; the larger effort is the more contended and goes first
    try r.init("%task[t.small effort=1 owner=ben] One day.\n\n%task[t.large effort=3 owner=ben] Three.\n\n%task[t.same effort=3 owner=ben] Three too, later in the plan.\n", "rank", start);
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.large\"]\nstart = 2027-03-01\nfinish = 2027-03-03\n");
    try expectContains(out, "[items.\"t.same\"]\nstart = 2027-03-04\nfinish = 2027-03-08\n");
    try expectContains(out, "[items.\"t.small\"]\nstart = 2027-03-09\nfinish = 2027-03-09\n");
    try expectContains(out, "criticalness = ");
}

test "the higher priority goes first: a number, or the place among an attribute's values" {
    var r: Run = undefined;
    try r.init("%task[t.large effort=3 owner=ben] Three.\n\n%task[t.urgent effort=1 owner=ben rank=900] First.\n", "rank", start);
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.urgent\"]\nstart = 2027-03-01\nfinish = 2027-03-01\n");
    try expectContains(out, "[items.\"t.large\"]\nstart = 2027-03-02\nfinish = 2027-03-04\n");

    var named: Run = undefined;
    try named.init("%task[t.large effort=3 owner=ben urgency=low] Three.\n\n%task[t.urgent effort=1 owner=ben urgency=high] First.\n\n%task[t.plain effort=1 owner=ben] Between.\n", "urgency", start);
    defer named.deinit();
    const by_name = try named.stored();
    try expectContains(by_name, "[items.\"t.urgent\"]\nstart = 2027-03-01\n");
    try expectContains(by_name, "[items.\"t.plain\"]\nstart = 2027-03-02\n");
    try expectContains(by_name, "[items.\"t.large\"]\nstart = 2027-03-03\n");
}

test "fixed work is booked first, and a span that does not get its hours is warned of" {
    var r: Run = undefined;
    // ben is taken on the 1st and 2nd; 3 days of effort do not fit in 2;
    // the float work waits for him
    try r.init("%task[t.fixed start=2027-03-01 days=2 effort=3 owner=ben] Too much for two days.\n\n%task[t.float effort=1 owner=ben rank=1000] Urgent, and still after.\n\n%task[t.span start=2027-03-01 days=2 owner=ben] Wants him too.\n", "rank", start);
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.fixed\"]\nstart = 2027-03-01\nfinish = 2027-03-02\nmode = \"fixed\"\nsource = \"written\"\n");
    try expectContains(out, "hours = 16.0\nwanted = 24.0\n");
    try expectContains(out, "[items.\"t.float\"]\nstart = 2027-03-03\nfinish = 2027-03-03\n");
    const said = try r.check();
    try expectContains(said, "t.fixed: its people have 16.0 of the 24.0 hours it asks of them on its dates (ben 16.0)");
    try expectContains(said, "t.span: its people have 0.0 of the 16.0 hours it asks of them on its dates\n");
}

test "work whose people have no time cannot be scheduled; someone not listed has no limit" {
    var r: Run = undefined;
    try r.init("%task[t.never effort=1 owner=cy] Nobody home.\n\n%task[t.zed effort=3 owner=zed] Not among the people.\n\n%task[t.nobody effort=2] Nobody assigned.\n", "rank", start);
    defer r.deinit();
    const out = try r.stored();
    try expectContains(out, "[items.\"t.never\"]\nmode = \"float\"\nsource = \"unscheduled\"\n");
    try expectContains(out, "[items.\"t.zed\"]\nstart = 2027-03-01\nfinish = 2027-03-03\n");
    try expectContains(out, "[items.\"t.nobody\"]\nstart = 2027-03-01\nfinish = 2027-03-02\n");
    try expectContains(try r.check(), "t.never: it cannot be scheduled: its people have no room for its 8.0 hours within 1830 days");
}

test "the slot of the schedule: finer slots give half time its exact hours a day" {
    var r: Run = undefined;
    // 0.8 of 8 hours is 6.4: with half-hour slots 6.5 a day, 32 a week
    try r.init("%task[t.a effort=4 owner=ben] His.\n", "rank", start ++ "\nslot = 30");
    defer r.deinit();
    try write(r.tmp.dir, ".skein/resources.toml", "[calendar]\nworkdays = [\"mon\", \"tue\", \"wed\", \"thu\", \"fri\"]\n[people.ben]\nshare = 0.8\n");
    const out = try r.stored();
    // 6.5 hours on four days are 26, and 6 on Friday make the week's 32
    try expectContains(out, "start = 2027-03-01\nfinish = 2027-03-05\n");

    var bad: Run = undefined;
    try bad.init("%task[t.a effort=1] One.\n", "rank", "slot = 7\nstart = \"soon\"");
    defer bad.deinit();
    const said = try bad.check();
    try expectContains(said, "the minutes of a slot of the schedule: 5, 10, 15, 20, 30 or 60");
    try expectContains(said, "a date, like 2027-03-01: where work with nothing else to place it starts");
}

// req: planning.schedule
test "skein level is gone, and says what took its place" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const parsed = try cli.parse(arena.allocator(), &.{ "level", "--write" });
    try expectContains(parsed.misuse, "level is gone: 'skein schedule' now places work where its people have time");
}

const sized_type =
    \\[attributes.size]
    \\[attributes.span]
    \\[attributes.wait]
    \\[attributes.rank]
    \\type = "integer"
    \\[attributes.owner]
    \\list = true
    \\
    \\[planning]
    \\duration = "span"
    \\estimate = "size"
    \\lag = "wait"
    \\assignees = "owner"
    \\priority = "rank"
    \\
;

// req: planning.amounts
test "amounts with units: effort in hours and minutes, spans in weeks, and what check says of them" {
    var r: Run = undefined;
    // ben has 8 hours a day: 6 for the first task; the second takes his
    // last 2 and 4 of Tuesday; 90 minutes are 2 slots of an hour
    try r.init("%task[t.a size=6h owner=ben] Six hours.\n\n%task[t.b size=6h owner=ben] Six more.\n\n%task[t.c span=1w] A week.\n\n%task[t.d size=90min owner=ben rank=1] Last.\n\n%task[t.e span=2.5d] Two and a half.\n", "rank", start);
    defer r.deinit();
    try write(r.tmp.dir, ".skein/types/task.toml", sized_type);
    const out = try r.stored();
    try expectContains(out, "[items.\"t.a\"]\nstart = 2027-03-01\nfinish = 2027-03-01\nend_time = \"15:00\"\nmode = \"float\"\nsource = \"computed\"\nslack = 4\ncritical = false\nhours = 6.0\n");
    try expectContains(out, "[items.\"t.b\"]\nstart = 2027-03-01\nstart_time = \"15:00\"\nfinish = 2027-03-02\nend_time = \"13:00\"\n");
    try expectContains(out, "[items.\"t.c\"]\nstart = 2027-03-01\nfinish = 2027-03-05\n");
    try expectContains(out, "[items.\"t.d\"]\nstart = 2027-03-02\nstart_time = \"13:00\"\nfinish = 2027-03-02\nend_time = \"15:00\"\nmode = \"float\"\nsource = \"computed\"\nslack = 3\ncritical = false\nhours = 2.0\n");
    try expectContains(out, "[items.\"t.e\"]\nstart = 2027-03-01\nfinish = 2027-03-03\n");
    const said = try r.check();
    try expectContains(said, "t.d: its estimate of 90min is counted as 2 slots of 60 minutes ([schedule] slot)");
    // a float span is in slots: two and a half days are 20 of them
    try testing.expect(std.mem.find(u8, said, "t.e:") == null);
    try expectContains(said, "no problems, 1 warning");

    // what is no amount is a problem, and so is a role on an attribute of another kind
    var bad: Run = undefined;
    try bad.init("%task[t.f size=soon wait=-1] When?\n", "rank", start);
    defer bad.deinit();
    try write(bad.tmp.dir, ".skein/types/task.toml", sized_type ++ "\n[attributes.sure]\ntype = \"boolean\"\n");
    const problems = try bad.check();
    try expectContains(problems, "t.f: estimate: 'soon' is no amount of time: a number of days, or a number with a unit: 30min, 6h, 2.5d, 1w");
    // a negative lag is a lead (#461)
    try testing.expect(std.mem.find(u8, problems, "t.f: lag:") == null);
    try write(bad.tmp.dir, ".skein/types/task.toml", try std.mem.replaceOwned(u8, bad.arena.allocator(), sized_type ++ "\n[attributes.sure]\ntype = \"boolean\"\n", "estimate = \"size\"", "estimate = \"sure\""));
    try expectContains(try bad.check(), "the attribute 'sure' must be of type \"integer\" for estimate, or \"string\" for amounts with units");
}
