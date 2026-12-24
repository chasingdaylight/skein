//! The plan built from the parser's tree as tj3 builds it (#471; the fifth
//! reading on #457).

// req: planning.tj.language, planning.tj.checks
// cspell:ignore undecl

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;

const Parser = @import("../../grammar/Parser.zig");
const Plan = @import("../Plan.zig");
const build = @import("../build.zig");
const Property = @import("../Property.zig");

const files = [_][2][]const u8{
    .{ "sub.tji", "task s \"S\"\nresource r2 \"R2\"\n" },
    .{ "outer.tji", "task mid \"Mid\"\ninclude \"inner.tji\" { taskprefix mid }\n" },
    .{ "inner.tji", "task deep \"Deep\"\n" },
    .{ "uses.tji", "task u \"U\" { allocate r2 }\n" },
};

fn read(_: ?*anyopaque, _: Allocator, _: []const u8, name: []const u8) Parser.Error!?Parser.Loader.Loaded {
    for (files) |f| if (std.mem.eql(u8, f[0], name)) return .{ .path = f[0], .text = f[1] };
    return null;
}

fn planOf(a: Allocator, text: []const u8) !*Plan {
    return build.build(a, try Parser.parse(a, "p.tjp", text, .{ .loader = .{ .read = read } }));
}

/// The messages as `id@line`, joined
fn messages(a: Allocator, plan: *const Plan) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (plan.messages.items) |m| try out.print(a, "{s}@{d} ", .{ m.id, m.at.line });
    return out.items;
}

/// The text of the first token of `name`'s value for `scenario` in the property `full_id`
fn valueOf(plan: *Plan, kind: Property.Kind, full_id: []const u8, name: []const u8, scenario: ?u32) ?[]const u8 {
    const p = plan.get(plan.find(kind, full_id) orelse return null);
    const a = p.value(name, scenario) orelse return null;
    const v = a.nodes[a.nodes.len - 1].values[0];
    return switch (v) {
        .token => |t| t.text,
        .group => |g| g[0].token.text,
        .list => |l| l[0].group[0].token.text,
        else => null,
    };
}

const header =
    \\project p "P" 2027-03-01 +3m { scenario plan "Plan" { scenario late "Late" } }
    \\
;

test "IDs made up, nested, and refused when taken" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a, header ++
        \\task "One" { task "Two" }
        \\task a "A" { task b "B" task b "Again" }
        \\task c "C" { task a "Not taken" }
        \\resource r "R" { resource r "Taken" }
        \\taskreport "R1" { taskreport x "R2" } taskreport "R3"
        \\taskreport report5 "R4" taskreport "R5"
    );
    try testing.expect(plan.find(.task, "_Task_1") != null);
    try testing.expect(plan.find(.task, "_Task_1._Task_2") != null);
    try testing.expect(plan.find(.task, "c.a") != null);
    // made-up report IDs count from 1 over every report, and may repeat one given
    try testing.expect(plan.find(.report, "report1.x") != null);
    try testing.expect(plan.find(.report, "report3") != null);
    try testing.expectEqualStrings("task_exists@3 resource_exists@5 skein_report_id_taken@7 ", try messages(a, plan));
}

test "a scenario's value reaches those below it, in place of theirs, warned of" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a, header ++
        \\task t "T" {
        \\  late:effort 7d
        \\  effort 5d
        \\  priority 300
        \\  flags x
        \\}
        \\flags x, y
    );
    try testing.expectEqualStrings("5", valueOf(plan, .task, "t", "effort", 1) orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("attr_overwrite@4 undecl_flag@6 ", try messages(a, plan));
}

test "inherited when declared: from the parent, from the top level, not later" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a, header ++
        \\resource early "Early"
        \\rate 100
        \\resource r "R" {
        \\  resource u "U"
        \\  rate 200
        \\  resource v "V"
        \\}
    );
    try testing.expectEqual(null, valueOf(plan, .resource, "early", "rate.resource", 0));
    try testing.expectEqualStrings("200", valueOf(plan, .resource, "r", "rate.resource", 0) orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("100", valueOf(plan, .resource, "u", "rate.resource", 0) orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("200", valueOf(plan, .resource, "v", "rate.resource", 0) orelse return error.TestUnexpectedNull);
    try testing.expect((plan.get(plan.find(.resource, "u") orelse return error.TestUnexpectedNull).value("rate.resource", 0) orelse return error.TestUnexpectedNull).inherited);
    try testing.expectEqualStrings("", try messages(a, plan));
}

test "lists added to; purge; references that must exist when read" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a, header ++
        \\flags x, y
        \\resource r "R"
        \\task t "T" {
        \\  flags x
        \\  flags y
        \\  allocate r, s
        \\  depends later
        \\  complete 120
        \\  effort 5d
        \\  purge effort
        \\}
        \\resource s "S"
        \\task later "Later"
    );
    const t = plan.get(plan.find(.task, "t") orelse return error.TestUnexpectedNull);
    try testing.expectEqual(@as(usize, 2), (t.value("flags.task", 0) orelse return error.TestUnexpectedNull).nodes.len);
    try testing.expectEqual(null, t.value("effort", 0));
    try testing.expectEqualStrings("resource_id_expected@7 task_complete@9 ", try messages(a, plan));
}

