//! TaskJuggler's project files as statements: a keyword, its arguments to
//! the end of the line (a line that ends in `,` or `-` goes on), and the
//! blocks in braces among them. `include "FILE"` puts the statements of
//! another file in its place. What each statement means is read.zig's.

const std = @import("std");

const lex = @import("lex.zig");

const Error = std.mem.Allocator.Error;
const Token = lex.Token;

pub const Statement = struct {
    keyword: Token,
    /// its arguments, blocks left out
    args: []const Token,
    /// the blocks in it, each after the argument it follows
    blocks: []const Block = &.{},
    /// the file it is in
    file: []const u8,

    pub fn block(self: Statement) []const Statement {
        return if (self.blocks.len > 0) self.blocks[0].body else &.{};
    }
};

pub const Block = struct {
    /// how many arguments come before it
    after: usize,
    body: []const Statement,
};

/// Reads the file an `include` names, from the file that names it; null
/// when it cannot be read
pub const Loader = struct {
    ctx: *anyopaque,
    read: *const fn (ctx: *anyopaque, arena: std.mem.Allocator, from: []const u8, path: []const u8) Error!?Loaded,

    pub const Loaded = struct { path: []const u8, text: []const u8 };
};

pub const Parsed = union(enum) {
    statements: []const Statement,
    failed: struct { file: []const u8, line: u32, message: []const u8 },
};

pub fn parse(arena: std.mem.Allocator, file: []const u8, text: []const u8, loader: Loader) Error!Parsed {
    var macros: lex.Macros = .empty;
    return parseWith(arena, file, text, loader, &macros, 0);
}

fn parseWith(arena: std.mem.Allocator, file: []const u8, text: []const u8, loader: Loader, macros: *lex.Macros, depth: u32) Error!Parsed {
    const lexed = try lex.tokens(arena, text, macros);
    if (lexed.problem) |p| return .{ .failed = .{ .file = file, .line = p.line, .message = p.message } };
    var p: Parser = .{ .arena = arena, .tokens = lexed.tokens, .file = file, .loader = loader, .macros = macros, .depth = depth };
    const out = try p.statements(false);
    if (p.failed) |f| return .{ .failed = f };
    return .{ .statements = out };
}

