//! TaskJuggler's project files as tokens, after their macros are expanded.
//! Written from the behavior TaskJuggler's manual describes, not from its
//! code (design, section 10.6).
//!
//! A macro is defined `macro NAME [ BODY ]` and used `${NAME}`, or
//! `${NAME "a" "b"}`, its body then having `${1}`, `${2}` for the
//! arguments. Comments are `#` and `//` to the end of the line, and
//! `/* ... */`. Strings are in double or single quotes, or between `-8<-`
//! and `->8-`.

const std = @import("std");

const Error = std.mem.Allocator.Error;

pub const Kind = enum {
    /// a keyword or an ID: `task`, `release.design`, `!design`, `plan:effort`
    word,
    string,
    /// `80`, `1.5`
    number,
    /// `2027-03-01`, with a time or not: `2027-03-01-09:00`
    date,
    /// a number with a unit: `5d`, `6h`, `30min`
    amount,
    /// `9:00`
    time,
    /// one of `{ } [ ] , - + ( ) ! < > =`
    symbol,
    newline,
};

pub const Token = struct {
    kind: Kind,
    text: []const u8,
    line: u32,

    pub fn is(self: Token, kind: Kind, text: []const u8) bool {
        return self.kind == kind and std.mem.eql(u8, self.text, text);
    }
};

pub const Macros = std.StringHashMapUnmanaged([]const u8);

/// What goes wrong in the text, with the line it is on
pub const Problem = struct { line: u32, message: []const u8 };

pub const Lexed = struct {
    tokens: []const Token,
    problem: ?Problem = null,
};

/// The tokens of `text`; macros it defines are added to `macros`
pub fn tokens(arena: std.mem.Allocator, text: []const u8, macros: *Macros) Error!Lexed {
    var expanded: std.ArrayList(u8) = .empty;
    // lines stay where they were: what a macro brings is put on its line
    if (try expand(arena, text, macros, &expanded, 0)) |p| return .{ .tokens = &.{}, .problem = p };
    return scan(arena, expanded.items);
}

/// Copies `text` to `out`, definitions of macros taken out and their uses
/// replaced by their bodies; a problem when one is not closed
fn expand(arena: std.mem.Allocator, text: []const u8, macros: *Macros, out: *std.ArrayList(u8), depth: u32) Error!?Problem {
    if (depth > 20) return .{ .line = 1, .message = "macros that use each other without end" };
    var i: usize = 0;
    var line: u32 = 1;
    while (i < text.len) {
        const c = text[i];
        if (c == '\n') line += 1;
        // comments are kept, so that a macro in one is not used
        if (c == '#' or (c == '/' and i + 1 < text.len and text[i + 1] == '/')) {
            const end = std.mem.findScalarPos(u8, text, i, '\n') orelse text.len;
            try out.appendSlice(arena, text[i..end]);
            i = end;
            continue;
        }
        if (c == '/' and i + 1 < text.len and text[i + 1] == '*') {
            const end = if (std.mem.findPos(u8, text, i + 2, "*/")) |e| e + 2 else text.len;
            line += @intCast(std.mem.count(u8, text[i..end], "\n"));
            try out.appendSlice(arena, text[i..end]);
            i = end;
            continue;
        }
        if (wordAt(text, i, "macro")) {
            var j = i + "macro".len;
            while (j < text.len and (text[j] == ' ' or text[j] == '\t')) j += 1;
            const name_start = j;
            while (j < text.len and isWordChar(text[j])) j += 1;
            const name = text[name_start..j];
            while (j < text.len and std.ascii.isWhitespace(text[j])) j += 1;
            if (name.len == 0 or j >= text.len or text[j] != '[') return .{ .line = line, .message = "a macro is written macro NAME [ BODY ]" };
            var level: u32 = 0;
            const body_start = j + 1;
            const end = while (j < text.len) : (j += 1) {
                if (text[j] == '[') level += 1;
                if (text[j] == ']') {
                    level -= 1;
                    if (level == 0) break j;
                }
            } else return .{ .line = line, .message = "a macro's body is never closed with ]" };
            try macros.put(arena, name, text[body_start..end]);
            // its lines, so that those after keep their numbers
            const lines = std.mem.count(u8, text[i .. end + 1], "\n");
            for (0..lines) |_| try out.append(arena, '\n');
            line += @intCast(lines);
            i = end + 1;
            continue;
        }
        if (c == '$' and i + 1 < text.len and text[i + 1] == '{') {
            const end = std.mem.findScalarPos(u8, text, i, '}') orelse return .{ .line = line, .message = "${ is never closed with }" };
            const use = try words(arena, text[i + 2 .. end]);
            if (use.len == 0) return .{ .line = line, .message = "${} names no macro" };
            const body = macros.get(use[0]) orelse {
                // an argument of the macro being expanded is replaced by the caller
                if (std.fmt.parseInt(u32, use[0], 10)) |_| {
                    try out.appendSlice(arena, text[i .. end + 1]);
                    i = end + 1;
                    continue;
                } else |_| {}
                return .{ .line = line, .message = try arena.print("there is no macro '{s}'", .{use[0]}) };
            };
            var with_args: std.ArrayList(u8) = .empty;
            var k: usize = 0;
            while (k < body.len) {
                if (body[k] == '$' and k + 1 < body.len and body[k + 1] == '{') if (std.mem.findScalarPos(u8, body, k, '}')) |close| {
                    if (std.fmt.parseInt(usize, std.mem.trim(u8, body[k + 2 .. close], " "), 10)) |n| {
                        if (n >= 1 and n < use.len) try with_args.appendSlice(arena, use[n]);
                        k = close + 1;
                        continue;
                    } else |_| {}
                };
                try with_args.append(arena, body[k]);
                k += 1;
            }
            // on one line, so that the lines after keep their numbers
            var inner: std.ArrayList(u8) = .empty;
            if (try expand(arena, with_args.items, macros, &inner, depth + 1)) |p| return .{ .line = line, .message = p.message };
            for (inner.items) |*ch| if (ch.* == '\n') {
                ch.* = ' ';
            };
            try out.appendSlice(arena, inner.items);
            i = end + 1;
            continue;
        }
        try out.append(arena, c);
        i += 1;
    }
    return null;
}

