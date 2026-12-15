//! `skein migrate plan` (#479): what moving a project's plan from its work
//! items' attributes and `.skein/resources.toml` to TaskJuggler files
//! writes, changes and removes, all worked out before anything is touched.
//! The plan is `plan.tjp`, as `skein export tjp` writes it, its resources
//! in `.skein/resources.tji` and the hours of `.skein/time/` as bookings in
//! `.skein/bookings.tji`, both included (or all in `plan.tjp`); the
//! configuration names it, the types lose their planning roles, and the
//! items their schedule attributes.

const std = @import("std");
const file_reads = @import("../files.zig");
const Io = std.Io;

const Planning = @import("../schema/Planning.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Resources = @import("../planning/Resources.zig");
const Time = @import("../planning/Time.zig");
const Work = @import("../planning/Work.zig");
const Workspace = @import("../commands/Workspace.zig");
const bookings = @import("bookings.zig");
const config_key = @import("../edit/config_key.zig");
const day = @import("../planning/day.zig");
const planning_forge = @import("../planning/forge.zig");
const schedule = @import("../planning/schedule.zig");
const strip = @import("strip.zig");
const time_plan = @import("../commands/time_plan.zig");
const toml_write = @import("../toml/write.zig");
const tracking = @import("../planning/tracking.zig");
const write = @import("../taskjuggler/write.zig");

pub const plan_file = "plan.tjp";
pub const resources_file = Project.dir_name ++ "/resources.tji";

pub const File = struct {
    path: []const u8,
    text: []const u8,
    /// what it holds or what changes, for the list of what is done
    what: []const u8,
};

pub const Migration = struct {
    /// the files written new
    writes: []const File,
    /// the files changed
    changes: []const File,
    /// the files removed
    removes: []const []const u8,
    /// what is not mapped, or not as it was
    notes: []const []const u8,
};

pub const Outcome = union(enum) { ok: Migration, refused: []const u8 };

/// The `[schedule]` keys the plan says in its own terms
const moved_keys = [_][]const u8{ "as_of", "slot", "start", "select" };

pub fn compute(io: Io, arena: std.mem.Allocator, ws: *const Workspace, offline: bool, single_file: bool) !Outcome {
    const project = &ws.project;
    if (project.schedule_file) |f| return .{ .refused = try arena.print("the plan is {s} already ([schedule] file): there is nothing to migrate", .{f}) };
    if (project.planning_span or project.planning_repository != null)
        return .{ .refused = "a repository that plans with others ([planning] span or repository) cannot be migrated yet" };
    for ([_][]const u8{ plan_file, resources_file, time_plan.bookings_file }) |path| {
        if (ws.root.access(io, path, .{})) |_| return .{ .refused = try arena.print("{s} is there already: move it away first", .{path}) } else |_| {}
    }

    var ignored: Report = .{ .arena = arena };
    const own = try Resources.load(io, arena, ws.root, &ignored);
    const resources = own orelse Resources.none;
    const works = (try planning_forge.collect(io, arena, ws.root, project, &ws.graph, offline)).works;
    if (works.len == 0 and own == null) return .{ .refused = "the project has no work items and no .skein/resources.toml: there is no plan to migrate" };
    const settings = try tracking.settings(io, arena, ws.root, project);
    const in: write.Input = .{
        .name = project.name,
        .works = works,
        .resources = &resources,
        .settings = settings,
        .entries = try schedule.compute(arena, works, &resources, settings),
    };
    const time = try Time.load(io, arena, ws.root, &ignored);
    const booked = try bookings.of(arena, works, (try write.parts(arena, in)).tj, &resources, time.all.items, settings.as_of);

    var notes: std.ArrayList([]const u8) = .empty;
    var sized = in;
    sized.works = try effortOf(arena, works, booked.hours, &resources, settings.as_of, &notes);
    const parts = try write.parts(arena, sized);
    try notes.insertSlice(arena, 0, parts.notes);
    try notes.appendSlice(arena, booked.notes);

    var writes: std.ArrayList(File) = .empty;
    var changes: std.ArrayList(File) = .empty;
    var removes: std.ArrayList([]const u8) = .empty;

    // the plan's files
    const has_resources = std.mem.trim(u8, parts.resources, " \n").len > 0;
    var plan: std.ArrayList(u8) = .empty;
    try plan.print(arena, "# The plan of {s}, moved from its work items by 'skein migrate plan'.\n", .{if (project.name.len > 0) project.name else "the project"});
    for (parts.notes) |n| try plan.print(arena, "# Not in TaskJuggler's terms: {s}\n", .{n});
    try plan.append(arena, '\n');
    try plan.appendSlice(arena, parts.header);
    if (has_resources) {
        if (single_file) try plan.appendSlice(arena, parts.resources) else {
            try plan.print(arena, "\ninclude \"{s}\"\n", .{resources_file});
            try writes.append(arena, .{ .path = resources_file, .what = try arena.print("{d} {s}", .{ resources.people.len, if (resources.people.len == 1) "person" else "people" }), .text = try std.mem.concat(arena, u8, &.{
                "# The people, holidays and accounts of the plan, which " ++ plan_file ++ " includes.\n",
                parts.resources,
            }) });
        }
    }
    try plan.appendSlice(arena, parts.tasks);
    try plan.appendSlice(arena, parts.report);
    if (booked.count > 0) {
        if (single_file) try plan.print(arena, "\n{s}", .{booked.text}) else {
            try plan.print(arena, "include \"{s}\"\n", .{try time_plan.fromPlan(arena, plan_file, time_plan.bookings_file)});
            try writes.append(arena, .{ .path = time_plan.bookings_file, .what = try arena.print("{d} booking{s}", .{ booked.count, if (booked.count == 1) "" else "s" }), .text = try std.mem.concat(arena, u8, &.{
                "# Time spent on the plan's tasks, which 'skein time' adds to.\n",
                booked.text,
            }) });
        }
    }
    try writes.insert(arena, 0, .{ .path = plan_file, .text = plan.items, .what = try arena.print("{d} task{s}", .{ works.len, if (works.len == 1) "" else "s" }) });

    // the configuration
    var config: []const u8 = try file_reads.readOrEmpty(io, arena, ws.root, Project.config_file, .limited(1 << 24));
    const config_before = config;
    config = try config_key.set(arena, config, "schedule", "file", try toml_write.string(arena, plan_file));
    for (moved_keys) |key| config = try config_key.remove(arena, config, "schedule", key);
    if (!std.mem.eql(u8, config, config_before)) try changes.append(arena, .{ .path = Project.config_file, .text = config, .what = "[schedule] file = \"" ++ plan_file ++ "\"" });

    // the types of work lose their roles
    for (project.schema.types) |*t| {
        const p = t.planning orelse continue;
        var any = false;
        for (p.roles.values) |r| any = any or r != null;
        if (!any) continue;
        const path = try arena.print("{s}/types/{s}.toml", .{ Project.dir_name, t.name });
        const before: []const u8 = ws.root.readFileAlloc(io, path, arena, .limited(1 << 24)) catch {
            try notes.append(arena, try arena.print("the type {s} is its template's: its [planning] roles stay, and the plan does not read them", .{t.name}));
            continue;
        };
        var text = before;
        for (@typeInfo(Planning.Role).@"enum".field_names, p.roles.values) |name, r| {
            if (r != null) text = try config_key.remove(arena, text, "planning", name);
        }
        if (!std.mem.eql(u8, text, before)) try changes.append(arena, .{ .path = path, .text = text, .what = "its [planning] roles" });
    }

    // the items lose their schedule attributes
    const stripped = try strip.strip(io, arena, ws.root, &project.schema, ws.graph.items);
    try notes.appendSlice(arena, stripped.notes);
    for (stripped.files) |f| try changes.append(arena, .{ .path = f.path, .text = f.text, .what = "schedule attributes" });

    // what the plan holds now
    if (own != null) try removes.append(arena, Resources.file);
    var files: std.array_hash_map.String(void) = .empty;
    for (time.all.items) |e| try files.put(arena, e.file, {});
    for (files.keys()) |f| {
        for (booked.kept) |k| {
            if (std.mem.eql(u8, k, f)) {
                try notes.append(arena, try arena.print("{s} stays, for the hours not booked", .{f}));
                break;
            }
        } else try removes.append(arena, f);
    }

    return .{ .ok = .{ .writes = writes.items, .changes = changes.items, .removes = removes.items, .notes = notes.items } };
}

/// `works` with their effort as the plan's bookings say it: what was
/// logged before the plan's day and what is left (`remaining`), or for
/// finished work what was logged; `remaining`, which the plan read only
/// as of a day, goes into the effort
fn effortOf(arena: std.mem.Allocator, works: []const Work, booked: []const f64, resources: *const Resources, as_of: ?day.Day, notes: *std.ArrayList([]const u8)) ![]const Work {
    const out = try arena.dupe(Work, works);
    for (out, booked) |*w, logged| {
        const left = w.remaining orelse {
            if (as_of == null or !w.done) continue;
            if (logged > 0) {
                w.estimate = .{ .value = logged, .unit = .h };
            } else if (w.estimate != null) try notes.append(arena, try arena.print("{s}: finished, with no hours logged before the plan's day: its task in the plan has its effort still to do", .{w.id}));
            continue;
        };
        w.remaining = null;
        if (as_of == null) {
            try notes.append(arena, try arena.print("{s}: its effort left, which the plan read only as of a day ([schedule] as_of), is not in the plan", .{w.id}));
        } else if (w.done and logged > 0) {
            w.estimate = .{ .value = logged, .unit = .h };
        } else w.estimate = .{ .value = logged + left.hours(&resources.calendar), .unit = .h };
    }
    return out;
}
