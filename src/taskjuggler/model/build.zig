//! The plan made from the parser's tree as tj3 makes it (#471; the second
//! and the fifth readings on #457): properties declared with their IDs,
//! made up where none is written, refused when one is taken; their blocks
//! read; included files under the parents their prefixes give.

// cspell:ignore icalreport nikureport

const std = @import("std");
const Allocator = std.mem.Allocator;

const Context = @import("../grammar/Context.zig");
const Parser = @import("../grammar/Parser.zig");
const Tree = @import("../grammar/Tree.zig");
const Builder = @import("Builder.zig");
const Plan = @import("Plan.zig");
const Property = @import("Property.zig");
const attrs = @import("attrs.zig");
const refs = @import("refs.zig");
const task_checks = @import("task_checks.zig");
const Token = @import("../Token.zig");

const Error = Builder.Error;

pub fn build(arena: Allocator, parsed: Parser.Parsed) Error!*Plan {
    const plan = try arena.create(Plan);
    plan.* = .{ .global = .{ .kind = .project, .context = .properties, .id = "", .full_id = "", .name = "", .token = undefined } };
    try plan.messages.appendSlice(arena, parsed.messages);
    var b: Builder = .{ .arena = arena, .plan = plan, .extensions = parsed.extensions };
    for (parsed.nodes) |*n| try top(&b, n);
    try task_checks.check(&b);
    try refs.later(&b);
    plan.extensions = parsed.extensions;
    return plan;
}

fn top(b: *Builder, n: *const Tree.Node) Error!void {
    const name = n.keyword.name();
    const eql = std.mem.eql;
    if (eql(u8, name, "project")) {
        b.plan.header = n;
        b.plan.global.token = n.token;
        const body = n.values[n.values.len - 1];
        if (body == .block) for (body.block) |*x| try headerAttr(b, x, null);
        if (b.plan.scenarios.items.len == 0) try b.plan.scenarios.append(b.arena, .{ .id = "plan", .name = "Plan Scenario" });
        return;
    }
    if (kindOf(name)) |k| {
        _ = try property(b, k.kind, k.context, n, b.prefix[@backingInt(k.kind)]);
        return;
    }
    if (eql(u8, name, "include.properties")) return include(b, n);
    if (eql(u8, name, "supplement")) return supplement(b, n);
    if (eql(u8, name, "journalentry")) return b.plan.journal.append(b.arena, .{ .node = n, .property = null });
    // `extend` here only as Skein's exports before #540 wrote it
    if (isOther(name) or eql(u8, name, "extend")) return b.plan.others.append(b.arena, n);
    try refs.check(b, null, n);
    try attrs.set(b, &b.plan.global, n);
}

/// The project header's attributes; its scenarios, nested in each other
fn headerAttr(b: *Builder, n: *const Tree.Node, parent: ?u32) Error!void {
    const name = n.keyword.name();
    if (std.mem.eql(u8, name, "scenario")) {
        const id = n.values[0].token;
        if (b.plan.scenario(id.text) != null) return b.report(.@"error", "scenario_exists", id, "the scenario '{s}' is declared already", .{id.text});
        const i: u32 = @intCast(b.plan.scenarios.items.len);
        var active = if (parent) |p| b.plan.scenarios.items[p].active else true;
        if (n.values[2] == .block) for (n.values[2].block) |x| {
            const word = x.keyword.word;
            if (std.mem.eql(u8, word, "active")) active = std.mem.eql(u8, x.values[0].token.text, "yes");
            if (std.mem.eql(u8, word, "disabled")) active = false;
            if (std.mem.eql(u8, word, "enabled")) active = true;
        };
        try b.plan.scenarios.append(b.arena, .{ .id = id.text, .name = n.values[1].token.text, .parent = parent, .token = n.token, .active = active });
        if (n.values[2] == .block) for (n.values[2].block) |*x| {
            if (std.mem.eql(u8, x.keyword.word, "scenario")) try headerAttr(b, x, i);
        };
        return;
    }
    if (std.mem.eql(u8, name, "include.project")) {
        if (n.values[1] == .block) for (n.values[1].block) |*x| try headerAttr(b, x, parent);
        return;
    }
    if (std.mem.eql(u8, name, "extend")) return b.plan.others.append(b.arena, n);
    if (std.mem.eql(u8, name, "journalentry")) return b.plan.journal.append(b.arena, .{ .node = n, .property = null });
    try refs.check(b, null, n);
    try attrs.set(b, &b.plan.global, n);
}

