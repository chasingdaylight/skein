//! TaskJuggler's tasks, as read.zig reads them: the task tree, sizes,
//! fixed dates, dependencies with their gaps, allocations with their
//! alternatives, priority, scheduling, charges and limits.

// cspell:ignore alap onend
const std = @import("std");

const Model = @import("Model.zig");
const read = @import("read.zig");
const values = @import("values.zig");

const Command = read.Command;
const Error = std.mem.Allocator.Error;
const Reader = read.Reader;
const eql = read.eql;

/// `task ID "NAME" { ... }`, in the task whose full ID is `parent`
pub fn task(self: *Reader, c: Command, parent: ?[]const u8) Error!usize {
    const named = read.idAndName(c.args) orelse {
        try self.skip(c, "a task without an ID");
        return c.args.len;
    };
    const id = if (parent) |p| try self.arena.print("{s}.{s}", .{ p, named.id }) else named.id;
    const at = self.tasks.items.len;
    try self.tasks.append(self.arena, .{ .id = id, .name = named.name, .parent = parent, .line = c.keyword.line });
    try self.each(c.block(), property, at);
    return c.args.len;
}

fn property(self: *Reader, c: Command, at: usize) Error!usize {
    const k = c.keyword.text;
    const args = c.args;
    if (eql(k, "task")) return task(self, c, self.tasks.items[at].id);
    const t = &self.tasks.items[at];
    if (eql(k, "effort") or eql(k, "length") or eql(k, "duration")) {
        const text = if (args.len > 0) try values.amountText(self.arena, args[0]) else null;
        if (text == null) {
            try self.skip(c, "amounts in months or years");
        } else if (eql(k, "effort")) {
            t.effort = text;
        } else {
            // a duration counts days of the calendar, a length working days
            if (eql(k, "duration")) try self.skip(c, "duration (calendar days), taken as working days");
            t.length = text;
        }
        return 1;
    }
    if (eql(k, "milestone")) {
        t.milestone = true;
        return 0;
    }
    if (eql(k, "start")) {
        if (args.len > 0) if (values.dateOf(args[0])) |d| {
            t.start = d.day;
        };
        return 1;
    }
    if (eql(k, "end")) {
        if (args.len > 0) t.last = values.lastDayOf(args[0]);
        return 1;
    }
    if (eql(k, "priority")) {
        if (read.numberOf(args, 0)) |n| t.priority = @intFromFloat(std.math.clamp(n, 1, 1000));
        return 1;
    }
    if (eql(k, "scheduling")) {
        if (args.len > 0) t.late = eql(args[0].text, "alap");
        return 1;
    }
    if (eql(k, "depends") or eql(k, "precedes")) return dependencies(self, c, at);
    if (eql(k, "allocate")) return allocations(self, c, at);
    if (eql(k, "chargeset")) {
        if (args.len > 0 and args[0].kind == .word) t.account = args[0].text;
        if (args.len > 1 and !args[1].is(.symbol, ",")) try self.skip(c, "a charge shared among accounts (the first is taken)");
        return args.len;
    }
    if (eql(k, "charge")) {
        const amount = read.numberOf(args, 0);
        const mode = if (args.len > 1) args[1].text else "";
        if (amount != null and eql(mode, "onstart")) {
            t.start_charge = amount;
        } else if (amount != null and eql(mode, "onend")) {
            t.end_charge = amount;
        } else try self.skip(c, "charges per day or per hour");
        return 2;
    }
    if (eql(k, "limits")) {
        var limits: [2]?[]const u8 = .{ t.daily, t.weekly };
        try self.each(c.block(), read.limitsOf, read.LimitsOut{ .hours = null, .text = &limits, .hours_a_day = self.model.hours_a_day });
        self.tasks.items[at].daily = limits[0];
        self.tasks.items[at].weekly = limits[1];
        return 0;
    }
    if (eql(k, "note")) {
        if (args.len > 0) t.note = args[0].text;
        return 1;
    }
    if (eql(k, "skein")) {
        if (args.len > 0 and args[0].kind == .string) t.skein_id = args[0].text;
        return 1;
    }
    try self.skip(c, try self.arena.print("task {s}", .{k}));
    return args.len;
}

