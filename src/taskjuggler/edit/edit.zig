//! Edits of a TaskJuggler plan where its text is written (#478): a value
//! changed at its source, a macro's argument at the call, an attribute
//! added after a property's last in the file's own layout, the rest of the
//! file left byte for byte. What came of a macro's body, and a value that
//! is an expression of TaskJuggler's, is refused unless asked for.

const std = @import("std");

const Property = @import("../model/Property.zig");
const Source = @import("../Source.zig");
const Token = @import("../Token.zig");
const Tree = @import("../grammar/Tree.zig");
const place = @import("place.zig");

const Error = std.mem.Allocator.Error;

/// The texts of the plan's files, by the paths its tokens give
pub const Texts = std.StringHashMapUnmanaged([]const u8);

/// Bytes of a file replaced by others
pub const Change = struct {
    file: []const u8,
    start: usize,
    end: usize,
    text: []const u8,
    /// what was there, to say so
    was: []const u8 = "",
};

/// Why an edit is not made
pub const Refusal = union(enum) {
    /// the value comes of a macro's body: editing it changes every call
    macro: struct { name: []const u8, call: Source.Position },
    /// the value is an expression (`2027-03-01 +2w`, `${projectstart}`): replaced only when asked
    expression: struct { at: Source.Position, was: []const u8 },
    /// the file of the text is not among the texts
    unread: []const u8,
};

pub const Result = union(enum) { change: Change, refused: Refusal };

/// Replaces the values of the attribute `n` with `text`; with `force`, an
/// expression or a macro call too
pub fn setValue(arena: std.mem.Allocator, texts: *const Texts, n: *const Tree.Node, text: []const u8, force: bool) Error!Result {
    var first: ?Token = null;
    var last: ?Token = null;
    for (n.values) |v| {
        if (first == null) first = place.firstToken(v);
        if (place.lastToken(v)) |t| last = t;
    }
    const a = first orelse return insertAfter(arena, texts, n, text);
    const b = last.?;
    if (a.call) |c| return fromMacro(arena, texts, c, a, b, text, force);
    if (b.call) |c| return fromMacro(arena, texts, c, a, b, text, force);
    const file_text = texts.get(a.at.file) orelse return .{ .refused = .{ .unread = a.at.file } };
    const start = place.offsetOf(file_text, a.at);
    var end = try place.tokenEnd(arena, file_text, b);
    // a date reckoned (`+2w`) is kept as the one date it comes to
    const reckoned = try reckonedEnd(arena, file_text, end);
    if (reckoned) |r| end = r;
    const was = file_text[start..end];
    if (!force and reckoned != null) return .{ .refused = .{ .expression = .{ .at = a.at, .was = was } } };
    return .{ .change = .{ .file = a.at.file, .start = start, .end = end, .text = text, .was = was } };
}

/// A value written for a keyword with none yet (a flag such as `milestone`)
fn insertAfter(arena: std.mem.Allocator, texts: *const Texts, n: *const Tree.Node, text: []const u8) Error!Result {
    if (n.token.call) |c| return .{ .refused = .{ .macro = .{ .name = c.name, .call = c.site() } } };
    const file_text = texts.get(n.token.at.file) orelse return .{ .refused = .{ .unread = n.token.at.file } };
    const end = try place.tokenEnd(arena, file_text, n.token);
    return .{ .change = .{ .file = n.token.at.file, .start = end, .end = end, .text = try arena.print(" {s}", .{text}) } };
}

/// A value from a macro: edited at the call where it is the call's
/// argument, written in a file; else refused, unless forced, when the call
/// is written in a file and the whole call is replaced
fn fromMacro(arena: std.mem.Allocator, texts: *const Texts, c: *const Source.Call, a: Token, b: Token, text: []const u8, force: bool) Error!Result {
    if (inArgument(a) and inArgument(b) and a.call == b.call) {
        const file_text = texts.get(a.at.file) orelse return .{ .refused = .{ .unread = a.at.file } };
        const start = place.offsetOf(file_text, a.at);
        const end = try place.tokenEnd(arena, file_text, b);
        return .{ .change = .{ .file = a.at.file, .start = start, .end = end, .text = text, .was = file_text[start..end] } };
    }
    var top = c;
    while (top.outer) |o| top = o;
    if (!force) return .{ .refused = .{ .macro = .{ .name = top.name, .call = top.at } } };
    const file_text = texts.get(top.at.file) orelse return .{ .refused = .{ .unread = top.at.file } };
    const start = place.offsetOf(file_text, top.at);
    const end = place.callEnd(file_text, start);
    return .{ .change = .{ .file = top.at.file, .start = start, .end = end, .text = text, .was = file_text[start..end] } };
}

