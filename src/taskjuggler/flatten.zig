//! A plan as tj3 reads it, in one file (#478): macros expanded, included
//! files inlined, written from the parser's nodes, two spaces to a level;
//! comments and layout are not kept. What `skein export tjp` writes for a
//! project with a plan. A file included with a prefix (#582) has its
//! top-level properties put under the prefix's (`supplement task top { ... }`)
//! and each reference the plan read under the prefix written as it was read,
//! in full, so that the file reads as the plan does. A lead, a negative
//! gap (#461), is Skein's alone: it is left out, and listed at the end.

const std = @import("std");

const Plan = @import("model/Plan.zig");
const Token = @import("Token.zig");
const Tree = @import("grammar/Tree.zig");
const write = @import("write.zig");

const Error = std.mem.Allocator.Error;

/// The plan of `nodes` in one file; `prefixed`, the plan's references read
/// under a prefix (`Plan.prefixed`)
pub fn plan(arena: std.mem.Allocator, nodes: []const Tree.Node, prefixed: []const Plan.Prefixed) Error![]const u8 {
    var p: Printer = .{ .arena = arena };
    for (prefixed) |r| try p.full.put(arena, try keyOf(arena, r.token), r.id);
    try p.nodes(nodes, 0);
    if (p.leads.items.len > 0) {
        try p.out.appendSlice(arena, "\n# leads left out, which tj3 cannot read, so it schedules the work after what it depends on:\n");
        for (p.leads.items) |l| try p.out.print(arena, "#   {s}\n", .{l});
    }
    return p.out.items;
}

/// The kinds a prefix puts properties under, as `supplement` names them
const Kind = enum { task, resource, account, report };

const Printer = struct {
    arena: std.mem.Allocator,
    out: std.ArrayList(u8) = .empty,
    /// the full IDs the includes' prefixes give, by kind
    prefix: [4]?[]const u8 = @splat(null),
    /// the references read under a prefix, by where they are written
    full: std.StringHashMapUnmanaged([]const u8) = .empty,
    /// where the leads left out are written, `file:line`
    leads: std.ArrayList([]const u8) = .empty,

    fn nodes(self: *Printer, list: []const Tree.Node, depth: usize) Error!void {
        for (list) |*n| try self.node(n, depth);
    }

    fn node(self: *Printer, n: *const Tree.Node, depth: usize) Error!void {
        const name = n.keyword.name();
        // expanded where called
        if (eql(name, "macro") or eql(name, "include.macro")) return;
        if (eql(name, "include.properties")) return self.include(n, depth);
        if (isLead(n)) {
            const at = n.token.at;
            return self.leads.append(self.arena, try self.arena.print("{s}:{d}: {s}", .{ at.file, at.line, name }));
        }
        if (depth == 0) if (propertyKind(name)) |k| if (self.prefix[@backingInt(k)]) |p| {
            // a property of a file under a prefix: under the prefix's
            try self.out.print(self.arena, "supplement {t} {s} {{\n", .{ k, p });
            try self.statement(n, 1);
            try self.out.appendSlice(self.arena, "}\n");
            return;
        };
        try self.statement(n, depth);
    }

    /// An included file's nodes, under the prefixes the include gives, each
    /// named as the plan read it, and the enclosing file's where it gives
    /// none; an include is written only at the top level
    fn include(self: *Printer, n: *const Tree.Node, depth: usize) Error!void {
        const saved = self.prefix;
        defer self.prefix = saved;
        if (n.values[1] == .block) for (n.values[1].block) |x| {
            const k: Kind = switch (x.keyword.word[0]) {
                'a' => .account,
                't' => .task,
                else => if (x.keyword.word[2] == 'p') .report else .resource,
            };
            const id = x.values[0].token;
            self.prefix[@backingInt(k)] = self.full.get(try keyOf(self.arena, id)) orelse id.text;
        };
        if (n.values[2] == .block) try self.nodes(n.values[2].block, depth);
    }

    fn statement(self: *Printer, n: *const Tree.Node, depth: usize) Error!void {
        const name = n.keyword.name();
        if (eql(name, "include.project")) {
            if (n.values[1] == .block) try self.nodes(n.values[1].block, depth);
            return;
        }
        try self.out.appendNTimes(self.arena, ' ', 2 * depth);
        if (n.scenario) |s| try self.out.print(self.arena, "{s}:", .{s.text});
        try self.out.appendSlice(self.arena, n.keyword.word);
        for (n.values) |v| if (!isEmpty(v)) {
            try self.out.append(self.arena, ' ');
            try self.value(v, depth);
        };
        try self.out.append(self.arena, '\n');
    }

    /// A value as written: an amount's unit right after its number, a date
    /// reckoned (`%{2027-03-01 + 5d}`) in its braces, a list's items with commas
    fn value(self: *Printer, v: Tree.Value, depth: usize) Error!void {
        const a = self.arena;
        switch (v) {
            .token => |t| try self.out.appendSlice(a, if (t.kind == .string) try write.string(a, t.text) else try named(self, t)),
            .absent => {},
            .block => |inner| {
                if (inner.len == 0) return self.out.appendSlice(a, "{}");
                try self.out.appendSlice(a, "{\n");
                try self.nodes(inner, depth + 1);
                try self.out.appendNTimes(a, ' ', 2 * depth);
                try self.out.append(a, '}');
            },
            .group => |parts| {
                const reckoned = parts.len > 0 and parts[0] == .token and parts[0].token.is(.literal, "%");
                if (reckoned) try self.out.appendSlice(a, "%{");
                var prev: ?Tree.Value = null;
                for (parts[if (reckoned) 1 else 0..]) |part| {
                    if (isEmpty(part)) continue;
                    if (prev != null and !isUnit(prev, part)) try self.out.append(a, ' ');
                    try self.value(part, depth);
                    prev = part;
                }
                if (reckoned) try self.out.append(a, '}');
            },
            .list => |items| for (items, 0..) |item, i| {
                if (i > 0) try self.out.appendSlice(a, ", ");
                try self.value(item, depth);
            },
            .expression => |e| try self.expr(e, false),
        }
    }

    /// An expression; one on the right of another in parentheses, as tj3
    /// reads operators from the left
    fn expr(self: *Printer, e: *const Tree.Expr, nested: bool) Error!void {
        const a = self.arena;
        switch (e.*) {
            .all, .none => |t| try self.out.appendSlice(a, t.text),
            .binary => |b| {
                if (nested) try self.out.append(a, '(');
                try self.expr(b.left, false);
                try self.out.print(a, " {s} ", .{b.op.text});
                try self.expr(b.right, true);
                if (nested) try self.out.append(a, ')');
            },
            .not => |n| {
                try self.out.appendSlice(a, n.op.text);
                try self.expr(n.operand, true);
            },
            .operand => |v| try self.value(v, 0),
            .function => |f| {
                try self.out.print(a, "{s}(", .{f.name.text});
                for (f.args, 0..) |arg, i| {
                    if (i > 0) try self.out.appendSlice(a, ", ");
                    try self.value(arg, 0);
                }
                try self.out.append(a, ')');
            },
        }
    }
};

