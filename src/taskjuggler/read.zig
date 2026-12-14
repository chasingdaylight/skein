//! What TaskJuggler's statements (parse.zig) mean to Skein (Model.zig):
//! the project's interval, calendar and currency, its resources, accounts
//! and tasks. Each statement takes the arguments it needs, and what is left
//! on its line is read as the next statement, so that `limits { dailymax
//! 6h weeklymax 30h }` is two. A keyword Skein has no place for is listed,
//! with how often and where first, not dropped silently. Of scenarios, the
//! first is taken.

const std = @import("std");

const Model = @import("Model.zig");
const day = @import("../planning/day.zig");
const lex = @import("lex.zig");
const parse = @import("parse.zig");
const task_reader = @import("read_task.zig");
const values = @import("values.zig");

const Error = std.mem.Allocator.Error;
const Statement = parse.Statement;
const Token = lex.Token;

pub fn read(arena: std.mem.Allocator, statements: []const Statement) Error!Model {
    var r: Reader = .{ .arena = arena };
    try r.each(statements, Reader.top, {});
    for (r.pending_precedes.items) |p| for (r.tasks.items) |*t| if (eql(t.id, p.task)) {
        t.depends = try std.mem.concat(arena, Model.Dependency, &.{ t.depends, &.{p.dependency} });
    };
    r.model.holidays = r.holidays.items;
    r.model.resources = r.resources.items;
    r.model.accounts = r.accounts.items;
    r.model.tasks = r.tasks.items;
    r.model.skipped = r.skips.values();
    for (r.revenue.items) |id| for (r.accounts.items) |*a| if (std.mem.eql(u8, a.id, id)) {
        a.revenue = true;
    };
    return r.model;
}

/// A statement as a handler sees it: what is left of a line once the
/// statements before on it took their arguments
pub const Command = struct {
    keyword: Token,
    args: []const Token,
    blocks: []const parse.Block,
    file: []const u8,

    pub fn block(self: Command) []const Statement {
        return if (self.blocks.len > 0) self.blocks[0].body else &.{};
    }

    /// The block after the argument `i`, if any
    pub fn blockAfter(self: Command, i: usize) []const Statement {
        for (self.blocks) |b| if (b.after == i + 1) return b.body;
        return &.{};
    }
};

