//! Logical expressions evaluated as tj3 evaluates them (#567; read from
//! its manual): operators from the left, all of one level, `&` and `|`
//! lazy; a number is true unless 0. What a flag, an attribute or a
//! function is comes from the subject the expression is evaluated for.

// cspell:ignore isvalid
const std = @import("std");

const Token = @import("Token.zig");
const Tree = @import("grammar/Tree.zig");
const day = @import("../planning/day.zig");
const values = @import("values.zig");

const eql = values.eql;

pub const Value = union(enum) {
    truth: bool,
    number: f64,
    /// minutes from the epoch's midnight, as the plan's clock counts them
    date: i64,
    text: []const u8,
    /// an attribute with no value: `isvalid()` is false
    unset,
};

/// What an expression is evaluated for: a task or a resource
pub const Subject = struct {
    ctx: *const anyopaque,
    /// whether it has the flag `name`
    flag: *const fn (ctx: *const anyopaque, name: []const u8) bool,
    /// `scenario.name`; null when Skein does not know it
    attribute: *const fn (ctx: *const anyopaque, scenario: []const u8, name: []const u8) ?Value,
    /// a function's value; null when Skein does not know it
    function: *const fn (ctx: *const anyopaque, name: []const u8, args: []const Tree.Value) ?Value,
};

/// Why an expression has no value, at the token that says so
pub const Failure = union(enum) {
    /// what Skein does not act on yet
    unknown: Token,
    /// an operator between values of two kinds
    mismatch: Token,
    /// an operator with a value that is not set
    unset: Token,
};

pub const Outcome = union(enum) { truth: bool, failed: Failure };

/// Whether `e` is true for `s`
pub fn truth(s: Subject, e: *const Tree.Expr) Outcome {
    var ev: Eval = .{ .s = s };
    // zwanzig-disable-next-line optional-unwrap -- isTrue fails only through fail, which sets failure
    const t = ev.isTrue(e) catch return .{ .failed = ev.failure.? };
    return .{ .truth = t };
}

/// The value of an operand written as `v`, for `s`; null when it is no
/// operand Skein knows
pub fn operandOf(s: Subject, v: Tree.Value) ?Value {
    var ev: Eval = .{ .s = s };
    // zwanzig-disable-next-line swallowed-error -- a value that cannot be reckoned is none
    return ev.operand(v) catch null;
}

/// `2027-03-01-12:00` as minutes from the epoch's midnight
pub fn dateValue(d: Token.Date) i64 {
    return @as(i64, day.fromCivil(d.year, d.month, d.day)) * 24 * 60 + @as(i64, d.hour) * 60 + d.minute;
}

