//! skein's requests for the planning views of an editor:
//!
//! - `skein/schedule`: the work items as `skein schedule` schedules them,
//!   with their links, assignees and statuses, and the calendar
//! - `skein/plan` (`{ "id": ID, "start": DATE }`, `"finish"` or
//!   `"status"`): what a drag in a view changes, written into the item's
//!   marker or front matter; then the stored schedule is written again, as
//!   `skein schedule` writes it. A float item given a start becomes fixed.
//!   A work item that is a task of the plan is written there (plan_drag.zig).

const std = @import("std");
const Allocator = std.mem.Allocator;
const json = std.json;

const Item = @import("../graph/Item.zig");
const Report = @import("../Report.zig");
const Resources = @import("../planning/Resources.zig");
const Schema = @import("../schema/Schema.zig");
const Server = @import("Server.zig");
const Work = @import("../planning/Work.zig");
const Workspace = @import("../commands/Workspace.zig");
const attribute = @import("../edit/attribute.zig");
const day = @import("../planning/day.zig");
const generated = @import("../render/generated.zig");
const plan_drag = @import("plan_drag.zig");
const planning_forge = @import("../planning/forge.zig");
const tracking = @import("../planning/tracking.zig");
const protocol = @import("protocol.zig");
const schedule = @import("../planning/schedule.zig");
const schedule_command = @import("../commands/schedule.zig");

const Entry = struct {
    id: []const u8,
    type: []const u8,
    title: []const u8,
    status: []const u8,
    uri: []const u8,
    line: usize,
    start: ?[]const u8 = null,
    finish: ?[]const u8 = null,
    duration: ?u32 = null,
    mode: []const u8,
    source: []const u8,
    slack: ?u32 = null,
    /// its booked hours at its people's rates, with two decimals
    cost: ?[]const u8 = null,
    critical: bool,
    milestone: bool,
    after: []const []const u8,
    parents: []const []const u8,
    assignees: []const []const u8,
};

pub fn resourcesOf(s: *Server, a: Allocator, ws: *const Workspace) Allocator.Error!*const Resources {
    var ignored: Report = .{ .arena = a };
    const c = try a.create(Resources);
    c.* = try Resources.of(a, s.io, ws, &ignored) orelse .none;
    return c;
}

