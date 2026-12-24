//! A TaskJuggler file of a project read whole (load.zig), and the files it
//! includes, each from the directory of the file that names it; a file
//! typed and not saved yet is read as typed.

const std = @import("std");
const Io = std.Io;

const Macros = @import("Macros.zig");
const Parser = @import("grammar/Parser.zig");
const Plan = @import("model/Plan.zig");
const Tree = @import("grammar/Tree.zig");
const build = @import("model/build.zig");
const edit = @import("edit/edit.zig");
const Project = @import("../Project.zig");
const env = @import("../env.zig");
const load = @import("load.zig");
const read_plan = @import("read.zig");

const Files = @This();

io: Io,
root: Io.Dir,
/// the project whose unsaved text is read in place of the files; null for none
project: ?*const Project = null,
/// a task's inherited values taken too, as the schedule takes them
taken: read_plan.Taken = .own,
/// the scenario read, by its ID; null for the first
scenario: ?[]const u8 = null,
/// the files read for includes, from the project's root, in the order read
included: std.ArrayList([]const u8) = .empty,

/// The file `path` read and scheduled as tj3 would; null when it cannot be read
pub fn loadFile(self: *Files, arena: std.mem.Allocator, path: []const u8) Parser.Error!?load.Loaded {
    const written = try self.text(arena, path) orelse return null;
    // tj3's `now` until the file sets one: the clock, cut to the hour
    const clock = Io.Clock.real.now(self.io).toSeconds();
    return try load.load(arena, path, written, .{
        .loader = .{ .ctx = self, .read = read },
        .env = .{ .get = environment },
        .now = clock - @mod(clock, 3600),
    }, .{ .taken = self.taken, .scenario = self.scenario });
}

/// The plan of `path` as tj3 builds it, with the text of each of its
/// files, to edit them (#478); null when it cannot be read
pub const Opened = struct { plan: *Plan, texts: edit.Texts, nodes: []const Tree.Node, macros: *const Macros };

pub fn open(self: *Files, arena: std.mem.Allocator, path: []const u8) Parser.Error!?Opened {
    var rec: Recorder = .{ .files = self };
    const written = try self.text(arena, path) orelse return null;
    try rec.texts.put(arena, path, written);
    const clock = Io.Clock.real.now(self.io).toSeconds();
    const parsed = try Parser.parse(arena, path, written, .{
        .loader = .{ .ctx = &rec, .read = recorded },
        .env = .{ .get = environment },
        .now = clock - @mod(clock, 3600),
    });
    return .{ .plan = try build.build(arena, parsed), .texts = rec.texts, .nodes = parsed.nodes, .macros = parsed.macros };
}

/// Reads files as `read` does, keeping each text
const Recorder = struct { files: *Files, texts: edit.Texts = .empty };

fn recorded(ctx: ?*anyopaque, arena: std.mem.Allocator, from: []const u8, path: []const u8) std.mem.Allocator.Error!?Parser.Loader.Loaded {
    // zwanzig-disable-next-line optional-unwrap -- the loader is always given its context
    const rec: *Recorder = @ptrCast(@alignCast(ctx.?));
    const got = try read(rec.files, arena, from, path) orelse return null;
    try rec.texts.put(arena, got.path, got.text);
    return got;
}

fn text(self: *Files, arena: std.mem.Allocator, path: []const u8) std.mem.Allocator.Error!?[]const u8 {
    if (self.project) |p| if (p.unsavedText(path)) |given| return given;
    return self.root.readFileAlloc(self.io, path, arena, .limited(1 << 26)) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
}

fn read(ctx: ?*anyopaque, arena: std.mem.Allocator, from: []const u8, path: []const u8) std.mem.Allocator.Error!?Parser.Loader.Loaded {
    // zwanzig-disable-next-line optional-unwrap -- the loader is always given its context
    const self: *Files = @ptrCast(@alignCast(ctx.?));
    const full = if (Io.Dir.path.dirnamePosix(from)) |d| try arena.print("{s}/{s}", .{ d, path }) else path;
    const found = try self.text(arena, full) orelse return null;
    try self.included.append(arena, full);
    return .{ .path = full, .text = found };
}

fn environment(_: ?*anyopaque, name: []const u8) ?[]const u8 {
    return env.get(name);
}
