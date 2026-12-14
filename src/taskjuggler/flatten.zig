//! A plan as tj3 reads it, in one file (#478): macros expanded, included
//! files inlined, written from the parser's nodes, two spaces to a level;
//! comments and layout are not kept. What `skein export tjp` writes for a
//! project with a plan. An include that sets a prefix is not inlined: its
//! file's absolute IDs are read under the prefix.

const std = @import("std");

const Source = @import("Source.zig");
const Tree = @import("grammar/Tree.zig");
const write = @import("write.zig");

const Error = std.mem.Allocator.Error;

pub const Result = union(enum) {
    text: []const u8,
    /// an include with a prefix, where it is written
    prefixed: Source.Position,
};

pub fn plan(arena: std.mem.Allocator, nodes: []const Tree.Node) Error!Result {
    var p: Printer = .{ .arena = arena };
    try p.nodes(nodes, 0);
    if (p.prefixed) |at| return .{ .prefixed = at };
    return .{ .text = p.out.items };
}

const Printer = struct {
    arena: std.mem.Allocator,
    out: std.ArrayList(u8) = .empty,
    prefixed: ?Source.Position = null,

    fn nodes(self: *Printer, list: []const Tree.Node, depth: usize) Error!void {
        for (list) |*n| try self.node(n, depth);
    }

    fn node(self: *Printer, n: *const Tree.Node, depth: usize) Error!void {
        const name = n.keyword.name();
        // expanded where called
        if (eql(name, "macro") or eql(name, "include.macro")) return;
        if (eql(name, "include.properties")) {
            if (n.values[1] == .block and n.values[1].block.len > 0) {
                if (self.prefixed == null) self.prefixed = n.token.at;
                return;
            }
            if (n.values[2] == .block) try self.nodes(n.values[2].block, depth);
            return;
        }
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
            .token => |t| try self.out.appendSlice(a, if (t.kind == .string) try write.string(a, t.text) else t.text),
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