const KindOf = struct { kind: Property.Kind, context: Context.Name };

fn kindOf(name: []const u8) ?KindOf {
    const table = [_]struct { []const u8, KindOf }{
        .{ "task", .{ .kind = .task, .context = .task } },
        .{ "resource", .{ .kind = .resource, .context = .resource } },
        .{ "account", .{ .kind = .account, .context = .account } },
        .{ "shift", .{ .kind = .shift, .context = .shift } },
        .{ "accountreport", .{ .kind = .report, .context = .report } },
        .{ "resourcereport", .{ .kind = .report, .context = .report } },
        .{ "taskreport", .{ .kind = .report, .context = .report } },
        .{ "textreport", .{ .kind = .report, .context = .report } },
        .{ "tracereport", .{ .kind = .report, .context = .report } },
        .{ "export", .{ .kind = .report, .context = .@"export" } },
        .{ "icalreport", .{ .kind = .report, .context = .icalreport } },
        .{ "nikureport", .{ .kind = .report, .context = .nikureport } },
        .{ "statussheetreport", .{ .kind = .report, .context = .sheetreport } },
        .{ "timesheetreport", .{ .kind = .report, .context = .sheetreport } },
        .{ "tagfile", .{ .kind = .report, .context = .tagfile } },
    };
    for (table) |t| if (std.mem.eql(u8, t[0], name)) return t[1];
    return null;
}

/// Kept as written, belonging to no property
fn isOther(name: []const u8) bool {
    const others = [_][]const u8{ "macro", "include.macro", "navigator", "timesheet", "statussheet" };
    for (others) |o| if (std.mem.eql(u8, o, name)) return true;
    return false;
}

/// The file an include names, under the parents its prefixes give, for
/// that file only: each named under the enclosing file's prefix, and the
/// enclosing file's where the include sets none (the sixth reading)
fn include(b: *Builder, n: *const Tree.Node) Error!void {
    const saved = b.prefix;
    defer b.prefix = saved;
    var set = b.prefix;
    if (n.values[1] == .block) for (n.values[1].block) |x| {
        const kind: Property.Kind = switch (x.keyword.word[0]) {
            'a' => .account,
            't' => .task,
            else => if (x.keyword.word[2] == 'p') .report else .resource,
        };
        const id = x.values[0].token;
        const full = try b.underPrefix(kind, id);
        const found = b.plan.find(kind, full) orelse {
            try b.report(.@"error", unknown(kind), id, "there is no {t} '{s}' to put the included file's under", .{ kind, full });
            continue;
        };
        try b.use(id, found);
        set[@backingInt(kind)] = found;
        if (kind == .resource or kind == .account) try b.report(.warning, "skein_prefix_breaks_references", x.token, "tj3 puts '{s}' before every {t} the included file names, and {t} IDs are not nested, so none of those references finds its {t}", .{ full, kind, kind, kind });
    };
    b.prefix = set;
    if (n.values[2] == .block) for (n.values[2].block) |*x| try top(b, x);
}

/// tj3's message for a reference to a property of `kind` that does not exist
fn unknown(kind: Property.Kind) []const u8 {
    return switch (kind) {
        .account => "unknown_account",
        .report => "report_id_expected",
        .resource => "resource_id_expected",
        .shift => "shift_id_expected",
        .task, .project => "unknown_task",
    };
}

/// Declares a property, inherits what it inherits, then reads its block; null when its ID is taken
fn property(b: *Builder, kind: Property.Kind, context: Context.Name, n: *const Tree.Node, parent: ?u32) Error!?u32 {
    const k = @backingInt(kind);
    b.counts[k] += 1;
    const written: ?Token = switch (n.values[0]) {
        .group => |g| g[0].token,
        else => null,
    };
    // a report's, from 1 over every report, those with IDs too (the sixth reading)
    const id = if (written) |t| t.text else if (kind == .report)
        try b.arena.print("report{d}", .{b.counts[k]})
    else
        try b.arena.print("_{s}_{d}", .{ capitalized(kind), b.counts[k] });
    const nested = if (kind == .task or kind == .report) parent else null;
    const full_id = if (nested) |up| try b.arena.print("{s}.{s}", .{ b.plan.get(up).full_id, id }) else id;
    if (b.plan.find(kind, full_id) != null) {
        // tj3 does not check a report's made-up ID against those given
        if (written == null and kind == .report) {
            try b.report(.warning, "skein_report_id_taken", n.token, "the report's made-up ID '{s}' is that of a report written before it; tj3 gives both that ID", .{full_id});
        } else {
            try b.report(.@"error", try b.arena.print("{t}_exists", .{kind}), written orelse n.token, "the {t} '{s}' is declared already", .{ kind, full_id });
            return null;
        }
    }
    const i: u32 = @intCast(b.plan.properties.items.len);
    try b.plan.properties.append(b.arena, .{ .kind = kind, .context = context, .id = id, .full_id = full_id, .name = n.values[1].token.text, .token = n.token, .node = n, .parent = parent });
    if (parent) |pi| {
        try b.plan.get(pi).children.append(b.arena, i);
        try attrs.inherit(b, i, b.plan.get(pi), .parent);
    } else try attrs.inherit(b, i, &b.plan.global, .global);
    const body = n.values[n.values.len - 1];
    if (body == .block) for (body.block) |*x| try inside(b, i, x);
    return i;
}

