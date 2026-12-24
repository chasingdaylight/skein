//! The rules of Skein's coding standard that a parse of one Zig file can
//! check: what the compiler, `zig fmt` and the outside linters leave to it.

const std = @import("std");
const Ast = std.zig.Ast;
const Allocator = std.mem.Allocator;

pub const Severity = enum { warning, @"error" };

pub const Rule = enum {
    catch_panic,
    builtin_name,
    allocator_first,
    many_pointer,
    switch_prong,
    file_long,
    file_too_long,
    em_dash,
    suppression,

    pub fn code(r: Rule) []const u8 {
        return switch (r) {
            .catch_panic => "CS001",
            .builtin_name => "CS002",
            .allocator_first => "CS003",
            .many_pointer => "CS004",
            .switch_prong => "CS005",
            .file_long => "CS006",
            .file_too_long => "CS007",
            .em_dash => "CS008",
            .suppression => "CS009",
        };
    }

    pub fn severity(r: Rule) Severity {
        return switch (r) {
            .file_long => .warning,
            .catch_panic, .builtin_name, .allocator_first, .many_pointer, .switch_prong, .file_too_long, .em_dash, .suppression => .@"error",
        };
    }
};

pub const Finding = struct {
    /// from 1
    line: usize,
    /// from 1, in bytes
    column: usize,
    rule: Rule,
    message: []const u8,
};

/// The lines past which a file is long, and too long
pub const long_lines = 500;
pub const too_long_lines = 1000;

/// The findings in one Zig file, in order; `stem` is its name without
/// `.zig`, the name of the struct the file is. A file that does not parse
/// gets only the checks of its text: its errors are the compiler's.
pub fn file(a: Allocator, stem: []const u8, source: [:0]const u8) Allocator.Error![]Finding {
    var tree = try Ast.parse(a, source, .{});
    defer tree.deinit(a);
    var c: Checker = .{ .a = a, .tree = &tree, .source = source };
    try c.text();
    if (tree.errors.len == 0) {
        try c.tokens();
        try c.container(stem, tree.rootDecls());
        try c.switches();
    }
    std.mem.sort(Finding, c.out.items, {}, struct {
        fn lt(_: void, x: Finding, y: Finding) bool {
            return x.line < y.line or (x.line == y.line and x.column < y.column);
        }
    }.lt);
    return c.out.items;
}

