//! `skein import taskjuggler FILE` without `--to` (#478): the TaskJuggler
//! project in FILE, in the project, becomes its plan (`[schedule] file`).
//! The type of work is made where there is none; a task whose ID is no ID
//! of that type gets one in the attribute `Skein` (its ID in lowercase),
//! declared with `extend task` where it is not; the rest of the files is
//! left as it was. What Skein does not act on yet is listed.

const std = @import("std");
const file_reads = @import("../files.zig");
const Io = std.Io;

const Files = @import("../taskjuggler/Files.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Schema = @import("../schema/Schema.zig");
const Workspace = @import("Workspace.zig");
const cli = @import("../cli.zig");
const config_key = @import("../edit/config_key.zig");
const edit = @import("../taskjuggler/edit/edit.zig");
const new_plan = @import("new_plan.zig");
const toml_write = @import("../toml/write.zig");
const tj_write = @import("../taskjuggler/write.zig");

pub fn run(arena: std.mem.Allocator, io: Io, options: cli.Import) !Workspace.Outcome {
    const root_path = Io.Dir.cwd().realPathFileAlloc(io, options.common.root, arena) catch return fail(arena, "cannot find the directory '{s}'", .{options.common.root});
    var root = try Io.Dir.cwd().openDir(io, root_path, .{});
    defer root.close(io);
    var report: Report = .{ .arena = arena };
    var project = try Project.load(arena, io, root, &report);

    const path = try inProject(arena, root_path, options.paths[0]) orelse return fail(arena, "{s} is not in the project: copy it, and the files it includes, into the project first", .{options.paths[0]});
    if (project.schedule_file) |had| if (!std.mem.eql(u8, had, path) and !options.replace)
        return fail(arena, "the plan is {s} already ([schedule] file; --replace names {s} instead)", .{ had, path });

    var files: Files = .{ .io = io, .root = root, .project = &project };
    const loaded = try files.loadFile(arena, path) orelse return fail(arena, "cannot read '{s}'", .{path});
    var out: std.ArrayList(u8) = .empty;
    for (loaded.messages) |msg| try out.appendSlice(arena, try msg.line(arena));
    if (loaded.failed) return .{ .text = try arena.print("{s}skein: import taskjuggler: {s} has errors, so it is not taken as the plan\n", .{ out.items, path }), .status = .misuse };
    const m = loaded.model;

    // the type of work
    var made: ?[]const u8 = null;
    const work: ?*const Schema.ItemType = switch (try typeOfWork(arena, &project.schema, options.item_type)) {
        .found => |t| t,
        .make => |name| blk: {
            made = name;
            break :blk null;
        },
        .refused => |why| return fail(arena, "{s}", .{why}),
    };

    // the Skein IDs tasks need, all good before anything is written
    const opened = try files.open(arena, path) orelse return fail(arena, "cannot read '{s}'", .{path});
    const skein_attr = new_plan.declared(opened.plan, &.{ "Skein", "skein" }) orelse "Skein";
    var changes: std.ArrayList(edit.Change) = .empty;
    var added: usize = 0;
    for (m.tasks) |t| {
        const id = t.skein_id orelse t.id;
        if (if (work) |w| w.idMatches(id) else isHierarchical(id)) continue;
        const lower = try std.ascii.allocLowerString(arena, t.id);
        if (if (work) |w| !w.idMatches(lower) else !isHierarchical(lower)) return fail(arena, "{s}:{d}: neither '{s}' nor '{s}' is an ID of the type of work; give the task a Skein attribute with one", .{ t.file, t.line, id, lower });
        const p = opened.plan.get(opened.plan.find(.task, t.id) orelse continue);
        // zwanzig-disable-next-line optional-unwrap -- a task is declared by a node: only the top level has none
        switch (try edit.addAttribute(arena, &opened.texts, p.node.?, try arena.print("{s} {s}", .{ skein_attr, try tj_write.quoted(arena, lower) }))) {
            .change => |c| try changes.append(arena, c),
            .refused => |r| return fail(arena, "{s}:{d}: {s}", .{ t.file, t.line, try edit.why(arena, r) }),
        }
        added += 1;
    }
    var declared = false;
    if (added > 0 and !opened.plan.extendsTask(skein_attr)) {
        const header = opened.plan.header orelse return fail(arena, "{s} has no project header to declare the attribute Skein in", .{path});
        switch (try edit.addAttribute(arena, &opened.texts, header, "extend task { text Skein \"Skein ID\" }")) {
            .change => |c| try changes.append(arena, c),
            .refused => |r| return fail(arena, "{s}", .{try edit.why(arena, r)}),
        }
        declared = true;
    }

    // written: the plan's files, the type, the configuration
    var it = opened.texts.iterator();
    while (it.next()) |e| {
        var mine: std.ArrayList(edit.Change) = .empty;
        for (changes.items) |c| if (std.mem.eql(u8, c.file, e.key_ptr.*)) try mine.append(arena, c);
        if (mine.items.len > 0) try root.writeFile(io, .{ .sub_path = e.key_ptr.*, .data = try edit.apply(arena, e.value_ptr.*, mine.items) });
    }
    if (made) |name| {
        try root.createDirPath(io, Project.dir_name ++ "/types");
        try root.writeFile(io, .{ .sub_path = try arena.print("{s}/types/{s}.toml", .{ Project.dir_name, name }), .data = "[planning]\n" });
    }
    const config = try file_reads.readOrEmpty(arena, io, root, Project.config_file, .limited(1 << 24));
    try root.createDirPath(io, Project.dir_name);
    try root.writeFile(io, .{ .sub_path = Project.config_file, .data = try config_key.set(arena, config, "schedule", "file", try toml_write.string(arena, path)) });

    const n = m.tasks.len;
    try out.print(arena, "skein: {s} is the plan ([schedule] file), with {d} task{s}\n", .{ path, n, if (n == 1) "" else "s" });
    if (made) |name| try out.print(arena, "       made the type of work {s}\n", .{name});
    if (added > 0) try out.print(arena, "       gave {d} task{s} a Skein ID, its ID in lowercase\n", .{ added, if (added == 1) "" else "s" });
    if (declared) try out.print(arena, "       declared the attribute Skein (extend task)\n", .{});
    if (m.skipped.len > 0) {
        try out.appendSlice(arena, "Not acted on yet:\n");
        for (m.skipped) |s| try out.print(arena, "  {s}:{d}: {s}{s}\n", .{ s.file, s.line, s.what, if (s.count > 1) try arena.print(" ({d} times)", .{s.count}) else "" });
    }
    try out.appendSlice(arena, "Run 'skein schedule', then 'skein check'.\n");
    return .{ .text = out.items };
}

/// `path` relative to the project's root, with `/`; null outside it
fn inProject(arena: std.mem.Allocator, root_path: []const u8, path: []const u8) !?[]const u8 {
    const full = try Io.Dir.path.resolveAlloc(arena, &.{ root_path, path });
    const base = std.mem.trimEnd(u8, root_path, "/\\");
    if (full.len <= base.len + 1 or !std.mem.startsWith(u8, full, base) or !Io.Dir.path.isSep(full[base.len])) return null;
    const out = try arena.dupe(u8, full[base.len + 1 ..]);
    std.mem.replaceScalar(u8, out, '\\', '/');
    return out;
}

const Work = union(enum) { found: *const Schema.ItemType, make: []const u8, refused: []const u8 };

/// The type of the plan's tasks: the one named, else the project's one type
/// of work, else `task`, made
fn typeOfWork(arena: std.mem.Allocator, schema: *const Schema, named: ?[]const u8) !Work {
    var found: ?*const Schema.ItemType = null;
    var count: usize = 0;
    for (schema.types) |*t| if (t.planning != null) {
        found = t;
        count += 1;
    };
    if (named) |name| {
        if (!Schema.names.valid(name)) return .{ .refused = try arena.print("'{s}' cannot be an item type: {s}", .{ name, Schema.names.rule }) };
        if (schema.itemType(name)) |t| return if (t.planning == null) .{ .refused = try arena.print("the item type '{s}' has no [planning], so it is no work", .{name}) } else if (count > 1) several(arena) else .{ .found = t };
        return if (found) |f| .{ .refused = try arena.print("the project has a type of work already ({s}); a plan's tasks are of one", .{f.name}) } else .{ .make = name };
    }
    if (count > 1) return several(arena);
    if (found) |t| return .{ .found = t };
    if (schema.itemType("task") != null) return .{ .refused = "the item type 'task' has no [planning]: name the type of work with --type" };
    return .{ .make = "task" };
}

fn several(arena: std.mem.Allocator) !Work {
    return .{ .refused = try arena.print("the project has several types of work; each task of the plan would need its Type, which adoption does not write yet", .{}) };
}

/// Whether `id` is an ID of a type made here: hierarchical
fn isHierarchical(id: []const u8) bool {
    const t: Schema.ItemType = .{ .name = "", .id = .hierarchical };
    return t.idMatches(id);
}

fn fail(arena: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !Workspace.Outcome {
    return .{ .text = try arena.print("skein: " ++ fmt ++ "\n", args), .status = .misuse };
}
