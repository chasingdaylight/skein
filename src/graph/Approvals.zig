//! Approvals: who approved which item, when, and what the item said then
//! (its fingerprint). They are kept in git, under `.skein/approvals/`
//! (record_files.zig), one line per item and approver:
//!
//!     "SRS-012"."A. Reviewer" = { on = 2027-03-01, fingerprint = "9f2c..." }
//!
//! and, for someone who approved an item in several roles (#357), one
//! line per role:
//!
//!     "T-1"."A. Reviewer"."engineering-ta" = { on = 2027-03-01, fingerprint = "9f2c..." }
//!
//! An approval is current while the item still says what it said; a
//! change to the item leaves the record, which then shows what was
//! approved, and the item is no longer approved.

// implements: DES-006
const std = @import("std");
const Io = std.Io;

const Graph = @import("Graph.zig");
const Item = @import("Item.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Schema = @import("../schema/Schema.zig");
const fingerprint = @import("fingerprint.zig");
const record_files = @import("record_files.zig");
const toml = @import("../toml.zig");

const Approvals = @This();

pub const dir = Project.dir_name ++ "/approvals";
const header = "# Approvals, written by skein. Do not edit: use 'skein approve'.\n";

all: std.ArrayList(Approval) = .empty,
/// the file each item's approvals were read from, by its ID
origins: std.array_hash_map.String([]const u8) = .empty,

pub const Approval = struct {
    item: []const u8,
    by: []const u8,
    on: toml.Date,
    fingerprint: []const u8,
    /// the role it was given in, where the type names roles
    as: ?[]const u8 = null,
    /// what shows who gave it, besides git's record (#288)
    evidence: Evidence = .{},
};

/// The electronic signature of an approval given in `skein serve` or on
/// the forge: how its approver was signed in, or the forge's own record
pub const Evidence = struct {
    /// in `skein serve`: how the approver was signed in
    signed_in: ?SignedIn = null,
    /// on the forge: the address of the pull request it was given in
    pull: ?[]const u8 = null,
    /// on the forge: whether it asked the reviewer to sign in again to approve
    reauth: bool = false,
};

pub const SignedIn = struct {
    /// `oidc:ISSUER`, `forge:KIND`, `proxy`
    provider: []const u8,
    /// who the provider says they are
    subject: []const u8,
    /// when they signed in, as RFC 3339
    at: []const u8,
    /// whether they signed in again to give this approval
    again: bool = false,
};

/// The approvals of `id`, in the order of their approvers
pub fn of(self: *const Approvals, arena: std.mem.Allocator, id: []const u8) std.mem.Allocator.Error![]const Approval {
    var out: std.ArrayList(Approval) = .empty;
    for (self.all.items) |a| {
        if (std.mem.eql(u8, a.item, id)) try out.append(arena, a);
    }
    std.mem.sort(Approval, out.items, {}, struct {
        fn lt(_: void, a: Approval, b: Approval) bool {
            return switch (std.mem.order(u8, a.by, b.by)) {
                .lt => true,
                .gt => false,
                .eq => std.mem.lessThan(u8, a.as orelse "", b.as orelse ""),
            };
        }
    }.lt);
    return out.items;
}

/// Whether `approval` is of the item as it is now
pub fn isCurrent(arena: std.mem.Allocator, graph: *const Graph, schema: *const Schema, approval: Approval, item: *const Item) std.mem.Allocator.Error!bool {
    return fingerprint.matches(arena, graph, schema, item, approval.fingerprint);
}

/// Records that `by` approved `item` as it is now, on `on`, in place of
/// an earlier approval by the same person in the same role. Their
/// approvals in other roles stay (#357); a plain approval and one in a
/// role take each other's place.
pub fn put(self: *Approvals, arena: std.mem.Allocator, graph: *const Graph, schema: *const Schema, item: *const Item, by: []const u8, on: toml.Date, as: ?[]const u8, evidence: Evidence) std.mem.Allocator.Error!void {
    const fp = try arena.dupe(u8, &try fingerprint.of(arena, graph, schema, item));
    var i: usize = 0;
    while (i < self.all.items.len) {
        const a = self.all.items[i];
        const theirs = std.mem.eql(u8, a.item, item.id) and std.mem.eql(u8, a.by, by);
        const same_role = if (as) |want| (if (a.as) |was| std.mem.eql(u8, was, want) else true) else true;
        if (theirs and same_role) {
            _ = self.all.orderedRemove(i);
        } else i += 1;
    }
    try self.all.append(arena, .{ .item = item.id, .by = by, .on = on, .fingerprint = fp, .as = as, .evidence = evidence });
}

/// How many approvals of `id` by `by` are held: more than one when they
/// approved in several roles
fn countOf(self: *const Approvals, id: []const u8, by: []const u8) usize {
    var n: usize = 0;
    for (self.all.items) |a| {
        if (std.mem.eql(u8, a.item, id) and std.mem.eql(u8, a.by, by)) n += 1;
    }
    return n;
}

/// Who may approve items of `item_type` in `role` (null for the plain
/// approval of a type with no roles); empty when anyone may
pub fn approversOf(item_type: *const Schema.ItemType, role: ?[]const u8) []const []const u8 {
    if (role) |r| for (item_type.role_approvers) |ra| {
        if (std.mem.eql(u8, ra.role, r)) return ra.people;
    };
    return item_type.approvers;
}

/// Whether `approval` counts: it was given by someone who may approve
pub fn counts(item_type: *const Schema.ItemType, approval: Approval) bool {
    const who = approversOf(item_type, approval.as);
    return who.len == 0 or Schema.names.contains(who, approval.by);
}

/// How a reviewer's approval of an item of `item_type` is recorded
pub const Basis = union(enum) {
    /// the plain approval of a type with no roles
    plain,
    /// in this role
    role: []const u8,
    /// the reviewer may not approve it
    none,
};

/// How `by` approves items of `item_type`: plainly, in the first role the
/// type lets them act in, or not at all
pub fn basisOf(item_type: *const Schema.ItemType, by: []const u8) Basis {
    if (item_type.approval_roles.len == 0) {
        const who = item_type.approvers;
        return if (who.len == 0 or Schema.names.contains(who, by)) .plain else .none;
    }
    // who may act in a role is who it names, else the type's list, else anyone: as `approve --as`
    for (item_type.approval_roles) |role| {
        const who = approversOf(item_type, role);
        if (who.len == 0 or Schema.names.contains(who, by)) return .{ .role = role };
    }
    return .none;
}

/// The roles of `item_type` that have no current approval of `item`
pub fn missingRoles(self: *const Approvals, arena: std.mem.Allocator, graph: *const Graph, schema: *const Schema, item_type: *const Schema.ItemType, item: *const Item) std.mem.Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    const approvals = try self.of(arena, item.id);
    for (item_type.approval_roles) |role| {
        const has = for (approvals) |a| {
            if (isAs(a, role) and counts(item_type, a) and try isCurrent(arena, graph, schema, a, item)) break true;
        } else false;
        if (!has) try out.append(arena, role);
    }
    return out.items;
}