/// `depends a, !b { gaplength 2d }`; `precedes` is the same seen from the
/// other task
fn dependencies(self: *Reader, c: Command, at: usize) Error!usize {
    const list = try values.ids(self.arena, c.args);
    const here = self.tasks.items[at].id;
    for (list.list, 0..) |ref, n| {
        // the argument index of this ID: IDs and commas between
        var dep: Model.Dependency = .{ .target = try resolve(self.arena, here, ref) };
        for (c.blockAfter(n * 2)) |s| {
            const k = s.keyword.text;
            if (eql(k, "gaplength") or eql(k, "gapduration")) {
                if (s.args.len > 0) if (values.calendarDays(s.args[0])) |d| {
                    dep.gap = @intCast(@max(d, 0));
                };
                if (eql(k, "gapduration")) try self.skip(.{ .keyword = s.keyword, .args = s.args, .blocks = s.blocks, .file = s.file }, "gapduration (calendar days), taken as working days");
            } else if (eql(k, "onstart")) {
                dep.on_start = true;
            } else if (!eql(k, "onend")) try self.skip(.{ .keyword = s.keyword, .args = s.args, .blocks = s.blocks, .file = s.file }, try self.arena.print("depends {s}", .{k}));
        }
        if (eql(c.keyword.text, "precedes")) {
            // the other task depends on this one
            const other = dep.target;
            dep.target = here;
            try self.pending_precedes.append(self.arena, .{ .task = other, .dependency = dep });
        } else {
            const t = &self.tasks.items[at];
            t.depends = try std.mem.concat(self.arena, Model.Dependency, &.{ t.depends, &.{dep} });
        }
    }
    return list.used;
}

/// The full ID a reference names from the task `here`: `!x` is a sibling,
/// each further `!` a level up; without one, from the top
pub fn resolve(arena: std.mem.Allocator, here: []const u8, ref: []const u8) Error![]const u8 {
    var bangs: usize = 0;
    while (bangs < ref.len and ref[bangs] == '!') bangs += 1;
    if (bangs == 0) return ref;
    var end = here.len;
    for (0..bangs) |_| end = std.mem.findScalarLast(u8, here[0..end], '.') orelse 0;
    const rest = ref[bangs..];
    if (end == 0) return rest;
    return arena.print("{s}.{s}", .{ here[0..end], rest });
}

/// `allocate ann, ben { alternative cy, dee }`: each a resource or
/// alternatives
fn allocations(self: *Reader, c: Command, at: usize) Error!usize {
    const list = try values.ids(self.arena, c.args);
    var out: std.ArrayList([]const u8) = .empty;
    for (list.list, 0..) |id, n| {
        var written: []const u8 = id;
        for (c.blockAfter(n * 2)) |s| {
            if (eql(s.keyword.text, "alternative")) {
                for ((try values.ids(self.arena, s.args)).list) |alt| written = try self.arena.print("{s}|{s}", .{ written, alt });
            } else try self.skip(.{ .keyword = s.keyword, .args = s.args, .blocks = s.blocks, .file = s.file }, try self.arena.print("allocate {s}", .{s.keyword.text}));
        }
        try out.append(self.arena, written);
    }
    const t = &self.tasks.items[at];
    t.allocate = try std.mem.concat(self.arena, []const u8, &.{ t.allocate, out.items });
    return list.used;
}

const testing = std.testing;

test "references to other tasks: from the top, a sibling, a level up" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings("a.b", try resolve(a, "x.y", "a.b"));
    try testing.expectEqualStrings("x.z", try resolve(a, "x.y", "!z"));
    try testing.expectEqualStrings("z", try resolve(a, "x.y", "!!z"));
    try testing.expectEqualStrings("z", try resolve(a, "y", "!z"));
}