pub const Reader = struct {
    arena: std.mem.Allocator,
    model: Model = .{},
    holidays: std.ArrayList(values.Range) = .empty,
    resources: std.ArrayList(Model.Resource) = .empty,
    accounts: std.ArrayList(Model.Account) = .empty,
    tasks: std.ArrayList(Model.Task) = .empty,
    revenue: std.ArrayList([]const u8) = .empty,
    /// `precedes`: dependencies of other tasks, which may come later
    pending_precedes: std.ArrayList(struct { task: []const u8, dependency: Model.Dependency }) = .empty,
    skips: std.array_hash_map.String(Model.Skip) = .empty,
    /// the first scenario: its values are taken, others' are not
    scenario: []const u8 = "plan",

    /// Notes what Skein does not take: `what`, at the command
    pub fn skip(self: *Reader, c: Command, what: []const u8) Error!void {
        const e = try self.skips.getOrPut(self.arena, what);
        if (e.found_existing) e.value_ptr.count += 1 else e.value_ptr.* = .{ .what = what, .count = 1, .file = c.file, .line = c.keyword.line };
    }

    /// Runs `handler` for each statement, and for what is left on its line
    pub fn each(self: *Reader, list: []const Statement, comptime handler: anytype, ctx: anytype) Error!void {
        for (list) |s| {
            var c: Command = .{ .keyword = s.keyword, .args = s.args, .blocks = s.blocks, .file = s.file };
            while (true) {
                // `plan:effort`: the first scenario's value is taken
                if (std.mem.findScalar(u8, c.keyword.text, ':')) |colon| {
                    if (std.mem.eql(u8, c.keyword.text[0..colon], self.scenario)) {
                        c.keyword.text = c.keyword.text[colon + 1 ..];
                    } else {
                        try self.skip(c, "values of scenarios other than the first");
                        break;
                    }
                }
                const used = @min(try handler(self, c, ctx), c.args.len);
                if (used >= c.args.len) break;
                if (c.args[used].kind != .word) {
                    try self.skip(c, try self.arena.print("what follows {s} on its line", .{c.keyword.text}));
                    break;
                }
                var blocks: std.ArrayList(parse.Block) = .empty;
                for (c.blocks) |b| if (b.after > used) try blocks.append(self.arena, .{ .after = b.after - used - 1, .body = b.body });
                c = .{ .keyword = c.args[used], .args = c.args[used + 1 ..], .blocks = blocks.items, .file = c.file };
            }
        }
    }

    fn top(self: *Reader, c: Command, _: void) Error!usize {
        const k = c.keyword.text;
        if (eql(k, "project")) return self.project(c);
        if (eql(k, "resource")) return self.resource(c, null);
        if (eql(k, "account")) return self.account(c, null);
        if (eql(k, "task")) return task_reader.task(self, c, null);
        if (eql(k, "leaves") or eql(k, "vacation")) {
            for (try leaves(self.arena, c.args)) |range| try self.holidays.append(self.arena, range);
            return c.args.len;
        }
        if (eql(k, "rate")) {
            self.model.rate = numberOf(c.args, 0);
            return 1;
        }
        if (eql(k, "currency")) {
            if (c.args.len > 0) self.model.currency = c.args[0].text;
            return 1;
        }
        if (eql(k, "extend")) return extend(self, c);
        if (eql(k, "balance")) return self.balance(c);
        if (std.mem.endsWith(u8, k, "report") or eql(k, "navigator") or eql(k, "export")) {
            try self.skip(c, "reports");
            return c.args.len;
        }
        try self.skip(c, k);
        return c.args.len;
    }

    /// `project ID "NAME" ["VERSION"] START (- END | +AMOUNT) { ... }`
    fn project(self: *Reader, c: Command) Error!usize {
        for (c.args) |t| {
            if (t.kind == .word and self.model.id.len == 0) self.model.id = t.text;
            if (t.kind == .string and self.model.name.len == 0) self.model.name = t.text;
        }
        for (c.args, 0..) |t, i| if (t.kind == .date) {
            if (values.interval(c.args[i..])) |iv| {
                self.model.start = iv.range.first;
                if (iv.used > 1) self.model.last = iv.range.last;
            }
            break;
        };
        try self.each(c.block(), projectProperty, {});
        return c.args.len;
    }

    fn projectProperty(self: *Reader, c: Command, _: void) Error!usize {
        const k = c.keyword.text;
        if (eql(k, "currency")) {
            if (c.args.len > 0) self.model.currency = c.args[0].text;
            return 1;
        }
        if (eql(k, "dailyworkinghours")) {
            self.model.hours_a_day = numberOf(c.args, 0) orelse self.model.hours_a_day;
            return 1;
        }
        if (eql(k, "workinghours")) {
            if (!values.workingHours(c.args, &self.model.week)) try self.skip(c, "working hours Skein cannot read");
            return c.args.len;
        }
        if (eql(k, "now")) {
            if (c.args.len > 0) if (values.dateOf(c.args[0])) |d| {
                self.model.now = d.day;
            };
            return 1;
        }
        if (eql(k, "scenario")) {
            if (c.args.len > 0 and c.args[0].kind == .word) self.scenario = c.args[0].text;
            for (c.block()) |s| if (eql(s.keyword.text, "scenario")) try self.skip(.{ .keyword = s.keyword, .args = s.args, .blocks = s.blocks, .file = s.file }, "scenarios other than the first");
            return c.args.len;
        }
        // exports before #540 wrote `balance` here and `extend` at the top level
        if (eql(k, "balance")) return self.balance(c);
        if (eql(k, "extend")) return extend(self, c);
        try self.skip(c, try self.arena.print("project {s}", .{k}));
        return c.args.len;
    }

    /// `balance COST REVENUE`: the second is of income
    fn balance(self: *Reader, c: Command) Error!usize {
        if (c.args.len >= 2) try self.revenue.append(self.arena, c.args[1].text);
        return 2;
    }

    fn resource(self: *Reader, c: Command, parent: ?[]const u8) Error!usize {
        const named = idAndName(c.args) orelse {
            try self.skip(c, "a resource without an ID");
            return c.args.len;
        };
        const at = self.resources.items.len;
        try self.resources.append(self.arena, .{ .id = named.id, .name = named.name, .parent = parent });
        try self.each(c.block(), resourceProperty, at);
        return c.args.len;
    }

    fn resourceProperty(self: *Reader, c: Command, at: usize) Error!usize {
        const k = c.keyword.text;
        if (eql(k, "resource")) return self.resource(c, self.resources.items[at].id);
        if (eql(k, "rate")) {
            self.resources.items[at].rate = numberOf(c.args, 0);
            return 1;
        }
        if (eql(k, "efficiency")) {
            self.resources.items[at].efficiency = numberOf(c.args, 0);
            return 1;
        }
        if (eql(k, "limits")) {
            var limits = self.resources.items[at].limits;
            try self.each(c.block(), limitsOf, LimitsOut{ .hours = &limits, .text = null, .hours_a_day = self.model.hours_a_day });
            self.resources.items[at].limits = limits;
            return 0;
        }
        if (eql(k, "leaves") or eql(k, "vacation")) {
            const r = &self.resources.items[at];
            r.absent = try std.mem.concat(self.arena, values.Range, &.{ r.absent, try leaves(self.arena, c.args) });
            return c.args.len;
        }
        if (eql(k, "workinghours")) {
            var week = self.resources.items[at].week orelse self.model.week;
            if (values.workingHours(c.args, &week)) self.resources.items[at].week = week else try self.skip(c, "working hours Skein cannot read");
            return c.args.len;
        }
        try self.skip(c, try self.arena.print("resource {s}", .{k}));
        return c.args.len;
    }

    fn account(self: *Reader, c: Command, parent: ?[]const u8) Error!usize {
        const named = idAndName(c.args) orelse {
            try self.skip(c, "an account without an ID");
            return c.args.len;
        };
        try self.accounts.append(self.arena, .{ .id = named.id, .name = named.name, .parent = parent });
        try self.each(c.block(), accountProperty, named.id);
        return c.args.len;
    }

    fn accountProperty(self: *Reader, c: Command, id: []const u8) Error!usize {
        if (eql(c.keyword.text, "account")) return self.account(c, id);
        try self.skip(c, try self.arena.print("account {s}", .{c.keyword.text}));
        return c.args.len;
    }
};

