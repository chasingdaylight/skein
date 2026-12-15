//! GitLab's requirements kept to the items through GitLab's GraphQL API
//! (#247), where `gitlab_requirements.zig` goes through its CSV import and
//! export. Requirements are work items of the type named "Requirement"
//! (Ultimate): an item without one gets one, made with its title and text,
//! and recorded in the map; one whose requirement says otherwise has it
//! brought back to the item's; a removed item's requirement is closed
//! (archived), and reopened when the item is back. Git stays the truth.
//! The map holds requirement IIDs (`REQ-N`), which the requirements report
//! and the CSV export use; the work item, with its own IID, is found from
//! one (#402). The API calls are `workItemCreate` and `workItemUpdate`, as
//! GitLab's GraphQL reference gives them (GitLab 19).

const std = @import("std");
const Io = std.Io;

const Forge = @import("Forge.zig");
const Graph = @import("../graph/Graph.zig");
const github = @import("github.zig");
const gitlab = @import("gitlab.zig");
const requirements = @import("gitlab_requirements.zig");
const Found = @import("found.zig").Found;

/// How the API is asked: GitLab itself, or recorded answers in tests
pub var call: *const fn (std.mem.Allocator, Io, *const Forge, []const u8, []const u8) anyerror!github.Reply = gitlab.graphql;

pub const Wanted = struct {
    id: []const u8,
    /// its former IDs, which may start its requirement's title
    aliases: []const []const u8 = &.{},
    /// null for an item that is gone
    item: ?*const Graph.Item,
    state: State,
};

pub const State = enum {
    /// its requirement is kept to it
    kept,
    /// removed: its requirement is archived (#404)
    removed,
    /// no longer in the project (a deleted marker or file): its requirement,
    /// which the map says Skein made, is archived (#404)
    gone,
    /// outside the profile: its requirement is left as it is, and said so
    outside,
    /// outside the profile, with `--archive-outside`: its requirement is archived (#419)
    excluded,
};

pub const Kind = enum { created, updated, reopened, archived, same, refused, outside };

pub const Done = struct {
    id: []const u8,
    kind: Kind,
    /// the requirement IID; 0 for one a dry run would create
    iid: u64,
    /// the work item IID the map had for it, rewritten as `iid` (#402)
    was: ?u64 = null,
    /// why an entry of the map was refused
    why: []const u8 = "",
    /// whether its item is gone
    gone: bool = false,
    /// whether its item is outside the profile
    outside: bool = false,
};

pub const Outcome = union(enum) {
    done: struct { actions: []const Done, entries: []const requirements.Entry },
    failed: []const u8,
};

