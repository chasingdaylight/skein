//! The macros tj3 defines itself (#471; the fourth reading on #457,
//! question 8): `projectstart`, `projectend` and `now` in the default
//! format, `today` in the header's `timeformat`. They are set once the
//! header's interval is read; `now` in the header sets `now` and `today`
//! again, `markdate` sets `today`. Times are in UTC: zones by name wait for
//! the scheduler (#472).

const std = @import("std");

const Token = @import("../Token.zig");
const timeformat = @import("../timeformat.zig");
const Parser = @import("Parser.zig");
const Tree = @import("Tree.zig");

const Error = Parser.Error;
const Seconds = timeformat.Seconds;

/// tj3's default timing resolution, which a month is rounded down to
const resolution: Seconds = 3600;

pub const Clock = struct {
    now: Seconds,
    today_format: []const u8 = "%Y-%m-%d",
};

/// The project's interval read: all four
pub fn header(p: *Parser, t: Token, interval: Tree.Value) Error!void {
    const parts = interval.group;
    const start = dateOf(parts[0]) orelse return;
    var end = start;
    if (parts.len == 3) end = switch (parts[2]) {
        .group => |g| if (g.len == 2) start + span(g) else dateOf(parts[2]) orelse return,
        else => dateOf(parts[2]) orelse return,
    };
    try define(p, t, "projectstart", try timeformat.default(p.arena, start, 0));
    try define(p, t, "projectend", try timeformat.default(p.arena, end, 0));
    try setNow(p, t, p.clock.now);
}

/// `now`, `markdate` or `timeformat` in the header, read
pub fn attribute(p: *Parser, n: Tree.Node) Error!void {
    const word = n.keyword.word;
    if (std.mem.eql(u8, word, "timeformat")) p.clock.today_format = n.values[0].token.text;
    const at = dateOf(n.values[0]) orelse return;
    if (std.mem.eql(u8, word, "now")) {
        p.clock.now = at;
        try setNow(p, n.token, at);
    }
    if (std.mem.eql(u8, word, "markdate")) try define(p, n.token, "today", try timeformat.format(p.arena, p.clock.today_format, at, 0));
}

fn setNow(p: *Parser, t: Token, at: Seconds) Error!void {
    try define(p, t, "now", try timeformat.default(p.arena, at, 0));
    try define(p, t, "today", try timeformat.format(p.arena, p.clock.today_format, at, 0));
}

fn define(p: *Parser, t: Token, name: []const u8, body: []const u8) Error!void {
    _ = try p.scanner.macros.define(p.arena, name, body, t.at);
}

/// The moment a date value names: a date, or one reckoned from one
pub fn dateOf(v: Tree.Value) ?Seconds {
    switch (v) {
        .token => |t| return switch (t.value) {
            .date => |d| timeformat.seconds(d, 0),
            else => null,
        },
        .group => |g| {
            if (g.len != 4) return null;
            const from = dateOf(g[1]) orelse return null;
            const s = span(g[3].group);
            return if (g[2].token.is(.literal, "-")) from - s else from + s;
        },
        else => return null,
    }
}

/// A number and a unit as calendar time: a month 30.4167 days and a year 365
fn span(g: []const Tree.Value) Seconds {
    const n: f64 = switch (g[0].token.value) {
        .integer => |i| @floatFromInt(i),
        .float => |f| f,
        else => 0,
    };
    const unit = g[1].token.text;
    const per: f64 = if (eql(unit, "min")) 60 else if (eql(unit, "h")) 3600 else if (eql(unit, "d")) 86400 else if (eql(unit, "w")) 7 * 86400 else if (eql(unit, "m")) 30.4167 * 86400 else 365 * 86400;
    const s: Seconds = @intFromFloat(@floor(n * per));
    return if (eql(unit, "m")) s - @mod(s, resolution) else s;
}

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}
