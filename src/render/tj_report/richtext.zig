//! TaskJuggler's rich text (a report's headline, caption, prolog and the
//! others; #482) as Markdown, by the markup its manual describes: headings
//! `== ==`, `*` and `#` lists, a line of four dashes, lines that start
//! with a space as they are, `''italic''`, `'''bold'''`, `''''code''''`,
//! links `[URL text]` and `[[page|text]]`, and the generators: a report
//! (`<[report id="x"]>`) put in its place, a `query` answered. What Skein
//! does not render (colors, navigators, other generators) is left out.

// cspell:ignore fcol nowiki reportlink
const std = @import("std");

pub const Error = std.mem.Allocator.Error;

/// What the generators draw on
pub const Generators = struct {
    ctx: *const anyopaque,
    /// the Markdown of the report `id`, put in the text's place; null when there is none
    report: *const fn (ctx: *const anyopaque, id: []const u8) Error!?[]const u8,
    /// the value of a `query` of `attribute`; null when Skein does not know it
    query: *const fn (ctx: *const anyopaque, attribute: []const u8) Error!?[]const u8,
    /// the file name of the report `id`, for a link; null when there is none
    link: *const fn (ctx: *const anyopaque, id: []const u8) Error!?[]const u8,
};

/// `text` as Markdown blocks, each ended by a blank line
pub fn markdown(a: std.mem.Allocator, text: []const u8, g: Generators) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    var code = false;
    var list = false;
    while (it.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, " \t\r");
        if (line.len > 0 and line[0] == ' ' and std.mem.trim(u8, line, " ").len > 0) {
            if (!code) try out.appendSlice(a, "```text\n");
            code = true;
            try out.print(a, "{s}\n", .{line[1..]});
            continue;
        }
        if (code) try out.appendSlice(a, "```\n\n");
        code = false;
        const t = std.mem.trimStart(u8, line, " \t");
        if (t.len == 0) {
            if (list) try out.append(a, '\n');
            list = false;
            if (out.items.len > 0 and !std.mem.endsWith(u8, out.items, "\n\n")) try out.append(a, '\n');
            continue;
        }
        if (heading(t)) |h| {
            try out.print(a, "{s} {s}\n\n", .{ "####"[0 .. h.level + 1], try spans(a, h.text, g) });
        } else if (std.mem.eql(u8, t, "----")) {
            try out.appendSlice(a, "\n---\n\n");
        } else if (marker(t)) |m| {
            list = true;
            for (1..m.depth) |_| try out.appendSlice(a, "   ");
            try out.print(a, "{s} {s}\n", .{ if (m.numbered) "1." else "-", try spans(a, m.text, g) });
        } else if (generator(t)) |gen| {
            if (std.mem.eql(u8, gen.name, "report")) if (param(gen.params, "id")) |id| if (try g.report(g.ctx, id)) |md| {
                try out.print(a, "{s}\n", .{std.mem.trimEnd(u8, md, "\n")});
            };
            try out.append(a, '\n');
        } else try out.print(a, "{s}\n", .{try spans(a, t, g)});
    }
    if (code) try out.appendSlice(a, "```\n");
    const trimmed = std.mem.trim(u8, out.items, "\n");
    if (trimmed.len == 0) return "";
    return a.print("{s}\n\n", .{trimmed});
}

const Heading = struct { level: usize, text: []const u8 };

/// `== A ==`, `=== B ===`, `==== C ====`: levels 1 to 3
fn heading(t: []const u8) ?Heading {
    var n: usize = 0;
    while (n < t.len and t[n] == '=') n += 1;
    if (n < 2 or n > 4 or !std.mem.endsWith(u8, t, t[0..n]) or t.len < 2 * n) return null;
    return .{ .level = n - 1, .text = std.mem.trim(u8, t[n .. t.len - n], " \t") };
}

const Marker = struct { depth: usize, numbered: bool, text: []const u8 };

/// `* a`, `** b`, `# c`: a list item and its depth
fn marker(t: []const u8) ?Marker {
    const c = t[0];
    if (c != '*' and c != '#') return null;
    var n: usize = 0;
    while (n < t.len and t[n] == c) n += 1;
    if (n > 3 or n >= t.len or t[n] != ' ') return null;
    return .{ .depth = n, .numbered = c == '#', .text = std.mem.trim(u8, t[n..], " ") };
}

const Generator = struct { name: []const u8, params: []const u8 };

/// `<[name a="b" ]>` alone on its line
fn generator(t: []const u8) ?Generator {
    if (!std.mem.startsWith(u8, t, "<[") or !std.mem.endsWith(u8, t, "]>")) return null;
    const inner = std.mem.trim(u8, t[2 .. t.len - 2], " ");
    const space = std.mem.findScalar(u8, inner, ' ') orelse inner.len;
    return .{ .name = inner[0..space], .params = inner[space..] };
}

