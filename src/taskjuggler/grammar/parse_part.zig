//! One part of a keyword's syntax read: what it takes, whether the next
//! token may start it, and what to name in an error that expects it (#471).

const std = @import("std");

const Token = @import("../Token.zig");
const Parser = @import("Parser.zig");
const P = @import("Part.zig");
const Tree = @import("Tree.zig");
const parse_expr = @import("parse_expr.zig");

const Error = Parser.Error;
const Part = P.Part;

/// The value of `part`, read; null, reported, when the tokens do not fit it
pub fn part(p: *Parser, x: Part) Error!?Tree.Value {
    switch (x) {
        .optional => |parts| {
            if (!try startsWith(p, parts[0])) {
                try p.skipped.appendSlice(p.arena, try names(p, parts[0]));
                return .absent;
            }
            return group(p, parts);
        },
        .list, .set => |parts| {
            var items: std.ArrayList(Tree.Value) = .empty;
            while (true) {
                const item = try group(p, parts) orelse return null;
                if (x == .set and items.items.len > 0 and same(items.items[0], item)) {
                    // zwanzig-disable-next-line optional-unwrap -- a parsed group holds a token
                    const t = firstToken(item).?;
                    try p.scanner.report(.@"error", "duplicate_in_list", t.at, t.call, "the list has its first item again", .{});
                }
                try items.append(p.arena, item);
                if (!(try p.peek()).is(.literal, ",")) break;
                _ = try p.take();
            }
            return .{ .list = items.items };
        },
        .choice => |alts| {
            for (alts) |alt| if (try startsWith(p, alt[0])) return group(p, alt);
            var expected: std.ArrayList([]const u8) = .empty;
            for (alts) |alt| try expected.appendSlice(p.arena, try names(p, alt[0]));
            try p.unexpected(try p.peek(), expected.items);
            return null;
        },
        .block => |b| {
            if (!(try p.peek()).is(.literal, "{")) {
                if (b.optional) {
                    try p.skipped.append(p.arena, "'{'");
                    return .absent;
                }
                try p.unexpected(try p.peek(), &.{"'{'"});
                return null;
            }
            _ = try p.take();
            return .{ .block = try p.body(b.context, .brace) };
        },
        .expression => return parse_expr.expression(p, false),
        .flag_expression => return parse_expr.expression(p, true),
        .gap => |units| {
            const sign = try p.peek();
            if (!sign.is(.literal, "-")) return part(p, .{ .duration = units });
            _ = try p.take();
            const d = try part(p, .{ .duration = units }) orelse return null;
            return .{ .group = try p.arena.dupe(Tree.Value, &.{ .{ .token = sign }, d.group[0], d.group[1] }) };
        },
        .duration => |units| {
            const n = try p.peek();
            if (n.kind != .integer and n.kind != .float) return fail(p, x);
            _ = try p.take();
            const u = try p.peek();
            for (units) |unit| if ((u.kind == .id or u.kind == .literal) and std.mem.eql(u8, u.text, unit)) {
                _ = try p.take();
                return .{ .group = try p.arena.dupe(Tree.Value, &.{ .{ .token = n }, .{ .token = u } }) };
            };
            try p.unexpected(u, try quoted(p, units));
            return null;
        },
        .interval => |end| {
            const start = try part(p, P.date) orelse return null;
            const sep = try p.peek();
            if (sep.is(.literal, "-")) {
                _ = try p.take();
                const to = try part(p, P.date) orelse return null;
                return .{ .group = try p.arena.dupe(Tree.Value, &.{ start, .{ .token = sep }, to }) };
            }
            if (sep.is(.literal, "+")) {
                _ = try p.take();
                const span = try part(p, P.duration) orelse return null;
                return .{ .group = try p.arena.dupe(Tree.Value, &.{ start, .{ .token = sep }, span }) };
            }
            if (end == .end_optional) return .{ .group = try p.arena.dupe(Tree.Value, &.{start}) };
            try p.unexpected(sep, &.{ "'-'", "'+'" });
            return null;
        },
        .date => {
            const t = try p.peek();
            if (t.kind == .date) return .{ .token = try p.take() };
            if (!t.is(.literal, "%")) return fail(p, x);
            return reckoned(p);
        },
        .task_ref => {
            var bangs: usize = 0;
            const first = try p.peek();
            while ((try p.peek()).is(.literal, "!")) : (bangs += 1) _ = try p.take();
            const t = try p.peek();
            if (t.kind != .id and t.kind != .absolute_id) return fail(p, x);
            _ = try p.take();
            if (bangs == 0) return .{ .token = t };
            var joined = t;
            joined.at = first.at;
            joined.call = first.call;
            const text = try p.arena.alloc(u8, bangs + t.text.len);
            @memset(text[0..bangs], '!');
            @memcpy(text[bangs..], t.text);
            joined.text = text;
            return .{ .token = joined };
        },
        else => {
            const t = try p.peek();
            if (!fits(x, t)) return fail(p, x);
            return .{ .token = try p.take() };
        },
    }
}

/// `parts` read one after the other
fn group(p: *Parser, parts: []const Part) Error!?Tree.Value {
    var values: std.ArrayList(Tree.Value) = .empty;
    for (parts) |x| try values.append(p.arena, try part(p, x) orelse return null);
    return .{ .group = values.items };
}

