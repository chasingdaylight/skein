//! `skein journal post|take [TASK...]` (#601): the plan's journal and the
//! comments on its tasks' issues, written both ways, each a command of its
//! own and never done by reading. `post` writes each entry of a task that
//! has an `Issue` (a `journalentry`, or a sheet's status) as a comment on
//! that issue (journal_post.zig); `take` writes each comment on such an
//! issue, as the mirror holds it, into the plan as a `journalentry` of the
//! task (journal_take.zig). What each wrote is linked in
//! `.skein/journal.toml`, so that neither writes an entry or a comment
//! twice, nor back what the other wrote. `--dry-run` says what would be
//! written; tasks named, by full ID or item ID, limit it to them.

const std = @import("std");
const Io = std.Io;

const Forge = @import("../forge/Forge.zig");
const JournalLinks = @import("../forge/JournalLinks.zig");
const Model = @import("../taskjuggler/Model.zig");
const Overlay = @import("../forge/Overlay.zig");
const Workspace = @import("Workspace.zig");
const cli = @import("../cli.zig");
const journal_post = @import("journal_post.zig");
const journal_take = @import("journal_take.zig");

/// A task with an issue: where its entries and the issue's comments meet
pub const Target = struct {
    task: *const Model.Task,
    /// the issue, `owner/repo#12`
    issue: []const u8,
    ref: Forge.Ref,
};

/// What both directions are given
pub const Run = struct {
    ws: *Workspace,
    model: *const Model,
    plan_file: []const u8,
    forge: *const Forge,
    links: *JournalLinks,
    targets: []const Target,
    dry_run: bool,
};

pub fn run(arena: std.mem.Allocator, io: Io, options: cli.Journal) !Workspace.Outcome {
    var ws = switch (try Workspace.open(arena, io, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    if (!ws.items_read) return ws.problems();
    const plan = ws.graph.plan orelse return misuse(arena, "the project has no plan in TaskJuggler's language, so no journal", .{});
    const forge = ws.project.forge orelse return misuse(arena, "the project names no forge: no issues to write to or take from", .{});
    if (options.direction == .post and options.common.offline) return misuse(arena, "writing to the forge needs it: not with --offline", .{});
    const before = ws.report.problems.items.len;
    var links = try JournalLinks.load(arena, io, ws.root, &ws.report);
    if (ws.report.problems.items.len > before) return ws.problems();
    const targets = switch (try targetsOf(arena, &plan.model, &forge, options.tasks)) {
        .ok => |t| t,
        .unknown => |id| return misuse(arena, "the plan has no task '{s}'", .{id}),
    };
    const r: Run = .{ .ws = &ws, .model = &plan.model, .plan_file = plan.file, .forge = &forge, .links = &links, .targets = targets, .dry_run = options.dry_run };
    return switch (options.direction) {
        .post => journal_post.run(arena, io, r),
        .take => journal_take.run(arena, io, r),
    };
}

const Targets = union(enum) { ok: []const Target, unknown: []const u8 };

/// The tasks with an issue of the forge, in the plan's order; of those
/// named (full IDs or item IDs) only, when any are
fn targetsOf(arena: std.mem.Allocator, m: *const Model, forge: *const Forge, names: []const []const u8) !Targets {
    for (names) |n| if (taskOf(m, n) == null) return .{ .unknown = n };
    var out: std.ArrayList(Target) = .empty;
    for (m.tasks) |*t| {
        if (names.len > 0) {
            const named = for (names) |n| {
                if (taskOf(m, n) == t) break true;
            } else false;
            if (!named) continue;
        }
        const written = (t.attribute("Issue") orelse continue).value;
        const r = forge.ref(written) orelse continue;
        try out.append(arena, .{ .task = t, .issue = try Overlay.canonical(arena, forge, written) orelse continue, .ref = r });
    }
    return .{ .ok = out.items };
}

/// The task by its full ID or its item's ID
fn taskOf(m: *const Model, id: []const u8) ?*const Model.Task {
    for (m.tasks) |*t| if (std.mem.eql(u8, t.id, id) or (if (t.skein_id) |had| std.mem.eql(u8, had, id) else false)) return t;
    return null;
}

pub fn misuse(arena: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !Workspace.Outcome {
    return .{ .text = try arena.print("skein: " ++ fmt ++ "\n", args), .status = .misuse };
}