const Checker = struct {
    a: Allocator,
    tree: *const Ast,
    source: [:0]const u8,
    out: std.ArrayList(Finding) = .empty,

    fn add(c: *Checker, offset: usize, rule: Rule, message: []const u8) Allocator.Error!void {
        var line: usize = 1;
        var start: usize = 0;
        for (c.source[0..offset], 0..) |ch, i| {
            if (ch == '\n') {
                line += 1;
                start = i + 1;
            }
        }
        if (ignored(c.source, start, rule)) return;
        try c.out.append(c.a, .{ .line = line, .column = offset - start + 1, .rule = rule, .message = message });
    }

    fn nodeStart(c: *Checker, node: Ast.Node.Index) usize {
        return c.tree.tokenStart(c.tree.firstToken(node));
    }

    /// The length of the file, and em dashes anywhere in it
    fn text(c: *Checker) Allocator.Error!void {
        const lines = std.mem.countScalar(u8, c.source, '\n') + @intFromBool(c.source.len > 0 and c.source[c.source.len - 1] != '\n');
        if (lines > too_long_lines) {
            try c.add(0, .file_too_long, try c.a.print("{d} lines: a file is never over {d}; split it into files of its own", .{ lines, too_long_lines }));
        } else if (lines > long_lines) {
            try c.add(0, .file_long, try c.a.print("{d} lines: a file is under {d} where it can be", .{ lines, long_lines }));
        }
        var i: usize = 0;
        while (std.mem.findPos(u8, c.source, i, "\u{2014}")) |at| : (i = at + 1) {
            try c.add(at, .em_dash, "an em dash: use a semicolon, or restructure the sentence");
        }
        try c.suppressions();
    }

    /// Suppressions that name no rule or give no reason
    fn suppressions(c: *Checker) Allocator.Error!void {
        var start: usize = 0;
        while (start < c.source.len) {
            const end = std.mem.findScalarPos(u8, c.source, start, '\n') orelse c.source.len;
            const line = c.source[start..end];
            if (commentAt(line)) |at| if (badSuppression(line[at + 2 ..])) |why| try c.add(start + at, .suppression, why);
            start = end + 1;
        }
    }

    /// `catch @panic`, and the builtin module under another name than `sysinfo`
    fn tokens(c: *Checker) Allocator.Error!void {
        const tags = c.tree.tokens.items(.tag);
        for (tags, 0..) |tag, i| switch (tag) {
            .keyword_catch => {
                var j = i + 1;
                if (j < tags.len and tags[j] == .pipe) j += 3;
                if (j < tags.len and tags[j] == .builtin and std.mem.eql(u8, c.slice(j), "@panic")) {
                    try c.add(c.tree.tokenStart(@intCast(i)), .catch_panic, "catch @panic: return the error with try, or handle it");
                }
            },
            .keyword_const => {
                if (i + 5 >= tags.len) continue;
                if (tags[i + 1] != .identifier or tags[i + 2] != .equal or tags[i + 3] != .builtin) continue;
                if (!std.mem.eql(u8, c.slice(i + 3), "@import") or tags[i + 4] != .l_paren) continue;
                if (tags[i + 5] != .string_literal or !std.mem.eql(u8, c.slice(i + 5), "\"builtin\"")) continue;
                if (std.mem.eql(u8, c.slice(i + 1), "sysinfo")) continue;
                try c.add(c.tree.tokenStart(@intCast(i + 1)), .builtin_name, "the builtin module is imported as `sysinfo`");
            },
            else => {},
        };
    }

    fn slice(c: *Checker, token: usize) []const u8 {
        return c.tree.tokenSlice(@intCast(token));
    }

    /// The functions of a container named `owner`, and of the containers in it
    fn container(c: *Checker, owner: []const u8, members: []const Ast.Node.Index) Allocator.Error!void {
        for (members) |m| switch (c.tree.nodeTag(m)) {
            .fn_decl => try c.function(owner, m),
            .global_var_decl, .local_var_decl, .aligned_var_decl, .simple_var_decl => {
                const v = c.tree.fullVarDecl(m) orelse continue;
                const init = v.ast.init_node.unwrap() orelse continue;
                var buf: [2]Ast.Node.Index = undefined;
                const inner = c.tree.fullContainerDecl(&buf, init) orelse continue;
                try c.container(c.slice(v.ast.mut_token + 1), inner.ast.members);
            },
            else => {},
        };
    }

    /// The allocator first, and slices rather than many-item pointers
    fn function(c: *Checker, owner: []const u8, node: Ast.Node.Index) Allocator.Error!void {
        var buf: [1]Ast.Node.Index = undefined;
        const proto = c.tree.fullFnProto(&buf, node) orelse return;
        const external = proto.ast.callconv_expr != .none or if (proto.extern_export_inline_token) |t| c.tree.tokenTag(t) != .keyword_inline else false;
        var it = proto.iterate(c.tree);
        var index: usize = 0;
        // whether a parameter that may not come before the allocator has
        var before = false;
        while (it.next()) |p| : (index += 1) {
            const ty = p.type_expr orelse {
                before = true;
                continue;
            };
            const type_text = c.tree.getNodeSource(ty);
            if (!external and std.mem.startsWith(u8, type_text, "[*")) {
                try c.add(c.nodeStart(ty), .many_pointer, "a many-item pointer parameter: take a slice");
            }
            if (isAllocator(type_text)) {
                if (before) try c.add(c.nodeStart(ty), .allocator_first, "the allocator comes after other parameters: an allocating function takes it first");
                continue;
            }
            const comptime_ = if (p.comptime_noalias) |t| c.tree.tokenTag(t) == .keyword_comptime else false;
            const receiver = index == 0 and isReceiver(owner, if (p.name_token) |t| c.slice(t) else "", type_text);
            if (!comptime_ and !receiver) before = true;
        }
    }

    /// Two prongs of a switch that map to the same value
    fn switches(c: *Checker) Allocator.Error!void {
        for (0..c.tree.nodes.len) |i| {
            const sw = c.tree.fullSwitch(@fromBackingInt(@intCast(i))) orelse continue;
            var seen: std.StringHashMapUnmanaged(void) = .empty;
            defer seen.deinit(c.a);
            for (sw.ast.cases) |case_node| {
                const case = c.tree.fullSwitchCase(case_node) orelse continue;
                if (case.payload_token != null or case.inline_token != null or case.ast.values.len == 0) continue;
                const target = case.ast.target_expr;
                if (!isValue(c.tree, target)) continue;
                const value = c.tree.getNodeSource(target);
                const got = try seen.getOrPut(c.a, value);
                if (got.found_existing) {
                    try c.add(c.nodeStart(case_node), .switch_prong, try c.a.print("another prong maps to {s} too: one prong per distinct value", .{value}));
                }
            }
        }
    }
};

