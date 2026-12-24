//! TaskJuggler's language parsed by the table of its keywords (#471): the
//! project header, then the keywords of each context, each by the parts of
//! its syntax, as a tree (`Tree.zig`). Errors are tj3's `no_reduce`, with
//! what was expected instead; Skein reports each one and reads on.

// cspell:ignore unexpctd

const std = @import("std");
const Allocator = std.mem.Allocator;

const Macros = @import("../Macros.zig");
const Message = @import("../Message.zig");
const Scanner = @import("../Scanner.zig");
const Token = @import("../Token.zig");
const Context = @import("Context.zig");
const Keyword = @import("Keyword.zig");
const Tree = @import("Tree.zig");
const old_exports = @import("old_exports.zig");
const parse_extend = @import("parse_extend.zig");
const parse_include = @import("parse_include.zig");
const parse_part = @import("parse_part.zig");
const predefined = @import("predefined.zig");
const project = @import("project.zig");
const report = @import("report.zig");
const resource = @import("resource.zig");
const retired = @import("retired.zig");
const task = @import("task.zig");

const Parser = @This();

pub const Error = Allocator.Error;

/// Reads the file an `include` names, from the file that names it; null when it cannot
pub const Loader = struct {
    ctx: ?*anyopaque = null,
    read: *const fn (ctx: ?*anyopaque, arena: Allocator, from: []const u8, name: []const u8) Error!?Loaded = none,

    pub const Loaded = struct { path: []const u8, text: []const u8 };

    fn none(_: ?*anyopaque, _: Allocator, _: []const u8, _: []const u8) Error!?Loaded {
        return null;
    }
};

pub const Options = struct {
    loader: Loader = .{},
    env: Scanner.Env = .{},
    /// the moment of the `now` and `today` macros, until the file sets `now`:
    /// tj3 takes the clock, cut to the hour
    now: i64 = 0,
};

pub const Parsed = struct {
    nodes: []const Tree.Node,
    messages: []const Message,
    /// the attributes `extend` declares, of tasks and of resources
    extensions: [2][]const Context.Attr,
    /// the macros as defined at the end, tj3's own among them
    macros: *const Macros,
};

/// Where a body ends: at the end of the text, at its `}`, or at the end of an included file
pub const End = enum { text, brace, file };

arena: Allocator,
scanner: *Scanner,
loader: Loader,
clock: predefined.Clock,
/// the next token, once looked at
look: ?Token = null,
/// what optional parts passed over would have taken, for the next error
skipped: std.ArrayList([]const u8) = .empty,
/// the scenarios declared, for `plan:` before a value
scenarios: std.ArrayList([]const u8) = .empty,
/// attributes of the user's own (`extend`), of tasks and of resources
extensions: [2]std.ArrayList(Context.Attr) = .{ .empty, .empty },
/// whether the project header has been read
has_project: bool = false,
/// whether a macro or an include has come before the header
prolog: bool = false,
/// the scenario a `purge` gave, which stays in effect after it, as in tj3, to
/// a keyword with a scenario prefix or the next task, resource, account or shift
purged: ?Token = null,
/// the file read and the files it includes, to the one read now
including: std.ArrayList([]const u8) = .empty,

pub fn parse(arena: Allocator, file: []const u8, text: []const u8, options: Options) Error!Parsed {
    const scanner = try arena.create(Scanner);
    scanner.* = try .init(arena, file, text, options.env);
    var p: Parser = .{ .arena = arena, .scanner = scanner, .loader = options.loader, .clock = .{ .now = options.now } };
    try p.including.append(arena, file);
    const nodes = try p.body(.properties, .text);
    return .{ .nodes = nodes, .messages = scanner.messages.items, .extensions = .{ p.extensions[0].items, p.extensions[1].items }, .macros = &scanner.macros };
}