pub fn scheduleOf(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!void {
    var ws = s.open(a, params) orelse return s.respond(a, id, null);
    defer ws.close();
    if (!ws.items_read) return s.respond(a, id, null);
    const resources = try resourcesOf(s, a, &ws);
    const calendar = &resources.calendar;
    // what the forge last said, from its cache: no request for each drag
    const works = (try planning_forge.collect(a, s.io, ws.root, &ws.project, &ws.graph, true)).works;
    var out: std.ArrayList(Entry) = .empty;
    var statuses: std.ArrayList([]const u8) = .empty;
    for (try schedule.compute(a, works, resources, try tracking.settings(a, s.io, ws.root, &ws.project))) |*e| {
        // the editor edits this repository's work; other repositories' places it
        if (e.work.repo != null) continue;
        const item = e.work.item;
        const t = ws.project.schema.itemType(item.type_name) orelse continue;
        for (t.statuses) |st| {
            if (if (t.tombstone) |had| std.mem.eql(u8, st, had) else false) continue;
            if (!Schema.names.contains(statuses.items, st)) try statuses.append(a, st);
        }
        try out.append(a, .{
            .id = item.id,
            .type = item.type_name,
            .title = firstLine(item.text),
            .status = item.effectiveStatus(t),
            .uri = try s.uriOf(a, &ws, item.file),
            .line = if (item.line > 0) item.line - 1 else 0,
            .start = if (e.start) |d| try a.dupe(u8, &day.format(d)) else null,
            .finish = if (e.finish) |d| try a.dupe(u8, &day.format(d)) else null,
            .duration = if (e.work.duration) |d| d.wholeDays(calendar) else null,
            .mode = @tagName(e.mode),
            .source = @tagName(e.source),
            .slack = e.slack,
            .cost = if (e.cost) |c| try a.print("{d:.2}", .{c}) else null,
            .critical = e.critical(),
            .milestone = e.work.isMilestone(),
            .after = e.work.after,
            .parents = e.work.parents,
            .assignees = e.work.assignees,
        });
    }
    var holidays: std.ArrayList([]const u8) = .empty;
    for (calendar.holidays) |h| try holidays.append(a, try a.dupe(u8, &day.format(h)));
    try s.respond(a, id, .{ .items = out.items, .statuses = statuses.items, .workdays = calendar.workdays, .holidays = holidays.items, .currency = resources.currency });
}

fn firstLine(text: []const u8) []const u8 {
    const p = generated.firstParagraph(text);
    return p[0 .. std.mem.findScalar(u8, p, '\n') orelse p.len];
}

pub const PlanParams = struct {
    id: []const u8,
    start: ?[]const u8 = null,
    finish: ?[]const u8 = null,
    status: ?[]const u8 = null,
};

pub fn plan(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!void {
    const p = Server.parse(PlanParams, a, params) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, "skein/plan: no id");
    var ws = s.open(a, params) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, "skein: no project");
    defer ws.close();
    if (!ws.items_read) return s.respondError(a, id, protocol.error_codes.invalid_params, "skein: the project has problems that stop it being read");
    const item = ws.graph.find(p.id) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: there is no item '{s}'", .{p.id}));
    const t = ws.project.schema.itemType(item.type_name) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: there is no type '{s}'", .{item.type_name}));
    const roles = t.planning orelse return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: {s} is no work item", .{item.id}));
    if (item.task != null and ws.graph.plan != null) return plan_drag.drag(s, a, id, &ws, item, t, p);
    if (ws.project.readOnlySource(item.file)) |src| return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: {s} is in the read-only source '{s}'", .{ item.id, src.path }));
    if (s.docs.get(try s.uriOf(a, &ws, item.file))) |shown| {
        // zwanzig-disable-next-line swallowed-error -- a file not on disk is empty there
        const on_disk = ws.root.readFileAlloc(s.io, item.file, a, .limited(1 << 26)) catch "";
        if (!std.mem.eql(u8, on_disk, shown)) return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: save {s} first: the change is made in the file", .{item.file}));
    }
    const resources = try resourcesOf(s, a, &ws);
    const calendar = &resources.calendar;
    const works = (try planning_forge.collect(a, s.io, ws.root, &ws.project, &ws.graph, true)).works;
    const w = Work.find(works, item.id) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: {s} is removed", .{item.id}));
    var edit: Edit = .{ .s = s, .a = a, .ws = &ws, .item = item };

    if (p.start) |text| {
        const start = day.parse(text) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: '{s}' is no date", .{text}));
        const key = roles.attribute(.start) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: a '{s}' has no start", .{t.name}));
        try edit.set(key, text, .date);
        // a float item placed by hand is fixed from then on
        if (roles.attribute(.mode)) |m| if (w.mode() != .fixed) try edit.set(m, "fixed", .string);
        // a finish written with the duration moves with the start
        if (w.finish != null) if (w.duration) |span| if (roles.attribute(.finish)) |f| try edit.set(f, &day.format(calendar.finishOf(start, span.wholeDays(calendar))), .date);
    }
    if (p.finish) |text| {
        const finish = day.parse(text) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: '{s}' is no date", .{text}));
        const start = (if (p.start) |st| day.parse(st) else null) orelse w.start orelse
            (try currentStart(a, works, resources, try tracking.settings(a, s.io, ws.root, &ws.project), item.id)) orelse return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: {s} has no start", .{item.id}));
        if (finish < start) return s.respondError(a, id, protocol.error_codes.invalid_params, "skein: the finish is before the start");
        if (roles.attribute(.duration)) |d| try edit.set(d, try a.print("{d}", .{calendar.workingDays(start, finish)}), .integer);
        if (roles.attribute(.finish)) |f| if (w.finish != null or roles.attribute(.duration) == null) try edit.set(f, text, .date);
    }
    if (p.status) |status| {
        if (!Schema.names.contains(t.statuses, status)) return s.respondError(a, id, protocol.error_codes.invalid_params, try a.print("skein: '{s}' is not a status of a '{s}'", .{ status, t.name }));
        try edit.status(status);
    }
    if (edit.failed) |message| return s.respondError(a, id, protocol.error_codes.invalid_params, message);
    try done(s, a, id, &ws, edit.changed);
}

