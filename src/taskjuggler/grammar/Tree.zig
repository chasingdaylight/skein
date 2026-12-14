//! What the parser makes of a TaskJuggler file (#471): each keyword written
//! as a node, with a value for each part of its syntax, in order.

// cspell:ignore ischildof isleaf

const Keyword = @import("Keyword.zig");
const Token = @import("../Token.zig");

pub const Node = struct {
    keyword: *const Keyword,
    /// the keyword's token, where it is written
    token: Token,
    /// `plan:` written before it: the scenario its value is for
    scenario: ?Token = null,
    /// one for each part of the keyword's syntax; an include's last is the included file's nodes
    values: []const Value,
};

pub const Value = union(enum) {
    token: Token,
    /// an optional part not written
    absent,
    /// the parts of an optional part written, of a list's item, of a choice
    /// made, of a duration, an interval, or a date reckoned from a date
    group: []const Value,
    /// a list's items, each a group
    list: []const Value,
    /// a block written; `.absent` when it is optional and not written
    block: []const Node,
    expression: *const Expr,
};

pub const Expr = union(enum) {
    all: Token,
    none: Token,
    /// `a | b`, `a & b`, `a > b`: all one level, from the left
    binary: struct { op: Token, left: *const Expr, right: *const Expr },
    /// `~a`
    not: struct { op: Token, operand: *const Expr },
    /// a flag, a number, a string, a date, or `scenario.attribute`
    operand: Value,
    /// `isleaf()`, `ischildof(a)`
    function: struct { name: Token, args: []const Value },
};
