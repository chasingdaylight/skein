//! Where in a file's bytes the scanner's tokens and the parser's nodes are
//! (#478): tokens keep a line and a column, counted without carriage
//! returns; edits need byte offsets in the file as it is.

const std = @import("std");

const Scanner = @import("../Scanner.zig");
const Source = @import("../Source.zig");
const Token = @import("../Token.zig");
const Tree = @import("../grammar/Tree.zig");

const Error = std.mem.Allocator.Error;

/// The byte offset of `pos` in `text`, lines counted by line feeds and
/// columns by characters, carriage returns not counted
pub fn offsetOf(text: []const u8, pos: Source.Position) usize {
    var line: u32 = 1;
    var column: u32 = 1;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        if (line == pos.line and column == pos.column) return i;
        const c = text[i];
        if (c == '\n') {
            line += 1;
            column = 1;
        } else if (c != '\r' and c & 0xC0 != 0x80) column += 1;
    }
    return text.len;
}

/// The next token from the byte `at` of `text`, with its bytes
pub const Found = struct { token: Token, start: usize, end: usize };

/// The token the scanner reads first from `at`, comments and space
/// skipped; null at the end of the text
pub fn next(arena: std.mem.Allocator, text: []const u8, at: usize) Error!?Found {
    const rest = text[at..];
    var s = try Scanner.init(arena, "", rest, .{});
    const t = try s.next();
    if (t.kind == .end_of_file or t.kind == .end_of_text) return null;
    return .{ .token = t, .start = at + offsetOf(rest, t.at), .end = at + offsetOf(rest, s.source.here()) };
}

/// The byte after the token written at `t`
pub fn tokenEnd(arena: std.mem.Allocator, text: []const u8, t: Token) Error!usize {
    const start = offsetOf(text, t.at);
    var found = try next(arena, text, start) orelse return start;
    // a token the parser joined of several written together (`!radio`)
    var read = found.token.text.len;
    while (read < t.text.len) {
        const more = try next(arena, text, found.end) orelse break;
        if (more.start != found.end or !std.mem.startsWith(u8, t.text[read..], more.token.text)) break;
        read += more.token.text.len;
        found = more;
    }
    return found.end;
}

/// The first token of a value, where it is written
pub fn firstToken(v: Tree.Value) ?Token {
    return switch (v) {
        .token => |t| t,
        .absent => null,
        .group, .list => |items| for (items) |x| {
            if (firstToken(x)) |t| break t;
        } else null,
        .block => |nodes| if (nodes.len > 0) nodes[0].token else null,
        .expression => |e| firstOfExpr(e),
    };
}

fn firstOfExpr(e: *const Tree.Expr) ?Token {
    return switch (e.*) {
        .all, .none => |t| t,
        .binary => |b| firstOfExpr(b.left),
        .not => |n| n.op,
        .operand => |v| firstToken(v),
        .function => |f| f.name,
    };
}

/// The last token of a value; a block's is the last of its last node
/// (its closing brace is found by `nodeEnd`)
pub fn lastToken(v: Tree.Value) ?Token {
    return switch (v) {
        .token => |t| t,
        .absent => null,
        .group, .list => |items| {
            var i = items.len;
            while (i > 0) {
                i -= 1;
                if (lastToken(items[i])) |t| return t;
            }
            return null;
        },
        .block => |nodes| if (nodes.len > 0) lastOfNode(&nodes[nodes.len - 1]) else null,
        .expression => |e| lastOfExpr(e),
    };
}

fn lastOfExpr(e: *const Tree.Expr) ?Token {
    return switch (e.*) {
        .all, .none => |t| t,
        .binary => |b| lastOfExpr(b.right),
        .not => |n| lastOfExpr(n.operand),
        .operand => |v| lastToken(v),
        // the closing parenthesis is not kept: the last argument, or the name
        .function => |f| if (f.args.len > 0) lastToken(f.args[f.args.len - 1]) else f.name,
    };
}

fn lastOfNode(n: *const Tree.Node) Token {
    var i = n.values.len;
    while (i > 0) {
        i -= 1;
        if (lastToken(n.values[i])) |t| return t;
    }
    return n.token;
}