/// Where `limits` go: hours, for a resource; amounts as Skein writes
/// them, for a task (daily and weekly)
pub const LimitsOut = struct {
    hours: ?*[3]?f64,
    text: ?*[2]?[]const u8,
    hours_a_day: f64,
};

pub fn limitsOf(self: *Reader, c: Command, out: LimitsOut) Error!usize {
    const k = c.keyword.text;
    const which: ?usize = if (eql(k, "dailymax")) 0 else if (eql(k, "weeklymax")) 1 else if (eql(k, "monthlymax")) 2 else null;
    if (which == null or c.args.len == 0 or c.blocks.len > 0) {
        try self.skip(c, try self.arena.print("limits {s}", .{k}));
        return c.args.len;
    }
    if (out.hours) |h| h[which.?] = values.hoursOf(c.args[0], out.hours_a_day);
    if (out.text) |t| {
        if (which.? < 2) t[which.?] = try values.amountText(self.arena, c.args[0]) else try self.skip(c, "a task's monthly limit");
    }
    return 1;
}

/// `leaves annual DATE - DATE, sick DATE`, `vacation "NAME" DATE - DATE`:
/// the days, whatever the kind of leave
fn leaves(arena: std.mem.Allocator, args: []const Token) Error![]const values.Range {
    var out: std.ArrayList(values.Range) = .empty;
    var i: usize = 0;
    while (i < args.len) {
        if (values.interval(args[i..])) |iv| {
            try out.append(arena, iv.range);
            i += iv.used;
        } else i += 1;
    }
    return out.items;
}

/// `extend task { text Skein "Skein ID" }`, which Skein's export writes,
/// is how the IDs Skein had come back (exports before #536 wrote `skein`,
/// which tj3 refuses, and are still read); other attributes are listed
fn extend(self: *Reader, c: Command) Error!usize {
    for (c.block()) |s| {
        const ours = eql(s.keyword.text, "text") and s.args.len > 0 and isSkein(s.args[0].text);
        if (!ours) try self.skip(.{ .keyword = s.keyword, .args = s.args, .blocks = s.blocks, .file = s.file }, "attributes of their own (extend)");
    }
    return c.args.len;
}

pub fn idAndName(args: []const Token) ?struct { id: []const u8, name: []const u8 } {
    if (args.len == 0 or args[0].kind != .word) return null;
    return .{ .id = args[0].text, .name = if (args.len > 1 and args[1].kind == .string) args[1].text else "" };
}

pub fn numberOf(args: []const Token, i: usize) ?f64 {
    if (i >= args.len or args[i].kind != .number) return null;
    return std.fmt.parseFloat(f64, args[i].text) catch null;
}

/// The attribute Skein's export keeps its IDs in, as written now or before #536
pub fn isSkein(id: []const u8) bool {
    return eql(id, "Skein") or eql(id, "skein");
}

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}
