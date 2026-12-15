//! The tasks of the project's plan (`[schedule] file`, #473) as work items.
//! A task's ID is its `Skein` attribute, else its full TaskJuggler ID; its
//! `Type`, `Status` and links are attributes of its own (`extend`), a link
//! type `delivers` being `Delivers "REQ-1, REQ-2"`. A work item of the
//! documents with that ID is the task's other half: it keeps its text and
//! place, and takes the task's links and status where it has none.

// implements: DES-003
const std = @import("std");
const Io = std.Io;

const Files = @import("../taskjuggler/Files.zig");
const Item = @import("Item.zig");
const Model = @import("../taskjuggler/Model.zig");
const TjPlan = @import("../taskjuggler/model/Plan.zig");
const Planning = @import("../schema/Planning.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Schema = @import("../schema/Schema.zig");
const write = @import("../taskjuggler/write.zig");

const Error = std.mem.Allocator.Error;
const eql = std.mem.eql;

/// The plan read, for the schedule
pub const Plan = struct {
    file: []const u8,
    /// the plan's file and those it includes
    files: []const []const u8 = &.{},
    model: Model,
    /// the plan's scenarios; `model` is of the project's, else the first
    scenarios: []const TjPlan.Scenario = &.{},

    /// The scenario `id`; null when the plan has none of that ID
    pub fn scenario(self: *const Plan, id: []const u8) ?TjPlan.Scenario {
        for (self.scenarios) |s| if (eql(u8, s.id, id)) return s;
        return null;
    }

    /// Gives `project`'s schedule what the plan says in place of its
    /// configuration: where work starts (the project's start), `now`, the
    /// day the plan is as of when it is projected (`trackingscenario`), and
    /// the slot (`timingresolution`)
    pub fn settle(self: *const Plan, project: *Project) void {
        if (self.model.start) |s| project.schedule_start = s;
        if (self.model.last) |l| project.schedule_end = l;
        if (self.model.now) |n| {
            project.schedule_now = @as(i64, n) * 24 * 60 + self.model.now_minute;
            if (self.model.projection) project.schedule_as_of = n;
        }
        project.schedule_slot = self.model.slot;
    }
};

/// Reads the plan the project names and adds its tasks to `items`, those of
/// the documents; null when the project names none or it cannot be read
pub fn add(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *const Project, report: *Report, items: *std.ArrayList(Item)) Error!?Plan {
    const path = project.schedule_file orelse return null;
    var files: Files = .{ .io = io, .root = root, .project = project, .taken = .inherited, .scenario = project.scenario };
    const loaded = try files.loadFile(arena, path) orelse {
        try report.add(Project.config_file, 0, 0, "schedule: cannot read the plan '{s}'", .{path});
        return null;
    };
    for (loaded.messages) |m| {
        const at = m.place();
        const text = try m.describe(arena);
        switch (m.severity) {
            .@"error" => try report.add(at.file, at.line, at.column, "{s}", .{text}),
            .warning => try report.warn(at.file, at.line, at.column, "{s}", .{text}),
        }
    }
    for (loaded.model.skipped) |s| {
        const times = if (s.count > 1) try arena.print(" ({d} times, the first here)", .{s.count}) else "";
        try report.warn(s.file, s.line, 1, "Skein does not act on this yet: {s}{s}", .{ s.what, times });
    }
    try merge(arena, &project.schema, report, path, &loaded.model, items);
    return .{ .file = path, .model = loaded.model, .scenarios = loaded.scenarios, .files = try std.mem.concat(arena, []const u8, &.{ &.{path}, files.included.items }) };
}

/// Adds the tasks of `model`, read from `path`, to `items`, and reports
/// what is wrong with the two halves of a work item
pub fn merge(arena: std.mem.Allocator, schema: *const Schema, report: *Report, path: []const u8, model: *const Model, items: *std.ArrayList(Item)) Error!void {
    const documented = items.items.len;
    var by_id: std.StringHashMapUnmanaged(usize) = .empty;
    for (items.items, 0..) |item, i| {
        const e = try by_id.getOrPut(arena, item.id);
        if (!e.found_existing) e.value_ptr.* = i;
    }
    const scheduled = try arena.alloc(bool, documented);
    @memset(scheduled, false);
    var unused: std.StringHashMapUnmanaged(void) = .empty;
    for (model.tasks) |*t| for (t.attributes) |a| {
        if (isKnown(schema, a.name) or (try unused.getOrPut(arena, a.name)).found_existing) continue;
        try report.warn(t.file, a.line, 1, "Skein does not act on this yet: the attribute {s} of tasks", .{a.name});
    };
    for (model.tasks, 0..) |*t, i| {
        const half = try taskItem(arena, schema, t, @intCast(i));
        if (by_id.get(half.id)) |at| if (!scheduled[at]) {
            scheduled[at] = true;
            try join(arena, schema, report, &items.items[at], half, t);
            continue;
        };
        if (try typed(schema, report, half, t)) |name| {
            var item = half;
            item.type_name = name;
            try items.append(arena, item);
        }
    }
    for (items.items[0..documented], scheduled) |item, has_task| {
        const ty = schema.itemType(item.type_name) orelse continue;
        const planning = ty.planning orelse continue;
        if (item.isTombstone(ty)) continue;
        if (!has_task) try report.warn(item.file, item.line, 1, "{s}: no task of {s} has its ID, so it is not scheduled", .{ item.id, path });
        for (item.attributes) |a| if (isRole(&planning, a.name)) {
            try report.warn(item.file, if (a.line > 0) a.line else item.line, 1, "{s}: '{s}' belongs in its task in {s}: the plan holds what schedules work", .{ item.id, a.name, path });
        };
    }
    try sameInTaskJuggler(arena, schema, report, model, items.items);
}

/// The task `t` as an item, its type the one it names, if any
fn taskItem(arena: std.mem.Allocator, schema: *const Schema, t: *const Model.Task, index: u32) Error!Item {
    var links: std.ArrayList(Item.Link) = .empty;
    var item: Item = .{
        .id = t.skein_id orelse t.id,
        .type_name = "",
        .text = if (t.name.len > 0) t.name else t.id,
        .file = t.file,
        .line = t.line,
        .last_line = t.line,
        .task = index,
    };
    for (t.attributes) |a| {
        if (eql(u8, a.name, "Type")) {
            item.type_name = a.value;
        } else if (eql(u8, a.name, "Status")) {
            item.status = a.value;
        } else if (linkOf(schema, a.name)) |l| {
            var it = std.mem.tokenizeAny(u8, a.value, ", ");
            while (it.next()) |target| try links.append(arena, .{ .type_name = l.name, .target = target, .line = a.line });
        }
    }
    item.links = links.items;
    return item;
}

/// The type of a task with no other half: the one it names, else the
/// project's one type of work; null, reported, when there is none
/// The item type `name`, when it is a type of work
fn workType(schema: *const Schema, name: []const u8) ?*const Schema.ItemType {
    const ty = schema.itemType(name) orelse return null;
    return if (ty.planning != null) ty else null;
}

fn typed(schema: *const Schema, report: *Report, half: Item, t: *const Model.Task) Error!?[]const u8 {
    const line = if (t.attribute("Type")) |a| a.line else t.line;
    if (half.type_name.len > 0) {
        const ty = workType(schema, half.type_name) orelse {
            try report.add(t.file, line, 1, "{s}: '{s}' is no type of work of the project", .{ half.id, half.type_name });
            return null;
        };
        return try idOk(report, ty, half, line);
    }
    var found: ?*const Schema.ItemType = null;
    for (schema.types) |*ty| if (ty.planning != null) {
        if (found != null) {
            try report.add(t.file, line, 1, "{s}: the task names no Type, and the project has several types of work", .{half.id});
            return null;
        }
        found = ty;
    };
    const ty = found orelse {
        try report.add(t.file, line, 1, "{s}: the project has no type of work for its tasks (an item type with [planning])", .{half.id});
        return null;
    };
    return try idOk(report, ty, half, line);
}

fn idOk(report: *Report, ty: *const Schema.ItemType, half: Item, line: u32) Error!?[]const u8 {
    if (ty.idMatches(half.id)) return ty.name;
    try report.add(half.file, line, 1, "'{s}' is no ID of the item type {s}: give the task a Skein attribute with one", .{ half.id, ty.name });
    return null;
}

/// Joins the task's half to the work item `doc` of the documents
fn join(arena: std.mem.Allocator, schema: *const Schema, report: *Report, doc: *Item, half: Item, t: *const Model.Task) Error!void {
    if (workType(schema, doc.type_name) == null) {
        try report.add(t.file, t.line, 1, "{s}: the task has the ID of the item at {s}:{d}, which is no work", .{ half.id, doc.file, doc.line });
        return;
    }
    if (half.type_name.len > 0 and !eql(u8, half.type_name, doc.type_name)) {
        try report.add(t.file, if (t.attribute("Type")) |a| a.line else t.line, 1, "{s}: the task's Type is '{s}', and its item at {s}:{d} is of type {s}", .{ half.id, half.type_name, doc.file, doc.line, doc.type_name });
    }
    var links: std.ArrayList(Item.Link) = .empty;
    try links.appendSlice(arena, doc.links);
    for (half.links, 0..) |l, i| {
        if (!hasLink(doc.links, l.type_name)) {
            // the place of a link of the task is its item's
            try links.append(arena, .{ .type_name = l.type_name, .target = l.target });
        } else if (!hasLink(half.links[0..i], l.type_name)) {
            try report.add(doc.file, doc.line, 1, "{s}: its {s} links are written both here and in its task at {s}:{d}: each has one place", .{ doc.id, l.type_name, t.file, l.line });
        }
    }
    doc.links = links.items;
    if (half.status) |s| {
        if (doc.status != null) {
            try report.add(doc.file, doc.line, 1, "{s}: its status is written both here and in its task at {s}:{d}: it has one place", .{ doc.id, t.file, if (t.attribute("Status")) |a| a.line else t.line });
        } else doc.status = s;
    }
    doc.task = half.task;
}

/// Two work items whose Skein IDs are one ID in TaskJuggler, where only
/// letters, digits and `_` are
fn sameInTaskJuggler(arena: std.mem.Allocator, schema: *const Schema, report: *Report, model: *const Model, items: []const Item) Error!void {
    var seen: std.StringHashMapUnmanaged([]const u8) = .empty;
    for (items) |item| {
        if (item.task) |i| {
            // a task written by hand has its TaskJuggler ID as its ID
            if (model.tasks[i].skein_id == null) continue;
        } else {
            const ty = schema.itemType(item.type_name) orelse continue;
            if (ty.planning == null) continue;
        }
        const e = try seen.getOrPut(arena, try write.idOf(arena, item.id));
        if (!e.found_existing) {
            e.value_ptr.* = item.id;
        } else if (!eql(u8, e.value_ptr.*, item.id)) {
            try report.add(item.file, item.line, 1, "{s}: in TaskJuggler it is '{s}', as '{s}' is", .{ item.id, e.key_ptr.*, e.value_ptr.* });
        }
    }
}

/// The link type whose attribute in a task is `name`: its name with a
/// capital first letter and `_` for `-` (`derives-from`, `Derives_from`)
fn linkOf(schema: *const Schema, name: []const u8) ?*const Schema.LinkType {
    for (schema.links) |*l| {
        if (l.name.len != name.len or std.ascii.toUpper(l.name[0]) != name[0]) continue;
        for (l.name[1..], name[1..]) |a, b| {
            if ((if (a == '-') '_' else a) != b) break;
        } else return l;
    }
    return null;
}

/// Whether Skein acts on the attribute `name` of a task
fn isKnown(schema: *const Schema, name: []const u8) bool {
    for ([_][]const u8{ "Type", "Status", "Issue" }) |n| if (eql(u8, n, name)) return true;
    return linkOf(schema, name) != null;
}

fn hasLink(links: []const Item.Link, type_name: []const u8) bool {
    for (links) |l| if (eql(u8, l.type_name, type_name)) return true;
    return false;
}

/// Whether `name` is the attribute of a planning role
fn isRole(planning: *const Planning, name: []const u8) bool {
    for (planning.roles.values) |r| if (r) |attr| if (eql(u8, attr, name)) return true;
    return false;
}