/// Brings GitLab's requirements to `wanted`, from the map `entries`; with
/// `dry_run`, only says what it would do. An entry of the map that names
/// no requirement of its item is refused and left as it is.
pub fn publish(arena: std.mem.Allocator, io: Io, forge: *const Forge, wanted: []const Wanted, entries: []const requirements.Entry, dry_run: bool, body_path: []const u8) !Outcome {
    var ctx: Ctx = .{ .io = io, .arena = arena, .forge = forge, .body_path = body_path };
    var map: std.array_hash_map.String(u64) = .empty;
    for (entries) |e| try map.put(arena, e.id, e.iid);
    var actions: std.ArrayList(Done) = .empty;
    var type_id: ?[]const u8 = null;
    for (wanted) |w| {
        // an entry under a former ID is the item's now
        if (map.get(w.id) == null) for (w.aliases) |a| if (map.fetchSwapRemove(a)) |kv| {
            try map.put(arena, w.id, kv.value);
            break;
        };
        const entry = map.get(w.id);
        if (w.state == .outside) {
            if (entry) |iid| try actions.append(arena, .{ .id = w.id, .kind = .outside, .iid = iid });
            continue;
        }
        const title = if (w.item) |item| try requirements.title(arena, item) else "";
        const text = if (w.item) |item| std.mem.trim(u8, item.text, " \r\n") else "";
        const closing = w.state != .kept;
        if (entry) |iid| {
            const found = switch (try ctx.find(w.id, w.aliases, iid)) {
                .found => |f| f,
                .missing => {
                    try actions.append(arena, .{ .id = w.id, .kind = .refused, .iid = iid, .why = try arena.print("neither REQ-{d} nor work item {d} is a requirement titled with its ID; the entry is left as it is", .{ iid, iid }) });
                    continue;
                },
                .failed => |why| return .{ .failed = why },
            };
            const now = found.work_item;
            const req_iid = found.iid;
            var kind: Kind = .same;
            if (closing) {
                if (now.open) kind = .archived;
            } else if (!now.open) {
                kind = .reopened;
            } else if (!std.mem.eql(u8, now.title, title) or !std.mem.eql(u8, std.mem.trim(u8, now.description, " \r\n"), text)) {
                kind = .updated;
            }
            if (kind != .same and !dry_run) {
                if (try ctx.update(now.id, if (closing) null else title, if (closing) null else text, switch (kind) {
                    .archived => "CLOSE",
                    .reopened => "REOPEN",
                    else => null,
                })) |why| return .{ .failed = try arena.print("{s}: {s}", .{ w.id, why }) };
            }
            if (req_iid != iid) try map.put(arena, w.id, req_iid);
            try actions.append(arena, .{ .id = w.id, .kind = kind, .iid = req_iid, .was = if (req_iid != iid) iid else null, .gone = w.state == .gone, .outside = w.state == .excluded });
            continue;
        }
        if (closing) continue;
        // asked in a dry run too, which fails as the run would (#405)
        const requirement_type = type_id orelse switch (try ctx.requirementType()) {
            .found => |id| id,
            .missing => return .{ .failed = "the project has no work item type 'Requirement' (GitLab Ultimate, with requirements)" },
            .failed => |why| return .{ .failed = why },
        };
        type_id = requirement_type;
        if (dry_run) {
            try actions.append(arena, .{ .id = w.id, .kind = .created, .iid = 0 });
            continue;
        }
        const iid = switch (try ctx.create(requirement_type, title, text)) {
            .found => |n| n,
            .missing => unreachable,
            .failed => |why| return .{ .failed = try arena.print("{s}: {s}", .{ w.id, why }) },
        };
        try map.put(arena, w.id, iid);
        try actions.append(arena, .{ .id = w.id, .kind = .created, .iid = iid });
    }
    var out: std.ArrayList(requirements.Entry) = .empty;
    for (map.keys(), map.values()) |id, iid| try out.append(arena, .{ .id = id, .iid = iid });
    return .{ .done = .{ .actions = actions.items, .entries = out.items } };
}

const WorkItem = struct {
    id: []const u8,
    iid: u64,
    title: []const u8,
    description: []const u8,
    open: bool,
    /// whether its type is Requirement
    requirement: bool,
    /// its requirement IID (`REQ-N`), from the legacy requirement widget
    legacy_iid: ?u64,

    /// Whether it is a requirement whose title starts with the item's ID
    /// or a former one, as Skein titles them
    fn isOf(self: WorkItem, id: []const u8, aliases: []const []const u8) bool {
        if (!self.requirement) return false;
        const named = self.title[0 .. std.mem.find(u8, self.title, ": ") orelse self.title.len];
        if (std.mem.eql(u8, named, id)) return true;
        for (aliases) |a| if (std.mem.eql(u8, named, a)) return true;
        return false;
    }
};

const Requirement = struct { iid: u64, work_item: WorkItem };

const work_item_fields = "id iid title state workItemType { name } widgets { ... on WorkItemWidgetDescription { description } ... on WorkItemWidgetRequirementLegacy { legacyIid } }";

