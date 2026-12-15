//! A project as it was at an earlier commit: its `.skein/` and its
//! sources, taken out of git into a directory of their own.

const std = @import("std");
const Io = std.Io;

const Graph = @import("graph/Graph.zig");
const Project = @import("Project.zig");
const Report = @import("Report.zig");
const git = @import("git.zig");

pub const Error = error{
    /// git is not there, or this is no git repository
    NoGit,
    /// git knows no commit by that name
    UnknownRevision,
    /// what git gave could not be unpacked
    SnapshotFailed,
} || std.mem.Allocator.Error;

/// What the message of a baseline's tag starts with (`skein baseline`)
pub const baseline_mark = "skein baseline";

pub const Baseline = struct { name: []const u8, date: []const u8 };

/// The baselines, oldest first: the tags whose message starts with the
/// mark; none when there is no git
pub fn baselines(arena: std.mem.Allocator, io: Io, root: Io.Dir) std.mem.Allocator.Error![]const Baseline {
    var out: std.ArrayList(Baseline) = .empty;
    const refs = try git.output(arena, io, root, &.{ "for-each-ref", "--sort=creatordate", "--format=%(refname:short)%09%(creatordate:short)%09%(contents:subject)", "refs/tags" }) orelse return out.items;
    var lines = std.mem.splitScalar(u8, refs, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, std.mem.trimEnd(u8, line, "\r"), '\t');
        const name = fields.next() orelse continue;
        const date = fields.next() orelse continue;
        const subject = fields.next() orelse continue;
        if (std.mem.startsWith(u8, subject, baseline_mark ++ " ")) try out.append(arena, .{ .name = name, .date = date });
    }
    return out.items;
}

/// The newest baseline; null when there is none or no git
pub fn lastBaseline(arena: std.mem.Allocator, io: Io, root: Io.Dir) std.mem.Allocator.Error!?[]const u8 {
    const all = try baselines(arena, io, root);
    return if (all.len > 0) all[all.len - 1].name else null;
}

pub const Snapshot = struct {
    io: Io,
    /// where the files are
    dir: Io.Dir,
    /// its parent and its name there, to remove it
    parent: Io.Dir,
    name: []const u8,
    /// where the files are, as an absolute path
    path: []const u8 = "",
    /// the commit, in full
    commit: []const u8,
    project: Project,
    graph: Graph,

    /// Removes the files
    pub fn deinit(self: *Snapshot) void {
        self.dir.close(self.io);
        // ziglint-ignore: Z026 a snapshot left behind is removed before the next one is taken
        // zwanzig-disable-next-line empty-catch-engine -- a snapshot left behind is removed before the next one is taken
        self.parent.deleteTree(self.io, self.name) catch {};
        self.parent.close(self.io);
    }
};

/// The project of the repository `root` at the commit `revision` (a
/// hash, a tag, a branch, `HEAD~2`). A commit without a `.skein/` gives
/// an empty project. What is wrong with the old project is not reported:
/// it is history.
pub fn snapshot(arena: std.mem.Allocator, io: Io, root: Io.Dir, revision: []const u8) Error!Snapshot {
    // inside git's own directory: never tracked, and there whenever git is
    return snapshotIn(arena, io, root, revision, try Io.Dir.path.join(arena, &.{ try gitDir(arena, io, root), "skein-snapshots" }));
}

/// The absolute path of the git directory of the repository `root` is in
pub fn gitDir(arena: std.mem.Allocator, io: Io, root: Io.Dir) Error![]const u8 {
    return trimmed(try git.output(arena, io, root, &.{ "rev-parse", "--absolute-git-dir" }) orelse return error.NoGit);
}

