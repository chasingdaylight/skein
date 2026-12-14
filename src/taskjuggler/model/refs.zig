//! What tj3 checks of an attribute when it reads it (#471; the fifth reading
//! on #457, questions 6, 8 and 11): the resources, tasks, accounts, shifts
//! and flags it names exist already, and numbers are in their range.
//! `responsible`, `managers` and dependencies may name what comes later;
//! they are settled when the plan is scheduled. Amounts and dates against
//! the slot, as the sixth reading found: effort, length and gaplength to
//! at least one slot, a gapduration to whole ones, dates on the grid; the
//! slot no larger than the time zone allows.

// cspell:ignore undecl

const std = @import("std");

const Token = @import("../Token.zig");
const Tree = @import("../grammar/Tree.zig");
const Builder = @import("Builder.zig");
const Property = @import("Property.zig");
const chargeset = @import("chargeset.zig");
const values = @import("../values.zig");
const zones = @import("../zones.zig");

const Error = Builder.Error;

/// Checks the attribute `n` written for the property `i`
pub fn check(b: *Builder, i: ?u32, n: *const Tree.Node) Error!void {
    const name = n.keyword.name();
    const eql = std.mem.eql;
    for (n.values) |v| try aligned(b, v);
    if (eql(u8, name, "effort")) {
        try someSlot(b, n, n.values[0], "effort_zero");
    } else if (eql(u8, name, "length")) {
        try someSlot(b, n, n.values[0], "working_duration_too_small");
    } else if (eql(u8, name, "depends") or eql(u8, name, "precedes")) {
        for (n.values[0].list) |item| if (item.group[1] == .block) for (item.group[1].block) |*x| {
            if (eql(u8, x.keyword.word, "gaplength")) try someSlot(b, x, x.values[0], "working_duration_too_small");
            if (eql(u8, x.keyword.word, "gapduration")) try wholeSlots(b, x);
            if (x.values.len > 0) if (values.amount(x.values[0])) |a| if (a.number < 0) {
                try b.report(.warning, "skein_lead", x.token, "a negative {s} is a lead, Skein's extension: tj3 cannot read this file", .{x.keyword.word});
            };
        };
    } else if (eql(u8, name, "allocate")) {
        for (n.values[0].list) |item| {
            try resource(b, item.group[0].token);
            if (item.group[1] == .block) for (item.group[1].block) |*x| {
                if (eql(u8, x.keyword.word, "alternative")) for (x.values[0].list) |alt| try resource(b, alt.group[0].token);
                if (eql(u8, x.keyword.word, "shift") or eql(u8, x.keyword.word, "shifts")) try shifts(b, x);
            };
        }
    } else if (eql(u8, name, "booking.task")) {
        try resource(b, n.values[0].token);
    } else if (eql(u8, name, "booking.resource")) {
        const t = n.values[0].token;
        if (try b.ref(.task, t) == null) try b.report(.@"error", "unknown_task", t, "there is no task '{s}'", .{t.text});
    } else if (eql(u8, name, "chargeset")) {
        try chargeset.check(b, i.?, n);
    } else if (eql(u8, name, "shift.task") or eql(u8, name, "shifts.task") or eql(u8, name, "shift.resource") or eql(u8, name, "shifts.resource")) {
        try container(b, i.?, n);
        try shifts(b, n);
    } else if (std.mem.startsWith(u8, name, "flags.")) {
        for (n.values[0].list) |item| {
            const f = item.group[0].token;
            if (!b.plan.hasFlag(f.text)) try b.report(.@"error", "undecl_flag", f, "the flag '{s}' is not declared with flags", .{f.text});
        }
    } else if (eql(u8, name, "flags")) {
        for (n.values[0].list) |item| try b.plan.flags.append(b.arena, item.group[0].token.text);
    } else if (eql(u8, name, "complete")) {
        try range(b, n, "task_complete", 100);
    } else if (eql(u8, name, "priority")) {
        try range(b, n, "task_priority", 1000);
    } else if (eql(u8, name, "timingresolution")) {
        const t = n.values[0].token;
        const ok = for ([_]i64{ 5, 10, 15, 20, 30, 60 }) |r| {
            if (t.value.integer == r) break true;
        } else false;
        if (!ok) try b.report(.@"error", "bad_timing_res", t, "the timing resolution is 5, 10, 15, 20, 30 or 60 minutes", .{});
        const most = zones.largestSlot(timezone(b));
        if (ok and t.value.integer > most) try b.report(.@"error", "too_large_timing_res", t, "the timing resolution is at most {d} minutes in the time zone {s}", .{ most, timezone(b).? });
    }
}

fn resource(b: *Builder, t: Token) Error!void {
    if (try b.ref(.resource, t) == null) try b.report(.@"error", "resource_id_expected", t, "there is no resource '{s}'{s}", .{ try b.prefixed(.resource, t.text), b.whyNot(.resource) });
}