const Ctx = struct {
    io: Io,
    arena: std.mem.Allocator,
    forge: *const Forge,
    body_path: []const u8,

    /// The `data` of the answer to `query` with `variables` (JSON), or why not
    fn ask(self: *Ctx, query: []const u8, variables: []const u8) !Found(std.json.Value) {
        const body = try self.arena.print("{{\"query\":{f},\"variables\":{s}}}", .{ std.json.fmt(query, .{}), variables });
        const text = switch (try call(self.arena, self.io, self.forge, body, self.body_path)) {
            .body => |t| t,
            .missing => return .missing,
            .unreachable_ => |why| return .{ .failed = why },
        };
        const v = std.json.parseFromSliceLeaky(std.json.Value, self.arena, text, .{}) catch return .{ .failed = "GitLab gave an answer skein cannot read" };
        if (v != .object) return .{ .failed = "GitLab gave an answer skein cannot read" };
        if (v.object.get("errors")) |errors| if (errors == .array and errors.array.items.len > 0) {
            const first = errors.array.items[0];
            const message = if (first == .object) first.object.get("message") else null;
            const said = if (message) |m| (if (m == .string) m.string else null) else null;
            return .{ .failed = said orelse "GitLab refused the request" };
        };
        return .{ .found = v.object.get("data") orelse return .{ .failed = "GitLab gave no data" } };
    }

    /// Why the project cannot be seen, when GitLab answers `namespace:
    /// null`: it does not exist, or it is private and no one is signed in
    /// (#405); null when it is there
    fn unseen(self: *Ctx, data: std.json.Value) !?[]const u8 {
        const ns = path(data, &.{"namespace"});
        if (if (ns) |had| had == .object else false) return null;
        return try self.arena.print("GitLab shows no project {s} here: it does not exist, or it is private and needs glab signed in to {s} or a token in GITLAB_TOKEN", .{ self.forge.repository, self.forge.host() });
    }

    fn requirementType(self: *Ctx) !Found([]const u8) {
        const data = switch (try self.ask("query($p: ID!) { namespace(fullPath: $p) { workItemTypes { nodes { id name } } } }", try self.arena.print("{{\"p\":{f}}}", .{std.json.fmt(self.forge.repository, .{})}))) {
            .found => |d| d,
            .missing => return .missing,
            .failed => |why| return .{ .failed = why },
        };
        if (try self.unseen(data)) |why| return .{ .failed = why };
        const nodes = path(data, &.{ "namespace", "workItemTypes", "nodes" }) orelse return .missing;
        if (nodes != .array) return .missing;
        for (nodes.array.items) |n| {
            const name = path(n, &.{"name"}) orelse continue;
            const id = path(n, &.{"id"}) orelse continue;
            if (name == .string and id == .string and std.ascii.eqlIgnoreCase(name.string, "Requirement")) return .{ .found = id.string };
        }
        return .missing;
    }

    /// The requirement of the item `id` (formerly `aliases`) that the map's
    /// `n` names: REQ-n, or, in a map written before #402, the requirement
    /// whose work item IID is `n`
    fn find(self: *Ctx, id: []const u8, aliases: []const []const u8, n: u64) !Found(Requirement) {
        // the same number, as the two arguments' types differ
        const vars = try self.arena.print("{{\"p\":{f},\"r\":\"{d}\",\"i\":\"{d}\"}}", .{ std.json.fmt(self.forge.repository, .{}), n, n });
        const data = switch (try self.ask("query($p: ID!, $r: ID!, $i: String!) { project(fullPath: $p) { requirement(iid: $r) { workItemIid } } namespace(fullPath: $p) { workItem(iid: $i) { " ++ work_item_fields ++ " } } }", vars)) {
            .found => |d| d,
            .missing => return .missing,
            .failed => |why| return .{ .failed = why },
        };
        if (try self.unseen(data)) |why| return .{ .failed = why };
        const by_number = workItemOf(path(data, &.{ "namespace", "workItem" }));
        if (numberOf(path(data, &.{ "project", "requirement", "workItemIid" }))) |w| {
            const of_req = if (if (by_number) |had| had.iid == w else false) by_number else switch (try self.workItem(w)) {
                .found => |f| f,
                .missing => null,
                .failed => |why| return .{ .failed = why },
            };
            if (of_req) |r| if (r.isOf(id, aliases)) return .{ .found = .{ .iid = n, .work_item = r } };
        }
        if (by_number) |b| if (b.isOf(id, aliases)) if (b.legacy_iid) |legacy| return .{ .found = .{ .iid = legacy, .work_item = b } };
        return .missing;
    }

    fn workItem(self: *Ctx, iid: u64) !Found(WorkItem) {
        const vars = try self.arena.print("{{\"p\":{f},\"i\":\"{d}\"}}", .{ std.json.fmt(self.forge.repository, .{}), iid });
        const data = switch (try self.ask("query($p: ID!, $i: String!) { namespace(fullPath: $p) { workItem(iid: $i) { " ++ work_item_fields ++ " } } }", vars)) {
            .found => |d| d,
            .missing => return .missing,
            .failed => |why| return .{ .failed = why },
        };
        if (try self.unseen(data)) |why| return .{ .failed = why };
        return if (workItemOf(path(data, &.{ "namespace", "workItem" }))) |w| .{ .found = w } else .missing;
    }

    /// Makes a requirement; its requirement IID
    fn create(self: *Ctx, type_id: []const u8, title: []const u8, text: []const u8) !Found(u64) {
        const vars = try self.arena.print("{{\"p\":{f},\"t\":{f},\"d\":{f},\"ty\":{f}}}", .{ std.json.fmt(self.forge.repository, .{}), std.json.fmt(title, .{}), std.json.fmt(text, .{}), std.json.fmt(type_id, .{}) });
        const data = switch (try self.ask("mutation($p: ID!, $t: String!, $d: String!, $ty: WorkItemsTypeID!) { workItemCreate(input: {namespacePath: $p, title: $t, descriptionWidget: {description: $d}, workItemTypeId: $ty}) { workItem { " ++ work_item_fields ++ " } errors } }", vars)) {
            .found => |d| d,
            .missing => return .{ .failed = "GitLab has no such project" },
            .failed => |why| return .{ .failed = why },
        };
        if (try mutationErrors(self.arena, data, "workItemCreate")) |why| return .{ .failed = why };
        const made = workItemOf(path(data, &.{ "workItemCreate", "workItem" })) orelse return .{ .failed = "GitLab made no work item" };
        return .{ .found = made.legacy_iid orelse return .{ .failed = try self.arena.print("GitLab gave work item {d} no requirement IID", .{made.iid}) } };
    }

    /// null when it was written, else why not
    fn update(self: *Ctx, id: []const u8, title: ?[]const u8, text: ?[]const u8, state_event: ?[]const u8) !?[]const u8 {
        var input: std.ArrayList(u8) = .empty;
        try input.print(self.arena, "{{\"id\":{f}", .{std.json.fmt(id, .{})});
        if (title) |t| try input.print(self.arena, ",\"title\":{f}", .{std.json.fmt(t, .{})});
        if (text) |d| try input.print(self.arena, ",\"descriptionWidget\":{{\"description\":{f}}}", .{std.json.fmt(d, .{})});
        if (state_event) |s| try input.print(self.arena, ",\"stateEvent\":\"{s}\"", .{s});
        try input.append(self.arena, '}');
        const data = switch (try self.ask("mutation($in: WorkItemUpdateInput!) { workItemUpdate(input: $in) { workItem { iid } errors } }", try self.arena.print("{{\"in\":{s}}}", .{input.items}))) {
            .found => |d| d,
            .missing => return "GitLab has no such work item",
            .failed => |why| return why,
        };
        return mutationErrors(self.arena, data, "workItemUpdate");
    }
};