/// The words of a macro's use: its name and its arguments, quoted or not
fn words(arena: std.mem.Allocator, text: []const u8) Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    while (i < text.len) {
        if (std.ascii.isWhitespace(text[i])) {
            i += 1;
            continue;
        }
        if (text[i] == '"' or text[i] == '\'') {
            const end = std.mem.findScalarPos(u8, text, i + 1, text[i]) orelse text.len;
            try out.append(arena, text[i + 1 .. end]);
            i = @min(end + 1, text.len);
            continue;
        }
        const start = i;
        while (i < text.len and !std.ascii.isWhitespace(text[i])) i += 1;
        try out.append(arena, text[start..i]);
    }
    return out.items;
}

fn wordAt(text: []const u8, i: usize, word: []const u8) bool {
    if (!std.mem.startsWith(u8, text[i..], word)) return false;
    if (i > 0 and isWordChar(text[i - 1])) return false;
    const after = i + word.len;
    return after >= text.len or !isWordChar(text[after]);
}

fn isWordChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

/// The tokens of text whose macros are expanded
fn scan(arena: std.mem.Allocator, text: []const u8) Error!Lexed {
    var out: std.ArrayList(Token) = .empty;
    var i: usize = 0;
    var line: u32 = 1;
    while (i < text.len) {
        const c = text[i];
        if (c == '\n') {
            try out.append(arena, .{ .kind = .newline, .text = "\n", .line = line });
            line += 1;
            i += 1;
            continue;
        }
        if (std.ascii.isWhitespace(c)) {
            i += 1;
            continue;
        }
        if (c == '#' or (c == '/' and i + 1 < text.len and text[i + 1] == '/')) {
            i = std.mem.findScalarPos(u8, text, i, '\n') orelse text.len;
            continue;
        }
        if (c == '/' and i + 1 < text.len and text[i + 1] == '*') {
            const end = if (std.mem.findPos(u8, text, i + 2, "*/")) |e| e + 2 else text.len;
            line += @intCast(std.mem.count(u8, text[i..end], "\n"));
            i = end;
            continue;
        }
        if (std.mem.startsWith(u8, text[i..], "-8<-")) {
            const end = std.mem.findPos(u8, text, i + 4, "->8-") orelse return .{ .tokens = out.items, .problem = .{ .line = line, .message = "a string begun with -8<- is never closed with ->8-" } };
            try out.append(arena, .{ .kind = .string, .text = std.mem.trim(u8, text[i + 4 .. end], " \t\r\n"), .line = line });
            line += @intCast(std.mem.count(u8, text[i..end], "\n"));
            i = end + 4;
            continue;
        }
        if (c == '"' or c == '\'') {
            var s: std.ArrayList(u8) = .empty;
            var j = i + 1;
            const start_line = line;
            while (j < text.len and text[j] != c) : (j += 1) {
                if (text[j] == '\\' and j + 1 < text.len) {
                    j += 1;
                } else if (text[j] == '\n') line += 1;
                try s.append(arena, text[j]);
            }
            if (j >= text.len) return .{ .tokens = out.items, .problem = .{ .line = start_line, .message = "a string is never closed" } };
            try out.append(arena, .{ .kind = .string, .text = s.items, .line = start_line });
            i = j + 1;
            continue;
        }
        if (std.ascii.isDigit(c)) {
            var j = i;
            while (j < text.len and (std.ascii.isAlphanumeric(text[j]) or text[j] == '.' or text[j] == ':' or text[j] == '-')) {
                // a '-' goes on only into a date's parts: `2027-03-01-09:00`
                if (text[j] == '-' and !(j + 1 < text.len and std.ascii.isDigit(text[j + 1]) and std.mem.countScalar(u8, text[i..j], '-') < 3 and isDateStart(text[i..]))) break;
                j += 1;
            }
            const t = text[i..j];
            try out.append(arena, .{ .kind = kindOfNumber(t), .text = t, .line = line });
            i = j;
            continue;
        }
        if (std.ascii.isAlphabetic(c) or c == '_' or c == '!') {
            var j = i;
            while (j < text.len and text[j] == '!') j += 1;
            while (j < text.len and (isWordChar(text[j]) or text[j] == '.' or text[j] == ':')) j += 1;
            try out.append(arena, .{ .kind = .word, .text = text[i..j], .line = line });
            i = j;
            continue;
        }
        try out.append(arena, .{ .kind = .symbol, .text = text[i .. i + 1], .line = line });
        i += 1;
    }
    return .{ .tokens = out.items };
}

