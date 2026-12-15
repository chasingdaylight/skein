//! A work item's task in the plan (`[schedule] file`), edited from the
//! editors' forms and views and from `skein link` (#480, #478): each value
//! set where the task writes it, else its attribute added, the rest of the
//! files as they were. The changes are made to the texts first, so that a
//! form's preview shows them, then written.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const Files = @import("../taskjuggler/Files.zig");
const Item = @import("../graph/Item.zig");
const Plan = @import("../taskjuggler/model/Plan.zig");
const Property = @import("../taskjuggler/model/Property.zig");
const Tree = @import("../taskjuggler/grammar/Tree.zig");
const Workspace = @import("../commands/Workspace.zig");
const edit = @import("../taskjuggler/edit/edit.zig");

/// An attribute of the task and its value as written: `start` `2027-03-01`, `Status` `"done"`
pub const Value = struct { name: []const u8, text: []const u8 };

/// A file of the plan as the edits leave it
pub const File = struct { path: []const u8, text: []const u8 };

/// The plan read, and the task an item is
pub const Opened = struct { files: Files.Opened, task: *Property };

pub fn Result(comptime T: type) type {
    return union(enum) { ok: T, refused: []const u8 };
}

/// The plan, and the task `item` is; refused when it is no task of the plan
pub fn open(a: Allocator, io: Io, ws: *const Workspace, item: *const Item) Allocator.Error!Result(Opened) {
    const plan = ws.graph.plan orelse return .{ .refused = "the project has no plan" };
    const index = item.task orelse return .{ .refused = try a.print("{s} is no task of the plan", .{item.id}) };
    const id = plan.model.tasks[index].id;
    var files: Files = .{ .io = io, .root = ws.root };
    const opened = try files.open(a, plan.file) orelse return .{ .refused = try a.print("cannot read the plan {s}", .{plan.file}) };
    const i = opened.plan.find(.task, id) orelse return .{ .refused = try a.print("the plan has no task {s}", .{id}) };
    return .{ .ok = .{ .files = opened, .task = opened.plan.get(i) } };
}

/// The node of the task's own attribute `name`, for the first scenario;
/// null where it has none of its own
pub fn own(task: *const Property, name: []const u8) ?*const Tree.Node {
    for (task.attrs.items) |at| {
        if (std.mem.eql(u8, at.keyword.word, name) and !at.inherited and (if (at.scenario) |had| had == 0 else true)) return at.nodes[at.nodes.len - 1];
    }
    return null;
}

/// Why the attribute `name` of tasks cannot be written: one of the user's
/// (capitalized) that the plan does not declare; null when it can
pub fn undeclared(a: Allocator, plan: *const Plan, name: []const u8) Allocator.Error!?[]const u8 {
    if (name.len == 0 or !std.ascii.isUpper(name[0]) or plan.extendsTask(name)) return null;
    return try a.print("the plan declares no attribute {s} of tasks; declare it with: extend task {{ text {s} \"{s}\" }}", .{ name, name, name });
}

/// `text` as a string of TaskJuggler's: in double quotes, those in it escaped
pub fn quoted(a: Allocator, text: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.append(a, '"');
    for (text) |c| {
        if (c == '"' or c == '\\') try out.append(a, '\\');
        try out.append(a, c);
    }
    try out.append(a, '"');
    return out.items;
}

/// The plan's files with `values` set for the task, those it changes
pub fn edits(a: Allocator, ws: *const Workspace, o: Opened, values: []const Value) Allocator.Error!Result([]const File) {
    var changes: std.ArrayList(edit.Change) = .empty;
    for (values) |v| {
        if (try undeclared(a, o.files.plan, v.name)) |why| return .{ .refused = why };
        const result = if (own(o.task, v.name)) |n|
            try edit.setValue(a, &o.files.texts, n, v.text, false)
        else
            // zwanzig-disable-next-line optional-unwrap -- a task is declared by a node: only the top level has none
            try edit.addAttribute(a, &o.files.texts, o.task.node.?, try a.print("{s} {s}", .{ v.name, v.text }));
        switch (result) {
            .change => |c| try changes.append(a, c),
            .refused => |r| return .{ .refused = try edit.why(a, r) },
        }
    }
    return applied(a, ws, &o.files.texts, changes.items);
}

/// The plan's files that `changes` change, as they leave them; refused
/// where one is in a read-only source
pub fn applied(a: Allocator, ws: *const Workspace, texts: *const edit.Texts, changes: []const edit.Change) Allocator.Error!Result([]const File) {
    var by_file: std.array_hash_map.String(std.ArrayList(edit.Change)) = .empty;
    for (changes) |change| {
        if (ws.project.readOnlySource(change.file)) |src| return .{ .refused = try a.print("{s} is in the read-only source '{s}'", .{ change.file, src.path }) };
        const entry = try by_file.getOrPut(a, change.file);
        if (!entry.found_existing) entry.value_ptr.* = .empty;
        try entry.value_ptr.append(a, change);
    }
    var out: std.ArrayList(File) = .empty;
    for (by_file.keys(), by_file.values()) |path, list| {
        // zwanzig-disable-next-line optional-unwrap -- an edit changes one of the texts it was given
        try out.append(a, .{ .path = path, .text = try edit.apply(a, texts.get(path).?, try merged(a, list.items)) });
    }
    return .{ .ok = out.items };
}

/// The changes with the attributes added at one place joined, in their order
fn merged(a: Allocator, changes: []const edit.Change) Allocator.Error![]const edit.Change {
    var out: std.ArrayList(edit.Change) = .empty;
    next: for (changes) |c| {
        if (c.start == c.end) for (out.items) |*m| if (m.start == c.start and m.end == c.end) {
            m.text = try std.mem.concat(a, u8, &.{ m.text, c.text });
            continue :next;
        };
        try out.append(a, c);
    }
    return out.items;
}

/// Writes the files; why not, when one cannot be
pub fn write(a: Allocator, io: Io, ws: *const Workspace, files: []const File) Allocator.Error!?[]const u8 {
    for (files) |f| ws.root.writeFile(io, .{ .sub_path = f.path, .data = f.text }) catch return try a.print("{s} cannot be written", .{f.path});
    return null;
}

/// Sets `values` for the task `item` is and writes the files; the files
/// written, or why not
pub fn set(a: Allocator, io: Io, ws: *const Workspace, item: *const Item, values: []const Value) Allocator.Error!Result([]const File) {
    const o = switch (try open(io, a, ws, item)) {
        .ok => |x| x,
        .refused => |why| return .{ .refused = why },
    };
    const files = switch (try edits(a, ws, o, values)) {
        .ok => |f| f,
        .refused => |why| return .{ .refused = why },
    };
    if (try write(io, a, ws, files)) |why| return .{ .refused = why };
    return .{ .ok = files };
}
