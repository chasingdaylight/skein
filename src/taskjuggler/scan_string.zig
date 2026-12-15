//! Strings as tj3 reads them (#471; the second reading on #457, questions
//! 5 and 6): in double or single quotes, over lines if need be, `\"` and
//! `\'` the only escapes; or between the cut marks `-8<-` and `->8-`, the
//! first line's indentation taken off each line. Macro calls in them are
//! expanded; an environment variable only on the line of the opening quote.

const std = @import("std");

const Scanner = @import("Scanner.zig");
const Token = @import("Token.zig");
const scan_macro = @import("scan_macro.zig");

const Error = Scanner.Error;

/// A string in quotes
pub fn quoted(s: *Scanner) Error!Token {
    const src = &s.source;
    const at = src.here();
    const call = src.current();
    // zwanzig-disable-next-line optional-unwrap -- called on a quote
    const q = src.next().?;
    var out: std.ArrayList(u8) = .empty;
    var line_start: usize = 0;
    var first_line = true;
    while (true) {
        const c = src.peek() orelse {
            try s.unterminated(at, call, "a string");
            break;
        };
        if (c == '\\' and src.peekAt(1) == q) {
            try out.append(s.arena, q);
            src.skip(2);
            continue;
        }
        if (c == q) {
            src.skip(1);
            break;
        }
        if (try expansion(s, out.items.len > line_start)) continue;
        if (first_line and try scan_macro.variable(s, true)) continue;
        if (c == '\n') {
            first_line = false;
            line_start = out.items.len + 1;
        }
        try out.append(s.arena, c);
        src.skip(1);
    }
    return .{ .kind = .string, .text = out.items, .at = at, .call = call };
}

/// A string between cut marks
pub fn cut(s: *Scanner) Error!Token {
    const src = &s.source;
    const at = src.here();
    const call = src.current();
    src.skip(4);
    while (src.peek()) |c| {
        if (c == '\n') break;
        if (c != ' ' and c != '\t') {
            try s.report(.@"error", "junk_after_cut", src.here(), src.current(), "only spaces may follow -8<- on its line", .{});
            while (src.peek()) |d| : (src.skip(1)) if (d == '\n') break;
            break;
        }
        src.skip(1);
    } else {
        try s.unterminated(at, call, "a string");
        return .{ .kind = .string, .text = "", .at = at, .call = call };
    }
    src.skip(1);
    var n: usize = 0;
    while (isBlank(src.peekAt(n))) n += 1;
    const indent = try s.arena.alloc(u8, n);
    for (indent, 0..) |*b, i| b.* = src.peekAt(i) orelse ' ';
    var out: std.ArrayList(u8) = .empty;
    lines: while (true) {
        var k: usize = 0;
        while (isBlank(src.peekAt(k))) k += 1;
        if (s.sees(k, "->8-")) {
            src.skip(k + 4);
            break;
        }
        var i: usize = 0;
        while (i < indent.len and src.peek() == indent[i]) : (i += 1) src.skip(1);
        const line_start = out.items.len;
        while (src.peek()) |c| {
            if (try expansion(s, out.items.len > line_start)) continue;
            try out.append(s.arena, c);
            src.skip(1);
            if (c == '\n') continue :lines;
        }
        try s.unterminated(at, call, "a string");
        break;
    }
    return .{ .kind = .string, .text = out.items, .at = at, .call = call };
}

/// Expands a macro's call at the next character; whether there was one.
/// `before`: the string has text on this line before the call.
fn expansion(s: *Scanner, before: bool) Error!bool {
    if (!scan_macro.isCall(s, 0)) return false;
    const at = s.source.here();
    const outer = s.source.current();
    if (try scan_macro.expandCall(s, null) and before)
        try s.report(.warning, "skein_empty_expansion", at, outer, "this call expands to nothing, and tj3 then drops the string's text before it on this line; Skein keeps it", .{});
    return true;
}

fn isBlank(c: ?u8) bool {
    return c == ' ' or c == '\t';
}