fn isDateStart(text: []const u8) bool {
    return text.len >= 10 and std.ascii.isDigit(text[0]) and std.ascii.isDigit(text[3]) and text[4] == '-' and text[7] == '-';
}

fn kindOfNumber(t: []const u8) Kind {
    if (isDateStart(t)) return .date;
    if (std.mem.findScalar(u8, t, ':') != null) return .time;
    for (t) |ch| if (std.ascii.isAlphabetic(ch)) return .amount;
    return .number;
}

const testing = std.testing;

test "tokens, comments, strings, and a macro with arguments" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var macros: Macros = .empty;
    const text =
        \\macro who [ allocate ${1} ]
        \\task a "A \"one\"" { # a comment
        \\  effort 2.5d ${who "ann"} // and another
        \\  start 2027-03-01-09:00 /* over
        \\  lines */ depends !b, a.c
        \\  note -8<- Long. ->8-
        \\}
    ;
    const lexed = try tokens(arena.allocator(), text, &macros);
    try testing.expectEqual(@as(?Problem, null), lexed.problem);
    var got: std.ArrayList(u8) = .empty;
    for (lexed.tokens) |t| if (t.kind != .newline) try got.print(arena.allocator(), "{t}:{s}@{d} ", .{ t.kind, t.text, t.line });
    try testing.expectEqualStrings("word:task@2 word:a@2 string:A \"one\"@2 symbol:{@2 word:effort@3 amount:2.5d@3 word:allocate@3 word:ann@3 word:start@4 date:2027-03-01-09:00@4 word:depends@5 word:!b@5 symbol:,@5 word:a.c@5 word:note@6 string:Long.@6 symbol:}@7 ", got.items);
}

test "a date range and a span from a start" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var macros: Macros = .empty;
    const lexed = try tokens(arena.allocator(), "project p \"P\" 2027-03-01 - 2027-06-30 +6m 9:00 - 17:00\n", &macros);
    var got: std.ArrayList(u8) = .empty;
    for (lexed.tokens) |t| try got.print(arena.allocator(), "{t}:{s} ", .{ t.kind, t.text });
    try testing.expectEqualStrings("word:project word:p string:P date:2027-03-01 symbol:- date:2027-06-30 symbol:+ amount:6m time:9:00 symbol:- time:17:00 newline:\n ", got.items);
}
