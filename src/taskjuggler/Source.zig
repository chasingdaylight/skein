//! The characters of TaskJuggler's files as the scanner reads them, its
//! macros expanded: each with where it is written, in a file or in a
//! macro's body, and the call that brought it there (#471). An expansion is
//! read as pieces, each from where it is written (a body's text, an
//! argument's), so that what comes of a macro is traced to its text.

const std = @import("std");
const Allocator = std.mem.Allocator;

const Source = @This();

/// How deep macros may call macros, as TaskJuggler allows
pub const max_depth = 20;

pub const Position = struct {
    file: []const u8,
    line: u32 = 1,
    column: u32 = 1,

    /// Where the text after `text`, written here, is
    pub fn after(self: Position, text: []const u8) Position {
        var p = self;
        for (text) |c| {
            if (c == '\n') {
                p.line += 1;
                p.column = 1;
            } else if (c & 0xC0 != 0x80) p.column += 1;
        }
        return p;
    }
};

/// A use of a macro: which, and where it is written
pub const Call = struct {
    name: []const u8,
    /// where `${` is written
    at: Position,
    /// the call that brought the text this call is written in; null in a file's own text
    outer: ?*const Call,

    /// Where the file being read has the call that brought it all
    pub fn site(self: *const Call) Position {
        var c = self;
        while (c.outer) |o| c = o;
        return c.at;
    }

    /// How many calls bring this one, itself included
    pub fn depth(self: *const Call) u32 {
        var n: u32 = 1;
        var c = self;
        while (c.outer) |o| : (n += 1) c = o;
        return n;
    }
};

/// What a text read is
pub const Kind = enum {
    /// a file's text: reading stops at its end until it is left
    file,
    /// a piece of an expansion, read on into what follows it as one text,
    /// as tj3 reads it (the third reading on #457, question 1)
    expansion,
};

const Frame = struct {
    text: []const u8,
    i: usize = 0,
    /// where `text[i]` is written
    at: Position,
    /// the call that brought this text; null for a file's own
    call: ?*const Call,
    kind: Kind,
};

arena: Allocator,
frames: std.ArrayList(Frame) = .empty,

pub fn init(arena: Allocator, file: []const u8, text: []const u8) Allocator.Error!Source {
    var s: Source = .{ .arena = arena };
    try s.push(.file, text, .{ .file = file }, null);
    return s;
}

/// Reads `text`, written at `at`, before what is left
pub fn push(self: *Source, kind: Kind, text: []const u8, at: Position, call: ?*const Call) Allocator.Error!void {
    try self.frames.append(self.arena, .{ .text = text, .at = at, .call = call, .kind = kind });
}

/// The character `n` places ahead, across the pieces of expansions, not past a file's end
pub fn peekAt(self: *const Source, n: usize) ?u8 {
    var left = n;
    var k = self.frames.items.len;
    while (k > 0) {
        k -= 1;
        const f = self.frames.items[k];
        const rest = f.text.len - f.i;
        if (left < rest) return f.text[f.i + left];
        left -= rest;
        if (f.kind == .file) return null;
    }
    return null;
}

pub fn peek(self: *const Source) ?u8 {
    return self.peekAt(0);
}

/// Takes the next character; null at the end of a file
pub fn next(self: *Source) ?u8 {
    self.dropRead();
    const f = self.top() orelse return null;
    if (f.i >= f.text.len) return null;
    const c = f.text[f.i];
    f.i += 1;
    f.at = f.at.after(&.{c});
    return c;
}

/// Takes `n` characters
pub fn skip(self: *Source, n: usize) void {
    for (0..n) |_| _ = self.next();
}

/// Where the next character is written, or where the file ends
pub fn here(self: *Source) Position {
    self.dropRead();
    const f = self.top() orelse return .{ .file = "" };
    return f.at;
}

/// The call that brought the next character; null in a file's own text
pub fn current(self: *Source) ?*const Call {
    self.dropRead();
    const f = self.top() orelse return null;
    return f.call;
}

/// The rest of the text read now, up to its end: for what is written in
/// one piece (a macro's call, a comment, a macro's body)
pub fn remaining(self: *Source) []const u8 {
    self.dropRead();
    const f = self.top() orelse return "";
    return f.text[f.i..];
}

/// Whether the text read now is a file's, and what is left of it ends a line
pub fn endsLine(self: *Source) bool {
    self.dropRead();
    const f = self.top() orelse return false;
    return f.kind == .file and f.text.len > 0 and f.text[f.text.len - 1] == '\n';
}

/// Whether a file is read to its end
pub fn atFileEnd(self: *Source) bool {
    self.dropRead();
    const f = self.top() orelse return true;
    return f.kind == .file and f.i >= f.text.len;
}

/// Leaves the file read to its end; whether any is left to read
pub fn leaveFile(self: *Source) bool {
    if (self.frames.items.len > 1) _ = self.frames.pop();
    return self.frames.items.len > 1 or !self.atFileEnd();
}

/// The files being read, the outermost first
pub fn files(self: *const Source, arena: Allocator) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (self.frames.items) |f| if (f.kind == .file) try out.append(arena, f.at.file);
    return out.items;
}

fn top(self: *const Source) ?*Frame {
    if (self.frames.items.len == 0) return null;
    return &self.frames.items[self.frames.items.len - 1];
}

/// Leaves the pieces of expansions read to their end
fn dropRead(self: *Source) void {
    while (self.top()) |f| {
        if (f.i < f.text.len or f.kind == .file) return;
        _ = self.frames.pop();
    }
}

test {
    _ = @import("_test/Source.zig");
}