/// Whether the line at `start`, or the one before it, says to ignore `rule`
/// (`// codestyle-ignore: CS003`)
fn ignored(source: []const u8, start: usize, rule: Rule) bool {
    const end = std.mem.findScalarPos(u8, source, start, '\n') orelse source.len;
    const prev = if (start == 0) start else (std.mem.findScalarLast(u8, source[0 .. start - 1], '\n') orelse 0);
    const marker = "codestyle-ignore: ";
    var i = prev;
    while (std.mem.findPos(u8, source[0..end], i, marker)) |at| : (i = at + 1) {
        if (std.mem.startsWith(u8, source[at + marker.len .. end], rule.code())) return true;
    }
    return false;
}

/// Where a comment starts in `line`: after nothing but blanks, or after a
/// blank outside a string; null for none
fn commentAt(line: []const u8) ?usize {
    // a line of a multiline string
    if (std.mem.startsWith(u8, std.mem.trimStart(u8, line, " \t"), "\\\\")) return null;
    var quotes: usize = 0;
    for (line, 0..) |ch, i| {
        if (ch == '"') quotes += 1;
        if (ch != '/' or i + 1 >= line.len or line[i + 1] != '/') continue;
        if (std.mem.trim(u8, line[0..i], " \t").len == 0) return i;
        if (line[i - 1] == ' ' and quotes % 2 == 0) return i;
        return null;
    }
    return null;
}

/// Why the comment `text` (after its `//`) is a suppression that names no
/// rule or gives no reason; null when it is none, or a good one
pub fn badSuppression(text: []const u8) ?[]const u8 {
    const t = std.mem.trim(u8, text, " \t\r");
    if (std.mem.startsWith(u8, t, "zlint-disable")) return "zlint is advisory: leave its finding in its report";
    if (std.mem.startsWith(u8, t, "zwanzig-disable")) {
        const word_end = std.mem.findAny(u8, t, " :") orelse return "name the rule and give the reason: // zwanzig-disable-next-line RULE -- reason";
        if (t[word_end] == ':') return "a colon after zwanzig's directive drops the suppression: // zwanzig-disable-next-line RULE -- reason";
        const dashes = std.mem.find(u8, t, " -- ") orelse return "give the reason: // zwanzig-disable-next-line RULE -- reason";
        if (std.mem.trim(u8, t[word_end..dashes], " ").len == 0) return "name the rule: // zwanzig-disable-next-line RULE -- reason";
        if (std.mem.trim(u8, t[dashes + 4 ..], " ").len == 0) return "give the reason: // zwanzig-disable-next-line RULE -- reason";
        return null;
    }
    for ([_][2][]const u8{ .{ "ziglint-ignore:", "Z" }, .{ "codestyle-ignore:", "CS" } }) |form| {
        if (!std.mem.startsWith(u8, t, form[0])) continue;
        const rest = std.mem.trim(u8, t[form[0].len..], " ");
        if (!std.mem.startsWith(u8, rest, form[1])) return "name the rule, then give the reason";
        const space = std.mem.findScalar(u8, rest, ' ') orelse return "give the reason after the rule";
        if (std.mem.trim(u8, rest[space..], " ").len == 0) return "give the reason after the rule";
        return null;
    }
    return null;
}

fn isAllocator(t: []const u8) bool {
    return eqlAny(t, &.{ "Allocator", "mem.Allocator", "std.mem.Allocator" });
}

/// Whether a first parameter named `name`, of type `t`, is a receiver: `self`,
/// a pointer, optional or not (a method split across files, or a callback's context), or
/// of the type of `owner`
fn isReceiver(owner: []const u8, name: []const u8, t: []const u8) bool {
    if (std.mem.eql(u8, name, "self") or std.mem.startsWith(u8, t, "*") or std.mem.startsWith(u8, t, "?*")) return true;
    return std.mem.eql(u8, t, owner) or eqlAny(t, &.{ "Self", "@This()" });
}

fn isValue(tree: *const Ast, node: Ast.Node.Index) bool {
    return switch (tree.nodeTag(node)) {
        .number_literal, .char_literal, .enum_literal, .string_literal => true,
        .identifier => eqlAny(tree.tokenSlice(tree.nodeMainToken(node)), &.{ "true", "false", "null" }),
        else => false,
    };
}

fn eqlAny(s: []const u8, all: []const []const u8) bool {
    for (all) |x| {
        if (std.mem.eql(u8, s, x)) return true;
    }
    return false;
}