/// Whether `t` is written in the argument of the call that brought it, in
/// a file: after the call, in its file, the call itself in a file's text
fn inArgument(t: Token) bool {
    const c = t.call orelse return false;
    if (c.outer != null or !std.mem.eql(u8, c.at.file, t.at.file)) return false;
    return t.at.line > c.at.line or (t.at.line == c.at.line and t.at.column > c.at.column);
}

/// Where an amount added to a value ends (`+2w` after `end`): the `+`,
/// its number and the unit right after it; null when none is added
fn reckonedEnd(arena: std.mem.Allocator, text: []const u8, end: usize) Error!?usize {
    const plus = try place.next(arena, text, end) orelse return null;
    if (plus.token.kind != .literal or !std.mem.eql(u8, plus.token.text, "+")) return null;
    const number = try place.next(arena, text, plus.end) orelse return plus.end;
    const unit = try place.next(arena, text, number.end) orelse return number.end;
    return if (unit.token.kind == .id and unit.start == number.end) unit.end else number.end;
}

/// Adds the attribute `line` (`effort 2d`) to the property `p`, declared
/// by `node`: after its last attribute, on that line where the property
/// is written on one line, else on a line of its own indented as that one;
/// into an empty block, or a new one
pub fn addAttribute(arena: std.mem.Allocator, texts: *const Texts, node: *const Tree.Node, line: []const u8) Error!Result {
    return addInBlock(arena, texts, node, line, false);
}

/// Adds the property `line` (`task radio "Radio"`) to the block of `node`,
/// after its last attribute or property, as `addAttribute` adds one
pub fn addChild(arena: std.mem.Allocator, texts: *const Texts, node: *const Tree.Node, line: []const u8) Error!Result {
    return addInBlock(arena, texts, node, line, true);
}

/// Adds the property `line` on a line of its own after `node`, indented as it is
pub fn addAfter(arena: std.mem.Allocator, texts: *const Texts, node: *const Tree.Node, line: []const u8) Error!Result {
    if (node.token.call) |c| return .{ .refused = .{ .macro = .{ .name = c.name, .call = c.site() } } };
    const file = node.token.at.file;
    const text = texts.get(file) orelse return .{ .refused = .{ .unread = file } };
    const end = place.lineEnd(text, try place.nodeEnd(arena, text, node));
    return .{ .change = .{ .file = file, .start = end, .end = end, .text = try arena.print("{s}{s}{s}", .{ place.newline(text), place.indentAt(text, place.offsetOf(text, node.token.at)), line }) } };
}

/// Adds `line` at the end of `file`, on a line of its own
pub fn addAtEnd(arena: std.mem.Allocator, texts: *const Texts, file: []const u8, line: []const u8) Error!Result {
    const text = texts.get(file) orelse return .{ .refused = .{ .unread = file } };
    const nl = place.newline(text);
    const before = if (text.len > 0 and text[text.len - 1] != '\n') nl else "";
    return .{ .change = .{ .file = file, .start = text.len, .end = text.len, .text = try arena.print("{s}{s}{s}", .{ before, line, nl }) } };
}

/// The line, from 1, the change's own text begins on: after the line
/// endings that lead it
pub fn lineOf(texts: *const Texts, c: Change) u32 {
    const text = texts.get(c.file) orelse return 0;
    var lead: usize = 0;
    while (lead < c.text.len and (c.text[lead] == '\r' or c.text[lead] == '\n' or c.text[lead] == ' ' or c.text[lead] == '\t')) lead += 1;
    return @intCast(1 + std.mem.count(u8, text[0..c.start], "\n") + std.mem.count(u8, c.text[0..lead], "\n"));
}