fn capitalized(kind: Property.Kind) []const u8 {
    return switch (kind) {
        .task => "Task",
        .resource => "Resource",
        .account => "Account",
        .shift => "Shift",
        .report, .project => unreachable,
    };
}

/// What is written in the block of the property `i`
fn inside(b: *Builder, i: u32, n: *const Tree.Node) Error!void {
    const name = n.keyword.name();
    const eql = std.mem.eql;
    if (kindOf(name)) |k| {
        _ = try property(b, k.kind, k.context, n, i);
        return;
    }
    if (eql(u8, name, "supplement.task")) {
        const id = n.values[1].token;
        const full = try b.arena.print("{s}.{s}", .{ b.plan.get(i).full_id, id.text });
        const t = b.plan.find(.task, full) orelse return b.report(.@"error", "unknown_task", id, "there is no task '{s}'", .{full});
        try b.use(id, t);
        if (n.values[2] == .block) for (n.values[2].block) |*x| try inside(b, t, x);
        return;
    }
    if (eql(u8, name, "supplement.resource")) {
        const id = n.values[0].token;
        const r = try b.ref(.resource, id) orelse return b.report(.@"error", "resource_id_expected", id, "there is no resource '{s}'{s}", .{ try b.prefixed(.resource, id.text), b.whyNot(.resource) });
        try b.report(.warning, "skein_supplement_resource", id, "tj3 fails on a supplement inside a resource; Skein adds the block to '{s}'", .{id.text});
        if (n.values[1] == .block) for (n.values[1].block) |*x| try inside(b, r, x);
        return;
    }
    if (eql(u8, name, "adopt.task")) return adopt(b, i, n);
    if (eql(u8, name, "purge")) return attrs.purge(b, b.plan.get(i), n);
    if (eql(u8, name, "journalentry")) return b.plan.journal.append(b.arena, .{ .node = n, .property = i });
    try refs.check(b, i, n);
    try attrs.set(b, b.plan.get(i), n);
}

/// `supplement account|report|resource|task ID { ... }` at the top level
fn supplement(b: *Builder, n: *const Tree.Node) Error!void {
    const g = n.values[0].group;
    const id = g[1].token;
    const kind: Property.Kind = switch (g[0].token.text[0]) {
        'a' => .account,
        't' => .task,
        else => if (g[0].token.text.len == 6) .report else .resource,
    };
    const i = try b.ref(kind, id) orelse return b.report(.@"error", unknown(kind), id, "there is no {t} '{s}'{s}", .{ kind, try b.prefixed(kind, id.text), b.whyNot(kind) });
    if (g[2] == .block) for (g[2].block) |*x| try inside(b, i, x);
}

/// `adopt`: tasks of another tree made step-children, inheriting nothing
fn adopt(b: *Builder, i: u32, n: *const Tree.Node) Error!void {
    for (n.values[0].list) |item| {
        const t = item.group[0].token;
        const a = try b.ref(.task, t) orelse {
            try b.report(.@"error", "unknown_abs_task", t, "there is no task '{s}'", .{t.text});
            continue;
        };
        if (a == i) {
            try b.report(.@"error", "adopt_self", t, "a task does not adopt itself", .{});
        } else if (b.plan.root(a) == b.plan.root(i)) {
            try b.report(.@"error", "adopt_duplicate_child", t, "'{s}' is in this task's tree already", .{t.text});
        } else try b.plan.get(i).adopted.append(b.arena, a);
    }
}

test {
    _ = @import("_test/build.zig");
}
