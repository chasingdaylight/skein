//! A template's standards (`project/standards/NAME/` in it), provided by
//! Skein rather than copied into the project (#263, #495): for each template
//! the project names, each standard is a read-only source whose files are
//! read from the template Skein carries, at the path it has in the template
//! (`standards/NAME`), with nothing written. A project that names a place in
//! `[project] standards` gets copies there, kept up to date and read from
//! there, for reading the text without Skein. A project whose configuration
//! names such a source itself keeps its own copy, and `check` says when that
//! copy is the template's text unchanged, so it can go.
//!
//! The copies an earlier Skein wrote (`standards/NAME/`, kept out of git by
//! its `.gitignore`) are removed, once, with a warning; one that holds files
//! Skein did not write is kept, and the warning says it is no longer read.

const std = @import("std");
const Io = std.Io;

const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Template = @import("Template.zig");
const files = @import("../files.zig");

const prefix = "project/";
/// what an earlier Skein wrote beside the copies it kept out of git
const ignore = "# Written by skein from a template it carries, and kept out of git: skein provides this standard.\n*\n";

pub fn provide(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *Project, report: *Report) std.mem.Allocator.Error!void {
    var sources: std.ArrayList(Project.Source) = .empty;
    try sources.appendSlice(arena, project.sources);
    for (project.templates) |use| {
        const all = try Template.filesOf(arena, use.name, prefix ++ "standards/");
        var dirs: std.ArrayList([]const u8) = .empty;
        for (all) |f| {
            const dir = dirOf(f.path[prefix.len..]);
            for (dirs.items) |d| {
                if (std.mem.eql(u8, d, dir)) break;
            } else try dirs.append(arena, dir);
        }
        for (dirs.items) |dir| {
            const own = for (project.sources) |s| {
                if (std.mem.eql(u8, s.path, dir)) break true;
            } else false;
            if (own) {
                if (try unchanged(arena, io, root, all, dir)) try report.warn(Project.config_file, 0, 0, "{s} is the template {s}'s own text, unchanged: skein provides it, so the directory and its [[sources]] can go", .{ dir, use.name });
                continue;
            }
            const copies = project.standards orelse {
                try retire(arena, io, root, all, dir, report);
                try sources.append(arena, .{ .path = dir, .kind = .documents, .read_only = true, .provided_by = use.name });
                continue;
            };
            const at = try arena.print("{s}/{s}", .{ copies, dir["standards/".len..] });
            if (!try write(arena, io, root, all, dir, at)) {
                try report.warn(Project.config_file, 0, 0, "the standards of the template {s} could not be written to {s}", .{ use.name, at });
                continue;
            }
            try sources.append(arena, .{ .path = at, .kind = .documents, .read_only = true });
        }
    }
    project.sources = sources.items;
}

/// `standards/NAME` of `standards/NAME/file.md`
fn dirOf(path: []const u8) []const u8 {
    const first = std.mem.findScalar(u8, path, '/') orelse return path;
    const second = std.mem.findScalarPos(u8, path, first + 1, '/') orelse return path;
    return path[0..second];
}

fn inDir(path: []const u8, dir: []const u8) bool {
    return path.len > dir.len and std.mem.startsWith(u8, path, dir) and path[dir.len] == '/';
}

/// Whether every file of the template under `dir` is in the project as it is
fn unchanged(arena: std.mem.Allocator, io: Io, root: Io.Dir, all: []const Template.File, dir: []const u8) std.mem.Allocator.Error!bool {
    for (all) |f| {
        const path = f.path[prefix.len..];
        if (!inDir(path, dir)) continue;
        if (!try same(arena, io, root, path, f.data)) return false;
    }
    return true;
}

/// Removes the copy an earlier Skein wrote at `dir`: one whose `.gitignore`
/// is Skein's and whose other files are the template's (their text was
/// written again by every run, so a text that differs is an older Skein's).
/// Anything else there is kept, with a warning that it is not read.
fn retire(arena: std.mem.Allocator, io: Io, root: Io.Dir, all: []const Template.File, dir: []const u8, report: *Report) std.mem.Allocator.Error!void {
    const listed = files.list(arena, io, root, dir, &.{""}) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        // nothing there, as for a project Skein never wrote one in
        else => return,
    };
    const marker = try arena.print("{s}/.gitignore", .{dir});
    const written = try same(arena, io, root, marker, ignore) and for (listed) |path| {
        if (std.mem.eql(u8, path, marker)) continue;
        const ours = for (all) |f| {
            if (std.mem.eql(u8, f.path[prefix.len..], path)) break true;
        } else false;
        if (!ours) break false;
    } else true;
    if (!written) {
        try report.warn(dir, 0, 0, "skein provides this standard and does not read {s}: remove it, or name it in [[sources]] to keep it", .{dir});
        return;
    }
    root.deleteTree(io, dir) catch |e| {
        try report.warn(dir, 0, 0, "{s}, the copy of a standard an earlier skein wrote, could not be removed ({t}): skein provides the standard now, so it can go", .{ dir, e });
        return;
    };
    // the directory of the standards, when nothing else is in it
    // ziglint-ignore: Z026 a directory that holds more stays
    // zwanzig-disable-next-line empty-catch-engine -- a directory that holds more stays
    if (Io.Dir.path.dirnamePosix(dir)) |parent| root.deleteDir(io, parent) catch {};
    try report.warn(dir, 0, 0, "removed {s}, the copy an earlier skein wrote: skein provides the standard without one", .{dir});
}

/// Writes the copies of the template's `dir` at `at`, what differs; and
/// takes away the `.gitignore` an earlier Skein wrote there, as the copies
/// are the project's to commit. False when it cannot.
fn write(arena: std.mem.Allocator, io: Io, root: Io.Dir, all: []const Template.File, dir: []const u8, at: []const u8) std.mem.Allocator.Error!bool {
    const marker = try arena.print("{s}/.gitignore", .{at});
    // ziglint-ignore: Z026 a .gitignore that stays keeps the copies out of git, nothing worse
    // zwanzig-disable-next-line empty-catch-engine -- a .gitignore that stays keeps the copies out of git, nothing worse
    if (try same(arena, io, root, marker, ignore)) root.deleteFile(io, marker) catch {};
    for (all) |f| {
        const from = f.path[prefix.len..];
        if (!inDir(from, dir)) continue;
        const path = try arena.print("{s}{s}", .{ at, from[dir.len..] });
        if (try same(arena, io, root, path, f.data)) continue;
        if (Io.Dir.path.dirnamePosix(path)) |parent| root.createDirPath(io, parent) catch return false;
        root.writeFile(io, .{ .sub_path = path, .data = f.data }) catch return false;
    }
    return true;
}

fn same(arena: std.mem.Allocator, io: Io, root: Io.Dir, path: []const u8, data: []const u8) std.mem.Allocator.Error!bool {
    // zwanzig-disable-next-line swallowed-error -- a file that cannot be read is not the same
    const have = root.readFileAlloc(io, path, arena, .limited(1 << 28)) catch return false;
    return std.mem.eql(u8, have, data);
}