fn addInBlock(arena: std.mem.Allocator, texts: *const Texts, node: *const Tree.Node, line: []const u8, properties_too: bool) Error!Result {
    if (node.token.call) |c| return .{ .refused = .{ .macro = .{ .name = c.name, .call = c.site() } } };
    const file = node.token.at.file;
    const text = texts.get(file) orelse return .{ .refused = .{ .unread = file } };
    const decl_line = node.token.at.line;
    const body = node.values[node.values.len - 1];
    if (body == .block) {
        const nodes = body.block;
        // after the last attribute, before the properties nested in it
        var last: ?*const Tree.Node = null;
        for (nodes) |*x| if (properties_too or !isProperty(x)) {
            last = x;
        };
        if (last) |l| {
            if (l.token.call) |c| return .{ .refused = .{ .macro = .{ .name = c.name, .call = c.site() } } };
            const inline_ = l.token.at.line == decl_line;
            const node_end = try place.nodeEnd(arena, text, l);
            // a line of its own goes after what ends the line: a comment
            const end = if (inline_) node_end else place.lineEnd(text, node_end);
            const sep = if (inline_) " " else try arena.print("{s}{s}", .{ place.newline(text), place.indentAt(text, place.offsetOf(text, l.token.at)) });
            return .{ .change = .{ .file = file, .start = end, .end = end, .text = try arena.print("{s}{s}", .{ sep, line }) } };
        }
        // the block's opening brace: the first `{` after the header
        const open = try braceAfter(arena, text, node) orelse return .{ .refused = .{ .unread = file } };
        const indent = place.indentAt(text, place.offsetOf(text, node.token.at));
        if (nodes.len == 0) {
            const close = try place.next(arena, text, open) orelse return .{ .refused = .{ .unread = file } };
            const one_line = std.mem.findScalar(u8, text[open..close.start], '\n') == null;
            if (one_line) return .{ .change = .{ .file = file, .start = open, .end = close.start, .text = try arena.print(" {s} ", .{line}) } };
        }
        return .{ .change = .{ .file = file, .start = open, .end = open, .text = try arena.print("{s}{s}{s}{s}", .{ place.newline(text), indent, place.indentUnit(text), line }) } };
    }
    // no block: one is added after the header
    const end = try place.nodeEnd(arena, text, node);
    return .{ .change = .{ .file = file, .start = end, .end = end, .text = try arena.print(" {{ {s} }}", .{line}) } };
}

fn isProperty(n: *const Tree.Node) bool {
    const w = n.keyword.word;
    for ([_][]const u8{ "task", "resource", "account", "shift" }) |k| if (std.mem.eql(u8, w, k)) return true;
    return false;
}

/// The byte after the `{` that opens the block of `node`
fn braceAfter(arena: std.mem.Allocator, text: []const u8, node: *const Tree.Node) Error!?usize {
    var at = place.offsetOf(text, node.token.at);
    while (try place.next(arena, text, at)) |found| {
        if (found.token.kind == .literal and std.mem.eql(u8, found.token.text, "{")) return found.end;
        at = found.end;
    }
    return null;
}

/// Why an edit was refused, for a message
pub fn why(arena: std.mem.Allocator, r: Refusal) Error![]const u8 {
    return switch (r) {
        .macro => |m| arena.print("the value comes of the macro '{s}', called at {s}:{d}; changing its body changes every call, so change it by hand", .{ m.name, m.call.file, m.call.line }),
        .expression => |e| arena.print("the value at {s}:{d} is reckoned ('{s}'); change it by hand", .{ e.at.file, e.at.line, e.was }),
        .unread => |file| arena.print("cannot read {s}", .{file}),
    };
}

/// `text` with `changes` made, each in it and none overlapping another
pub fn apply(arena: std.mem.Allocator, text: []const u8, changes: []const Change) Error![]const u8 {
    const sorted = try arena.dupe(Change, changes);
    std.mem.sort(Change, sorted, {}, struct {
        fn lt(_: void, a: Change, b: Change) bool {
            return a.start < b.start;
        }
    }.lt);
    var out: std.ArrayList(u8) = .empty;
    var at: usize = 0;
    for (sorted) |c| {
        try out.appendSlice(arena, text[at..c.start]);
        try out.appendSlice(arena, c.text);
        at = c.end;
    }
    try out.appendSlice(arena, text[at..]);
    return out.items;
}

test {
    _ = @import("_test/edit.zig");
}
