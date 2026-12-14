//! Shifts (#559): each `shift`'s working hours, its parent shift's and the
//! project's where it gives none, and the `shifts` of resources, tasks and
//! allocations, each a shift for an interval.

const std = @import("std");

const Model = @import("Model.zig");
const Property = @import("model/Property.zig");
const Tree = @import("grammar/Tree.zig");
const read = @import("read.zig");
const values = @import("values.zig");

const Error = std.mem.Allocator.Error;
const Reader = read.Reader;
const eql = std.mem.eql;

/// Notes the working hours of every shift, and reports what of one Skein
/// does not act on
pub fn weeks(r: *Reader) Error!void {
    for (r.plan.properties.items) |*p| {
        if (p.kind != .shift) continue;
        try r.shift_weeks.put(r.arena, p.id, try r.weekOf(p) orelse r.model.week);
        for (try r.own(p)) |n| {
            if (!eql(u8, n.keyword.word, "workinghours")) try r.skip(n.token, try r.arena.print("shift {s}", .{n.keyword.word}));
        }
    }
}

/// The shifts written for `p` (`shifts`, or the older `shift`), its own and those it inherits
pub fn of(r: *Reader, p: *const Property) Error![]const values.Shift {
    var out: std.ArrayList(values.Shift) = .empty;
    for (p.attrs.items) |a| {
        if (!isShifts(a.keyword.word) or (a.scenario != null and a.scenario.? != 0)) continue;
        for (a.nodes) |n| try out.appendSlice(r.arena, try list(r, n));
    }
    return out.items;
}

pub fn isShifts(word: []const u8) bool {
    return eql(u8, word, "shifts") or eql(u8, word, "shift");
}

/// The shifts of one `shifts NAME [INTERVAL], ...`; without an interval, for all time
pub fn list(r: *Reader, n: *const Tree.Node) Error![]const values.Shift {
    var out: std.ArrayList(values.Shift) = .empty;
    const items: []const Tree.Value = switch (n.values[0]) {
        .list => |l| l,
        else => n.values[0..1],
    };
    for (items) |item| {
        const g: []const Tree.Value = switch (item) {
            .group => |g| g,
            else => &.{item},
        };
        const week = r.shift_weeks.get(g[0].token.text) orelse continue;
        var s: values.Shift = .{ .from = std.math.minInt(i64), .to = std.math.maxInt(i64), .spans = week.days };
        if (if (g.len > 1) intervalOf(g[1]) else null) |v| {
            if (v == .group and v.group.len >= 3) {
                const span = values.momentsOf(v) orelse continue;
                s.from = span.from;
                s.to = span.to;
            } else s.from = values.momentOf(if (v == .group) v.group[0] else v) orelse continue;
        }
        try out.append(r.arena, s);
    }
    return out.items;
}

/// The interval of an optional part: the group it is wrapped in taken off;
/// null when none is written
fn intervalOf(v: Tree.Value) ?Tree.Value {
    return switch (v) {
        .absent => null,
        .group => |g| if (g.len == 1) g[0] else v,
        else => v,
    };
}
