//! TaskJuggler's language parsed by the table of its keywords (#471): the
//! project header, then the keywords of each context, each by the parts of
//! its syntax, as a tree (`Tree.zig`). Errors are tj3's `no_reduce`, with
//! what was expected instead; Skein reports each one and reads on.

const std = @import("std");
const Allocator = std.mem.Allocator;

const Scanner = @import("../Scanner.zig");
const Token = @import("../Token.zig");
const Context = @import("Context.zig");
const Keyword = @import("Keyword.zig");
const P = @import("Part.zig");
const Tree = @import("Tree.zig");
const project = @import("project.zig");
const parse_part = @import("parse_part.zig");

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

pub const Parsed = struct {
    nodes: []const Tree.Node,
    messages: []const @import("../Message.zig"),
};

arena: Allocator,
scanner: *Scanner,
loader: Loader,
/// the next token, once looked at
look: ?Token = null,
/// tokens looked at before a file was included, read again after it
held: std.ArrayList(Token) = .empty,
/// what optional parts passed over would have taken, for the next error
skipped: std.ArrayList([]const u8) = .empty,
/// the scenarios declared, for `plan:` before a value
scenarios: std.ArrayList([]const u8) = .empty,
/// attributes of the user's own (`extend`), of tasks and of resources
extensions: [2]std.ArrayList(Context.Attr) = .{ .empty, .empty },
/// whether the project header has been read
has_project: bool = false,

pub fn parse(arena: Allocator, file: []const u8, text: []const u8, loader: Loader, env: Scanner.Env) Error!Parsed {
    const scanner = try arena.create(Scanner);
    scanner.* = try .init(arena, file, text, env);
    var p: Parser = .{ .arena = arena, .scanner = scanner, .loader = loader };
    const nodes = try p.body(.properties, false);
    return .{ .nodes = nodes, .messages = scanner.messages.items };
}

/// The keywords of `context` up to its `}`, or to the end when not `closed`
pub fn body(p: *Parser, context: Context.Name, closed: bool) Error![]const Tree.Node {
    var out: std.ArrayList(Tree.Node) = .empty;
    while (true) {
        const t = try p.peek();
        switch (t.kind) {
            .end_of_text => {
                if (closed) try p.unexpected(t, try p.keywordsOf(context, true));
                return out.items;
            },
            .literal => if (closed and t.is(.literal, "}")) {
                _ = try p.take();
                return out.items;
            },
            .id_with_colon => if (hasScenarios(context)) {
                _ = try p.take();
                try p.checkScenario(t);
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
                if (try p.keyword(at.keyword, null, context)) |n| try out.append(p.arena, n);
                continue;
            },
            else => {},
        }
        try p.unexpected(t, try p.keywordsOf(context, closed));
        _ = try p.take();
        try p.recover(context);
    }
}

/// The keyword `t` names in `context`, with what it is there
fn find(p: *Parser, context: Context.Name, t: Token) ?Context.Attr {
    if (t.kind != .id) return null;
    if (context == .properties and !p.has_project) {
        if (t.is(.id, "project")) return .{ .keyword = &project.project };
        if (!t.is(.id, "macro") and !t.is(.id, "include")) return null;
    }
    if (Context.find(context, t.text)) |at| return at;
    if (std.mem.eql(u8, t.text, "include")) return .{ .keyword = &project.include_macro };
    const ext: ?usize = switch (context) {
        .task => 0,
        .resource => 1,
        else => null,
    };
    if (ext) |e| for (p.extensions[e].items) |at| if (std.mem.eql(u8, at.keyword.word, t.text)) return at;
    return null;
}

/// A keyword and its parts; null when they are not written as its syntax says
fn keyword(p: *Parser, kw: *const Keyword, scenario: ?Token, context: Context.Name) Error!?Tree.Node {
    const t = try p.take();
    var values: std.ArrayList(Tree.Value) = .empty;
    for (kw.parts) |part| {
        const v = try parse_part.part(p, part) orelse {
            try p.recover(context);
            return null;
        };
        try values.append(p.arena, v);
        if (part == .macro_body) try p.scanner.define(values.items[0].token, v.token);
    }
    const node: Tree.Node = .{ .keyword = kw, .token = t, .scenario = scenario, .values = values.items };
    if (kw == &project.project) p.has_project = true;
    if (kw == &project.scenario) try p.scenarios.append(p.arena, values.items[0].token.text);
    if (kw == &project.extend) try p.extend(node);
    if (std.mem.eql(u8, kw.word, "include")) try p.include(node);
    return node;
}

