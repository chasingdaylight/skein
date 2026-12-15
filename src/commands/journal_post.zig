//! `skein journal post` (#601): each entry of the journal of a task with an
//! issue, not linked to a comment yet, written as a comment on the issue,
//! and the link recorded. The comment is the entry as the journal view
//! shows it: its date, headline, alert level, author and where it came
//! from, then its summary and details.

const std = @import("std");
const Io = std.Io;

const Forge = @import("../forge/Forge.zig");
const JournalLinks = @import("../forge/JournalLinks.zig");
const Model = @import("../taskjuggler/Model.zig");
const Workspace = @import("Workspace.zig");
const adapter = @import("../forge/adapter.zig");
const day = @import("../planning/day.zig");
const github = @import("../forge/github.zig");
const history = @import("../history.zig");
const journal = @import("journal.zig");
const mirror_fetch = @import("../forge/mirror_fetch.zig");

/// How a comment is sent; a test stands in for the forge
pub var send: *const fn (std.mem.Allocator, Io, *const Forge, []const u8, []const u8, []const u8, []const u8) anyerror!github.Reply = adapter.send;
/// Between writes to GitHub, which limits how fast content is created
pub var pause: Io.Duration = .fromSeconds(1);

pub fn run(io: Io, arena: std.mem.Allocator, r: journal.Run) !Workspace.Outcome {
    const git_dir = history.gitDir(arena, io, r.ws.root) catch return journal.misuse(arena, "this is no git repository", .{});
    const body_path = try Io.Dir.path.join(arena, &.{ git_dir, "skein", "forge", "comment.json" });
    const lab = r.forge.kind == .gitlab;
    const base = try mirror_fetch.baseOf(arena, r.forge);
    var out: std.ArrayList(u8) = .empty;
    var posted: usize = 0;
    var left: usize = 0;
    var stopped: ?[]const u8 = null;
    targets: for (r.targets) |t| for (r.model.journal) |*e| {
        if (!std.mem.eql(u8, e.task orelse continue, t.task.id)) continue;
        const key = try JournalLinks.entryKey(arena, &day.format(e.day), e.minute, e.headline);
        if (r.links.hasEntry(t.task.id, key)) continue;
        if (stopped != null) {
            left += 1;
            continue;
        }
        try out.print(arena, "{s} {s} -> {s}{s}\n", .{ t.task.id, key, t.issue, if (r.dry_run) " (dry run)" else "" });
        if (r.dry_run) {
            posted += 1;
            continue;
        }
        const json = try arena.print("{{\"body\":{f}}}", .{std.json.fmt(try body(arena, r.model, e), .{})});
        const path = try arena.print("{s}/issues/{d}/{s}", .{ base, t.ref.number, if (lab) "notes" else "comments" });
        const reply = send(arena, io, r.forge, "POST", path, json, body_path) catch |err| github.Reply{ .unreachable_ = try arena.print("{t}", .{err}) };
        if (r.forge.kind == .github) try io.sleep(pause, .awake);
        switch (reply) {
            .body => |text| {
                const c = mirror_fetch.commentOf(std.json.parseFromSliceLeaky(std.json.Value, arena, text, .{}) catch .null, lab);
                if (c.created.len == 0) {
                    stopped = "the forge's answer to a new comment cannot be read";
                    left += 1;
                    continue;
                }
                try r.links.add(arena, .{ .issue = t.issue, .created = c.created, .author = c.author, .task = t.task.id, .entry = key });
                posted += 1;
            },
            .missing => {
                try out.print(arena, "{s}: the forge has no such issue; {s}'s entries are not posted\n", .{ t.issue, t.task.id });
                left += 1;
                continue :targets;
            },
            .unreachable_ => |why| {
                stopped = why;
                left += 1;
            },
        }
    };
    if (!r.dry_run and posted > 0) try r.links.save(arena, io, r.ws.root);
    if (stopped) |why| try out.print(arena, "skein: stopped: {s}\n", .{why});
    try out.print(arena, "skein: {d} {s} {s} as comments, {d} not\n", .{ posted, if (posted == 1) "entry" else "entries", if (r.dry_run) "would be posted" else "posted", left });
    return .{ .text = out.items, .status = if (left > 0) .problems else .ok };
}

/// The comment of the entry `e`: `**2027-03-03 14:00: Started** (amber; by
/// Ann; status sheet)`, then its summary and details as paragraphs
pub fn body(arena: std.mem.Allocator, m: *const Model, e: *const Model.Entry) ![]const u8 {
    var meta: std.ArrayList([]const u8) = .empty;
    if (!std.mem.eql(u8, e.alert, m.alert_levels[0])) try meta.append(arena, e.alert);
    if (e.author) |who| try meta.append(arena, try arena.print("by {s}", .{who}));
    switch (e.source) {
        .journal => {},
        .timesheet => try meta.append(arena, "time sheet"),
        .statussheet => try meta.append(arena, "status sheet"),
    }
    var text: std.ArrayList(u8) = .empty;
    const date = day.format(e.day);
    if (e.minute > 0) {
        try text.print(arena, "**{s} {d:0>2}:{d:0>2}: {s}**", .{ &date, e.minute / 60, e.minute % 60, e.headline });
    } else try text.print(arena, "**{s}: {s}**", .{ &date, e.headline });
    if (meta.items.len > 0) try text.print(arena, " ({s})", .{try std.mem.join(arena, "; ", meta.items)});
    try text.append(arena, '\n');
    for ([_][]const u8{ e.summary, e.details }) |part| {
        const trimmed = std.mem.trim(u8, part, " \t\r\n");
        if (trimmed.len > 0) try text.print(arena, "\n{s}\n", .{trimmed});
    }
    return text.items;
}
