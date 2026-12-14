//! TaskJuggler's macros: their table, and what a call of one expands to,
//! its arguments put in as tj3 puts them in (#471; the second reading on
//! #457, question 4). The expansion is kept as pieces, each from where its
//! text is written, so that positions trace to the body or the call.

const std = @import("std");
const Allocator = std.mem.Allocator;

const Source = @import("Source.zig");
const Position = Source.Position;
const Call = Source.Call;

const Macros = @This();

pub const Macro = struct {
    body: []const u8,
    /// where the body's text starts
    at: Position,
};

/// Text written in one place
pub const Piece = struct { text: []const u8, at: Position, call: ?*const Call };

/// An argument of a call, as read: its quotes taken off
pub const Arg = struct { text: []const u8, at: Position };

pub const Expansion = struct {
    pieces: []const Piece,
    /// `${n}` left as written because the one before took the character
    /// before it, as tj3 leaves them: `${1}${1}` puts the argument in once
    skipped: u32 = 0,
    /// an argument holds a backslash before a digit or a backslash, which
    /// tj3 may read as a reference to its pattern; Skein puts it in as written
    backslash: bool = false,

    pub fn isEmpty(self: Expansion) bool {
        for (self.pieces) |p| if (p.text.len > 0) return false;
        return true;
    }
};

table: std.StringHashMapUnmanaged(Macro) = .empty,

/// Defines `name`, in place of a definition before; whether there was one
pub fn define(self: *Macros, arena: Allocator, name: []const u8, body: []const u8, at: Position) Allocator.Error!bool {
    const had = self.table.contains(name);
    try self.table.put(arena, name, .{ .body = body, .at = at });
    return had;
}

pub fn get(self: *const Macros, name: []const u8) ?Macro {
    return self.table.get(name);
}

/// What `call` of `macro` expands to: `args[0]` is the name as the call
/// writes it, for `${0}`, and `args[n]` the n-th argument, for `${n}`. Each
/// is put in for every `${n}` in turn, as tj3 does, then `$${` becomes `${`.
pub fn expand(arena: Allocator, macro: Macro, call: *const Call, args: []const Arg) Allocator.Error!Expansion {
    var e: Expansion = .{ .pieces = &.{} };
    var pieces: []const Piece = try arena.dupe(Piece, &.{.{ .text = macro.body, .at = macro.at, .call = call }});
    for (args, 0..) |arg, n| {
        if (hasBackslashReference(arg.text)) e.backslash = true;
        const pattern = try arena.print("${{{d}}}", .{n});
        pieces = try substitute(arena, pieces, pattern, .{ .text = arg.text, .at = arg.at, .call = call.outer }, &e.skipped);
    }
    e.pieces = try unescape(arena, pieces);
    return e;
}

/// `pattern` replaced with `with`, where the character before it is not
/// `$` and is not the end of the one replaced before
fn substitute(arena: Allocator, pieces: []const Piece, pattern: []const u8, with: Piece, skipped: *u32) Allocator.Error![]const Piece {
    const flat = try flatten(arena, pieces);
    var out: std.ArrayList(Piece) = .empty;
    var copied: usize = 0;
    var i: usize = 0;
    while (std.mem.findPos(u8, flat, i, pattern)) |p| {
        if (p > 0 and (flat[p - 1] == '$' or p - 1 < copied)) {
            if (flat[p - 1] != '$') skipped.* += 1;
            i = p + 1;
            continue;
        }
        try slice(arena, &out, pieces, copied, p);
        if (with.text.len > 0) try out.append(arena, with);
        copied = p + pattern.len;
        i = copied;
    }
    try slice(arena, &out, pieces, copied, flat.len);
    return out.items;
}

/// Every `$${` made `${`
fn unescape(arena: Allocator, pieces: []const Piece) Allocator.Error![]const Piece {
    const flat = try flatten(arena, pieces);
    var out: std.ArrayList(Piece) = .empty;
    var copied: usize = 0;
    var i: usize = 0;
    while (std.mem.findPos(u8, flat, i, "$${")) |p| {
        try slice(arena, &out, pieces, copied, p);
        copied = p + 1;
        i = p + 3;
    }
    try slice(arena, &out, pieces, copied, flat.len);
    return out.items;
}

fn flatten(arena: Allocator, pieces: []const Piece) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (pieces) |p| try out.appendSlice(arena, p.text);
    return out.items;
}

/// The pieces of the text from `a` to `b` of `pieces` put together
fn slice(arena: Allocator, out: *std.ArrayList(Piece), pieces: []const Piece, a: usize, b: usize) Allocator.Error!void {
    var start: usize = 0;
    for (pieces) |p| {
        const end = start + p.text.len;
        const lo = @max(a, start);
        const hi = @min(b, end);
        if (lo < hi) try out.append(arena, .{
            .text = p.text[lo - start .. hi - start],
            .at = p.at.after(p.text[0 .. lo - start]),
            .call = p.call,
        });
        start = end;
    }
}

fn hasBackslashReference(text: []const u8) bool {
    var i: usize = 0;
    while (i + 1 < text.len) : (i += 1) {
        if (text[i] == '\\' and (std.ascii.isDigit(text[i + 1]) or text[i + 1] == '\\')) return true;
    }
    return false;
}

test {
    _ = @import("_test/Macros.zig");
}
