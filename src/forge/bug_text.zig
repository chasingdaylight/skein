//! What a bug's issue says it is against: the IDs of a `Requirements:` line,
//! of a `### Requirements` section (as an issue form writes it), and of
//! `%[ID]` references, outside code. `none` there says it is against no
//! requirement: one that is missing.

const std = @import("std");

const Forge = @import("Forge.zig");

pub const Trace = struct {
    /// the IDs named, as written, each once
    ids: []const []const u8 = &.{},
    /// the issue says it is against no requirement
    none: bool = false,
};

pub fn parse(arena: std.mem.Allocator, body: []const u8) std.mem.Allocator.Error!Trace {
    var ids: std.ArrayList([]const u8) = .empty;
    var none = false;
    var fence: ?[]const u8 = null;
    var in_section = false;
    var lines = std.mem.splitScalar(u8, body, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (fenceOf(line)) |f| {
            if (fence) |open| {
                if (std.mem.startsWith(u8, line, open)) fence = null;
            } else fence = f;
            continue;
        }
        if (fence != null) continue;
        if (line.len > 0 and line[0] == '#') {
            in_section = isLabel(std.mem.trim(u8, line, "# \t"));
            continue;
        }
        if (in_section) {
            if (!std.mem.eql(u8, line, "_No response_")) try words(arena, line, &ids, &none);
            continue;
        }
        const plain = std.mem.trimStart(u8, line, " \t>-*");
        if (labelEnd(plain)) |end| {
            try words(arena, std.mem.trimStart(u8, plain[end..], " \t*_"), &ids, &none);
            continue;
        }
        try references(arena, line, &ids);
    }
    return .{ .ids = ids.items, .none = none };
}

/// The fence a line opens or closes, "```" or "~~~"
fn fenceOf(line: []const u8) ?[]const u8 {
    if (std.mem.startsWith(u8, line, "```")) return "```";
    if (std.mem.startsWith(u8, line, "~~~")) return "~~~";
    return null;
}

fn isLabel(s: []const u8) bool {
    return std.ascii.eqlIgnoreCase(s, "requirements") or std.ascii.eqlIgnoreCase(s, "requirement");
}

/// Where the text after `Requirements:` starts; null when the line is no such label
fn labelEnd(s: []const u8) ?usize {
    const colon = std.mem.findScalar(u8, s, ':') orelse return null;
    if (!isLabel(std.mem.trimEnd(u8, s[0..colon], "*_ "))) return null;
    return colon + 1;
}

/// The IDs of a list, separated by commas, semicolons or spaces
fn words(arena: std.mem.Allocator, s: []const u8, ids: *std.ArrayList([]const u8), none: *bool) !void {
    var it = std.mem.tokenizeAny(u8, s, ", \t;");
    while (it.next()) |w| {
        var id = std.mem.trim(u8, w, "`*_.()");
        if (std.mem.startsWith(u8, id, "%[")) id = id[2..];
        id = std.mem.trimEnd(u8, id, "]");
        if (std.ascii.eqlIgnoreCase(id, "none")) {
            none.* = true;
            continue;
        }
        if (id.len == 0 or Forge.isRef(id)) continue;
        try add(arena, ids, id);
    }
}

/// The `%[ID]` references of a line, outside code spans
fn references(arena: std.mem.Allocator, line: []const u8, ids: *std.ArrayList([]const u8)) !void {
    var in_code = false;
    var at: usize = 0;
    while (at < line.len) : (at += 1) {
        if (line[at] == '`') in_code = !in_code;
        if (in_code or !std.mem.startsWith(u8, line[at..], "%[")) continue;
        const close = std.mem.findScalarPos(u8, line, at, ']') orelse return;
        const inner = std.mem.trim(u8, line[at + 2 .. close], " ");
        const id = inner[0 .. std.mem.findScalar(u8, inner, ' ') orelse inner.len];
        if (id.len > 0 and !Forge.isRef(id)) try add(arena, ids, id);
        at = close;
    }
}

fn add(arena: std.mem.Allocator, ids: *std.ArrayList([]const u8), id: []const u8) !void {
    for (ids.items) |had| if (std.mem.eql(u8, had, id)) return;
    try ids.append(arena, id);
}