/// With roles that approve in order: the first current approval given
/// before a role before it approved what the item says now; null when none was
pub fn outOfOrder(self: *const Approvals, arena: std.mem.Allocator, graph: *const Graph, schema: *const Schema, item_type: *const Schema.ItemType, item: *const Item) std.mem.Allocator.Error!?[]const u8 {
    const approvals = try self.of(arena, item.id);
    var earliest: std.ArrayList(?toml.Date) = .empty;
    for (item_type.approval_roles) |role| {
        var first: ?toml.Date = null;
        for (approvals) |a| {
            if (!isAs(a, role) or !counts(item_type, a) or !try isCurrent(arena, graph, schema, a, item)) continue;
            if (if (first) |f| before(a.on, f) else true) first = a.on;
        }
        try earliest.append(arena, first);
    }
    for (item_type.approval_roles, earliest.items, 0..) |role, on, i| {
        const this = on orelse continue;
        for (item_type.approval_roles[0..i], earliest.items[0..i]) |prior, prior_on| {
            const prior_this = prior_on orelse return try arena.print("approved as {s} before it was as {s}, whose approval comes first", .{ role, prior });
            if (before(this, prior_this)) return try arena.print("approved as {s} on {d:0>4}-{d:0>2}-{d:0>2}, before it was as {s}, whose approval comes first", .{ role, this.year, this.month, this.day, prior });
        }
    }
    return null;
}