test "an include's prefixes, supplement, adopt" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a, header ++
        \\task top "Top"
        \\resource staff "Staff"
        \\include "sub.tji" { taskprefix top resourceprefix staff }
        \\supplement task top.s { effort 2d }
        \\supplement resource none { }
        \\task other "Other" { adopt top.s adopt other }
    );
    try testing.expectEqualStrings("2", valueOf(plan, .task, "top.s", "effort", 0) orelse return error.TestUnexpectedNull);
    try testing.expectEqual(plan.find(.resource, "staff"), plan.get(plan.find(.resource, "r2") orelse return error.TestUnexpectedNull).parent);
    try testing.expectEqual(plan.find(.task, "top.s") orelse return error.TestUnexpectedNull, plan.get(plan.find(.task, "other") orelse return error.TestUnexpectedNull).adopted.items[0]);
    try testing.expectEqualStrings("skein_prefix_breaks_references@4 resource_id_expected@6 adopt_self@7 ", try messages(a, plan));
}

test "an include's prefixes: under the enclosing file's, and breaking resource references" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a, header ++
        \\task top "Top"
        \\resource staff "Staff"
        \\resource r2 "R2"
        \\include "outer.tji" { taskprefix top }
        \\include "uses.tji" { resourceprefix staff }
    );
    // the inner file's prefix is under the outer one's
    try testing.expect(plan.find(.task, "top.mid.deep") != null);
    // the resource reference gets the prefix, and so finds nothing
    try testing.expect(plan.find(.task, "u") != null);
    try testing.expectEqualStrings("skein_prefix_breaks_references@6 resource_id_expected@1 ", try messages(a, plan));
    for (plan.messages.items) |m| if (std.mem.eql(u8, m.id, "resource_id_expected")) try testing.expect(std.mem.find(u8, m.text, "'staff.r2'") != null);
}

test "amounts and dates against the slot, as tj3 checks them" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a,
        \\project p "P" 2027-03-01 +3m { timingresolution 30min }
        \\task a "A" { effort 10min }
        \\task b "B" { length 0d }
        \\task c "C" { depends a { gaplength 5min } }
        \\task d "D" { depends a { gapduration 0h } }
        \\task e "E" { depends a { gapduration 45min } }
        \\task f "F" { start 2027-03-01-10:15 }
        \\task g "G" { effort 20min start 2027-03-01-10:30 depends a { gaplength 15min gapduration 1h } }
    );
    try testing.expectEqualStrings("effort_zero@2 working_duration_too_small@3 working_duration_too_small@4 zero_duration@5 iv_duration_not_aligned@6 misaligned_date@7 ", try messages(a, plan));
}
test "chargeset as tj3 checks it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a, header ++
        \\account cost "Cost" { account dev "Dev" account ops "Ops" }
        \\account income "Income" { account sales "Sales" }
        \\account pay "Pay" { aggregate resources }
        \\task t "T" {
        \\  chargeset dev 60%, ops
        \\  chargeset ops
        \\}
        \\task u "U" { chargeset cost }
        \\task v "V" { chargeset dev 50%, sales 50% }
        \\task w "W" { chargeset dev 30%, ops 30% }
        \\task x "X" { chargeset pay }
    );
    try testing.expectEqualStrings("chargeset_master@7 chargeset@9 chargeset@10 chargeset@11 account_bad_aggregate@12 ", try messages(a, plan));
}

test "the task tree as tj3 checks it before scheduling" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a,
        \\project p "P" 2027-03-01 +3m
        \\task c "C" {
        \\  effort 2d milestone
        \\  task x "X" { depends !x }
        \\  task y "Y" { depends c }
        \\  task z "Z" { depends !x, !x }
        \\}
        \\task d "D" { depends c.x }
        \\task m "M" { milestone length 1d start 2027-03-02 end 2027-03-03 }
        \\task q "Q" { depends q.r task r "R" }
    );
    try testing.expectEqualStrings("container_duration@3 container_milestone@3 task_depend_self@4 task_depend_parent@5 task_depend_multi@6 milestone_duration@9 milestone_start_end@9 task_depend_child@10 ", try messages(a, plan));
}

test "a start, an end and a length: too many, unless the task is scheduled or sized by effort" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plan = try planOf(a,
        \\project p "P" 2027-03-01 +3m
        \\task a "A" { start 2027-03-01 end 2027-03-05 length 2d }
        \\task b "B" { start 2027-03-01 end 2027-03-05 effort 2d }
        \\task c "C" { start 2027-03-01 end 2027-03-05 duration 2d scheduled }
    );
    try testing.expectEqualStrings("task_overspecified@2 ", try messages(a, plan));
}