/// The keywords of `context` up to where it ends
pub fn body(p: *Parser, context: Context.Name, end: End) Error![]const Tree.Node {
    var out: std.ArrayList(Tree.Node) = .empty;
    while (true) {
        const t = try p.peek();
        switch (t.kind) {
            .end_of_text, .end_of_file => {
                if (end == .file and t.kind == .end_of_file) {
                    _ = try p.take();
                } else if (end != .text) try p.unexpected(t, try p.keywordsOf(context, end));
                return out.items;
            },
            .literal => if (end == .brace and t.is(.literal, "}")) {
                _ = try p.take();
                return out.items;
            },
            .id_with_colon => if (hasScenarios(context)) {
                _ = try p.take();
                try p.checkScenario(t);
                p.purged = null;
                const next = try p.peek();
                if (p.find(context, next)) |at| if (at.scenario) {
                    if (try p.keyword(at.keyword, t, context)) |n| try out.append(p.arena, n);
                    continue;
                };
                try p.unexpected(next, try p.scenarioKeywords(context));
                try p.recover(context);
                continue;
            },
            .id => if (p.find(context, t)) |at| {
                const scenario = if (at.scenario) try p.stillPurged(t) else null;
                if (try p.keyword(at.keyword, scenario, context)) |n| try out.append(p.arena, n);
                continue;
            } else if (try old_exports.keyword(p, context, t)) |kw| {
                if (try p.keyword(kw, null, context)) |n| try out.append(p.arena, n);
                continue;
            },
            else => {},
        }
        if (context == .properties and !p.has_project and !p.prolog) {
            try p.unexpectedAs(t, "unexpctd_token", try p.keywordsOf(context, end));
        } else try p.unexpected(t, try p.keywordsOf(context, end));
        _ = try p.take();
        try p.recover(context);
    }
}

/// The keyword `t` names in `context`, with what it is there
fn find(p: *Parser, context: Context.Name, t: Token) ?Context.Attr {
    if (t.kind != .id) return null;
    if (context == .properties and !p.has_project) {
        if (t.is(.id, "project")) return .{ .keyword = &project.project };
        if (t.is(.id, "macro")) return .{ .keyword = &project.macro };
        if (t.is(.id, "include")) return .{ .keyword = &project.include_macro };
        return null;
    }
    if (Context.find(context, t.text)) |at| return at;
    return parse_extend.find(p, parse_extend.index(context) orelse return null, t.text);
}

/// A keyword and its parts; null when they are not written as its syntax says, or it is removed
fn keyword(p: *Parser, kw: *const Keyword, scenario: ?Token, context: Context.Name) Error!?Tree.Node {
    const t = try p.take();
    const current = try retired.check(p, kw, t);
    var values: std.ArrayList(Tree.Value) = .empty;
    for (kw.parts) |part| {
        if (kw == &project.project and part == .block) {
            try predefined.header(p, t, values.items[values.items.len - 1]);
            p.has_project = true;
        }
        const v = try parse_part.part(p, part) orelse {
            try p.recover(context);
            return null;
        };
        try values.append(p.arena, v);
        if (part == .macro_body) try p.scanner.define(values.items[0].token, v.token);
    }
    if (kw == &project.project) p.has_project = true;
    if (kw == &project.macro or kw == &project.include_macro) p.prolog = true;
    if (kw == &project.scenario) try p.scenarios.append(p.arena, values.items[0].token.text);
    if (kw == &task.purge) try p.purgeScenario(context, values.items);
    if (kw == &task.task or kw == &resource.resource or kw == &resource.account or kw == &resource.shift) p.purged = null;
    if (std.mem.eql(u8, kw.word, "include")) try values.append(p.arena, try parse_include.include(p, .{ .keyword = kw, .token = t, .values = values.items }, context));
    const node: Tree.Node = .{ .keyword = kw, .token = t, .scenario = scenario, .values = values.items };
    if (kw == &project.extend) try parse_extend.extend(p, node);
    if (kw == &project.now or kw == &project.markdate or kw == &project.timeformat) try predefined.attribute(p, node);
    if (kw == &report.columns) try retired.checkColumns(p, node);
    return if (current) node else null;
}

/// The scenario `purge` leaves in effect: the one it gives, or the first when it
/// gives none for an attribute that is scenario-specific (the fifth reading on #457, question 4)
fn purgeScenario(p: *Parser, context: Context.Name, values: []const Tree.Value) Error!void {
    if (values[0] != .absent) {
        p.purged = values[0].group[0].token;
        return;
    }
    const at = p.find(context, values[1].token) orelse return;
    if (at.scenario) p.purged = null;
}

/// The scenario a `purge` before gave, which tj3 keeps for the keyword `t`, warned of
fn stillPurged(p: *Parser, t: Token) Error!?Token {
    const s = p.purged orelse return null;
    try p.scanner.report(.warning, "skein_purge_scenario", t.at, t.call, "'{s}' is for the scenario '{s}' that a purge before gave; tj3 keeps it in effect", .{ t.text, s.text });
    return s;
}