/// After a drag's changes: the stored schedule written again, the answer, the problems
pub fn done(s: *Server, a: Allocator, id: json.Value, ws: *const Workspace, changed: usize) Server.Error!void {
    _ = schedule_command.run(a, s.io, .{ .common = .{ .root = ws.root_path } }) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {},
    };
    try s.respond(a, id, .{ .changed = changed });
    try s.publishAll(a);
}

/// The days the schedule gives an item now
pub const Dates = struct { start: ?day.Day, finish: ?day.Day };

/// The days the schedule gives the item `item_id` now; null when it is not scheduled
pub fn datesOf(s: *Server, a: Allocator, ws: *Workspace, item_id: []const u8) Server.Error!?Dates {
    if (!ws.items_read) return null;
    const resources = try resourcesOf(s, a, ws);
    const works = (try planning_forge.collect(a, s.io, ws.root, &ws.project, &ws.graph, true)).works;
    for (try schedule.compute(a, works, resources, try tracking.settings(a, s.io, ws.root, &ws.project))) |e| {
        if (std.mem.eql(u8, e.work.item.id, item_id)) return .{ .start = e.start, .finish = e.finish };
    }
    return null;
}

/// The start the schedule gives an item now
fn currentStart(a: Allocator, works: []Work, resources: *const Resources, settings: schedule.Settings, item_id: []const u8) Allocator.Error!?day.Day {
    for (try schedule.compute(a, works, resources, settings)) |e| {
        if (std.mem.eql(u8, e.work.item.id, item_id)) return e.start;
    }
    return null;
}

/// The changes to one item's file, made one after another
pub const Edit = struct {
    s: *Server,
    a: Allocator,
    ws: *const Workspace,
    item: *const Item,
    changed: usize = 0,
    failed: ?[]const u8 = null,

    const Kind = enum { date, integer, string };

    fn set(self: *Edit, key: []const u8, value: []const u8, kind: Kind) Allocator.Error!void {
        if (self.failed != null) return;
        const text = self.read() orelse return;
        const toml_value = if (kind == .string) try self.a.print("\"{s}\"", .{value}) else value;
        const edited = if (self.item.in_document) try attribute.marker(self.a, text, self.item.line, key, value) else try attribute.frontMatter(self.a, text, key, toml_value);
        try self.write(edited, key);
    }

    pub fn status(self: *Edit, value: []const u8) Allocator.Error!void {
        if (self.failed != null) return;
        const text = self.read() orelse return;
        const edited = if (self.item.in_document) try attribute.markerWord(self.a, text, self.item.line, self.item.status, value) else try attribute.frontMatter(self.a, text, "status", try self.a.print("\"{s}\"", .{value}));
        try self.write(edited, "status");
    }

    fn read(self: *Edit) ?[]const u8 {
        return self.ws.root.readFileAlloc(self.s.io, self.item.file, self.a, .limited(1 << 26)) catch {
            self.failed = "skein: the item's file cannot be read";
            return null;
        };
    }

    fn write(self: *Edit, edited: ?[]const u8, key: []const u8) Allocator.Error!void {
        const data = edited orelse {
            self.failed = try self.a.print("skein: {s}: the {s} is written in a way skein does not change; change it by hand", .{ self.item.file, key });
            return;
        };
        self.ws.root.writeFile(self.s.io, .{ .sub_path = self.item.file, .data = data }) catch {
            self.failed = try self.a.print("skein: {s} cannot be written", .{self.item.file});
            return;
        };
        self.changed += 1;
    }
};
