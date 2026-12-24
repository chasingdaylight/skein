//! The IDs written in a TaskJuggler file (#480): the token a property is
//! declared with, and which part of a reference names which property.
//! `t.radio` names `t.radio`, and its `t` the task `t`; `!radio` names
//! the sibling, its `!` writing no ID.

const std = @import("std");

const Plan = @import("../taskjuggler/model/Plan.zig");
const Property = @import("../taskjuggler/model/Property.zig");
const Token = @import("../taskjuggler/Token.zig");

/// The token of the ID a property is declared with; null when none is written
pub fn idToken(prop: *const Property) ?Token {
    const n = prop.node orelse return null;
    if (n.values.len == 0) return null;
    return switch (n.values[0]) {
        .group => |g| g[0].token,
        else => null,
    };
}

/// Whether the IDs of `kind` are written with their parents' (`t.radio`)
pub fn nested(kind: Property.Kind) bool {
    return kind == .task or kind == .report;
}

/// How many levels above the property a reference names is the one the
/// byte `at` of its text names: the parts after it, one a level
pub fn levelAt(text: []const u8, at: usize) usize {
    return std.mem.count(u8, text[@min(at, text.len)..], ".");
}

/// Bytes of a reference's text
pub const Span = struct { start: usize, end: usize };

/// The part of a reference's text that names the property `level` levels
/// above the one it names; null when that is not written
pub fn segment(text: []const u8, level: usize) ?Span {
    var bangs: usize = 0;
    while (bangs < text.len and text[bangs] == '!') bangs += 1;
    var end = text.len;
    var l: usize = 0;
    while (true) : (l += 1) {
        const dot = std.mem.findScalarLast(u8, text[bangs..end], '.');
        const start = if (dot) |d| bangs + d + 1 else bangs;
        if (l == level) return .{ .start = start, .end = end };
        if (dot == null) return null;
        end = start - 1;
    }
}

/// The property `level` levels above `i`, as far as there are parents
pub fn ancestor(plan: *Plan, i: u32, level: usize) u32 {
    if (!nested(plan.get(i).kind)) return i;
    var at = i;
    for (0..level) |_| at = plan.get(at).parent orelse break;
    return at;
}

/// How many levels `of` is above `i`, itself none; null when it is not
pub fn distance(plan: *Plan, i: u32, of: u32) ?usize {
    if (!nested(plan.get(i).kind)) return if (i == of) 0 else null;
    var at: ?u32 = i;
    var d: usize = 0;
    while (at) |x| : (d += 1) {
        if (x == of) return d;
        at = plan.get(x).parent;
    }
    return null;
}
