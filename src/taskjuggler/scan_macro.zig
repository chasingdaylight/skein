//! Macro calls, `${NAME "a" "b"}`, and environment variables, `$(NAME)`,
//! as tj3 reads them (#471; the second reading on #457, questions 1 to 4):
//! what is written right before one, letters, digits and `_ - > : . +`, is
//! joined to what it expands to, and the two are read again as one text
//! with what follows the call (the third reading, question 1).

const std = @import("std");

const Scanner = @import("Scanner.zig");
const Source = @import("Source.zig");
const Macros = @import("Macros.zig");

const Error = Scanner.Error;

/// A macro's call at the next token, what is written before it joined to
/// its expansion; whether there was one
pub fn call(s: *Scanner) Error!bool {
    const n = prefixLength(s);
    if (!isCall(s, n)) return false;
    const prefix = try takePrefix(s, n);
    if (!std.mem.startsWith(u8, s.source.remaining(), "${")) return pushPrefix(s, prefix);
    _ = try expandCall(s, prefix);
    return true;
}

/// Whether a macro's call starts `n` characters ahead: `${`, spaces or
/// tabs, `?` or not, then a letter or `_`
pub fn isCall(s: *const Scanner, n: usize) bool {
    const src = &s.source;
    if (src.peekAt(n) != '$' or src.peekAt(n + 1) != '{') return false;
    var k = n + 2;
    while (src.peekAt(k)) |c| : (k += 1) if (c != ' ' and c != '\t') break;
    if (src.peekAt(k) == '?') k += 1;
    return Scanner.isIdStart(src.peekAt(k));
}

/// An environment variable at the next token, what is written before it
/// joined to its value (none in a string); whether there was one
pub fn variable(s: *Scanner, in_string: bool) Error!bool {
    const n = if (in_string) 0 else prefixLength(s);
    const src = &s.source;
    if (src.peekAt(n) != '$' or src.peekAt(n + 1) != '(') return false;
    var k = n + 2;
    if (!isNameStart(src.peekAt(k))) return false;
    while (isNameStart(src.peekAt(k)) or std.ascii.isDigit(src.peekAt(k) orelse 0)) k += 1;
    if (src.peekAt(k) != ')') return false;
    const prefix = try takePrefix(s, n);
    const at = src.here();
    const outer = src.current();
    src.skip(2);
    const name = try s.take(k - n - 2);
    src.skip(1);
    const value = s.env.get(s.env.ctx, name) orelse {
        try s.report(.@"error", "unknown_env_var", at, outer, "the environment variable '{s}' is not set", .{name});
        _ = try pushPrefix(s, prefix);
        return true;
    };
    try s.report(.warning, "skein_environment", at, outer, "the plan reads the environment variable '{s}', so it reads differently where that is set differently", .{name});
    if (value.len > 0) try src.push(.expansion, value, at, outer);
    _ = try pushPrefix(s, prefix);
    return true;
}

/// Expands the call at the next character, then `prefix` before it: null
/// in a string; whether it expanded to nothing
pub fn expandCall(s: *Scanner, prefix: ?Macros.Piece) Error!bool {
    const written = try readCall(s) orelse return pushPrefix(s, prefix);
    const optional = std.mem.startsWith(u8, written.name, "?");
    const name = if (optional) written.name[1..] else written.name;
    const c = try s.arena.create(Source.Call);
    c.* = .{ .name = name, .at = written.at, .outer = written.outer };
    const macro = s.macros.get(name) orelse {
        if (optional) return emptyExpansion(s, prefix);
        try s.report(.@"error", "undefined_macro", written.at, written.outer, "there is no macro '{s}'", .{name});
        return pushPrefix(s, prefix);
    };
    if (c.depth() > Source.max_depth) {
        try s.report(.@"error", "macro_stack_overflow", written.at, written.outer, "macros call macros more than {d} deep", .{Source.max_depth});
        return pushPrefix(s, prefix);
    }
    const args = try s.arena.alloc(Macros.Arg, written.args.len + 1);
    args[0] = .{ .text = written.name, .at = written.at.after("${") };
    @memcpy(args[1..], written.args);
    const e = try Macros.expand(s.arena, macro, c, args);
    if (e.skipped > 0) try s.report(.warning, "skein_macro_argument_skipped", written.at, written.outer, "a ${{n}} right after the same ${{n}} in the body of '{s}' is left as written, as tj3 leaves it", .{name});
    if (e.backslash) try s.report(.warning, "skein_macro_argument_backslash", written.at, written.outer, "an argument has a backslash before a digit or a backslash, which tj3 may not put in as written", .{});
    if (e.isEmpty()) return emptyExpansion(s, prefix);
    var k = e.pieces.len;
    while (k > 0) {
        k -= 1;
        const p = e.pieces[k];
        if (p.text.len > 0) try s.source.push(.expansion, p.text, p.at, p.call);
    }
    _ = try pushPrefix(s, prefix);
    return false;
}