/// The byte after a node: after its last token, or after the closing
/// brace of its block, or parenthesis of its function
pub fn nodeEnd(arena: std.mem.Allocator, text: []const u8, n: *const Tree.Node) Error!usize {
    const last = lastOfNode(n);
    // what came of a macro ends where its call does
    var end = if (last.call) |c| callEnd(text, offsetOf(text, c.site())) else outOfCall(text, try tokenEnd(arena, text, last));
    // what is written but kept as no token: closing braces and parentheses
    var open = closers(n);
    while (open > 0) : (open -= 1) {
        const found = try next(arena, text, end) orelse break;
        if (!isCloser(found.token)) break;
        end = found.end;
    }
    return end;
}

/// How many braces and parentheses close after the node's last token
fn closers(n: *const Tree.Node) u32 {
    if (n.values.len == 0) return 0;
    const last = n.values[n.values.len - 1];
    return switch (last) {
        .block => |nodes| 1 + if (nodes.len > 0) closers(&nodes[nodes.len - 1]) else 0,
        .expression => |e| if (e.* == .function) 1 else 0,
        else => 0,
    };
}

fn isCloser(t: Token) bool {
    return t.kind == .literal and (std.mem.eql(u8, t.text, "}") or std.mem.eql(u8, t.text, ")"));
}

/// `at`, or the end of the macro call on its line it is inside of (a
/// call's argument), the outermost
pub fn outOfCall(text: []const u8, at: usize) usize {
    var end = at;
    var i = lineStart(text, at);
    while (std.mem.findPos(u8, text[0..at], i, "${")) |k| {
        const after = callEnd(text, k);
        if (after > at) {
            end = @max(end, after);
            break;
        }
        i = k + 2;
    }
    return end;
}

/// The byte after a macro call `${...}` that starts at `start`
pub fn callEnd(text: []const u8, start: usize) usize {
    var depth: u32 = 0;
    var i = start;
    while (i < text.len) : (i += 1) {
        if (text[i] == '{') depth += 1;
        if (text[i] == '}') {
            depth -|= 1;
            if (depth == 0) return i + 1;
        }
    }
    return text.len;
}

/// The byte where the line holding `at` ends, before its line ending,
/// where only space and a comment follow `at` on it; else `at`
pub fn lineEnd(text: []const u8, at: usize) usize {
    var i = at;
    while (i < text.len and (text[i] == ' ' or text[i] == '\t')) i += 1;
    const comment = i < text.len and (text[i] == '#' or std.mem.startsWith(u8, text[i..], "//"));
    if (!comment and i < text.len and text[i] != '\n' and text[i] != '\r') return at;
    while (i < text.len and text[i] != '\n') i += 1;
    if (i > at and text[i - 1] == '\r') i -= 1;
    return if (comment) i else at;
}

/// The byte where the line holding `at` starts
pub fn lineStart(text: []const u8, at: usize) usize {
    return if (std.mem.findScalarLast(u8, text[0..at], '\n')) |i| i + 1 else 0;
}

/// The space and tabs that begin the line holding `at`
pub fn indentAt(text: []const u8, at: usize) []const u8 {
    const start = lineStart(text, at);
    var i = start;
    while (i < text.len and (text[i] == ' ' or text[i] == '\t')) i += 1;
    return text[start..i];
}

/// The file's line ending: a carriage return and a line feed where its
/// first line ends so, else a line feed
pub fn newline(text: []const u8) []const u8 {
    const i = std.mem.findScalar(u8, text, '\n') orelse return "\n";
    return if (i > 0 and text[i - 1] == '\r') "\r\n" else "\n";
}

/// One level of the file's indentation: that of its first indented line;
/// two spaces when it has none
pub fn indentUnit(text: []const u8) []const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var i: usize = 0;
        while (i < line.len and (line[i] == ' ' or line[i] == '\t')) i += 1;
        if (i > 0 and i < line.len and line[i] != '\r') return line[0..i];
    }
    return "  ";
}