/// Reads the file an `include` names next, then what follows the include
fn include(p: *Parser, node: Tree.Node) Error!void {
    const name = node.values[0].token;
    if (!p.has_project) return p.scanner.report(.@"error", "include_before_project", name.at, name.call, "a file is included before the project header", .{});
    const loaded = try p.loader.read(p.loader.ctx, p.arena, name.at.file, name.text) orelse
        return p.scanner.report(.@"error", "bad_include", name.at, name.call, "cannot read the included file '{s}'", .{name.text});
    for (try p.scanner.source.files(p.arena)) |f| if (std.mem.eql(u8, f, loaded.path))
        return p.scanner.report(.@"error", "include_recursion", name.at, name.call, "'{s}' includes itself", .{loaded.path});
    if (p.look) |l| try p.held.append(p.arena, l);
    p.look = null;
    try p.scanner.include(loaded.path, loaded.text);
}

/// Adds the attributes an `extend` declares to the tasks' or the resources'
fn extend(p: *Parser, node: Tree.Node) Error!void {
    const e: usize = if (node.values[0].token.is(.id, "task")) 0 else 1;
    const declared = switch (node.values[1]) {
        .block => |b| b,
        else => return,
    };
    for (declared) |d| {
        const value: P.Part = switch (d.keyword.word[0]) {
            'd' => P.date,
            'n' => .{ .number = "value" },
            else => P.string("STRING"),
        };
        var specific = false;
        switch (d.values[2]) {
            .block => |b| for (b) |x| {
                if (std.mem.eql(u8, x.keyword.word, "scenariospecific")) specific = true;
            },
            else => {},
        }
        const k = try p.arena.create(Keyword);
        k.* = .{ .word = d.values[0].token.text, .id = d.keyword.name(), .parts = try p.arena.dupe(P.Part, &.{value}) };
        try p.extensions[e].append(p.arena, .{ .keyword = k, .scenario = specific });
    }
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
    var t = try p.scanner.next();
    while (t.kind == .end_of_file) t = p.held.pop() orelse try p.scanner.next();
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
    var all: std.ArrayList([]const u8) = .empty;
    try all.appendSlice(p.arena, p.skipped.items);
    for (expected) |e| {
        for (all.items) |x| {
            if (std.mem.eql(u8, x, e)) break;
        } else try all.append(p.arena, e);
    }
    const list = try std.mem.join(p.arena, ", ", all.items);
    try p.scanner.report(.@"error", "no_reduce", t.at, t.call, "Unexpected token '{s}' found. Expecting {s}{s}", .{ t.text, if (all.items.len > 1) "one of " else "", list });
    p.skipped.clearRetainingCapacity();
}

/// Passes over what follows an error, to the next keyword of `context`, its `}` or the end
pub fn recover(p: *Parser, context: Context.Name) Error!void {
    var depth: usize = 0;
    while (true) {
        const t = try p.peek();
        if (t.kind == .end_of_text) return;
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

/// `'}'` and the keywords of `context`, quoted, for an error
fn keywordsOf(p: *Parser, context: Context.Name, closed: bool) Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    if (closed) try out.append(p.arena, "'}'");
    if (context == .properties and !p.has_project) {
        try out.appendSlice(p.arena, &.{ "'include'", "'macro'", "'project'" });
        return out.items;
    }
    for (Context.attrs(context)) |at| try appendQuoted(p, &out, at.keyword.word);
    if (hasScenarios(context)) try out.append(p.arena, ":ID_WITH_COLON");
    return out.items;
}

fn scenarioKeywords(p: *Parser, context: Context.Name) Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (Context.attrs(context)) |at| if (at.scenario) try appendQuoted(p, &out, at.keyword.word);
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
