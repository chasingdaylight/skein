//! `skein export`: the project's graph for other tools. `json` (the
//! default) is everything; `items`, `links` and `citations` are lists as
//! CSV, for a spreadsheet; `xlsx` is the plan as a workbook, to a file.

// implements: DES-007
const std = @import("std");
const Io = std.Io;

const Approvals = @import("../graph/Approvals.zig");
const cli = @import("../cli.zig");
const Csv = @import("../output/Csv.zig");
const Graph = @import("../graph/Graph.zig");
const Json = @import("../output/Json.zig");
const Reviews = @import("../graph/Reviews.zig");
const Schema = @import("../schema/Schema.zig");
const Workspace = @import("Workspace.zig");
const coverage = @import("../graph/coverage.zig");
const describe = @import("../output/describe.zig");
const fingerprint = @import("../graph/fingerprint.zig");
const git = @import("../git.zig");
const gitlab_requirements = @import("../forge/gitlab_requirements.zig");
const reqif_output = @import("../output/reqif.zig");
const Resources = @import("../planning/Resources.zig");
const planning_forge = @import("../planning/forge.zig");
const schedule = @import("../planning/schedule.zig");
const tjp_write = @import("../taskjuggler/write.zig");
const TjFiles = @import("../taskjuggler/Files.zig");
const flatten = @import("../taskjuggler/flatten.zig");
const tracking = @import("../planning/tracking.zig");
const workbook = @import("../planning/workbook.zig");
const earned_report = @import("../planning/earned_report.zig");
const schedule_command = @import("schedule.zig");
const Work = @import("../planning/Work.zig");
const Report = @import("../Report.zig");
const build_options = @import("build_options");

pub const What = cli.Export.What;