/// `%{ DATE +|- value unit }`
fn reckoned(p: *Parser) Error!?Tree.Value {
    const pct = try p.take();
    if (!(try p.peek()).is(.literal, "{")) return failNames(p, &.{"'{'"});
    _ = try p.take();
    const from = try p.peek();
    if (from.kind != .date) return failNames(p, &.{":DATE"});
    _ = try p.take();
    const op = try p.peek();
    if (!op.is(.literal, "+") and !op.is(.literal, "-")) return failNames(p, &.{ "'+'", "'-'" });
    _ = try p.take();
    const span = try part(p, P.duration) orelse return null;
    if (!(try p.peek()).is(.literal, "}")) return failNames(p, &.{"'}'"});
    _ = try p.take();
    return .{ .group = try p.arena.dupe(Tree.Value, &.{ .{ .token = pct }, .{ .token = from }, .{ .token = op }, span }) };
}

/// Whether two items are written the same: tj3 compares the values they make,
/// Skein their tokens (an interval written two ways differs here)
fn same(a: Tree.Value, b: Tree.Value) bool {
    return switch (a) {
        .token => |t| b == .token and std.mem.eql(u8, t.text, b.token.text),
        .absent => b == .absent,
        .group, .list => |xs| {
            const ys = switch (b) {
                .group, .list => |ys| ys,
                else => return false,
            };
            if (xs.len != ys.len) return false;
            for (xs, ys) |x, y| if (!same(x, y)) return false;
            return true;
        },
        else => false,
    };
}

/// The first token of a value, for where to report it
fn firstToken(v: Tree.Value) ?Token {
    return switch (v) {
        .token => |t| t,
        .group, .list => |xs| for (xs) |x| {
            if (firstToken(x)) |t| break t;
        } else null,
        else => null,
    };
}

/// Whether the next token may start `x`
pub fn startsWith(p: *Parser, x: Part) Error!bool {
    const t = try p.peek();
    return switch (x) {
        .optional, .list, .set => |parts| startsWith(p, parts[0]),
        .choice => |alts| for (alts) |alt| {
            if (try startsWith(p, alt[0])) break true;
        } else false,
        .block => t.is(.literal, "{"),
        .expression => parse_expr.startsOperand(t, false) or t.is(.literal, "@"),
        .flag_expression => parse_expr.startsOperand(t, true),
        .duration => t.kind == .integer or t.kind == .float,
        .gap => t.kind == .integer or t.kind == .float or t.is(.literal, "-"),
        .interval, .date => t.kind == .date or t.is(.literal, "%"),
        .task_ref => t.kind == .id or t.kind == .absolute_id or t.is(.literal, "!"),
        else => fits(x, t),
    };
}

/// Whether `t` is the one token `x` takes
fn fits(x: Part, t: Token) bool {
    return switch (x) {
        .id => t.kind == .id,
        .absolute_id => t.kind == .id or t.kind == .absolute_id,
        .string => t.kind == .string,
        .integer => t.kind == .integer,
        .number => t.kind == .integer or t.kind == .float,
        .time => t.kind == .time,
        .word => |words| t.kind == .id and for (words) |w| {
            if (std.mem.eql(u8, w, t.text)) break true;
        } else false,
        .literal => |l| t.is(.literal, l),
        .macro_body => t.kind == .macro_body,
        .scenario => t.kind == .id_with_colon,
        else => false,
    };
}

/// What to name in an error that expects `x`
pub fn names(p: *Parser, x: Part) Error![]const []const u8 {
    return switch (x) {
        .id => &.{":ID"},
        .scenario => &.{":ID_WITH_COLON"},
        .absolute_id => &.{ ":ABSOLUTE_ID", ":ID" },
        .task_ref => &.{ "'!'", ":ABSOLUTE_ID", ":ID" },
        .string => &.{":STRING"},
        .integer => &.{":INTEGER"},
        .number, .duration, .gap => &.{ ":INTEGER", ":FLOAT" },
        .date, .interval => &.{ ":DATE", "'%'" },
        .time => &.{":TIME"},
        .word => |words| quoted(p, words),
        .literal => |l| quoted(p, &.{l}),
        .macro_body => &.{":MACRO"},
        .block => &.{"'{'"},
        .expression => &.{ "'('", "'~'", "'@'", "'%'", ":ABSOLUTE_ID", ":DATE", ":ID", ":INTEGER", ":FLOAT", ":STRING" },
        .flag_expression => &.{":ID"},
        .optional, .list, .set => |parts| names(p, parts[0]),
        .choice => |alts| blk: {
            var out: std.ArrayList([]const u8) = .empty;
            for (alts) |alt| try out.appendSlice(p.arena, try names(p, alt[0]));
            break :blk out.items;
        },
    };
}

fn quoted(p: *Parser, words: []const []const u8) Error![]const []const u8 {
    const out = try p.arena.alloc([]const u8, words.len);
    for (words, out) |w, *o| o.* = try p.arena.print("'{s}'", .{w});
    return out;
}

fn fail(p: *Parser, x: Part) Error!?Tree.Value {
    return failNames(p, try names(p, x));
}

fn failNames(p: *Parser, expected: []const []const u8) Error!?Tree.Value {
    try p.unexpected(try p.peek(), expected);
    return null;
}
