//! Logical expressions as tj3 reads them (#471; the second reading on #457,
//! question 15): `@all` or `@none` alone, or operands joined by `|`, `&`,
//! `>`, `<`, `=`, `>=`, `<=`, `!=`, all of one level, from the left. An
//! expression of flags takes flags, `|` and `&` only.

const std = @import("std");

const Token = @import("../Token.zig");
const Parser = @import("Parser.zig");
const P = @import("Part.zig");
const Tree = @import("Tree.zig");
const parse_part = @import("parse_part.zig");

const Error = Parser.Error;

const operators = [_][]const u8{ "|", "&", ">", "<", "=", ">=", "<=", "!=" };

pub fn expression(p: *Parser, flags: bool) Error!?Tree.Value {
    const t = try p.peek();
    if (!flags and t.is(.literal, "@")) {
        _ = try p.take();
        const w = try p.peek();
        const e = try p.arena.create(Tree.Expr);
        if (w.is(.id, "all")) {
            e.* = .{ .all = try p.take() };
        } else if (w.is(.id, "none")) {
            e.* = .{ .none = try p.take() };
        } else {
            try p.unexpected(w, &.{ "'all'", "'none'" });
            return null;
        }
        return .{ .expression = e };
    }
    var left = try operand(p, flags) orelse return null;
    while (true) {
        const op = try p.peek();
        if (op.kind != .literal or !isOperator(op.text, flags)) break;
        _ = try p.take();
        const right = try operand(p, flags) orelse return null;
        const e = try p.arena.create(Tree.Expr);
        e.* = .{ .binary = .{ .op = op, .left = left, .right = right } };
        left = e;
    }
    return .{ .expression = left };
}

fn isOperator(text: []const u8, flags: bool) bool {
    const ops = if (flags) operators[0..2] else operators[0..];
    for (ops) |o| if (std.mem.eql(u8, o, text)) return true;
    return false;
}

/// Whether `t` may start an operand
pub fn startsOperand(t: Token, flags: bool) bool {
    if (flags) return t.kind == .id;
    return switch (t.kind) {
        .id, .absolute_id, .date, .integer, .float, .string => true,
        .literal => t.is(.literal, "(") or t.is(.literal, "~") or t.is(.literal, "%"),
        else => false,
    };
}

fn operand(p: *Parser, flags: bool) Error!?*const Tree.Expr {
    const t = try p.peek();
    const e = try p.arena.create(Tree.Expr);
    if (flags) {
        if (t.kind != .id) {
            try p.unexpected(t, &.{":ID"});
            return null;
        }
        e.* = .{ .operand = .{ .token = try p.take() } };
        return e;
    }
    if (t.is(.literal, "(")) {
        _ = try p.take();
        const inner = try expression(p, false) orelse return null;
        if (!(try p.peek()).is(.literal, ")")) {
            try p.unexpected(try p.peek(), &.{"')'"});
            return null;
        }
        _ = try p.take();
        return inner.expression;
    }
    if (t.is(.literal, "~")) {
        _ = try p.take();
        e.* = .{ .not = .{ .op = t, .operand = try operand(p, false) orelse return null } };
        return e;
    }
    if (t.kind == .date or t.is(.literal, "%")) {
        e.* = .{ .operand = try parse_part.part(p, P.date) orelse return null };
        return e;
    }
    if (t.kind == .id) {
        _ = try p.take();
        if (!(try p.peek()).is(.literal, "(")) {
            e.* = .{ .operand = .{ .token = t } };
            return e;
        }
        _ = try p.take();
        var args: std.ArrayList(Tree.Value) = .empty;
        if (!(try p.peek()).is(.literal, ")")) while (true) {
            const a = try p.peek();
            switch (a.kind) {
                .absolute_id, .date, .id, .integer, .float => try args.append(p.arena, .{ .token = try p.take() }),
                else => {
                    try p.unexpected(a, &.{ ":ABSOLUTE_ID", ":DATE", ":ID", ":INTEGER", ":FLOAT" });
                    return null;
                },
            }
            if (!(try p.peek()).is(.literal, ",")) break;
            _ = try p.take();
        };
        if (!(try p.peek()).is(.literal, ")")) {
            try p.unexpected(try p.peek(), &.{ "')'", "','" });
            return null;
        }
        _ = try p.take();
        e.* = .{ .function = .{ .name = t, .args = args.items } };
        return e;
    }
    switch (t.kind) {
        .absolute_id, .integer, .float, .string => {
            e.* = .{ .operand = .{ .token = try p.take() } };
            return e;
        },
        else => {
            try p.unexpected(t, &.{ "'('", "'~'", "'%'", ":ABSOLUTE_ID", ":DATE", ":ID", ":INTEGER", ":FLOAT", ":STRING" });
            return null;
        },
    }
}
