//! `skein import taskjuggler FILE.tjp --type TYPE --to DIR`: a TaskJuggler
//! project's tasks as work items of TYPE, one file each in DIR, and its
//! calendar, resources and accounts as `.skein/resources.toml`
//! (taskjuggler/). A task's ID is its full ID in lowercase
//! (`release.design`), or the ID the Skein export gave it. Its parent and
//! its dependencies are links of the types whose planning role is `parent`,
//! `follows` (or `precedes`) and `start-to-start`, made when the project
//! has none; the gaps of its dependencies its lag. When TYPE is not there,
//! it is made with an attribute for each planning role. What Skein has no
//! place for is listed. The file is read as tj3 reads it (#471): one with
//! errors is not imported, and its errors and warnings are listed.

const std = @import("std");
const Io = std.Io;

const Model = @import("../taskjuggler/Model.zig");
const Planning = @import("../schema/Planning.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Resources = @import("../planning/Resources.zig");
const Schema = @import("../schema/Schema.zig");
const Workspace = @import("Workspace.zig");
const cli = @import("../cli.zig");
const config_key = @import("../edit/config_key.zig");
const day = @import("../planning/day.zig");
const import_csv = @import("import_csv.zig");
const Parser = @import("../taskjuggler/grammar/Parser.zig");
const env = @import("../env.zig");
const load = @import("../taskjuggler/load.zig");
const resources_file = @import("../taskjuggler/resources_file.zig");
const write = @import("../toml/write.zig");

const Role = Planning.Role;

/// The item type made when there is none: an attribute for each role
const new_type =
    \\[attributes.start]
    \\type = "date"
    \\[attributes.finish]
    \\type = "date"
    \\[attributes.duration]
    \\[attributes.estimate]
    \\[attributes.lag]
    \\type = "integer"
    \\[attributes.priority]
    \\type = "integer"
    \\[attributes.assignees]
    \\list = true
    \\[attributes.mode]
    \\values = ["fixed", "float", "late"]
    \\[attributes.daily]
    \\[attributes.weekly]
    \\[attributes.account]
    \\[attributes.start_charge]
    \\[attributes.finish_charge]
    \\
    \\[planning]
    \\start = "start"
    \\finish = "finish"
    \\duration = "duration"
    \\estimate = "estimate"
    \\lag = "lag"
    \\priority = "priority"
    \\assignees = "assignees"
    \\mode = "mode"
    \\daily = "daily"
    \\weekly = "weekly"
    \\account = "account"
    \\start_charge = "start_charge"
    \\finish_charge = "finish_charge"
    \\
;

pub fn run(io: Io, arena: std.mem.Allocator, options: cli.Import) !Workspace.Outcome {
    const type_name = options.item_type orelse return fail(arena, "import taskjuggler: name the item type with --type", .{});
    const to = std.mem.trimEnd(u8, options.to orelse return fail(arena, "import taskjuggler: name the directory for the items with --to", .{}), "/");
    if (!Schema.names.valid(type_name)) return fail(arena, "'{s}' cannot be an item type: {s}", .{ type_name, Schema.names.rule });
    const root_path = Io.Dir.cwd().realPathFileAlloc(io, options.common.root, arena) catch return fail(arena, "cannot find the directory '{s}'", .{options.common.root});
    var root = try Io.Dir.cwd().openDir(io, root_path, .{});
    defer root.close(io);
    var report: Report = .{ .arena = arena };
    var project = try Project.load(io, arena, root, &report);

    const path = options.paths[0];
    const text = root.readFileAlloc(io, path, arena, .limited(1 << 26)) catch return fail(arena, "cannot read '{s}'", .{path});
    var files: Files = .{ .io = io, .root = root };
    // tj3's `now` until the file sets one: the clock, cut to the hour
    const clock = Io.Clock.real.now(io).toSeconds();
    const loaded = try load.load(arena, path, text, .{
        .loader = .{ .ctx = &files, .read = Files.read },
        .env = .{ .get = environment },
        .now = clock - @mod(clock, 3600),
    });
    var messages: std.ArrayList(u8) = .empty;
    for (loaded.messages) |msg| try messages.print(arena, "{s}:{d}: {t}: {s} ({s})\n", .{ msg.at.file, msg.at.line, msg.severity, msg.text, msg.id });
    if (loaded.failed) return .{ .text = try arena.print("{s}skein: import taskjuggler: {s} has errors, so nothing is imported\n", .{ messages.items, path }), .status = .misuse };
    const m = loaded.model;
    if (m.tasks.len == 0) return fail(arena, "{s}: there are no tasks", .{path});

    // the type, and the link types
    var made: std.ArrayList([]const u8) = .empty;
    const roles: Planning = if (project.schema.itemType(type_name)) |t| t.planning orelse
        return fail(arena, "the item type '{s}' has no [planning], so it is no work", .{type_name}) else blk: {
        try root.createDirPath(io, Project.dir_name ++ "/types");
        try root.writeFile(io, .{ .sub_path = try arena.print("{s}/types/{s}.toml", .{ Project.dir_name, type_name }), .data = new_type });
        try made.append(arena, try arena.print("the item type {s}", .{type_name}));
        var p: Planning = .{};
        inline for (@typeInfo(Role).@"enum".field_names) |name| p.roles.set(@field(Role, name), name);
        p.roles.set(.milestone, null);
        p.roles.set(.remaining, null);
        p.roles.set(.issue, null);
        break :blk p;
    };
    var needs_ss = false;
    var needs_follows = false;
    var needs_parent = false;
    for (m.tasks) |t| {
        for (t.depends) |d| if (d.on_start) {
            needs_ss = true;
        } else {
            needs_follows = true;
        };
        if (t.parent != null) needs_parent = true;
    }
    const follows = try linkType(io, arena, root, &project, &.{ .follows, .precedes }, "follows", "follows", needs_follows, &made);
    const parent_link = try linkType(io, arena, root, &project, &.{.parent}, "part_of", "parent", needs_parent, &made);
    const ss_link = try linkType(io, arena, root, &project, &.{.start_to_start}, "starts_with", "start-to-start", needs_ss, &made);
    for ([_]struct { bool, ?Link, []const u8 }{ .{ needs_follows, follows, "follows" }, .{ needs_parent, parent_link, "part_of" }, .{ needs_ss, ss_link, "starts_with" } }) |l| {
        if (l[0] and l[1] == null) return fail(arena, "the link type '{s}' is there, with another planning role", .{l[2]});
    }

    // the IDs, all good before anything is written
    var ids: std.StringHashMapUnmanaged([]const u8) = .empty;
    var taken: std.StringHashMapUnmanaged(void) = .empty;
    for (m.tasks) |t| {
        const id = t.skein_id orelse try std.ascii.allocLowerString(arena, t.id);
        if (project.schema.itemType(type_name)) |it| if (!it.idMatches(id)) return fail(arena, "{s}:{d}: '{s}' is no ID of the item type {s}", .{ path, t.line, id, type_name });
        if ((try taken.getOrPut(arena, id)).found_existing) return fail(arena, "{s}:{d}: two tasks have the ID '{s}'", .{ path, t.line, id });
        try ids.put(arena, t.id, id);
    }
    var dir = root.createDirPathOpen(io, to, .{}) catch return fail(arena, "cannot make the directory '{s}'", .{to});
    defer dir.close(io);
    if (!options.replace) for (m.tasks) |t| {
        const name = try arena.print("{s}.md", .{ids.get(t.id).?});
        if (dir.access(io, name, .{})) |_| return fail(arena, "{s}/{s} is there already (--replace writes over it)", .{ to, name }) else |_| {}
    };

    // the items
    var unwritten: std.array_hash_map.String(void) = .empty;
    for (m.tasks) |*t| {
        var w: Item = .{ .arena = arena, .roles = &roles, .unwritten = &unwritten };
        try w.out.print(arena, "+++\nid = {s}\n", .{try write.string(arena, ids.get(t.id).?)});
        if (t.start) |s| try w.raw(.start, &day.format(s));
        if (t.last) |l| try w.raw(.finish, &day.format(l));
        if (t.milestone) try w.text(.duration, "0d") else if (t.length) |l| try w.text(.duration, l);
        if (t.effort) |e| try w.text(.estimate, e);
        if (t.priority) |p| try w.raw(.priority, try arena.print("{d}", .{p}));
        if (t.allocate.len > 0) try w.raw(.assignees, try write.strings(arena, t.allocate));
        if (t.late) try w.text(.mode, "late");
        if (t.daily) |d| try w.text(.daily, d);
        if (t.weekly) |d| try w.text(.weekly, d);
        if (t.account) |a| try w.text(.account, a);
        if (t.start_charge) |c| try w.text(.start_charge, try arena.print("{d}", .{c}));
        if (t.end_charge) |c| try w.text(.finish_charge, try arena.print("{d}", .{c}));
        var gap: u32 = 0;
        var after: std.ArrayList([]const u8) = .empty;
        var with: std.ArrayList([]const u8) = .empty;
        for (t.depends) |d| {
            const target = ids.get(d.target) orelse {
                try unwritten.put(arena, try arena.print("{s}:{d}: a dependency on '{s}', which is no task", .{ path, t.line, d.target }), {});
                continue;
            };
            if (d.on_start) {
                if (ss_link) |_| try with.append(arena, target);
            } else {
                if (gap != 0 and d.gap != gap) try unwritten.put(arena, "gaps that differ among one task's dependencies (the largest is its lag)", {});
                gap = @max(gap, d.gap);
                try after.append(arena, target);
            }
        }
        if (gap > 0) try w.raw(.lag, try arena.print("{d}", .{gap}));
        if (after.items.len > 0 and follows.?.role == .follows) try w.out.print(arena, "{s} = {s}\n", .{ follows.?.name, try write.strings(arena, after.items) });
        if (with.items.len > 0) try w.out.print(arena, "{s} = {s}\n", .{ ss_link.?.name, try write.strings(arena, with.items) });
        if (t.parent) |p| try w.out.print(arena, "{s} = {s}\n", .{ parent_link.?.name, try write.strings(arena, &.{ids.get(p).?}) });
        // `precedes` is written on the earlier task
        if (follows != null and follows.?.role == .precedes) {
            var before: std.ArrayList([]const u8) = .empty;
            for (m.tasks) |*other| for (other.depends) |d| if (!d.on_start and std.mem.eql(u8, d.target, t.id)) {
                try before.append(arena, ids.get(other.id).?);
            };
            if (before.items.len > 0) try w.out.print(arena, "{s} = {s}\n", .{ follows.?.name, try write.strings(arena, before.items) });
        }
        try w.out.print(arena, "+++\n\n{s}\n", .{if (t.name.len > 0) t.name else t.id});
        if (t.note.len > 0) try w.out.print(arena, "\n{s}\n", .{t.note});
        try dir.writeFile(io, .{ .sub_path = try arena.print("{s}.md", .{ids.get(t.id).?}), .data = w.out.items });
    }
    try import_csv.addSource(io, arena, root, &project, to, type_name);

    // the resources, and where the plan starts
    var kept_resources = false;
    if (!options.replace and (if (root.access(io, Resources.file, .{})) |_| true else |_| false)) {
        kept_resources = true;
    } else try root.writeFile(io, .{ .sub_path = Resources.file, .data = try resources_file.text(arena, &m) });
    var config = root.readFileAlloc(io, Project.config_file, arena, .limited(1 << 24)) catch "";
    if (m.start) |s| config = try config_key.set(arena, config, "schedule", "start", &day.format(s));
    if (m.now) |n| config = try config_key.set(arena, config, "schedule", "as_of", &day.format(n));
    try root.writeFile(io, .{ .sub_path = Project.config_file, .data = config });

    var out: std.ArrayList(u8) = messages;
    const n = m.tasks.len;
    try out.print(arena, "skein: imported {d} task{s} of {s} as items of type {s} into {s}\n", .{ n, if (n == 1) "" else "s", path, type_name, to });
    for (made.items) |what| try out.print(arena, "       made {s}\n", .{what});
    if (kept_resources) try out.print(arena, "       kept {s} as it is (--replace writes over it)\n", .{Resources.file}) else try out.print(arena, "       wrote {s}\n", .{Resources.file});
    if (m.skipped.len > 0 or unwritten.count() > 0) {
        try out.appendSlice(arena, "Not taken, as Skein has no place for it:\n");
        for (m.skipped) |s| try out.print(arena, "  {s}:{d}: {s}{s}\n", .{ s.file, s.line, s.what, if (s.count > 1) try arena.print(" ({d} times)", .{s.count}) else "" });
        for (unwritten.keys()) |what| try out.print(arena, "  {s}\n", .{what});
    }
    try out.appendSlice(arena, "Run 'skein schedule', then 'skein check'.\n");
    return .{ .text = out.items };
}

/// An item's front matter, with the attribute of each role the type has
const Item = struct {
    arena: std.mem.Allocator,
    out: std.ArrayList(u8) = .empty,
    roles: *const Planning,
    unwritten: *std.array_hash_map.String(void),

    fn raw(self: *Item, role: Role, value: []const u8) !void {
        const attr = self.roles.attribute(role) orelse {
            try self.unwritten.put(self.arena, try self.arena.print("values for {t}, a role the item type does not have", .{role}), {});
            return;
        };
        try self.out.print(self.arena, "{s} = {s}\n", .{ attr, value });
    }

    fn text(self: *Item, role: Role, value: []const u8) !void {
        try self.raw(role, try write.string(self.arena, value));
    }
};

const Link = struct { name: []const u8, role: Planning.LinkRole };

/// The project's link type of one of `roles`; when it has none and the
/// link is `wanted`, one named `name` is made. Null when that name is
/// another's, or when none is wanted.
fn linkType(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *Project, roles: []const Planning.LinkRole, name: []const u8, role_text: []const u8, wanted: bool, made: *std.ArrayList([]const u8)) !?Link {
    for (roles) |want| for (project.schema.links) |l| if (l.planning == want) return .{ .name = l.name, .role = want };
    if (!wanted or project.schema.linkType(name) != null) return null;
    try root.createDirPath(io, Project.dir_name ++ "/links");
    try root.writeFile(io, .{ .sub_path = try arena.print("{s}/links/{s}.toml", .{ Project.dir_name, name }), .data = try arena.print("[planning]\nrole = \"{s}\"\n", .{role_text}) });
    try made.append(arena, try arena.print("the link type {s}", .{name}));
    return .{ .name = name, .role = roles[0] };
}

/// Reads the files `include` names, from the directory of the file that names them
const Files = struct {
    io: Io,
    root: Io.Dir,

    fn read(ctx: ?*anyopaque, arena: std.mem.Allocator, from: []const u8, path: []const u8) std.mem.Allocator.Error!?Parser.Loader.Loaded {
        const self: *Files = @ptrCast(@alignCast(ctx.?));
        const full = if (Io.Dir.path.dirname(from)) |d| try Io.Dir.path.join(arena, &.{ d, path }) else path;
        const text = self.root.readFileAlloc(self.io, full, arena, .limited(1 << 26)) catch return null;
        return .{ .path = full, .text = text };
    }
};

fn environment(_: ?*anyopaque, name: []const u8) ?[]const u8 {
    return env.get(name);
}

fn fail(arena: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !Workspace.Outcome {
    return .{ .text = try arena.print("skein: " ++ fmt ++ "\n", args), .status = .misuse };
}