/// The value of `name="v"` or `name='v'` among `params`
fn param(params: []const u8, name: []const u8) ?[]const u8 {
    var at: usize = 0;
    while (std.mem.findPos(u8, params, at, name)) |i| {
        at = i + name.len;
        if (i > 0 and params[i - 1] != ' ') continue;
        var j = at;
        while (j < params.len and params[j] == ' ') j += 1;
        if (j >= params.len or params[j] != '=') continue;
        j += 1;
        while (j < params.len and params[j] == ' ') j += 1;
        if (j >= params.len or (params[j] != '"' and params[j] != '\'')) continue;
        const close = std.mem.findScalarPos(u8, params, j + 1, params[j]) orelse return null;
        return params[j + 1 .. close];
    }
    return null;
}

/// The inline markup of `t` as Markdown
pub fn spans(a: std.mem.Allocator, t: []const u8, g: Generators) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < t.len) {
        const rest = t[i..];
        if (std.mem.startsWith(u8, rest, "<nowiki>")) {
            const end = std.mem.find(u8, rest, "</nowiki>") orelse rest.len;
            try out.appendSlice(a, rest["<nowiki>".len..end]);
            i += @min(rest.len, end + "</nowiki>".len);
        } else if (std.mem.startsWith(u8, rest, "<fcol:")) {
            i += (std.mem.findScalar(u8, rest, '>') orelse rest.len - 1) + 1;
        } else if (std.mem.startsWith(u8, rest, "</fcol>")) {
            i += "</fcol>".len;
        } else if (std.mem.startsWith(u8, rest, "<-")) {
            const end = std.mem.find(u8, rest, "->") orelse {
                try out.appendSlice(a, rest);
                break;
            };
            try generated(a, &out, std.mem.trim(u8, rest[2..end], " "), g);
            i += end + 2;
        } else if (std.mem.startsWith(u8, rest, "[[")) {
            const end = std.mem.find(u8, rest, "]]") orelse {
                try out.appendSlice(a, rest);
                break;
            };
            try page(a, &out, rest[2..end]);
            i += end + 2;
        } else if (rest[0] == '[' and isUrl(rest[1..])) {
            const end = std.mem.findScalar(u8, rest, ']') orelse {
                try out.appendSlice(a, rest);
                break;
            };
            const inner = rest[1..end];
            const space = std.mem.findScalar(u8, inner, ' ');
            const url = inner[0 .. space orelse inner.len];
            const label = if (space) |s| std.mem.trim(u8, inner[s..], " ") else url;
            try out.print(a, "[{s}]({s})", .{ label, url });
            i += end + 1;
        } else if (rest[0] == '\'' and quotes(rest) >= 2) {
            const n = quotes(rest);
            const close = findQuotes(rest[n..], n) orelse {
                try out.appendSlice(a, rest[0..n]);
                i += n;
                continue;
            };
            // code as written; bold and italic may hold other markup
            const inner = if (n == 4) rest[n .. n + close] else try spans(a, rest[n .. n + close], g);
            const mark = switch (n) {
                2 => "*",
                3 => "**",
                4 => "`",
                else => "***",
            };
            try out.print(a, "{s}{s}{s}", .{ mark, inner, mark });
            i += n + close + n;
        } else {
            try out.append(a, rest[0]);
            i += 1;
        }
    }
    return out.items;
}

fn isUrl(s: []const u8) bool {
    for ([_][]const u8{ "http://", "https://", "mailto:", "ftp://" }) |p| if (std.mem.startsWith(u8, s, p)) return true;
    return false;
}

/// How many apostrophes `s` starts with, at most 5
fn quotes(s: []const u8) usize {
    var n: usize = 0;
    while (n < s.len and n < 5 and s[n] == '\'') n += 1;
    return n;
}

/// Where a run of exactly `n` apostrophes starts in `s`
fn findQuotes(s: []const u8, n: usize) ?usize {
    var i: usize = 0;
    while (i < s.len) {
        if (s[i] != '\'') {
            i += 1;
            continue;
        }
        var run: usize = 0;
        while (i + run < s.len and s[i + run] == '\'') run += 1;
        if (run == n) return i;
        i += run;
    }
    return null;
}

/// `[[page]]`, `[[page|text]]`, `[[File:a.png]]`: a page beside it, or an image
fn page(a: std.mem.Allocator, out: *std.ArrayList(u8), inner: []const u8) Error!void {
    const bar = std.mem.findScalar(u8, inner, '|');
    const target = inner[0 .. bar orelse inner.len];
    const label = if (bar) |b| inner[b + 1 ..] else target;
    if (std.mem.startsWith(u8, target, "File:")) return out.print(a, "![{s}]({s})", .{ if (bar != null) label else "", target["File:".len..] });
    try out.print(a, "[{s}]({s}.md)", .{ label, target });
}

/// An inline generator: `query attribute="name"`, `reportlink id="x"`
fn generated(a: std.mem.Allocator, out: *std.ArrayList(u8), inner: []const u8, g: Generators) Error!void {
    const space = std.mem.findScalar(u8, inner, ' ') orelse inner.len;
    const name = inner[0..space];
    const params = inner[space..];
    if (std.mem.eql(u8, name, "query")) {
        const attribute = param(params, "attribute") orelse return;
        if (try g.query(g.ctx, attribute)) |v| try out.appendSlice(a, v);
    } else if (std.mem.eql(u8, name, "reportlink")) {
        const id = param(params, "id") orelse return;
        if (try g.link(g.ctx, id)) |file| try out.print(a, "[{s}]({s}.md)", .{ file, file });
    }
}