pub fn run(arena: std.mem.Allocator, io: Io, options: cli.Export) !Workspace.Outcome {
    var ws = switch (try Workspace.open(arena, io, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    if (!ws.items_read) return ws.problems();

    const profile = if (options.profile) |name| ws.project.schema.profile(name) orelse return .{
        .text = try arena.print("skein: there is no profile '{s}'\n", .{name}),
        .status = .misuse,
    } else null;
    var ignored: Report = .{ .arena = arena };
    const reviews = try Reviews.load(arena, io, ws.root, &ignored);
    const approvals = try Approvals.load(arena, io, ws.root, &ignored);
    const ctx: describe.Context = .{
        .arena = arena,
        .project = &ws.project,
        .graph = &ws.graph,
        .citations = &ws.citations,
        .reviews = &reviews,
        .approvals = &approvals,
    };
    const exporter: Exporter = .{ .ctx = ctx, .profile = profile };
    if (options.what == .tjp) if (ws.graph.plan) |p| return flattened(arena, io, &ws, p.file);
    if (options.what == .xlsx) return xlsx(arena, io, &ws, options);
    return .{ .text = switch (options.what) {
        .json => try exporter.json(),
        .items => try exporter.items(),
        .links => try exporter.links(),
        .citations => try exporter.citations(),
        .@"gitlab-requirements" => try exporter.gitlabRequirements(),
        .reqif => try exporter.reqif(io, ws.root),
        .tjp => try tjp(arena, io, &ws, options.common.offline),
        .xlsx => unreachable,
    } };
}

/// The project's plan in one file, as tj3 reads it (taskjuggler/flatten.zig)
fn flattened(arena: std.mem.Allocator, io: Io, ws: *Workspace, file: []const u8) !Workspace.Outcome {
    var files: TjFiles = .{ .io = io, .root = ws.root, .project = &ws.project };
    const opened = try files.open(arena, file) orelse return .{ .text = try arena.print("skein: cannot read the plan {s}\n", .{file}), .status = .misuse };
    const text = try flatten.plan(arena, opened.nodes, opened.plan.prefixed.items);
    return .{ .text = try arena.print("# {s} as tj3 reads it: macros expanded, included files inlined\n{s}", .{ file, text }) };
}

const Planned = struct { works: []const Work, resources: *const Resources, settings: schedule.Settings, entries: []const schedule.Entry };

/// The work items, scheduled as `skein schedule` schedules them
fn planned(arena: std.mem.Allocator, io: Io, ws: *const Workspace, offline: bool) !Planned {
    var ignored: Report = .{ .arena = arena };
    const resources = try arena.create(Resources);
    resources.* = try Resources.of(arena, io, ws, &ignored) orelse Resources.none;
    const works = (try planning_forge.collect(arena, io, ws.root, &ws.project, &ws.graph, offline)).works;
    const settings = try tracking.settings(arena, io, ws.root, &ws.project);
    return .{ .works = works, .resources = resources, .settings = settings, .entries = try schedule.compute(arena, works, resources, settings) };
}

/// The work items as a TaskJuggler project file (taskjuggler/write.zig)
fn tjp(arena: std.mem.Allocator, io: Io, ws: *const Workspace, offline: bool) ![]const u8 {
    const p = try planned(arena, io, ws, offline);
    return tjp_write.project(arena, .{
        .name = ws.project.name,
        .works = p.works,
        .resources = p.resources,
        .settings = p.settings,
        .entries = p.entries,
    });
}

/// The plan as a workbook with formulas, written to `--out`, with earned
/// value where there is a baseline (planning/workbook.zig)
fn xlsx(arena: std.mem.Allocator, io: Io, ws: *Workspace, options: cli.Export) !Workspace.Outcome {
    const out = options.out orelse return .{ .text = "skein: export xlsx: give the file with --out FILE\n", .status = .misuse };
    const p = try planned(arena, io, ws, options.common.offline);
    if (p.works.len == 0) return .{ .text = "skein: there are no work items: no item type has [planning]\n", .status = .misuse };
    var ev: ?workbook.Input.Earned = null;
    if (options.baseline orelse ws.project.schedule_baseline) |name| {
        const result = try schedule_command.earnedOf(arena, io, ws, p.works, p.resources, name, options.common.offline) orelse return schedule_command.noBaseline(arena, name);
        ev = .{ .result = result, .baseline = name, .unit = earned_report.unitOf(result, p.resources.currency) };
    }
    const bytes = try workbook.write(arena, .{ .entries = p.entries, .resources = p.resources, .earned = ev });
    Io.Dir.cwd().writeFile(io, .{ .sub_path = out, .data = bytes }) catch |e|
        return .{ .text = try arena.print("skein: cannot write '{s}' ({t})\n", .{ out, e }), .status = .misuse };
    return .{ .text = try arena.print("skein: wrote the plan to {s}: {d} task{s}\n", .{ out, p.entries.len, if (p.entries.len == 1) "" else "s" }) };
}

/// The time of the last commit of each file of `items`, and of the last
/// commit at all; a fixed time outside a repository, so that the export
/// stays the same for the same files
fn commitTimes(arena: std.mem.Allocator, io: Io, root: Io.Dir, items: []const *const Graph.Item) !struct { std.StringHashMapUnmanaged([]const u8), []const u8 } {
    var times: std.StringHashMapUnmanaged([]const u8) = .empty;
    const last = try git.output(arena, io, root, &.{ "log", "-1", "--format=%cI" });
    const fallback = if (last) |t| std.mem.trim(u8, t, " \r\n") else "";
    const default = if (fallback.len > 0) fallback else "1970-01-01T00:00:00Z";
    if (last == null) return .{ times, default };
    for (items) |item| {
        if (times.contains(item.file)) continue;
        const t = try git.output(arena, io, root, &.{ "log", "-1", "--format=%cI", "--", item.file }) orelse continue;
        const trimmed = std.mem.trim(u8, t, " \r\n");
        if (trimmed.len > 0) try times.put(arena, item.file, trimmed);
    }
    return .{ times, default };
}

const Exporter = struct {
    ctx: describe.Context,
    profile: ?*const Schema.Profile,

    /// Whether the item `id` is among what is exported
    fn included(self: Exporter, item: *const Graph.Item) bool {
        const p = self.profile orelse return true;
        return coverage.inProfile(p, &self.ctx.project.schema, self.ctx.graph, item);
    }

    fn json(self: Exporter) ![]const u8 {
        const project = self.ctx.project;
        var j: Json = .{ .arena = self.ctx.arena };
        try j.beginObject();
        try j.key("project");
        try j.string(project.name);
        try j.key("profile");
        try j.optional(if (self.profile) |p| p.name else null);

        try j.key("types");
        try j.beginArray();
        for (project.schema.types) |t| {
            try j.beginObject();
            try j.key("name");
            try j.string(t.name);
            try j.key("description");
            try j.string(t.description);
            try j.key("categories");
            try j.strings(t.categories);
            try j.key("statuses");
            try j.strings(t.statuses);
            try j.endObject();
        }
        try j.endArray();

        try j.key("link_types");
        try j.beginArray();
        for (project.schema.links) |l| {
            try j.beginObject();
            try j.key("name");
            try j.string(l.name);
            try j.key("description");
            try j.string(l.description);
            try j.key("from");
            try j.strings(l.from);
            try j.key("to");
            try j.strings(l.to);
            try j.key("required");
            try j.boolean(l.required);
            try j.key("expected");
            try j.boolean(l.expected);
            try j.key("review");
            try j.boolean(l.review);
            try j.endObject();
        }
        try j.endArray();

        try j.key("items");
        try j.beginArray();
        for (self.ctx.graph.items) |*item| {
            if (self.included(item)) try describe.json(self.ctx, &j, item, true);
        }
        try j.endArray();
        try j.endObject();
        return j.finish();
    }

    /// Every item of the export, removed ones too, as ReqIF
    fn reqif(self: Exporter, io: Io, root: Io.Dir) ![]const u8 {
        var list: std.ArrayList(*const Graph.Item) = .empty;
        for (self.ctx.graph.items) |*item| if (self.included(item)) try list.append(self.ctx.arena, item);
        const times, const default = try commitTimes(self.ctx.arena, io, root, list.items);
        return reqif_output.write(self.ctx.arena, .{
            .project = self.ctx.project,
            .graph = self.ctx.graph,
            .items = list.items,
            .tool = build_options.version,
            .times = &times,
            .default_time = default,
        });
    }

    /// The items, not removed ones, as GitLab's requirements import takes them
    fn gitlabRequirements(self: Exporter) ![]const u8 {
        var list: std.ArrayList(*const Graph.Item) = .empty;
        for (self.ctx.graph.items) |*item| {
            const item_type = self.ctx.project.schema.itemType(item.type_name) orelse continue;
            if (self.included(item) and !item.isTombstone(item_type)) try list.append(self.ctx.arena, item);
        }
        return gitlab_requirements.importCsv(self.ctx.arena, list.items);
    }

    /// One row per item: what it is, its attributes (one column each,
    /// for every attribute any type declares), and its text
    fn items(self: Exporter) ![]const u8 {
        const a = self.ctx.arena;
        var attributes: std.ArrayList([]const u8) = .empty;
        for (self.ctx.project.schema.types) |t| {
            for (t.attributes) |attr| {
                if (!Schema.names.contains(attributes.items, attr.name)) try attributes.append(a, attr.name);
            }
        }
        var csv: Csv = .{ .arena = a };
        for ([_][]const u8{ "id", "type", "category", "status", "verification", "part_of", "file", "line", "fingerprint" }) |h| try csv.field(h);
        for (attributes.items) |name| try csv.field(name);
        try csv.field("text");
        try csv.endRow();

        for (self.ctx.graph.items) |*item| {
            if (!self.included(item)) continue;
            const item_type = self.ctx.project.schema.itemType(item.type_name);
            try csv.field(item.id);
            try csv.field(item.type_name);
            try csv.field(item.category orelse "");
            try csv.field(if (item_type) |t| item.effectiveStatus(t) else item.status orelse "");
            try csv.field(item.verification orelse "");
            try csv.field(item.parent orelse "");
            try csv.field(item.file);
            try csv.integer(item.line);
            try csv.field(&try fingerprint.of(a, self.ctx.graph, &self.ctx.project.schema, item));
            for (attributes.items) |name| try csv.field(item.attribute(name) orelse "");
            try csv.field(item.text);
            try csv.endRow();
        }
        return csv.out.items;
    }

    /// One row per link: a traceability matrix in its long form
    fn links(self: Exporter) ![]const u8 {
        const a = self.ctx.arena;
        var csv: Csv = .{ .arena = a };
        try csv.row(&.{ "from", "from_type", "link", "to", "to_type", "review" });
        for (self.ctx.graph.items) |*item| {
            if (!self.included(item)) continue;
            for (item.links) |link| {
                const target = self.ctx.graph.find(link.target);
                const state = try self.ctx.reviews.stateOf(a, &self.ctx.project.schema, self.ctx.graph, item, link);
                try csv.row(&.{
                    item.id,
                    item.type_name,
                    link.type_name,
                    link.target,
                    if (target) |t| t.type_name else "",
                    if (state) |s| switch (s) {
                        .reviewed => "reviewed",
                        .never_reviewed => "never reviewed",
                        .suspect => "suspect",
                    } else "",
                });
            }
        }
        return csv.out.items;
    }

    /// One row per citation
    fn citations(self: Exporter) ![]const u8 {
        var csv: Csv = .{ .arena = self.ctx.arena };
        try csv.row(&.{ "set", "file", "line", "item", "item_type" });
        for (self.ctx.citations.all) |c| {
            const target = self.ctx.graph.find(c.target);
            if (target) |t| {
                if (!self.included(t)) continue;
            } else if (self.profile != null) continue;
            try csv.field(c.set);
            try csv.field(c.file);
            try csv.integer(c.line);
            try csv.field(c.target);
            try csv.field(if (target) |t| t.type_name else "");
            try csv.endRow();
        }
        return csv.out.items;
    }
};

test {
    _ = Csv;
    _ = @import("_test/export.zig");
}