const Eval = struct {
    s: Subject,
    failure: ?Failure = null,

    fn fail(self: *Eval, f: Failure) error{Failed} {
        self.failure = f;
        return error.Failed;
    }

    fn isTrue(self: *Eval, e: *const Tree.Expr) error{Failed}!bool {
        return switch (try self.value(e)) {
            .truth => |t| t,
            .number => |n| n != 0,
            .unset => false,
            .date, .text => true,
        };
    }

    fn value(self: *Eval, e: *const Tree.Expr) error{Failed}!Value {
        switch (e.*) {
            .all => return .{ .truth = true },
            .none => return .{ .truth = false },
            .not => |n| return .{ .truth = !try self.isTrue(n.operand) },
            .operand => |v| return self.operand(v),
            .function => |f| return self.s.function(self.s.ctx, f.name.text, f.args) orelse self.fail(.{ .unknown = f.name }),
            .binary => |b| {
                const op = b.op.text;
                if (eql(op, "&")) return .{ .truth = try self.isTrue(b.left) and try self.isTrue(b.right) };
                if (eql(op, "|")) return .{ .truth = try self.isTrue(b.left) or try self.isTrue(b.right) };
                const order = try self.compare(b.op, try self.value(b.left), try self.value(b.right));
                return .{ .truth = if (eql(op, "=")) order == .eq else if (eql(op, "!=")) order != .eq else if (eql(op, "<")) order == .lt else if (eql(op, ">")) order == .gt else if (eql(op, "<=")) order != .gt else order != .lt };
            },
        }
    }

    fn compare(self: *Eval, op: Token, a: Value, b: Value) error{Failed}!std.math.Order {
        if (a == .unset or b == .unset) return self.fail(.{ .unset = op });
        if (std.meta.activeTag(a) != std.meta.activeTag(b)) return self.fail(.{ .mismatch = op });
        return switch (a) {
            .truth => |x| std.math.order(@intFromBool(x), @intFromBool(b.truth)),
            .number => |x| std.math.order(x, b.number),
            .date => |x| std.math.order(x, b.date),
            .text => |x| std.mem.order(u8, x, b.text),
            .unset => unreachable,
        };
    }

    fn operand(self: *Eval, v: Tree.Value) error{Failed}!Value {
        switch (v) {
            .token => |t| switch (t.kind) {
                .integer, .float => return .{ .number = values.number(v) orelse return self.fail(.{ .unknown = t }) },
                .string => return .{ .text = t.text },
                .date => return .{ .date = dateValue(t.value.date) },
                .id => return .{ .truth = self.s.flag(self.s.ctx, t.text) },
                .absolute_id => {
                    const dot = std.mem.findScalar(u8, t.text, '.') orelse return self.fail(.{ .unknown = t });
                    return self.s.attribute(self.s.ctx, t.text[0..dot], t.text[dot + 1 ..]) orelse self.fail(.{ .unknown = t });
                },
                else => return self.fail(.{ .unknown = t }),
            },
            // a date reckoned from a date: `2027-03-01 + 2d`
            .group => |g| {
                // zwanzig-disable-next-line optional-unwrap -- a group holds a token
                const d = values.dateOf(v) orelse return self.fail(.{ .unknown = firstToken(v).? });
                const minutes: i64 = if (g[1] == .token and g[1].token.kind == .date) @as(i64, g[1].token.value.date.hour) * 60 + g[1].token.value.date.minute else 0;
                return .{ .date = @as(i64, d.day) * 24 * 60 + minutes };
            },
            else => return self.fail(.{ .unknown = firstToken(v) orelse return error.Failed }),
        }
    }
};

fn firstToken(v: Tree.Value) ?Token {
    return switch (v) {
        .token => |t| t,
        .group, .list => |xs| for (xs) |x| {
            if (firstToken(x)) |t| break t;
        } else null,
        .expression => |e| exprToken(e),
        else => null,
    };
}

fn exprToken(e: *const Tree.Expr) ?Token {
    return switch (e.*) {
        .all, .none => |t| t,
        .binary => |b| exprToken(b.left),
        .not => |n| n.op,
        .operand => |v| firstToken(v),
        .function => |f| f.name,
    };
}

/// `e` as text, for a message: `plan.end > plan.maxend & isleaf()`
pub fn text(arena: std.mem.Allocator, e: *const Tree.Expr) std.mem.Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try write(arena, &out, e);
    return out.items;
}

fn write(arena: std.mem.Allocator, out: *std.ArrayList(u8), e: *const Tree.Expr) std.mem.Allocator.Error!void {
    switch (e.*) {
        .all => try out.appendSlice(arena, "@all"),
        .none => try out.appendSlice(arena, "@none"),
        .not => |n| {
            try out.append(arena, '~');
            try inner(arena, out, n.operand);
        },
        .operand => |v| try writeValue(arena, out, v),
        .function => |f| {
            try out.print(arena, "{s}(", .{f.name.text});
            for (f.args, 0..) |a, i| {
                if (i > 0) try out.appendSlice(arena, ", ");
                try writeValue(arena, out, a);
            }
            try out.append(arena, ')');
        },
        .binary => |b| {
            try write(arena, out, b.left);
            try out.print(arena, " {s} ", .{b.op.text});
            // from the left: a group on the right was written in parentheses
            try inner(arena, out, b.right);
        },
    }
}

fn inner(arena: std.mem.Allocator, out: *std.ArrayList(u8), e: *const Tree.Expr) std.mem.Allocator.Error!void {
    if (e.* != .binary) return write(arena, out, e);
    try out.append(arena, '(');
    try write(arena, out, e);
    try out.append(arena, ')');
}

fn writeValue(arena: std.mem.Allocator, out: *std.ArrayList(u8), v: Tree.Value) std.mem.Allocator.Error!void {
    switch (v) {
        .token => |t| if (t.kind == .string) try out.print(arena, "\"{s}\"", .{t.text}) else try out.appendSlice(arena, t.text),
        .group, .list => |xs| for (xs, 0..) |x, i| {
            if (i > 0) try out.append(arena, ' ');
            try writeValue(arena, out, x);
        },
        .expression => |e| try write(arena, out, e),
        else => {},
    }
}