/// A work item as `work_item_fields` asks for it; null when it is none
fn workItemOf(value: ?std.json.Value) ?WorkItem {
    const w = value orelse return null;
    if (w != .object) return null;
    const id = path(w, &.{"id"}) orelse return null;
    const title = path(w, &.{"title"}) orelse return null;
    const state = path(w, &.{"state"}) orelse return null;
    if (id != .string or title != .string or state != .string) return null;
    var description: []const u8 = "";
    var legacy: ?u64 = null;
    if (path(w, &.{"widgets"})) |widgets| if (widgets == .array) for (widgets.array.items) |wd| {
        if (path(wd, &.{"description"})) |d| if (d == .string) {
            description = d.string;
        };
        if (numberOf(path(wd, &.{"legacyIid"}))) |n| legacy = n;
    };
    const type_name = path(w, &.{ "workItemType", "name" });
    return .{
        .id = id.string,
        .iid = numberOf(path(w, &.{"iid"})) orelse 0,
        .title = title.string,
        .description = description,
        .open = std.mem.eql(u8, state.string, "OPEN"),
        .requirement = if (type_name) |t| t == .string and std.ascii.eqlIgnoreCase(t.string, "Requirement") else false,
        .legacy_iid = legacy,
    };
}

/// An IID, which GitLab gives as a string or a number
fn numberOf(value: ?std.json.Value) ?u64 {
    const v = value orelse return null;
    return switch (v) {
        .integer => |n| if (n > 0) @intCast(n) else null,
        // zwanzig-disable-next-line swallowed-error -- not a number: none
        .string => |s| std.fmt.parseInt(u64, s, 10) catch null,
        else => null,
    };
}

/// The first of a mutation's `errors`; null when there are none
fn mutationErrors(arena: std.mem.Allocator, data: std.json.Value, name: []const u8) !?[]const u8 {
    _ = arena;
    const errors = path(data, &.{ name, "errors" }) orelse return null;
    if (errors != .array or errors.array.items.len == 0) return null;
    const first = errors.array.items[0];
    return if (first == .string) first.string else "GitLab refused the change";
}

fn path(v: std.json.Value, keys: []const []const u8) ?std.json.Value {
    var cur = v;
    for (keys) |k| {
        if (cur != .object) return null;
        cur = cur.object.get(k) orelse return null;
    }
    return cur;
}

test {
    _ = @import("_test/gitlab_publish.zig");
}