fn hasScenarios(context: Context.Name) bool {
    return switch (context) {
        .account, .task, .resource, .shift => true,
        else => false,
    };
}

fn checkScenario(p: *Parser, t: Token) Error!void {
    if (p.scenarios.items.len == 0 and std.mem.eql(u8, t.text, "plan")) return;
    for (p.scenarios.items) |s| if (std.mem.eql(u8, s, t.text)) return;
    try p.scanner.report(.@"error", "unknown_scenario_id", t.at, t.call, "there is no scenario '{s}'", .{t.text});
}

/// The next token, looked at, not taken
pub fn peek(p: *Parser) Error!Token {
    if (p.look) |t| return t;
    const t = try p.scanner.next();
    p.look = t;
    return t;
}

pub fn take(p: *Parser) Error!Token {
    const t = try p.peek();
    p.look = null;
    p.skipped.clearRetainingCapacity();
    return t;
}

/// Reports `t` where one of `expected` should be, as tj3 does
pub fn unexpected(p: *Parser, t: Token, expected: []const []const u8) Error!void {
    try p.unexpectedAs(t, "no_reduce", expected);
}

fn unexpectedAs(p: *Parser, t: Token, id: []const u8, expected: []const []const u8) Error!void {
    var all: std.ArrayList([]const u8) = .empty;
    try all.appendSlice(p.arena, p.skipped.items);
    for (expected) |e| {
        for (all.items) |x| {
            if (std.mem.eql(u8, x, e)) break;
        } else try all.append(p.arena, e);
    }
    const list = try std.mem.join(p.arena, ", ", all.items);
    try p.scanner.report(.@"error", id, t.at, t.call, "Unexpected token '{s}' found. Expecting {s}{s}", .{ t.text, if (all.items.len > 1) "one of " else "", list });
    p.skipped.clearRetainingCapacity();
}

/// Passes over what follows an error, to the next keyword of `context`, its `}` or a file's end
pub fn recover(p: *Parser, context: Context.Name) Error!void {
    var depth: usize = 0;
    while (true) {
        const t = try p.peek();
        if (t.kind == .end_of_text or t.kind == .end_of_file) return;
        if (depth == 0) {
            if (t.is(.literal, "}")) return;
            if (p.find(context, t) != null) return;
            if (t.kind == .id_with_colon and hasScenarios(context)) return;
        }
        if (t.is(.literal, "{")) depth += 1;
        if (t.is(.literal, "}")) depth -= 1;
        _ = try p.take();
    }
}

/// The keywords of `context`, quoted, then `'}'` where a block ends, for an error
fn keywordsOf(p: *Parser, context: Context.Name, end: End) Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    if (context == .properties and !p.has_project) {
        if (p.prolog) return &.{"'project'"};
        return &.{ "'include'", "'macro'", "'project'" };
    }
    for (Context.attrs(context)) |at| try appendQuoted(p, &out, at.keyword.word);
    // tj3 lists a resource's `supplement` after the scenario prefix, and the user's
    // own attributes at the end of their rule: scenario-specific ones before the prefix
    const after = if (context == .resource) out.pop() else null;
    const e = parse_extend.index(context);
    if (e) |x| for (p.extensions[x].items) |at| if (at.scenario) try appendQuoted(p, &out, at.keyword.word);
    if (hasScenarios(context)) try out.append(p.arena, ":ID_WITH_COLON");
    if (after) |x| try out.append(p.arena, x);
    if (e) |x| for (p.extensions[x].items) |at| if (!at.scenario) try appendQuoted(p, &out, at.keyword.word);
    if (end == .brace) try out.append(p.arena, "'}'");
    return out.items;
}

fn scenarioKeywords(p: *Parser, context: Context.Name) Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (Context.attrs(context)) |at| if (at.scenario) try appendQuoted(p, &out, at.keyword.word);
    if (parse_extend.index(context)) |e| for (p.extensions[e].items) |at| if (at.scenario) try appendQuoted(p, &out, at.keyword.word);
    return out.items;
}

fn appendQuoted(p: *Parser, out: *std.ArrayList([]const u8), word: []const u8) Error!void {
    const q = try p.arena.print("'{s}'", .{word});
    for (out.items) |x| if (std.mem.eql(u8, x, q)) return;
    try out.append(p.arena, q);
}

test {
    _ = @import("_test/Parser.zig");
}