/// A token, or the full ID a reference was read as under a prefix
fn named(self: *const Printer, t: Token) Error![]const u8 {
    if (self.full.size == 0) return t.text;
    return self.full.get(try keyOf(self.arena, t)) orelse t.text;
}

/// Where a token is written: its place, and the macro call it came of
fn keyOf(arena: std.mem.Allocator, t: Token) Error![]const u8 {
    return arena.print("{s}\x00{d}:{d}:{x}", .{ t.at.file, t.at.line, t.at.column, if (t.call) |c| @intFromPtr(c) else 0 });
}

/// The kind of property the keyword `name` declares, of those a prefix puts under another
fn propertyKind(name: []const u8) ?Kind {
    if (eql(name, "task")) return .task;
    if (eql(name, "resource")) return .resource;
    if (eql(name, "account")) return .account;
    const reports = [_][]const u8{ "accountreport", "resourcereport", "taskreport", "textreport", "tracereport", "export", "icalreport", "nikureport", "statussheetreport", "timesheetreport", "tagfile" };
    for (reports) |r| if (eql(name, r)) return .report;
    return null;
}

/// Whether nothing of `v` is written
fn isEmpty(v: Tree.Value) bool {
    return switch (v) {
        .absent => true,
        .group, .list => |parts| for (parts) |x| {
            if (!isEmpty(x)) break false;
        } else true,
        else => false,
    };
}

/// Whether `n` is a negative gap, a lead
fn isLead(n: *const Tree.Node) bool {
    const word = n.keyword.word;
    if (!eql(word, "gaplength") and !eql(word, "gapduration")) return false;
    const v = n.values[0];
    return v == .group and v.group.len == 3 and v.group[0] == .token and v.group[0].token.is(.literal, "-");
}

fn isUnit(prev: ?Tree.Value, part: Tree.Value) bool {
    const p = prev orelse return false;
    if (p != .token or part != .token) return false;
    return (p.token.kind == .integer or p.token.kind == .float) and part.token.kind == .id;
}

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

test {
    _ = @import("_test/flatten.zig");
}
