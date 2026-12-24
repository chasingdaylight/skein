//! Which source holds a file: a source inside another, or naming one file
//! of its directory, holds its own files, which the outer one does not read.
//! The text of a source's file comes from here too: a template's standard
//! is read from the template skein carries, never from the disk (#495).

const std = @import("std");
const Io = std.Io;

const Project = @import("Project.zig");
const Report = @import("Report.zig");
const Template = @import("template/Template.zig");
const files = @import("files.zig");

/// where a template's files for the project are, in the template
const in_template = "project/";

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
pub fn holds(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *const Project, file: []const u8) bool {
    if (file.len == 0 or file[0] == '/' or std.mem.find(u8, file, "..") != null or std.mem.findScalar(u8, file, '\\') != null or std.mem.findScalar(u8, file, ':') != null) return false;
    for (project.sources, 0..) |_, i| {
        // zwanzig-disable-next-line swallowed-error -- a source that cannot be read was reported when the items were
        const listed = filesOf(arena, io, root, project, i) catch continue;
        for (listed) |f| if (std.mem.eql(u8, f, file)) return true;
    }
    return false;
}

/// The Markdown files source `i` holds, by path: those of its directory, or
/// the one file it names, less those a source inside it holds. A source a
/// template provides lists the template's files, sorted.
pub fn filesOf(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *const Project, i: usize) ![]const []const u8 {
    const path = project.sources[i].path;
    if (project.sources[i].provided_by) |name| {
        var out: std.ArrayList([]const u8) = .empty;
        for (try Template.filesOf(arena, name, in_template)) |f| {
            const file = f.path[in_template.len..];
            if (std.mem.endsWith(u8, file, ".md") and inside(file, path) and holding(project, file) == i) try out.append(arena, file);
        }
        std.mem.sort([]const u8, out.items, {}, struct {
            fn lt(_: void, a: []const u8, b: []const u8) bool {
                return std.mem.order(u8, a, b) == .lt;
            }
        }.lt);
        return out.items;
    }
    const listed = files.list(arena, io, root, path, &.{".md"}) catch |e| switch (e) {
        error.NotDir => return arena.dupe([]const u8, &.{path}),
        else => return e,
    };
    var out: std.ArrayList([]const u8) = .empty;
    for (listed) |file| if (holding(project, file) == i) try out.append(arena, file);
    return out.items;
}

/// The text a template provides for `file`, when a source it provides holds
/// it; null for a file of the project's own
pub fn provided(project: *const Project, file: []const u8) ?[]const u8 {
    const i = holding(project, file) orelse return null;
    const name = project.sources[i].provided_by orelse return null;
    return Template.dataOf(name, in_template, file);
}

/// The text of `file`, a file of the project's sources: what is given
/// unsaved, what a template provides, or what is on disk
pub fn read(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *const Project, file: []const u8, limit: Io.Limit) Io.Dir.ReadFileAllocError![]const u8 {
    if (project.unsavedText(file)) |given| return given;
    if (provided(project, file)) |data| return data;
    return root.readFileAlloc(io, file, arena, limit);
}

/// The text of `file`, as `read` gives it; null when it cannot be read,
/// with a warning that says what is left undone (`files.readOrWarn`)
pub fn readOrWarn(arena: std.mem.Allocator, io: Io, root: Io.Dir, project: *const Project, file: []const u8, limit: Io.Limit, report: *Report, undone: []const u8) std.mem.Allocator.Error!?[]const u8 {
    if (project.unsavedText(file)) |given| return given;
    if (provided(project, file)) |data| return data;
    return files.readOrWarn(arena, io, root, file, limit, report, undone);
}

test {
    _ = @import("_test/sources.zig");
}