const Parser = struct {
    arena: std.mem.Allocator,
    tokens: []const Token,
    at: usize = 0,
    file: []const u8,
    loader: Loader,
    macros: *lex.Macros,
    depth: u32,
    failed: ?@FieldType(Parsed, "failed") = null,

    fn peek(self: *Parser) ?Token {
        return if (self.at < self.tokens.len) self.tokens[self.at] else null;
    }

    fn fail(self: *Parser, line: u32, comptime fmt: []const u8, args: anytype) Error!void {
        if (self.failed == null) self.failed = .{ .file = self.file, .line = line, .message = try self.arena.print(fmt, args) };
    }

    /// Statements up to the end, or to the `}` that closes a block
    fn statements(self: *Parser, in_block: bool) Error![]const Statement {
        var out: std.ArrayList(Statement) = .empty;
        while (self.peek()) |t| {
            if (self.failed != null) break;
            if (t.kind == .newline or t.is(.symbol, ";")) {
                self.at += 1;
                continue;
            }
            if (t.is(.symbol, "}")) {
                if (in_block) return out.items;
                try self.fail(t.line, "a }} that closes nothing", .{});
                break;
            }
            if (t.kind != .word) {
                try self.fail(t.line, "expected a keyword, not '{s}'", .{t.text});
                break;
            }
            self.at += 1;
            const s = try self.rest(t);
            if (std.mem.eql(u8, t.text, "include")) {
                try out.appendSlice(self.arena, try self.include(s));
            } else try out.append(self.arena, s);
        }
        if (in_block and self.failed == null) try self.fail(if (self.tokens.len > 0) self.tokens[self.tokens.len - 1].line else 1, "a {{ is never closed with }}", .{});
        return out.items;
    }

    /// The arguments and blocks of the statement `keyword` begins
    fn rest(self: *Parser, keyword: Token) Error!Statement {
        var args: std.ArrayList(Token) = .empty;
        var blocks: std.ArrayList(Block) = .empty;
        while (self.peek()) |t| {
            if (t.kind == .newline or t.is(.symbol, ";")) {
                // a line that ends in `,` or `-` goes on
                if (args.items.len > 0) {
                    const last = args.items[args.items.len - 1];
                    if (last.is(.symbol, ",") or last.is(.symbol, "-")) {
                        self.at += 1;
                        continue;
                    }
                }
                break;
            }
            if (t.is(.symbol, "}")) break;
            if (t.is(.symbol, "{")) {
                self.at += 1;
                const body = try self.statements(true);
                if (self.failed != null) break;
                self.at += 1; // the }
                try blocks.append(self.arena, .{ .after = args.items.len, .body = body });
                // `depends a { ... }, b`: a comma after a block goes on
                if (self.peek()) |next| if (next.is(.symbol, ",")) continue;
                break;
            }
            try args.append(self.arena, t);
            self.at += 1;
        }
        return .{ .keyword = keyword, .args = args.items, .blocks = blocks.items, .file = self.file };
    }

    fn include(self: *Parser, s: Statement) Error![]const Statement {
        if (s.args.len == 0 or s.args[0].kind != .string) {
            try self.fail(s.keyword.line, "include names a file in quotes", .{});
            return &.{};
        }
        if (self.depth > 10) {
            try self.fail(s.keyword.line, "files that include each other without end", .{});
            return &.{};
        }
        const loaded = try self.loader.read(self.loader.ctx, self.arena, self.file, s.args[0].text) orelse {
            try self.fail(s.keyword.line, "cannot read the included file '{s}'", .{s.args[0].text});
            return &.{};
        };
        switch (try parseWith(self.arena, loaded.path, loaded.text, self.loader, self.macros, self.depth + 1)) {
            .statements => |list| return list,
            .failed => |f| {
                if (self.failed == null) self.failed = f;
                return &.{};
            },
        }
    }
};

const testing = std.testing;

fn noFiles(_: *anyopaque, _: std.mem.Allocator, _: []const u8, _: []const u8) Error!?Loader.Loaded {
    return null;
}

test "statements, blocks, lines that go on, and a block after each of a list" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var dummy: u8 = 0;
    const text =
        \\project p "P" 2027-03-01 +2m {
        \\  workinghours mon - fri 9:00 - 12:00,
        \\               13:00 - 17:00
        \\}
        \\task a "A" {
        \\  depends b { gaplength 2d }, c
        \\  limits { dailymax 4h weeklymax 20h }
        \\}
    ;
    const parsed = try parse(arena.allocator(), "p.tjp", text, .{ .ctx = &dummy, .read = noFiles });
    const list = parsed.statements;
    try testing.expectEqual(@as(usize, 2), list.len);
    try testing.expectEqualStrings("project", list[0].keyword.text);
    const hours = list[0].block()[0];
    try testing.expectEqual(@as(usize, 10), hours.args.len);
    const task = list[1].block();
    try testing.expectEqual(@as(usize, 2), task.len);
    try testing.expectEqual(@as(usize, 3), task[0].args.len);
    try testing.expectEqual(@as(usize, 1), task[0].blocks[0].after);
    try testing.expectEqualStrings("gaplength", task[0].blocks[0].body[0].keyword.text);
    try testing.expectEqualStrings("weeklymax", task[1].block()[0].args[1].text);
}

test "a block never closed, and an include that cannot be read" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var dummy: u8 = 0;
    const loader: Loader = .{ .ctx = &dummy, .read = noFiles };
    try testing.expectEqualStrings("a { is never closed with }", (try parse(arena.allocator(), "p.tjp", "task a \"A\" {\n effort 1d\n", loader)).failed.message);
    try testing.expectEqualStrings("cannot read the included file 'x.tji'", (try parse(arena.allocator(), "p.tjp", "include \"x.tji\"\n", loader)).failed.message);
}
