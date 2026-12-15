//! The parser's tree as text, for the tests (#471).

const std = @import("std");
const Allocator = std.mem.Allocator;

const Parser = @import("../Parser.zig");
const Tree = @import("../Tree.zig");

/// The tree as text: each keyword's name, then its values
pub fn dump(a: Allocator, out: *std.ArrayList(u8), nodes: []const Tree.Node) Allocator.Error!void {
    for (nodes) |n| {
        try out.appendSlice(a, n.keyword.name());
        if (n.scenario) |s| try out.print(a, "@{s}", .{s.text});
        for (n.values) |v| try value(a, out, v);
        try out.appendSlice(a, "; ");
    }
}

fn value(a: Allocator, out: *std.ArrayList(u8), v: Tree.Value) Allocator.Error!void {
    switch (v) {
        .token => |t| try out.print(a, " {s}", .{t.text}),
        .absent => try out.appendSlice(a, " _"),
        .group => |g| {
            try out.appendSlice(a, " (");
            for (g) |x| try value(a, out, x);
            try out.appendSlice(a, " )");
        },
        .list => |l| {
            try out.appendSlice(a, " [");
            for (l) |x| try value(a, out, x);
            try out.appendSlice(a, " ]");
        },
        .block => |b| {
            try out.appendSlice(a, " { ");
            try dump(a, out, b);
            try out.appendSlice(a, "}");
        },
        .expression => |e| {
            try out.appendSlice(a, " <");
            try expr(a, out, e);
            try out.appendSlice(a, " >");
        },
    }
}

fn expr(a: Allocator, out: *std.ArrayList(u8), e: *const Tree.Expr) Allocator.Error!void {
    switch (e.*) {
        .all => try out.appendSlice(a, " @all"),
        .none => try out.appendSlice(a, " @none"),
        .binary => |b| {
            try out.appendSlice(a, " (");
            try expr(a, out, b.left);
            try out.print(a, " {s}", .{b.op.text});
            try expr(a, out, b.right);
            try out.appendSlice(a, " )");
        },
        .not => |n| {
            try out.appendSlice(a, " ~");
            try expr(a, out, n.operand);
        },
        .operand => |v| try value(a, out, v),
        .function => |f| {
            try out.print(a, " {s}(", .{f.name.text});
            for (f.args) |x| try value(a, out, x);
            try out.appendSlice(a, " )");
        },
    }
}

pub fn parsed(a: Allocator, text: []const u8, options: Parser.Options) ![]const u8 {
    const p = try Parser.parse(a, "p.tjp", text, options);
    var out: std.ArrayList(u8) = .empty;
    try dump(a, &out, p.nodes);
    for (p.messages) |m| try out.print(a, "| {s}@{d}: {s} ", .{ m.id, m.at.line, m.text });
    return out.items;
}

pub fn has(got: []const u8, want: []const u8) !void {
    if (std.mem.find(u8, got, want) == null) {
        std.debug.print("\n{s}\nhas no\n{s}\n", .{ got, want });
        return error.TestExpectedText;
    }
}
