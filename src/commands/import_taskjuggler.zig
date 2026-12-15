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
const file_reads = @import("../files.zig");
const Io = std.Io;

const Files = @import("../taskjuggler/Files.zig");
const Planning = @import("../schema/Planning.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Resources = @import("../planning/Resources.zig");
const Schema = @import("../schema/Schema.zig");
const Workspace = @import("Workspace.zig");
const adopt = @import("adopt_taskjuggler.zig");
const cli = @import("../cli.zig");
const config_key = @import("../edit/config_key.zig");
const day = @import("../planning/day.zig");
const import_csv = @import("import_csv.zig");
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

/// The item ID of the task `tj_id`
fn idOf(ids: *const std.StringHashMapUnmanaged([]const u8), tj_id: []const u8) []const u8 {
    // zwanzig-disable-next-line optional-unwrap -- run takes an ID for every task before it writes anything
    return ids.get(tj_id).?;
}

pub fn run(arena: std.mem.Allocator, io: Io, options: cli.Import) !Workspace.Outcome {
    // with no directory for items, the file is the plan
    const given_to = options.to orelse return adopt.run(arena, io, options);
    const type_name = options.item_type orelse return fail(arena, "import taskjuggler: name the item type with --type", .{});
    const to = std.mem.trimEnd(u8, given_to, "/");
    if (!Schema.names.valid(type_name)) return fail(arena, "'{s}' cannot be an item type: {s}", .{ type_name, Schema.names.rule });
    const root_path = Io.Dir.cwd().realPathFileAlloc(io, options.common.root, arena) catch return fail(arena, "cannot find the directory '{s}'", .{options.common.root});
    var root = try Io.Dir.cwd().openDir(io, root_path, .{});
    defer root.close(io);
    var report: Report = .{ .arena = arena };
    var project = try Project.load(arena, io, root, &report);

    const path = options.paths[0];
    var files: Files = .{ .io = io, .root = root };
    const loaded = try files.loadFile(arena, path) orelse return fail(arena, "cannot read '{s}'", .{path});
    var messages: std.ArrayList(u8) = .empty;
    for (loaded.messages) |msg| try messages.appendSlice(arena, try msg.line(arena));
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
    const follows = try linkType(arena, io, root, &project, &.{ .follows, .precedes }, "follows", "follows", needs_follows, &made);
    const parent_link = try linkType(arena, io, root, &project, &.{.parent}, "part_of", "parent", needs_parent, &made);
    const ss_link = try linkType(arena, io, root, &project, &.{.start_to_start}, "starts_with", "start-to-start", needs_ss, &made);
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
        const name = try arena.print("{s}.md", .{idOf(&ids, t.id)});
        if (dir.access(io, name, .{})) |_| return fail(arena, "{s}/{s} is there already (--replace writes over it)", .{ to, name }) else |_| {}
    };

    // the items
    var unwritten: std.array_hash_map.String(void) = .empty;
    for (m.tasks) |*t| {
        var w: Item = .{ .arena = arena, .roles = &roles, .unwritten = &unwritten };
        try w.out.print(arena, "+++\nid = {s}\n", .{try write.string(arena, idOf(&ids, t.id))});
        if (t.start) |s| try w.raw(.start, &day.format(s));
        if (t.last) |l| try w.raw(.finish, &day.format(l));
        if (t.milestone) try w.text(.duration, "0d") else if (t.length) |l| try w.text(.duration, l) else if (t.duration) |minutes| {
            try w.text(.duration, try arena.print("{d}d", .{(minutes + 1439) / 1440}));
            try unwritten.put(arena, "duration (calendar time), taken as working days", {});
        }
        if (t.effort) |e| try w.text(.estimate, e);
        if (t.priority) |p| try w.raw(.priority, try arena.print("{d}", .{p}));
        if (t.allocate.len > 0) {
            const names = try arena.alloc([]const u8, t.allocate.len);
            for (t.allocate, names) |x, *n| n.* = try m.handles(arena, x);
            try w.raw(.assignees, try write.strings(arena, names));
        }
        if (t.late) try w.text(.mode, "late");
        if (t.daily) |d| try w.text(.daily, d);
        if (t.weekly) |d| try w.text(.weekly, d);
        if (t.account) |a| try w.text(.account, a);
        if (t.start_charge) |c| try w.text(.start_charge, try arena.print("{d}", .{c}));
        if (t.end_charge) |c| try w.text(.finish_charge, try arena.print("{d}", .{c}));
        for (t.attributes) |a| try unwritten.put(arena, try arena.print("the task attribute {s} (extend)", .{a.name}), {});
        var gap: ?i32 = null;
        var after: std.ArrayList([]const u8) = .empty;
        var with: std.ArrayList([]const u8) = .empty;
        for (t.depends) |d| {
            if (d.gap_duration != null) try unwritten.put(arena, "gapduration (calendar time), taken as working days", {});
            const target = ids.get(d.target) orelse {
                try unwritten.put(arena, try arena.print("{s}:{d}: a dependency on '{s}', which is no task", .{ path, t.line, d.target }), {});
                continue;
            };
            // a lag is the item's, on all its links
            if (gap) |g| if (g != d.gap) try unwritten.put(arena, "gaps that differ among one task's dependencies (the largest is its lag)", {});
            gap = @max(gap orelse d.gap, d.gap);
            if (d.on_start) {
                if (ss_link) |_| try with.append(arena, target);
            } else try after.append(arena, target);
        }
        // a link type needed is there: refused above if not
        if (gap) |g| if (g != 0) try w.raw(.lag, try arena.print("{d}", .{g}));
        if (follows) |f| if (after.items.len > 0 and f.role == .follows) try w.out.print(arena, "{s} = {s}\n", .{ f.name, try write.strings(arena, after.items) });
        if (ss_link) |l| if (with.items.len > 0) try w.out.print(arena, "{s} = {s}\n", .{ l.name, try write.strings(arena, with.items) });
        if (t.parent) |p| if (parent_link) |l| try w.out.print(arena, "{s} = {s}\n", .{ l.name, try write.strings(arena, &.{idOf(&ids, p)}) });
        // `precedes` is written on the earlier task
        if (follows) |f| if (f.role == .precedes) {
            var before: std.ArrayList([]const u8) = .empty;
            for (m.tasks) |*other| for (other.depends) |d| if (!d.on_start and std.mem.eql(u8, d.target, t.id)) {
                try before.append(arena, idOf(&ids, other.id));
            };
            if (before.items.len > 0) try w.out.print(arena, "{s} = {s}\n", .{ f.name, try write.strings(arena, before.items) });
        };
        try w.out.print(arena, "+++\n\n{s}\n", .{if (t.name.len > 0) t.name else t.id});
        if (t.note.len > 0) try w.out.print(arena, "\n{s}\n", .{t.note});
        try dir.writeFile(io, .{ .sub_path = try arena.print("{s}.md", .{idOf(&ids, t.id)}), .data = w.out.items });
    }
    try import_csv.addSource(arena, io, root, &project, to, type_name);

    // the resources, and where the plan starts
    var kept_resources = false;
    if (!options.replace and (if (root.access(io, Resources.file, .{})) |_| true else |_| false)) {
        kept_resources = true;
    } else try root.writeFile(io, .{ .sub_path = Resources.file, .data = try resources_file.text(arena, &m) });
    var config = try file_reads.readOrEmpty(arena, io, root, Project.config_file, .limited(1 << 24));
    if (m.start) |s| config = try config_key.set(arena, config, "schedule", "start", &day.format(s));
    if (m.now) |n| config = try config_key.set(arena, config, "schedule", "as_of", &day.format(n));
    if (m.slot != 60) config = try config_key.set(arena, config, "schedule", "slot", try arena.print("{d}", .{m.slot}));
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
fn linkType(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *Project, roles: []const Planning.LinkRole, name: []const u8, role_text: []const u8, wanted: bool, made: *std.ArrayList([]const u8)) !?Link {
    for (roles) |want| for (project.schema.links) |l| if (l.planning == want) return .{ .name = l.name, .role = want };
    if (!wanted or project.schema.linkType(name) != null) return null;
    try root.createDirPath(io, Project.dir_name ++ "/links");
    try root.writeFile(io, .{ .sub_path = try arena.print("{s}/links/{s}.toml", .{ Project.dir_name, name }), .data = try arena.print("[planning]\nrole = \"{s}\"\n", .{role_text}) });
    try made.append(arena, try arena.print("the link type {s}", .{name}));
    return .{ .name = name, .role = roles[0] };
}

fn fail(arena: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !Workspace.Outcome {
    return .{ .text = try arena.print("skein: " ++ fmt ++ "\n", args), .status = .misuse };
}
