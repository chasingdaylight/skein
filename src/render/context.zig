//! What rendering a project's documents draws on, as `skein render` and the
//! language server's preview (`skein/render`) both build it: the item
//! sources, test results, what the forge said of issues, document control
//! and the schedule.

const std = @import("std");
const Io = std.Io;

const Control = @import("Control.zig");
const Forge = @import("../forge/Forge.zig");
const JournalLinks = @import("../forge/JournalLinks.zig");
const Report = @import("../Report.zig");
const Mirror = @import("../forge/Mirror.zig");
const Results = @import("../results/Results.zig");
const measures = @import("measures.zig");
const Schema = @import("../schema/Schema.zig");
const Workspace = @import("../commands/Workspace.zig");
const bugs = @import("../forge/bugs.zig");
const files = @import("../files.zig");
const forge = @import("../forge/checks.zig");
const generated = @import("generated.zig");
const markdown = @import("markdown.zig");
const plan = @import("plan.zig");

pub const Options = struct {
    profile: ?*const Schema.Profile = null,
    /// results files besides the project's own, and what produced them
    results: Results.Given = .{},
    /// read the forge's issues from the cache only
    offline: bool = false,
    /// read document control from git
    control: bool = true,
};

/// The context; results that cannot be read are in the report of `ws`
pub fn build(arena: std.mem.Allocator, io: Io, ws: *Workspace, options: Options) !markdown.Context {
    var item_sources: std.ArrayList([]const u8) = .empty;
    for (ws.project.sources) |source| {
        if (source.kind == .items) try item_sources.append(arena, source.path);
    }
    const results = try arena.create(Results);
    results.* = try Results.load(arena, io, ws.root, &ws.project, &ws.graph, options.results, &ws.report);
    const idx = try arena.create(Results.Index);
    idx.* = try results.index(arena, &ws.graph, &ws.citations);
    const known = try forge.learn(arena, io, ws.root, &ws.project, &ws.graph, options.offline);
    const issues = if (known) |k| blk: {
        const p = try arena.create(@TypeOf(k));
        p.* = k;
        break :blk p;
    } else null;
    var control: ?*const Control = null;
    if (options.control) {
        // document control, from git: every file of every source
        var all_files: std.ArrayList([]const u8) = .empty;
        for (ws.project.sources) |source| {
            // zwanzig-disable-next-line swallowed-error -- a source that cannot be read was reported when the items were
            const found = files.list(arena, io, ws.root, source.path, &.{".md"}) catch continue;
            try all_files.appendSlice(arena, found);
        }
        const c = try arena.create(Control);
        c.* = try Control.load(arena, io, ws.root, &ws.project, all_files.items, &ws.report);
        control = c;
    }
    return .{
        .arena = arena,
        .graph = &ws.graph,
        .schema = &ws.project.schema,
        .item_sources = item_sources.items,
        .project = &ws.project,
        .citations = &ws.citations,
        .profile = options.profile,
        .results = if (results.all.len > 0) .{ .results = results, .index = idx } else null,
        .issues = issues,
        .bugs = if (try bugs.read(arena, io, ws.root, ws.project.forge, options.offline)) |b| blk: {
            const p = try arena.create(bugs.Bugs);
            p.* = b;
            break :blk p;
        } else null,
        .control = control,
        .planning = try plan.load(arena, io, ws, options.offline),
        .history = blk: {
            const h = try arena.create(measures.History);
            h.* = .{ .io = io, .arena = arena, .ws = ws };
            break :blk h;
        },
        .mirror = blk: {
            const m = try arena.create(MirrorReader);
            // a broken record is reported by skein journal, which writes it
            var quiet: Report = .{ .arena = arena };
            m.* = .{ .io = io, .arena = arena, .root = ws.root, .links = try JournalLinks.load(arena, io, ws.root, &quiet) };
            break :blk .{ .ctx = m, .get = MirrorReader.get };
        },
    };
}

/// Issues and their comments, read from the mirror when the journal asks;
/// less the comments that are entries of the journal (`skein journal`)
const MirrorReader = struct {
    io: Io,
    arena: std.mem.Allocator,
    root: Io.Dir,
    links: JournalLinks,

    fn get(ctx: *const anyopaque, r: Forge.Ref) generated.Error!?Mirror.Issue {
        const self: *const MirrorReader = @ptrCast(@alignCast(ctx));
        var issue = try Mirror.issue(self.arena, self.io, self.root, r) orelse return null;
        const key = try self.arena.print("{s}#{d}", .{ r.repository, r.number });
        var kept: std.ArrayList(Mirror.Comment) = .empty;
        for (issue.comments) |c| if (!self.links.hasComment(key, c.created)) try kept.append(self.arena, c);
        issue.comments = kept.items;
        return issue;
    }
};