fn before(a: toml.Date, b: toml.Date) bool {
    if (a.year != b.year) return a.year < b.year;
    if (a.month != b.month) return a.month < b.month;
    return a.day < b.day;
}

pub fn fileOf(arena: std.mem.Allocator, item: *const Item) ![]const u8 {
    return record_files.fileOf(arena, dir, item);
}

/// Reads every approval under `.skein/approvals/`. Files that cannot be
/// read are reported.
pub fn load(arena: std.mem.Allocator, io: Io, root: Io.Dir, report: *Report) std.mem.Allocator.Error!Approvals {
    var out: Approvals = .{};
    for (try record_files.load(arena, io, root, dir, report)) |file| {
        out.read(arena, file.table, file.path) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.NotRecords => try report.add(file.path, 0, 0, "this is no file of approvals; skein writes them, with 'skein approve'", .{}),
        };
    }
    return out;
}

/// Whether `a` was given as `role`
fn isAs(a: Approval, role: []const u8) bool {
    const as = a.as orelse return false;
    return std.mem.eql(u8, as, role);
}

fn read(self: *Approvals, arena: std.mem.Allocator, table: *const toml.Table, path: []const u8) !void {
    for (table.keys(), table.values()) |item, by_approver| {
        if (by_approver != .table) return error.NotRecords;
        try self.origins.put(arena, item, path);
        for (by_approver.table.keys(), by_approver.table.values()) |by, record| {
            if (record != .table) return error.NotRecords;
            // one record, or one for each role they approved in
            if (record.table.get("on")) |on| if (on == .datetime) {
                try self.readRecord(arena, item, by, null, record.table);
                continue;
            };
            if (record.table.keys().len == 0) return error.NotRecords;
            for (record.table.keys(), record.table.values()) |role, in_role| {
                if (in_role != .table) return error.NotRecords;
                try self.readRecord(arena, item, by, role, in_role.table);
            }
        }
    }
}

/// One record; `role` when its key names the role, which `as` then may not
fn readRecord(self: *Approvals, arena: std.mem.Allocator, item: []const u8, by: []const u8, role: ?[]const u8, record: *const toml.Table) !void {
    const on = record.get("on") orelse return error.NotRecords;
    const fp = record.get("fingerprint") orelse return error.NotRecords;
    if (on != .datetime or fp != .string) return error.NotRecords;
    const date = on.datetime.date orelse return error.NotRecords;
    var as = role;
    if (record.get("as")) |v| {
        if (v != .string or role != null) return error.NotRecords;
        as = v.string;
    }
    try self.all.append(arena, .{ .item = item, .by = by, .on = date, .fingerprint = fp.string, .as = as, .evidence = try evidenceOf(record) });
}

/// Reports the items whose status needs an approval (their type's
/// `approval` statuses) and that have none of what they say now.
pub fn check(self: *const Approvals, arena: std.mem.Allocator, schema: *const Schema, graph: *const Graph, report: *Report) std.mem.Allocator.Error!void {
    for (graph.items) |*item| {
        const item_type = schema.itemType(item.type_name) orelse continue;
        const status = item.effectiveStatus(item_type);
        if (!Schema.names.contains(item_type.approval, status)) continue;
        // every role the type names must have approved it as it is
        if (item_type.approval_roles.len > 0) {
            if (item_type.approval_in_order) if (try self.outOfOrder(arena, graph, schema, item_type, item)) |why| {
                try report.add(item.file, item.line, 1, "{s}: {s}", .{ item.id, why });
                continue;
            };
            const missing = try self.missingRoles(arena, graph, schema, item_type, item);
            if (missing.len > 0) try report.add(item.file, item.line, 1, "{s}: the status '{s}' needs an approval of what the item says now as {s} ('skein approve {s} --as ROLE')", .{ item.id, status, try std.mem.join(arena, ", ", missing), item.id });
            continue;
        }
        const approvals = try self.of(arena, item.id);
        var current = false;
        var unauthorized: ?Approval = null;
        for (approvals) |a| {
            if (!try isCurrent(arena, graph, schema, a, item)) continue;
            if (counts(item_type, a)) current = true else unauthorized = a;
        }
        if (current) continue;
        if (unauthorized) |a| {
            try report.add(item.file, item.line, 1, "{s}: the status '{s}' needs an approval by {s}; {s} approved it, who may not ('skein approve {s}')", .{ item.id, status, try std.mem.join(arena, ", ", item_type.approvers), a.by, item.id });
        } else if (approvals.len == 0) {
            try report.add(item.file, item.line, 1, "{s}: the status '{s}' needs an approval, and the item has none ('skein approve {s}')", .{ item.id, status, item.id });
        } else {
            try report.add(item.file, item.line, 1, "{s}: the item has changed since {s} approved it, and the status '{s}' needs an approval ('skein approve {s}')", .{ item.id, approvals[0].by, status, item.id });
        }
    }
}

