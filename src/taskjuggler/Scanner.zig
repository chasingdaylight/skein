//! TaskJuggler's files as tokens, as tj3's scanner divides them (#471):
//! at each place the first kind of token that fits, in tj3's order
//! (whitespace, comments, macro calls and environment variables, IDs,
//! numbers and dates, strings, macro bodies, literals), from the second
//! clean-room reading on #457. Tokens are taken one at a time, so that the
//! parser defines macros and includes files before what follows is read.
//! Where tj3 stops at an error, Skein reports it and goes on.

const std = @import("std");
const Allocator = std.mem.Allocator;

const Source = @import("Source.zig");
const Macros = @import("Macros.zig");
const Message = @import("Message.zig");
const Token = @import("Token.zig");
const scan_macro = @import("scan_macro.zig");
const scan_number = @import("scan_number.zig");
const scan_string = @import("scan_string.zig");

const Scanner = @This();

pub const Error = Allocator.Error;

/// Where the values of environment variables come from
pub const Env = struct {
    ctx: ?*anyopaque = null,
    get: *const fn (ctx: ?*anyopaque, name: []const u8) ?[]const u8 = none,

    fn none(_: ?*anyopaque, _: []const u8) ?[]const u8 {
        return null;
    }
};

arena: Allocator,
source: Source,
macros: Macros = .{},
env: Env,
messages: std.ArrayList(Message) = .empty,

pub fn init(arena: Allocator, file: []const u8, text: []const u8, env: Env) Error!Scanner {
    var s: Scanner = .{ .arena = arena, .source = undefined, .env = env };
    s.source = try .init(arena, file, try s.prepare(file, text));
    return s;
}

/// Reads `file` next, as `include` does, then goes on after it
pub fn include(self: *Scanner, file: []const u8, text: []const u8) Error!void {
    try self.source.push(.file, try self.prepare(file, text), .{ .file = file }, null);
}

/// Defines a macro from its name and its body, warning when it was defined before
pub fn define(self: *Scanner, name: Token, body: Token) Error!void {
    if (try self.macros.define(self.arena, name.text, body.text, body.at))
        try self.report(.warning, "marco_redefinition", name.at, name.call, "the macro '{s}' is defined again; this definition replaces the one before", .{name.text});
}

/// The next token; after the last, `.end_of_text` again and again
pub fn next(self: *Scanner) Error!Token {
    while (true) {
        self.skipSpace();
        if (self.source.atFileEnd()) {
            const at = self.source.here();
            if (self.source.leaveFile()) return .{ .kind = .end_of_file, .text = "<END>", .at = at };
            return .{ .kind = .end_of_text, .text = "<EOT>", .at = at };
        }
        // zwanzig-disable-next-line optional-unwrap -- not at a file end
        const c = self.source.peek().?;
        if (c == '#' or (c == '/' and self.source.peekAt(1) == '/')) {
            self.skipLine();
            continue;
        }
        if (c == '/' and self.source.peekAt(1) == '*') {
            try self.blockComment();
            continue;
        }
        if (try scan_macro.call(self)) continue;
        if (try scan_macro.variable(self, false)) continue;
        if (try self.identifier()) |t| return t;
        if (try scan_number.token(self)) |t| return t;
        if (c == '"' or c == '\'') return scan_string.quoted(self);
        if (self.sees(0, "-8<-")) return scan_string.cut(self);
        if (c == '[') return self.macroBody();
        return self.literal();
    }
}

pub fn report(self: *Scanner, severity: Message.Severity, id: []const u8, at: Source.Position, call: ?*const Source.Call, comptime fmt: []const u8, args: anytype) Error!void {
    try self.messages.append(self.arena, .{ .severity = severity, .id = id, .at = at, .call = call, .text = try self.arena.print(fmt, args) });
}

/// Reports what starts at `at` and is never closed, as tj3 does: a runaway
/// token when the file ends a line, no token that fits when it does not
pub fn unterminated(self: *Scanner, at: Source.Position, call: ?*const Source.Call, what: []const u8) Error!void {
    if (self.source.endsLine())
        try self.report(.@"error", "runaway_token", at, call, "{s} that starts here is never closed", .{what})
    else
        try self.report(.@"error", "no_token_match", at, call, "{s} that starts here is never closed before the file ends", .{what});
}

/// The next `n` characters, taken
pub fn take(self: *Scanner, n: usize) Error![]const u8 {
    const out = try self.arena.alloc(u8, n);
    for (out, 0..) |*b, i| b.* = self.source.next() orelse return out[0..i];
    return out;
}

/// Whether `text` is `at` characters ahead, across the pieces of expansions
pub fn sees(self: *const Scanner, at: usize, text: []const u8) bool {
    for (text, 0..) |c, i| if (self.source.peekAt(at + i) != c) return false;
    return true;
}

pub fn isIdStart(c: ?u8) bool {
    const ch = c orelse return false;
    return std.ascii.isAlphabetic(ch) or ch == '_';
}

