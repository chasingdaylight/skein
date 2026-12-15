//! Who does the work, from its assignees as written. An assignee is a
//! person's handle; a team of the resources file, which stands for all its
//! members; or alternatives (`ann|ben`), of which the schedule picks one
//! for each slot (Offer.zig), as TaskJuggler's `allocate` with
//! `alternative` does. A team among alternatives is one of them, which
//! books each of its members who is free.

const std = @import("std");

const Calendar = @import("Calendar.zig");
const Resources = @import("Resources.zig");

const Error = std.mem.Allocator.Error;

/// One handle, or the alternatives of which one is picked
pub const Choice = []const []const u8;

/// How the schedule picks among alternatives (`[schedule] select`)
pub const Select = enum {
    /// the one whose time is least asked for, against what they have
    least_asked,
    /// the one booked the fewest hours so far
    least_booked,
    /// the one booked the most hours so far
    most_booked,
    /// the first written
    first,
    /// one at random, by the project's seed (`[schedule] seed`)
    random,

    pub const expected = "\"least-asked\", \"least-booked\", \"most-booked\", \"first\" or \"random\"";

    const tj_names = [_]struct { []const u8, Select }{ .{ "minallocated", .least_asked }, .{ "minloaded", .least_booked }, .{ "maxloaded", .most_booked }, .{ "order", .first }, .{ "random", .random } };

    /// The mode of TaskJuggler's `select` named `word`
    pub fn ofTaskJuggler(word: []const u8) ?Select {
        for (tj_names) |n| if (std.mem.eql(u8, n[0], word)) return n[1];
        return null;
    }

    /// The word of TaskJuggler's `select` for the mode
    pub fn taskJuggler(self: Select) []const u8 {
        for (tj_names) |n| if (n[1] == self) return n[0];
        unreachable;
    }

    pub fn parse(text: []const u8) ?Select {
        var buf: [16]u8 = undefined;
        if (text.len > buf.len) return null;
        _ = std.mem.replace(u8, text, "-", "_", buf[0..text.len]);
        if (std.mem.findScalar(u8, text, '_') != null) return null;
        return std.meta.stringToEnum(Select, buf[0..text.len]);
    }
};

/// What an allocation says besides who: TaskJuggler's `persistent`,
/// `mandatory` and `select`
pub const Options = struct {
    /// the one picked first is kept while they have time left
    persistent: bool = false,
    /// no slot is booked unless one of it is free
    mandatory: bool = false,
    /// how one is picked; null for the project's way
    select: ?Select = null,
    /// the shifts it books in (TaskJuggler's `shifts` of an allocation)
    shifts: []const Calendar.Shift = &.{},
};

/// One of alternatives: a person, or a team and its members
pub const Candidate = struct { name: []const u8, members: []const []const u8 };

/// A choice: every handle it names, its candidates, and the options of
/// the allocation it came from
pub const Pick = struct { options: Choice, candidates: []const Candidate, how: Options };

/// The choices `assignees` make, in their order: a team written alone
/// gives one for each member, and a handle given twice counts once
pub fn choices(arena: std.mem.Allocator, resources: *const Resources, assignees: []const []const u8) Error![]const Choice {
    const all = try picks(arena, resources, assignees, &.{});
    const out = try arena.alloc(Choice, all.len);
    for (all, out) |p, *c| c.* = p.options;
    return out;
}

/// The choices of `choices`, each with the options `how` gives the
/// assignee it came from (none past its end)
pub fn picks(arena: std.mem.Allocator, resources: *const Resources, assignees: []const []const u8, how: []const Options) Error![]const Pick {
    var out: std.ArrayList(Pick) = .empty;
    for (assignees, 0..) |written, n| {
        const options: Options = if (n < how.len) how[n] else .{};
        if (std.mem.findScalar(u8, written, '|') == null) {
            const named: []const []const u8 = if (resources.team(written)) |t| t.members else &.{written};
            for (named) |h| if (!has(out.items, h)) {
                const one = try arena.dupe([]const u8, &.{h});
                try out.append(arena, .{ .options = one, .candidates = try arena.dupe(Candidate, &.{.{ .name = h, .members = one }}), .how = options });
            };
            continue;
        }
        var alternatives: std.ArrayList([]const u8) = .empty;
        var candidates: std.ArrayList(Candidate) = .empty;
        var parts = std.mem.splitScalar(u8, written, '|');
        while (parts.next()) |raw| {
            const part = std.mem.trim(u8, raw, " ");
            if (part.len == 0) continue;
            const named: []const []const u8 = if (resources.team(part)) |t| t.members else try arena.dupe([]const u8, &.{part});
            const seen = for (candidates.items) |c| {
                if (std.mem.eql(u8, c.name, part)) break true;
            } else false;
            if (!seen) try candidates.append(arena, .{ .name = part, .members = named });
            for (named) |h| if (!among(alternatives.items, h)) {
                try alternatives.append(arena, h);
            };
        }
        if (alternatives.items.len > 0) try out.append(arena, .{ .options = alternatives.items, .candidates = candidates.items, .how = options });
    }
    return out.items;
}

/// Whether `list` has `handle`
pub fn among(list: []const []const u8, handle: []const u8) bool {
    for (list) |h| if (std.mem.eql(u8, h, handle)) return true;
    return false;
}

/// Whether a choice of one already names `handle`
fn has(list: []const Pick, handle: []const u8) bool {
    for (list) |c| if (c.options.len == 1 and std.mem.eql(u8, c.options[0], handle)) return true;
    return false;
}

/// Every handle the choices name, once
pub fn handles(arena: std.mem.Allocator, list: []const Choice) Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (list) |c| for (c) |h| if (!among(out.items, h)) try out.append(arena, h);
    return out.items;
}

const testing = std.testing;

// req: planning.alternatives
test "choices: handles, teams for their members, and alternatives" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const resources: Resources = .{ .teams = &.{.{ .name = "web", .members = &.{ "ann", "ben" } }} };
    const got = try choices(a, &resources, &.{ "web", "cy", "ann", "dee|web", "eve | " });
    try testing.expectEqual(5, got.len);
    try testing.expectEqualStrings("ann", got[0][0]);
    try testing.expectEqualStrings("ben", got[1][0]);
    try testing.expectEqualStrings("cy", got[2][0]);
    try testing.expectEqual(3, got[3].len);
    try testing.expectEqualStrings("ben", got[3][2]);
    try testing.expectEqualStrings("eve", got[4][0]);
    try testing.expectEqual(5, (try handles(a, got)).len);
    try testing.expectEqual(.least_booked, Select.parse("least-booked") orelse return error.TestUnexpectedNull);
    try testing.expectEqual(null, Select.parse("least_booked"));
    try testing.expectEqual(.random, Select.parse("random") orelse return error.TestUnexpectedNull);
    try testing.expectEqual(null, Select.parse("minloaded"));
    try testing.expectEqual(.least_booked, Select.ofTaskJuggler("minloaded") orelse return error.TestUnexpectedNull);
}
