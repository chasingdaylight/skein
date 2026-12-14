//! The plan built from the parser's tree as tj3 builds it (#471; the fifth
//! reading on #457).

// req: planning.tj.language
// cspell:ignore undecl

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;

const Parser = @import("../../grammar/Parser.zig");
const Plan = @import("../Plan.zig");
const build = @import("../build.zig");

const files = [_][2][]const u8{
    .{ "sub.tji", "task s \"S\"\nresource r2 \"R2\"\n" },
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
fn valueOf(plan: *Plan, kind: @import("../Property.zig").Kind, full_id: []const u8, name: []const u8, scenario: ?u32) ?[]const u8 {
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
    );
    try testing.expect(plan.find(.task, "_Task_1") != null);
    try testing.expect(plan.find(.task, "_Task_1._Task_2") != null);
    try testing.expect(plan.find(.task, "c.a") != null);
    try testing.expect(plan.find(.report, "report0.x") != null);
    try testing.expect(plan.find(.report, "report2") != null);
    try testing.expectEqualStrings("task_exists@3 resource_exists@5 ", try messages(a, plan));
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
    try testing.expectEqualStrings("5", valueOf(plan, .task, "t", "effort", 1).?);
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
    try testing.expectEqualStrings("200", valueOf(plan, .resource, "r", "rate.resource", 0).?);
    try testing.expectEqualStrings("100", valueOf(plan, .resource, "u", "rate.resource", 0).?);
    try testing.expectEqualStrings("200", valueOf(plan, .resource, "v", "rate.resource", 0).?);
    try testing.expect(plan.get(plan.find(.resource, "u").?).value("rate.resource", 0).?.inherited);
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
    const t = plan.get(plan.find(.task, "t").?);
    try testing.expectEqual(@as(usize, 2), t.value("flags.task", 0).?.nodes.len);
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
    try testing.expectEqualStrings("2", valueOf(plan, .task, "top.s", "effort", 0).?);
    try testing.expectEqual(plan.find(.resource, "staff"), plan.get(plan.find(.resource, "r2").?).parent);
    try testing.expectEqual(plan.find(.task, "top.s").?, plan.get(plan.find(.task, "other").?).adopted.items[0]);
    try testing.expectEqualStrings("resource_id_expected@6 adopt_self@7 ", try messages(a, plan));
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