/// tj3 drops what is written right before a call that expands to nothing
fn emptyExpansion(s: *Scanner, prefix: ?Macros.Piece) Error!bool {
    const p = prefix orelse return true;
    if (p.text.len > 0) try s.report(.warning, "skein_empty_expansion", p.at, p.call, "this call expands to nothing, so '{s}', written right before it, is dropped, as tj3 drops it", .{p.text});
    return true;
}

const Written = struct {
    at: Source.Position,
    outer: ?*const Source.Call,
    /// as written, `?` and all
    name: []const u8,
    args: []const Macros.Arg,
};

/// The call at the next character, taken: its name and its arguments in
/// double quotes; null, reported, when it is not written so
fn readCall(s: *Scanner) Error!?Written {
    const at = s.source.here();
    const outer = s.source.current();
    const rest = s.source.remaining();
    var i: usize = 2;
    var quoted = false;
    const close = while (i < rest.len) : (i += 1) {
        const c = rest[i];
        if (quoted) {
            if (c == '\\' and i + 1 < rest.len and rest[i + 1] == '"') i += 1 else if (c == '"') quoted = false;
        } else if (c == '"') quoted = true else if (c == '}') break i;
    } else {
        s.source.skip(rest.len);
        try s.unterminated(at, outer, "a macro's call");
        return null;
    };
    s.source.skip(close + 1);
    const raw = rest[2..close];
    const lead = raw.len - std.mem.trimStart(u8, raw, " \t\n\r").len;
    const text = std.mem.trim(u8, raw, " \t\n\r");
    // the name ends at the first space: a tab or a line break is in it
    const name_end = std.mem.findScalar(u8, text, ' ') orelse text.len;
    var args: std.ArrayList(Macros.Arg) = .empty;
    var j = name_end;
    while (true) {
        while (j < text.len and std.mem.findScalar(u8, " \t\n\r", text[j]) != null) j += 1;
        if (j >= text.len) break;
        const arg_at = at.after(rest[0 .. 2 + lead + j + 1]);
        if (text[j] != '"') return junk(s, arg_at, outer);
        var value: std.ArrayList(u8) = .empty;
        j += 1;
        while (true) : (j += 1) {
            if (j >= text.len or text[j] == '\n') return junk(s, arg_at, outer);
            if (text[j] == '\\' and j + 1 < text.len and text[j + 1] == '"') {
                j += 1;
            } else if (text[j] == '"') break;
            try value.append(s.arena, text[j]);
        }
        j += 1;
        try args.append(s.arena, .{ .text = value.items, .at = arg_at });
    }
    return .{ .at = at, .outer = outer, .name = text[0..name_end], .args = args.items };
}

fn junk(s: *Scanner, at: Source.Position, outer: ?*const Source.Call) Error!?Written {
    try s.report(.@"error", "junk_at_eom", at, outer, "a macro's arguments are each written in double quotes, on one line", .{});
    return null;
}

/// How many characters before a call or a variable are joined to it
fn prefixLength(s: *const Scanner) usize {
    var n: usize = 0;
    while (s.source.peekAt(n)) |c| : (n += 1) {
        if (!std.ascii.isAlphanumeric(c) and std.mem.findScalar(u8, "_->:.+", c) == null) break;
    }
    return n;
}

fn takePrefix(s: *Scanner, n: usize) Error!Macros.Piece {
    const at = s.source.here();
    const outer = s.source.current();
    return .{ .text = try s.take(n), .at = at, .call = outer };
}

/// Reads `prefix` next; false, for a call that did not expand to nothing
fn pushPrefix(s: *Scanner, prefix: ?Macros.Piece) Error!bool {
    const p = prefix orelse return false;
    if (p.text.len > 0) try s.source.push(.expansion, p.text, p.at, p.call);
    return false;
}

fn isNameStart(c: ?u8) bool {
    const ch = c orelse return false;
    return std.ascii.isUpper(ch) or ch == '_';
}
