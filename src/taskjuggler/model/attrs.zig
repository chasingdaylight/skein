//! Attributes as tj3 keeps them (#471; the fifth reading on #457, questions
//! 2 and 3): copied from the parent or the top level when a property is
//! declared; a scenario's value copied at once to every scenario below it,
//! in place of what they had; a value given again warned of, a list's
//! added to.

const std = @import("std");

const Context = @import("../grammar/Context.zig");
const Keyword = @import("../grammar/Keyword.zig");
const Tree = @import("../grammar/Tree.zig");
const Builder = @import("Builder.zig");
const Property = @import("Property.zig");

const Error = Builder.Error;

/// tj3 gives these again silently, the last winning
const silent = [_][]const u8{ "start", "end", "scheduling", "projectid", "shifts", "workinghours" };

/// Copies to the property `i` what it inherits from `from`, its parent or the top level
pub fn inherit(b: *Builder, i: u32, from: *const Property, how: enum { parent, global }) Error!void {
    for (from.attrs.items) |a| {
        const p = b.plan.get(i);
        const target = b.findAttr(p, a.keyword.word) orelse continue;
        if (if (how == .parent) !target.parent else !target.global) continue;
        if (target.scenario and a.scenario == null) {
            // a value the same in every scenario, as the top level's `rate`, for each
            for (0..b.plan.scenarios.items.len) |s| try p.attrs.append(b.arena, .{ .keyword = target.keyword, .scenario = @intCast(s), .nodes = a.nodes, .inherited = true });
            continue;
        }
        if (!target.scenario and (if (a.scenario) |s| s != 0 else false)) continue;
        try p.attrs.append(b.arena, .{ .keyword = target.keyword, .scenario = if (target.scenario) a.scenario else null, .nodes = a.nodes, .inherited = true });
    }
}

/// The attribute `n` written for `p`
pub fn set(b: *Builder, p: *Property, n: *const Tree.Node) Error!void {
    const at = b.findAttr(p, n.keyword.word) orelse Context.Attr{ .keyword = n.keyword };
    const kw = at.keyword;
    if (!at.scenario) {
        const a = p.slot(kw, null) orelse return p.attrs.append(b.arena, .{ .keyword = kw, .scenario = null, .nodes = try one(b, n) });
        if (kw.list) {
            a.nodes = try std.mem.concat(b.arena, *const Tree.Node, &.{ a.nodes, &.{n} });
        } else {
            if (!a.inherited) try overwritten(b, kw, n);
            a.* = .{ .keyword = kw, .scenario = null, .nodes = try one(b, n) };
        }
        return;
    }
    const s = if (n.scenario) |t| b.plan.scenario(t.text) orelse 0 else 0;
    const nodes = if (kw.list) blk: {
        const before = if (p.slot(kw, s)) |a| a.nodes else &.{};
        break :blk try std.mem.concat(b.arena, *const Tree.Node, &.{ before, &.{n} });
    } else try one(b, n);
    var written = false;
    for (0..b.plan.scenarios.items.len) |x| {
        const t: u32 = @intCast(x);
        if (!b.plan.derives(t, s)) continue;
        const new: Property.Attr = .{ .keyword = kw, .scenario = t, .nodes = nodes, .inherited = t != s };
        if (p.slot(kw, t)) |a| {
            if (!a.inherited) written = true;
            a.* = new;
        } else try p.attrs.append(b.arena, new);
    }
    if (written and !kw.list) try overwritten(b, kw, n);
}

fn one(b: *Builder, n: *const Tree.Node) Error![]const *const Tree.Node {
    return b.arena.dupe(*const Tree.Node, &.{n});
}

fn overwritten(b: *Builder, kw: *const Keyword, n: *const Tree.Node) Error!void {
    for (silent) |w| if (std.mem.eql(u8, w, kw.word)) return;
    try b.report(.warning, "attr_overwrite", n.token, "'{s}' is given again; this value replaces the one before", .{kw.word});
}

/// `purge [scenario:] attribute`: the attribute back to none, in the scenario and those below it
pub fn purge(b: *Builder, p: *Property, n: *const Tree.Node) Error!void {
    const word = n.values[1].token;
    const at = b.findAttr(p, word.text) orelse return b.report(.@"error", "purge_unknown_id", word, "there is no attribute '{s}' here", .{word.text});
    var scenario: ?u32 = null;
    if (n.values[0] == .group) {
        if (!at.scenario) return b.report(.@"error", "purge_non_sc_spec_attr", word, "'{s}' is the same in every scenario", .{word.text});
        scenario = b.plan.scenario(n.values[0].group[0].token.text) orelse 0;
    } else if (at.scenario) scenario = 0;
    var k: usize = 0;
    while (k < p.attrs.items.len) {
        const a = p.attrs.items[k];
        const hit = a.keyword == at.keyword and (if (scenario) |had| (if (a.scenario) |s| b.plan.derives(s, had) else true) else true);
        if (hit) _ = p.attrs.orderedRemove(k) else k += 1;
    }
}
