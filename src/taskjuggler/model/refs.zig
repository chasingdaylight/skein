//! What tj3 checks of an attribute when it reads it (#471; the fifth reading
//! on #457, questions 6, 8 and 11): the resources, tasks, accounts, shifts
//! and flags it names exist already, and numbers are in their range.
//! `responsible`, `managers` and dependencies may name what comes later;
//! they are settled when the plan is scheduled.

// cspell:ignore undecl

const std = @import("std");

const Token = @import("../Token.zig");
const Tree = @import("../grammar/Tree.zig");
const Builder = @import("Builder.zig");
const Property = @import("Property.zig");
const chargeset = @import("chargeset.zig");

const Error = Builder.Error;

/// Checks the attribute `n` written for the property `i`
pub fn check(b: *Builder, i: ?u32, n: *const Tree.Node) Error!void {
    const name = n.keyword.name();
    const eql = std.mem.eql;
    if (eql(u8, name, "allocate")) {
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
        if (try b.task(t.text) == null) try b.report(.@"error", "unknown_task", t, "there is no task '{s}'", .{t.text});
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
    }
}

fn resource(b: *Builder, t: Token) Error!void {
    if (b.plan.find(.resource, t.text) == null) try b.report(.@"error", "resource_id_expected", t, "there is no resource '{s}'", .{t.text});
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
        if (b.plan.find(.shift, t.text) == null) try b.report(.@"error", "shift_id_expected", t, "there is no shift '{s}'", .{t.text});
    }
}

/// tj3 refuses some attributes once a property has children
pub fn container(b: *Builder, i: u32, n: *const Tree.Node) Error!void {
    if (b.plan.get(i).children.items.len > 0)
        try b.report(.@"error", "container_attribute", n.token, "'{s}' is not given to a property with properties under it", .{n.keyword.word});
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
