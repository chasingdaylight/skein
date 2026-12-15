//! `skein migrate plan [--write] [--single-file]` (#479): moves the plan of
//! a project from its work items' attributes and `.skein/resources.toml`
//! to TaskJuggler files (migrate/plan.zig). It says what it would do, and
//! does it only with `--write`, and not over uncommitted changes to the
//! files it touches.

const std = @import("std");
const Io = std.Io;

const Workspace = @import("Workspace.zig");
const cli = @import("../cli.zig");
const git = @import("../git.zig");
const migrate_plan = @import("../migrate/plan.zig");

pub fn run(io: Io, arena: std.mem.Allocator, options: cli.Migrate) !Workspace.Outcome {
    var ws = switch (try Workspace.open(io, arena, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    if (!ws.items_read) return ws.problems();

    const m = switch (try migrate_plan.compute(io, arena, &ws, options.common.offline, options.single_file)) {
        .ok => |m| m,
        .refused => |why| return .{ .text = try arena.print("skein: migrate plan: {s}\n", .{why}), .status = .misuse },
    };
    if (options.write) {
        if (try uncommitted(io, arena, ws.root, m)) |files| return .{
            .text = try arena.print("skein: migrate plan: these files it changes have changes not committed; commit or stash them first:\n{s}", .{files}),
            .status = .misuse,
        };
        for (m.writes) |f| try writeFile(io, ws.root, f);
        for (m.changes) |f| try writeFile(io, ws.root, f);
        for (m.removes) |path| ws.root.deleteFile(io, path) catch |e| switch (e) {
            error.FileNotFound => {},
            else => |err| return err,
        };
    }

    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, if (options.write) "skein: migrated the plan to TaskJuggler's language:\n" else "skein: migrate plan would do this (run it with --write to do it):\n");
    for (m.writes) |f| try out.print(arena, "  write  {s} ({s})\n", .{ f.path, f.what });
    for (m.changes) |f| try out.print(arena, "  change {s} ({s})\n", .{ f.path, f.what });
    for (m.removes) |path| try out.print(arena, "  remove {s}\n", .{path});
    if (m.notes.len > 0) {
        try out.appendSlice(arena, "Not mapped, or not as it was:\n");
        for (m.notes) |n| try out.print(arena, "  {s}\n", .{n});
    }
    if (options.write) try out.appendSlice(arena, "Run 'skein schedule', then 'skein check'.\n");
    return .{ .text = out.items };
}

fn writeFile(io: Io, root: Io.Dir, f: migrate_plan.File) !void {
    if (Io.Dir.path.dirnamePosix(f.path)) |d| try root.createDirPath(io, d);
    try root.writeFile(io, .{ .sub_path = f.path, .data = f.text });
}

/// `git status` of the files `m` touches, when any has changes not
/// committed; null when none has, or outside a repository
fn uncommitted(io: Io, arena: std.mem.Allocator, root: Io.Dir, m: migrate_plan.Migration) !?[]const u8 {
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(arena, &.{ "status", "--porcelain", "--untracked-files=all", "--" });
    for (m.writes) |f| try args.append(arena, f.path);
    for (m.changes) |f| try args.append(arena, f.path);
    try args.appendSlice(arena, m.removes);
    const status = try git.output(arena, io, root, args.items) orelse return null;
    return if (std.mem.trim(u8, status, " \r\n").len > 0) status else null;
}