fn shifts(b: *Builder, n: *const Tree.Node) Error!void {
    const items: []const Tree.Value = switch (n.values[0]) {
        .list => |l| l,
        else => n.values[0..1],
    };
    for (items) |item| {
        const t = switch (item) {
            .group => |g| g[0].token,
            .token => |t| t,
            else => continue,
        };
        if (b.plan.find(.shift, t.text)) |x| try b.use(t, x) else try b.report(.@"error", "shift_id_expected", t, "there is no shift '{s}'", .{t.text});
    }
}

/// The resources `responsible` and `managers` name, which may be declared
/// after them, recorded once the plan is read
pub fn later(b: *Builder) Error!void {
    for (b.plan.properties.items) |*p| for (p.attrs.items) |a| {
        if (a.inherited) continue;
        const word = a.keyword.word;
        if (!std.mem.eql(u8, word, "responsible") and !std.mem.eql(u8, word, "managers")) continue;
        for (a.nodes) |n| if (n.values[0] == .list) for (n.values[0].list) |item| {
            const t = switch (item) {
                .group => |g| g[0].token,
                .token => |t| t,
                else => continue,
            };
            if (b.plan.find(.resource, t.text)) |x| try b.use(t, x);
        };
    };
}

/// tj3 refuses some attributes once a property has children
pub fn container(b: *Builder, i: u32, n: *const Tree.Node) Error!void {
    if (b.plan.get(i).children.items.len > 0)
        try b.report(.@"error", "container_attribute", n.token, "'{s}' is not given to a property with properties under it", .{n.keyword.word});
}

/// The plan's slot in minutes, `timingresolution` as read so far, else
/// the largest the time zone allows
fn resolution(b: *Builder) i64 {
    const default = zones.largestSlot(timezone(b));
    const v = b.plan.global.value("timingresolution", 0) orelse return default;
    const t = v.nodes[v.nodes.len - 1].values[0].token;
    return if (t.value == .integer) t.value.integer else default;
}

/// The project's `timezone` as read so far
fn timezone(b: *Builder) ?[]const u8 {
    const v = b.plan.global.value("timezone", 0) orelse return null;
    return v.nodes[v.nodes.len - 1].values[0].token.text;
}

/// The hours of a day of working time, `dailyworkinghours` as read so far
fn hoursADay(b: *Builder) f64 {
    const v = b.plan.global.value("dailyworkinghours", 0) orelse return 8;
    return values.number(v.nodes[v.nodes.len - 1].values[0]) orelse 8;
}

/// tj3 refuses an amount of working time that rounds to no slot
fn someSlot(b: *Builder, n: *const Tree.Node, v: Tree.Value, id: []const u8) Error!void {
    const a = values.amount(v) orelse return;
    const hours = @abs(values.hoursOf(v, hoursADay(b)) orelse if (a.number == 0) 0 else return);
    const res = resolution(b);
    if (@round(hours * 60 / @as(f64, @floatFromInt(res))) < 1) try b.report(.@"error", id, n.token, "the {s} comes to no slot of {d} minutes", .{ n.keyword.word, res });
}

/// tj3 refuses a gapduration of none, and one of part of a slot
fn wholeSlots(b: *Builder, n: *const Tree.Node) Error!void {
    const a = values.amount(n.values[0]) orelse return;
    const minutes: f64 = (values.hoursOf(n.values[0], 24) orelse return) * 60;
    const res: f64 = @floatFromInt(resolution(b));
    if (a.number == 0) {
        try b.report(.@"error", "zero_duration", n.token, "a gapduration is more than none", .{});
    } else if (@abs(minutes / res - @round(minutes / res)) > 1e-9) try b.report(.@"error", "iv_duration_not_aligned", n.token, "the gapduration is not a whole number of slots of {d} minutes", .{res});
}

/// tj3 refuses a date that is not at the start of a slot
fn aligned(b: *Builder, v: Tree.Value) Error!void {
    switch (v) {
        .token => |t| if (t.value == .date) {
            const d = t.value.date;
            const minute = @as(i64, d.hour) * 60 + d.minute - (d.zone orelse 0);
            const res = resolution(b);
            if (d.second != 0 or @mod(minute, res) != 0) try b.report(.@"error", "misaligned_date", t, "{s} is not at the start of a slot of {d} minutes", .{ t.text, res });
        },
        .group, .list => |g| for (g) |x| try aligned(b, x),
        else => {},
    }
}

fn range(b: *Builder, n: *const Tree.Node, id: []const u8, most: f64) Error!void {
    const t = n.values[0].token;
    const v: f64 = switch (t.value) {
        .integer => |x| @floatFromInt(x),
        .float => |x| x,
        else => return,
    };
    if (v < 0 or v > most) try b.report(.@"error", id, t, "'{s}' is from 0 to {d}", .{ n.keyword.word, most });
}
