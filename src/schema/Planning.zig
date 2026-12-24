//! What makes an item type work: its `[planning]` table, which says which
//! of its attributes holds each planning role. skein names no attribute
//! itself (`principle.schema-driven`), so a project names them as it likes.
//!
//!     [attributes.start]
//!     type = "date"
//!     [attributes.days]
//!     type = "integer"
//!
//!     [planning]
//!     start = "start"
//!     duration = "days"

const std = @import("std");

const Attribute = @import("ItemType.zig").Attribute;
const Reader = @import("Reader.zig");

const Planning = @This();

/// The attribute of each role; null for a role the type does not have
roles: std.EnumArray(Role, ?[]const u8) = .initFill(null),
/// the statuses of finished work (`done = [...]`); empty for the type's
/// last status before its tombstone (`doneStatuses`)
done: []const []const u8 = &.{},

/// The statuses that count work as done, for burndown and burnup charts
pub fn doneStatuses(self: *const Planning, statuses: []const []const u8, tombstone: ?[]const u8) []const []const u8 {
    if (self.done.len > 0) return self.done;
    var i = statuses.len;
    while (i > 0) : (i -= 1) {
        const s = statuses[i - 1];
        if (if (tombstone) |had| !std.mem.eql(u8, s, had) else true) return statuses[i - 1 .. i];
    }
    return &.{};
}

pub const Role = enum {
    start,
    finish,
    /// working days, from the first to the last
    duration,
    /// the effort expected, in days
    estimate,
    /// the effort still to do, in days
    remaining,
    assignees,
    priority,
    milestone,
    /// `fixed` (the dates written are kept) or `float` (scheduled)
    mode,
    /// days to wait after the predecessors finish
    lag,
    /// the issue on the forge (`#12`) that is this work: its assignees, its
    /// milestone and when that is due, and whether it is closed are the
    /// forge's, read through the adapter
    issue,
    /// the most a day, and a week, it takes of each of its people
    daily,
    weekly,
    /// the account its cost is charged to, of the resources file's
    account,
    /// an amount of money charged to its account on the day it starts, and
    /// on the day it finishes (a payment at a milestone)
    start_charge,
    finish_charge,

    /// Whether the role holds an amount of working time (planning/amount.zig)
    pub fn isAmount(role: Role) bool {
        return switch (role) {
            .duration, .estimate, .remaining, .lag, .daily, .weekly => true,
            .start, .finish, .assignees, .priority, .milestone, .mode, .issue, .account, .start_charge, .finish_charge => false,
        };
    }

    /// Whether the role holds money, a number that may have decimals
    pub fn isMoney(role: Role) bool {
        return role == .start_charge or role == .finish_charge;
    }

    /// The kind of attribute the role takes; null when any
    pub fn kind(role: Role) ?Attribute.Kind {
        return switch (role) {
            .start, .finish => .date,
            .duration, .estimate, .remaining, .lag, .daily, .weekly, .start_charge, .finish_charge => .integer,
            .mode, .issue, .account => .string,
            .assignees, .priority, .milestone => null,
        };
    }
};

/// `late` is placed backward, from what follows it (schedule.zig)
pub const Mode = enum { fixed, float, late };

/// What a link type is to the schedule, by its `[planning] role`, written
/// in TOML with dashes (`"start-to-start"`)
pub const LinkRole = enum {
    /// finish to start: the target starts once the item has finished
    precedes,
    /// finish to start, written on the later work: the item starts once
    /// the target has finished
    follows,
    /// the item starts no earlier than its target starts
    start_to_start,
    /// the item finishes no earlier than its target finishes
    finish_to_finish,
    /// the item finishes no earlier than its target starts
    start_to_finish,
    /// the item is part of its target
    parent,
    /// the item blocks its target, without scheduling it
    blocks,

    const names = "\"precedes\", \"follows\", \"start-to-start\", \"finish-to-finish\", \"start-to-finish\", \"parent\" or \"blocks\"";

    fn parse(text: []const u8) ?LinkRole {
        var buf: [24]u8 = undefined;
        if (text.len > buf.len or std.mem.findScalar(u8, text, '_') != null) return null;
        _ = std.mem.replace(u8, text, "-", "_", buf[0..text.len]);
        return std.meta.stringToEnum(LinkRole, buf[0..text.len]);
    }
};

pub fn attribute(self: *const Planning, role: Role) ?[]const u8 {
    return self.roles.get(role);
}

/// The `[planning]` table of an item type whose attributes are
/// `attributes`; problems go to the reader's report
pub fn read(r: Reader, attributes: []const Attribute) Reader.Error!Planning {
    var out: Planning = .{};
    const fields = @typeInfo(Role).@"enum".field_names;
    try r.known(fields ++ .{"done"});
    out.done = try r.strings("done");
    inline for (fields) |name| {
        const role = @field(Role, name);
        if (try r.string(name)) |attr_name| {
            out.roles.set(role, attr_name);
            const declared = for (attributes) |*a| {
                if (std.mem.eql(u8, a.name, attr_name)) break a;
            } else null;
            if (declared) |a| {
                // an amount of time is a number of days, or a string with a unit (`6h`)
                if (role.kind()) |k| if (a.kind != k and !((role.isAmount() or role.isMoney()) and a.kind == .string)) {
                    const or_string = if (role.isAmount()) ", or \"string\" for amounts with units" else if (role.isMoney()) ", or \"string\" for amounts with decimals" else "";
                    try r.complain(name, "the attribute '{s}' must be of type \"{t}\" for {s}{s}", .{ attr_name, k, name, or_string });
                };
                if (role == .mode) for (a.values) |v| {
                    if (std.meta.stringToEnum(Mode, v) == null) try r.complain(name, "the attribute '{s}' may only have the values \"fixed\", \"float\" and \"late\"", .{attr_name});
                };
            } else try r.complain(name, "there is no attribute '{s}' (declare it under [attributes])", .{attr_name});
        }
    }
    return out;
}

/// The `[planning]` table of a link type: its role
pub fn readLink(r: Reader) Reader.Error!?LinkRole {
    try r.known(&.{"role"});
    const role = try r.string("role") orelse {
        try r.complain("role", "a link type's [planning] needs a role: " ++ LinkRole.names, .{});
        return null;
    };
    return LinkRole.parse(role) orelse {
        try r.complain("role", "expected " ++ LinkRole.names, .{});
        return null;
    };
}
