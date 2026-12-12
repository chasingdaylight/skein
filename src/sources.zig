//! Which source holds a file: a source inside another, or naming one file
//! of its directory, holds its own files, which the outer one does not read.

const std = @import("std");
const Io = std.Io;

const Project = @import("Project.zig");
const files = @import("files.zig");

/// Whether `file` is `path` or under it; everything is under "."
pub fn inside(file: []const u8, path: []const u8) bool {
    if (std.mem.eql(u8, path, ".") or std.mem.eql(u8, file, path)) return true;
    return file.len > path.len and std.mem.startsWith(u8, file, path) and file[path.len] == '/';
}

/// The index of the source that holds `file`: the innermost it is in; null
/// when it is in none
pub fn holding(project: *const Project, file: []const u8) ?usize {
    var found: ?usize = null;
    for (project.sources, 0..) |s, i| {
        if (!inside(file, s.path)) continue;
        if (found) |f| if (!longer(s.path, project.sources[f].path)) continue;
        found = i;
    }
    return found;
}

fn longer(a: []const u8, b: []const u8) bool {
    if (std.mem.eql(u8, b, ".")) return !std.mem.eql(u8, a, ".");
    return a.len > b.len;
}

/// Whether `file` (from the root, with forward slashes) is a Markdown file
/// of one of the project's sources: what an edit may write to, and never a
/// path that leaves them
pub fn holds(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, file: []const u8) bool {
    if (file.len == 0 or file[0] == '/' or std.mem.find(u8, file, "..") != null or std.mem.findScalar(u8, file, '\\') != null or std.mem.findScalar(u8, file, ':') != null) return false;
    for (project.sources, 0..) |_, i| {
        const listed = filesOf(io, arena, root, project, i) catch continue;
        for (listed) |f| if (std.mem.eql(u8, f, file)) return true;
    }
    return false;
}

/// The Markdown files source `i` holds, by path: those of its directory, or
/// the one file it names, less those a source inside it holds
pub fn filesOf(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, i: usize) ![]const []const u8 {
    const path = project.sources[i].path;
    const listed = files.list(io, arena, root, path, &.{".md"}) catch |e| switch (e) {
        error.NotDir => return arena.dupe([]const u8, &.{path}),
        else => return e,
    };
    var out: std.ArrayList([]const u8) = .empty;
    for (listed) |file| if (holding(project, file) == i) try out.append(arena, file);
    return out.items;
}

test {
    _ = @import("_test/sources.zig");
}