pub fn isIdChar(c: ?u8) bool {
    const ch = c orelse return false;
    return std.ascii.isAlphanumeric(ch) or ch == '_';
}

fn skipSpace(self: *Scanner) void {
    while (self.source.peek()) |c| switch (c) {
        ' ', '\t', '\n', '\r', 0x0B, 0x0C => _ = self.source.next(),
        else => return,
    };
}

/// A `#` or `//` comment, to the end of its line
fn skipLine(self: *Scanner) void {
    while (self.source.peekAt(0)) |c| {
        if (c == '\n') return;
        _ = self.source.next();
    }
}

/// `/* */`: on one line, to the last `*/` on it; else to the last `*/` on
/// the first later line that has one. They do not nest.
fn blockComment(self: *Scanner) Error!void {
    const at = self.source.here();
    const call = self.source.current();
    const rest = self.source.remaining();
    const first_end = std.mem.findScalar(u8, rest, '\n') orelse rest.len;
    if (std.mem.findLast(u8, rest[2..first_end], "*/")) |e| return self.source.skip(2 + e + 2);
    var end = first_end;
    while (end < rest.len) {
        const start = end + 1;
        end = std.mem.findScalarPos(u8, rest, start, '\n') orelse rest.len;
        if (std.mem.findLast(u8, rest[start..end], "*/")) |e| return self.source.skip(start + e + 2);
    }
    self.source.skip(rest.len);
    try self.unterminated(at, call, "a comment");
}

/// `a`, `a.b`, or `plan:` before a scenario's value
fn identifier(self: *Scanner) Error!?Token {
    const src = &self.source;
    if (!isIdStart(src.peekAt(0))) return null;
    const at = src.here();
    const call = src.current();
    var n: usize = 1;
    while (isIdChar(src.peekAt(n))) n += 1;
    if (src.peekAt(n) == ':') {
        const text = try self.take(n);
        src.skip(1);
        return .{ .kind = .id_with_colon, .text = text, .at = at, .call = call };
    }
    var kind: Token.Kind = .id;
    while (src.peekAt(n) == '.' and isIdStart(src.peekAt(n + 1))) {
        kind = .absolute_id;
        n += 2;
        while (isIdChar(src.peekAt(n))) n += 1;
    }
    return .{ .kind = kind, .text = try self.take(n), .at = at, .call = call };
}

/// `[`, its body to the first line that ends in `]`, which closes it
fn macroBody(self: *Scanner) Error!Token {
    const at = self.source.here();
    const call = self.source.current();
    const rest = self.source.remaining();
    var start: usize = 0;
    while (std.mem.findScalarPos(u8, rest, start, '\n')) |e| : (start = e + 1) {
        if (e >= 2 and rest[e - 1] == ']') {
            self.source.skip(1);
            const body_at = self.source.here();
            self.source.skip(e - 1);
            return .{ .kind = .macro_body, .text = rest[1 .. e - 1], .at = body_at, .call = call };
        }
    }
    self.source.skip(rest.len);
    try self.unterminated(at, call, "a macro's body");
    return .{ .kind = .macro_body, .text = "", .at = at, .call = call };
}

/// A character of its own, or `<=`, `>=`, `!=`
fn literal(self: *Scanner) Error!Token {
    const at = self.source.here();
    const call = self.source.current();
    // zwanzig-disable-next-line optional-unwrap -- called on a character
    const c = self.source.peek().?;
    const n: usize = if ((c == '<' or c == '>' or c == '!') and self.source.peekAt(1) == '=')
        2
    else
        std.unicode.utf8ByteSequenceLength(c) catch 1;
    return .{ .kind = .literal, .text = try self.take(n), .at = at, .call = call };
}

/// A file's text as tj3 reads it: UTF-8, its line ends LF
fn prepare(self: *Scanner, file: []const u8, text: []const u8) Error![]const u8 {
    const t = text;
    if (!std.unicode.utf8ValidateSlice(t)) {
        var line: u32 = 1;
        var i: usize = 0;
        while (i < t.len) {
            // zwanzig-disable-next-line swallowed-error -- the first byte that starts no sequence is the line sought
            const len = std.unicode.utf8ByteSequenceLength(t[i]) catch break;
            if (i + len > t.len) break;
            if (!std.unicode.utf8ValidateSlice(t[i .. i + len])) break;
            if (t[i] == '\n') line += 1;
            i += len;
        }
        try self.report(.@"error", "fileEncoding", .{ .file = file, .line = line }, null, "the file is not UTF-8 at line {d}", .{line});
    }
    if (std.mem.findScalar(u8, t, '\r') == null) return t;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < t.len) : (i += 1) {
        if (t[i] != '\r') {
            try out.append(self.arena, t[i]);
            continue;
        }
        try out.append(self.arena, '\n');
        if (i + 1 < t.len and t[i + 1] == '\n') i += 1;
    }
    return out.items;
}

test {
    _ = @import("_test/Scanner.zig");
}
