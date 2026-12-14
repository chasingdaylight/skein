//! `extend task` and `extend resource` (#471; the fourth reading on #457,
//! question 2): each attribute declared becomes a keyword of tasks or
//! resources, its ID the word, its value by its kind: a date, a number, a
//! string, or for a reference a URL and a block of labels.

const std = @import("std");

const Context = @import("Context.zig");
const Keyword = @import("Keyword.zig");
const P = @import("Part.zig");
const Parser = @import("Parser.zig");
const Tree = @import("Tree.zig");
const old_exports = @import("old_exports.zig");

const Error = Parser.Error;

/// 0 for tasks, 1 for resources
pub fn index(context: Context.Name) ?usize {
    return switch (context) {
        .task => 0,
        .resource => 1,
        else => null,
    };
}

pub fn find(p: *Parser, e: usize, word: []const u8) ?Context.Attr {
    for (p.extensions[e].items) |at| if (std.mem.eql(u8, at.keyword.word, word)) return at;
    return null;
}

/// Adds the attributes `node` declares
pub fn extend(p: *Parser, node: Tree.Node) Error!void {
    const e: usize = if (node.values[0].token.is(.id, "task")) 0 else 1;
    const declared = switch (node.values[1]) {
        .block => |b| b,
        else => return,
    };
    for (declared) |d| {
        const id = d.values[0].token;
        if (!std.ascii.isUpper(id.text[0]) and !try old_exports.lowercaseId(p, id)) {
            try p.scanner.report(.@"error", "extend_id_cap", id.at, id.call, "the ID of an attribute of your own starts with a capital letter: '{s}'", .{id.text});
            continue;
        }
        if (find(p, e, id.text) != null) {
            try p.scanner.report(.@"error", "extend_redefinition", id.at, id.call, "the attribute '{s}' is declared already", .{id.text});
            continue;
        }
        var at: Context.Attr = .{ .keyword = undefined };
        switch (d.values[2]) {
            .block => |b| for (b) |x| {
                if (std.mem.eql(u8, x.keyword.word, "scenariospecific")) at.scenario = true;
                if (std.mem.eql(u8, x.keyword.word, "inherit")) at.parent = true;
            },
            else => {},
        }
        const k = try p.arena.create(Keyword);
        k.* = .{ .word = id.text, .parts = parts(d.keyword.word) };
        at.keyword = k;
        try p.extensions[e].append(p.arena, at);
    }
}

const date_parts: []const P.Part = &.{P.date};
const number_parts: []const P.Part = &.{.{ .number = "value" }};
const reference_parts: []const P.Part = &.{ P.string("URL"), P.block(.reference) };
const string_parts: []const P.Part = &.{P.string("STRING")};

fn parts(kind: []const u8) []const P.Part {
    const eql = std.mem.eql;
    if (eql(u8, kind, "date")) return date_parts;
    if (eql(u8, kind, "number")) return number_parts;
    if (eql(u8, kind, "reference")) return reference_parts;
    return string_parts;
}