/// As `snapshot`, with the files unpacked under `scratch` (an absolute
/// path), so that another repository's own directory is left alone
pub fn snapshotIn(arena: std.mem.Allocator, io: Io, root: Io.Dir, revision: []const u8, scratch: []const u8) Error!Snapshot {
    _ = try gitDir(arena, io, root);
    // never an option to git
    if (revision.len == 0 or revision[0] == '-') return error.UnknownRevision;
    const spec = try arena.print("{s}^{{commit}}", .{revision});
    const commit = trimmed(try git.output(arena, io, root, &.{ "rev-parse", "--verify", "--quiet", spec }) orelse return error.UnknownRevision);

    var parent = Io.Dir.cwd().createDirPathOpen(io, scratch, .{}) catch return error.SnapshotFailed;
    errdefer parent.close(io);
    parent.deleteTree(io, commit) catch return error.SnapshotFailed;
    var dir = parent.createDirPathOpen(io, commit, .{}) catch return error.SnapshotFailed;
    errdefer dir.close(io);

    var out: Snapshot = .{ .io = io, .dir = dir, .parent = parent, .name = commit, .path = try Io.Dir.path.join(arena, &.{ scratch, commit }), .commit = commit, .project = .{}, .graph = .{} };
    if (!try extract(arena, io, root, dir, commit, &.{Project.dir_name})) return out;

    var ignored: Report = .{ .arena = arena };
    out.project = try Project.load(arena, io, dir, &ignored);
    // .skein/ again, with the sources and the files that cite items (for
    // what coverage was then), each once: one inside another, as everything
    // is inside ".", would be unpacked twice, which fails
    var paths: std.ArrayList([]const u8) = .empty;
    try paths.append(arena, Project.dir_name);
    for (out.project.sources) |source| {
        // a path that is not in the commit would make git refuse them all
        const listed = try git.output(arena, io, root, &.{ "ls-tree", "--name-only", commit, "--", source.path }) orelse continue;
        if (trimmed(listed).len > 0) try paths.append(arena, normalized(source.path));
    }
    for (out.project.citations) |c| {
        const listed = try git.output(arena, io, root, &.{ "ls-tree", "--name-only", commit, "--", c.path }) orelse continue;
        if (trimmed(listed).len > 0) try paths.append(arena, normalized(c.path));
    }
    dir.deleteTree(io, Project.dir_name) catch return error.SnapshotFailed;
    _ = try extract(arena, io, root, dir, commit, try outermost(arena, paths.items));
    out.graph = try Graph.load(arena, io, dir, &out.project, &ignored);
    return out;
}

/// Unpacks `paths` of `commit` into `dir`; false when the commit has none
/// of them
fn extract(arena: std.mem.Allocator, io: Io, root: Io.Dir, dir: Io.Dir, commit: []const u8, paths: []const []const u8) Error!bool {
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(arena, &.{ "archive", "--format=tar", commit, "--" });
    try args.appendSlice(arena, paths);
    const tar = try git.output(arena, io, root, args.items) orelse return false;
    var reader: Io.Reader = .fixed(tar);
    std.tar.extract(io, dir, &reader, .{ .mode_mode = .ignore }) catch return error.SnapshotFailed;
    return true;
}

/// `paths` without those inside another of them, and each once
pub fn outermost(arena: std.mem.Allocator, paths: []const []const u8) std.mem.Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (paths, 0..) |p, i| {
        const covered = for (paths, 0..) |q, j| {
            if (i == j or !inside(p, q)) continue;
            // the same path twice: the first is kept
            if (inside(q, p) and j > i) continue;
            break true;
        } else false;
        if (!covered) try out.append(arena, p);
    }
    return out.items;
}

fn inside(path: []const u8, other: []const u8) bool {
    if (std.mem.eql(u8, other, ".")) return true;
    return std.mem.startsWith(u8, path, other) and (path.len == other.len or path[other.len] == '/');
}

/// A path of the configuration as git archive's output names it: no `./`
/// before it, no `/` after it, and "." for the root
fn normalized(path: []const u8) []const u8 {
    var p = std.mem.trimEnd(u8, path, "/");
    while (std.mem.startsWith(u8, p, "./")) p = p[2..];
    return if (p.len == 0) "." else p;
}

fn trimmed(text: []const u8) []const u8 {
    return std.mem.trim(u8, text, " \t\r\n");
}
