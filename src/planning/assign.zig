//! Who does the work, from its assignees as written. An assignee is a
//! person's handle; a team of the resources file, which stands for all its
//! members; or alternatives (`ann|ben`), of which the schedule picks one
//! and keeps them for the task. A team among alternatives stands for each
//! of its members as one.

const std = @import("std");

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

    pub const expected = "\"least-asked\", \"least-booked\", \"most-booked\" or \"first\"";

    pub fn parse(text: []const u8) ?Select {
        var buf: [16]u8 = undefined;
        if (text.len > buf.len) return null;
        _ = std.mem.replace(u8, text, "-", "_", buf[0..text.len]);
        if (std.mem.findScalar(u8, text, '_') != null) return null;
        return std.meta.stringToEnum(Select, buf[0..text.len]);
    }
};

/// The choices `assignees` make, in their order: a team written alone
/// gives one for each member, and a handle given twice counts once
pub fn choices(arena: std.mem.Allocator, resources: *const Resources, assignees: []const []const u8) Error![]const Choice {
    var out: std.ArrayList(Choice) = .empty;
    for (assignees) |written| {
        if (std.mem.findScalar(u8, written, '|') == null) {
            const named: []const []const u8 = if (resources.team(written)) |t| t.members else &.{written};
            for (named) |h| if (!has(out.items, h)) try out.append(arena, try arena.dupe([]const u8, &.{h}));
            continue;
        }
        var options: std.ArrayList([]const u8) = .empty;
        var parts = std.mem.splitScalar(u8, written, '|');
        while (parts.next()) |raw| {
            const part = std.mem.trim(u8, raw, " ");
            if (part.len == 0) continue;
            const named: []const []const u8 = if (resources.team(part)) |t| t.members else &.{part};
            for (named) |h| if (!among(options.items, h)) {
                try options.append(arena, h);
            };
        }
        if (options.items.len > 0) try out.append(arena, options.items);
    }
    return out.items;
}

/// Whether `list` has `handle`
pub fn among(list: []const []const u8, handle: []const u8) bool {
    for (list) |h| if (std.mem.eql(u8, h, handle)) return true;
    return false;
}

/// Whether a choice of one already names `handle`
fn has(list: []const Choice, handle: []const u8) bool {
    for (list) |c| if (c.len == 1 and std.mem.eql(u8, c[0], handle)) return true;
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
    try testing.expectEqual(.least_booked, Select.parse("least-booked").?);
    try testing.expectEqual(null, Select.parse("least_booked"));
    try testing.expectEqual(null, Select.parse("random"));
}
