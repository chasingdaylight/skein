//! The document skeletons of the templates a project uses (their
//! `documents/`, written under `docs/swe/` or the project's `[project] documents`): `skein template documents` writes
//! those not there yet, as when a template is brought along once an option
//! is given (`[[includes]]`), and `check` says of a template brought along that has
//! none of its documents in the project (#264). A project that names no place
//! and has a template's documents in `docs/` alone, where they were before
//! v0.3.0, keeps that template's there, with a warning; none is written twice.

const std = @import("std");
const Io = std.Io;

const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Template = @import("Template.zig");
const files = @import("../files.zig");
const use = @import("use.zig");

const prefix = "documents/";

/// Where the templates' documents were before v0.3.0
pub const former = "docs";

/// Where the skeleton `f` of a template is in a project whose documents are in `dir`
pub fn pathOf(arena: std.mem.Allocator, dir: []const u8, f: Template.File) std.mem.Allocator.Error![]const u8 {
    return arena.print("{s}/{s}", .{ dir, f.path[prefix.len..] });
}

/// The directory the project keeps the documents of the template `name` in:
/// its documents, or the former `docs/` when it names no place and has some
/// of them there and none in its documents
pub fn dirOf(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, name: []const u8) std.mem.Allocator.Error![]const u8 {
    if (project.documents_given) return project.documents;
    const skeletons = try Template.filesOf(arena, name, prefix);
    var old = false;
    for (skeletons) |f| {
        if (exists(io, root, try pathOf(arena, project.documents, f))) return project.documents;
        old = old or exists(io, root, try pathOf(arena, former, f));
    }
    return if (old) former else project.documents;
}

fn exists(io: Io, root: Io.Dir, path: []const u8) bool {
    root.access(io, path, .{}) catch return false;
    return true;
}

/// Writes the skeletons of `u` that the project has not, where it keeps
/// that template's documents, with its options; the number written
pub fn write(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, u: use.Use) !usize {
    const dir = try dirOf(io, arena, root, project, u.name);
    var written: usize = 0;
    for (try Template.filesOf(arena, u.name, prefix)) |f| {
        const path = try pathOf(arena, dir, f);
        if (try files.writeNew(io, root, path, try Template.substitute(arena, f.data, u.options))) written += 1;
    }
    return written;
}

/// Warns of templates whose documents are still in the former `docs/`, and
/// of each template brought along none of whose skeletons is in the
/// project, as when an option has just brought it
pub fn check(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, report: *Report) std.mem.Allocator.Error!void {
    var moved: std.ArrayList([]const u8) = .empty;
    for (project.templates) |u| {
        const dir = try dirOf(io, arena, root, project, u.name);
        if (!project.documents_given and std.mem.eql(u8, dir, former)) {
            try moved.append(arena, u.name);
            continue;
        }
        // one the project names itself may be used for its types alone
        const by = u.brought_by orelse continue;
        const skeletons = try Template.filesOf(arena, u.name, prefix);
        if (skeletons.len == 0) continue;
        const any = for (skeletons) |f| {
            if (exists(io, root, try pathOf(arena, dir, f))) break true;
        } else false;
        if (any) continue;
        try report.warn(Project.config_file, 0, 0, "the template {s}, which {s} brings along, has none of its {d} documents in {s}/: skein template documents writes them", .{ u.name, by, skeletons.len, dir });
    }
    if (moved.items.len > 0) try report.warn(Project.config_file, 0, 0, "the documents of {s} are in {s}/, where they were before v0.3.0: move them to {s}/, or give documents = \"{s}\" in [project]", .{ try std.mem.join(arena, " and ", moved.items), former, project.documents, former });
}