/// The line that records `a`, of the item `id`, as the files hold it:
/// keyed by its role too when its approver approved the item in several,
/// so that a record of someone with one stays the line it was (and the
/// commit that signed it the one that wrote it)
pub fn recordLine(self: *const Approvals, arena: std.mem.Allocator, id: []const u8, a: Approval) std.mem.Allocator.Error![]const u8 {
    const e = record_files.escape;
    var extra: std.ArrayList(u8) = .empty;
    const by_role = a.as != null and self.countOf(a.item, a.by) > 1;
    var key: []const u8 = "";
    if (a.as) |r| {
        if (by_role) key = try arena.print(".\"{s}\"", .{try e(arena, r)}) else try extra.print(arena, ", as = \"{s}\"", .{try e(arena, r)});
    }
    if (a.evidence.signed_in) |si| try extra.print(arena, ", signed_in = {{ provider = \"{s}\", subject = \"{s}\", at = \"{s}\", again = {} }}", .{ try e(arena, si.provider), try e(arena, si.subject), try e(arena, si.at), si.again });
    if (a.evidence.pull) |url| try extra.print(arena, ", pull = \"{s}\", reauth = {}", .{ try e(arena, url), a.evidence.reauth });
    return arena.print("\"{s}\".\"{s}\"{s} = {{ on = {d:0>4}-{d:0>2}-{d:0>2}, fingerprint = \"{s}\"{s} }}", .{
        id, try e(arena, a.by), key, a.on.year, a.on.month, a.on.day, a.fingerprint, extra.items,
    });
}

/// The evidence a record keeps, when it keeps any
fn evidenceOf(record: *const toml.Table) !Evidence {
    var out: Evidence = .{};
    if (record.get("signed_in")) |v| {
        if (v != .table) return error.NotRecords;
        const t = v.table;
        const provider = t.get("provider") orelse return error.NotRecords;
        const subject = t.get("subject") orelse return error.NotRecords;
        const at = t.get("at") orelse return error.NotRecords;
        if (provider != .string or subject != .string or at != .string) return error.NotRecords;
        const again = if (t.get("again")) |g| (if (g == .boolean) g.boolean else return error.NotRecords) else false;
        out.signed_in = .{ .provider = provider.string, .subject = subject.string, .at = at.string, .again = again };
    }
    if (record.get("pull")) |v| out.pull = if (v == .string) v.string else return error.NotRecords;
    if (record.get("reauth")) |v| out.reauth = if (v == .boolean) v.boolean else return error.NotRecords;
    return out;
}

/// Writes the approval files named in `files` again, from the approvals
/// held: those of items that still exist. An item whose approvals were in
/// one of them and that has moved has its new file written too, so its
/// approvals move with it.
pub fn write(self: *const Approvals, arena: std.mem.Allocator, io: Io, root: Io.Dir, graph: *const Graph, files: []const []const u8) !void {
    for (try record_files.withMoved(arena, dir, files, &self.origins, graph)) |file| {
        var lines: std.ArrayList([]const u8) = .empty;
        // by approval, not by item: there are far fewer
        for (self.all.items) |a| {
            const item = graph.find(a.item) orelse continue;
            if (!std.mem.eql(u8, try fileOf(arena, item), file)) continue;
            try lines.append(arena, try arena.print("{s}\n", .{try self.recordLine(arena, item.id, a)}));
        }
        try record_files.write(arena, io, root, file, header, lines.items);
    }
}

test {
    _ = @import("_test/approvals.zig");
    _ = @import("_test/roles.zig");
    _ = @import("_test/approvers.zig");
    _ = @import("_test/signatures.zig");
    _ = @import("signatures.zig");
}
