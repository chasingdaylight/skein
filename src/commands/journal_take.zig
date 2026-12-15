//! `skein journal take` (#601): each comment on the issue of a task, as
//! the mirror holds it and not linked to an entry yet, written into the
//! plan as a `journalentry` of the task, where the task is written (the
//! plan editor, taskjuggler/edit/), and the link recorded. The entry is
//! dated the comment's day and time as the forge gives them (UTC), its
//! headline the comment's first line, its summary the rest, its author the
//! resource whose `Login` (or ID) is the comment's author. A comment with a
//! macro call (`${`, `$(`) is not taken: TaskJuggler would expand it.

const std = @import("std");
const Io = std.Io;

const Files = @import("../taskjuggler/Files.zig");
const JournalLinks = @import("../forge/JournalLinks.zig");
const Mirror = @import("../forge/Mirror.zig");
const Model = @import("../taskjuggler/Model.zig");
const Workspace = @import("Workspace.zig");
const edit = @import("../taskjuggler/edit/edit.zig");
const journal = @import("journal.zig");
const plan_task = @import("../edit/plan_task.zig");

pub fn run(arena: std.mem.Allocator, io: Io, r: journal.Run) !Workspace.Outcome {
    var files: Files = .{ .io = io, .root = r.ws.root };
    const opened = try files.open(arena, r.plan_file) orelse return journal.misuse(arena, "cannot read the plan {s}", .{r.plan_file});
    var changes: std.ArrayList(edit.Change) = .empty;
    var out: std.ArrayList(u8) = .empty;
    var taken: usize = 0;
    var left: usize = 0;
    targets: for (r.targets) |t| {
        const issue = try Mirror.issue(arena, io, r.ws.root, t.ref) orelse {
            try out.print(arena, "{s}: not in the mirror ('skein mirror' copies the forge's issues); {s} takes nothing from it\n", .{ t.issue, t.task.id });
            left += 1;
            continue;
        };
        const node = opened.plan.get(opened.plan.find(.task, t.task.id) orelse continue).node orelse continue;
        for (issue.comments) |c| {
            if (r.links.hasComment(t.issue, c.created)) continue;
            const what = try arena.print("{s} the comment of {s} by {s}", .{ t.issue, c.created, c.author });
            const at = when(c.created) orelse {
                try out.print(arena, "{s}: its time cannot be read; not taken\n", .{what});
                left += 1;
                continue;
            };
            if (std.mem.find(u8, c.body, "${") != null or std.mem.find(u8, c.body, "$(") != null) {
                try out.print(arena, "{s}: has '${{' or '$(', which TaskJuggler would read as a macro; not taken\n", .{what});
                left += 1;
                continue;
            }
            const parts = split(c.body);
            const author = resourceOf(r.model, c.author);
            const lines = try entryLines(arena, at, parts.headline, if (author) |res| res.id else null, parts.rest);
            var change = switch (try edit.addChild(arena, &opened.texts, node, lines[0])) {
                .change => |x| x,
                .refused => |why| {
                    try out.print(arena, "{s}: {s}; {s} takes nothing\n", .{ t.task.id, try edit.why(arena, why), t.task.id });
                    left += 1;
                    continue :targets;
                },
            };
            // zwanzig-disable-next-line optional-unwrap -- addChild's change holds the line it adds
            const i = std.mem.findLast(u8, change.text, lines[0]).?;
            change.text = try std.mem.concat(arena, u8, &.{ try indented(arena, change.text[0..i], lines), change.text[i + lines[0].len ..] });
            try changes.append(arena, change);
            const key = try JournalLinks.entryKey(arena, at.day, at.minute, parts.headline);
            try r.links.add(arena, .{ .issue = t.issue, .created = c.created, .author = c.author, .task = t.task.id, .entry = key });
            try out.print(arena, "{s} -> {s} {s}{s}{s}\n", .{ what, t.task.id, key, if (author == null and c.author.len > 0) " (its author is no resource's Login)" else "", if (r.dry_run) " (dry run)" else "" });
            taken += 1;
        }
    }
    if (!r.dry_run and changes.items.len > 0) {
        const written = switch (try plan_task.applied(arena, r.ws, &opened.texts, changes.items)) {
            .ok => |f| f,
            .refused => |why| return .{ .text = try arena.print("{s}skein: {s}; nothing taken\n", .{ out.items, why }), .status = .problems },
        };
        if (try plan_task.write(arena, io, r.ws, written)) |why| return .{ .text = try arena.print("{s}skein: {s}; nothing taken\n", .{ out.items, why }), .status = .problems };
        try r.links.save(arena, io, r.ws.root);
    }
    try out.print(arena, "skein: {d} comment{s} {s} as entries of the journal, {d} not\n", .{ taken, if (taken == 1) "" else "s", if (r.dry_run) "would be taken" else "taken", left });
    return .{ .text = out.items, .status = if (left > 0) .problems else .ok };
}

/// A comment's day and minute, from the forge's `2027-03-05T14:00:00Z`
pub const When = struct { day: []const u8, minute: u16 };

fn when(created: []const u8) ?When {
    if (created.len < 16 or created[10] != 'T' or created[13] != ':') return null;
    const h = std.fmt.parseInt(u16, created[11..13], 10) catch return null;
    const m = std.fmt.parseInt(u16, created[14..16], 10) catch return null;
    if (h > 23 or m > 59) return null;
    return .{ .day = created[0..10], .minute = h * 60 + m };
}

/// A comment's first line, less a heading's marks or bold around it, and the rest
pub const Parts = struct { headline: []const u8, rest: []const u8 };

pub fn split(body: []const u8) Parts {
    const text = std.mem.trim(u8, body, " \t\r\n");
    const end = std.mem.findScalar(u8, text, '\n') orelse text.len;
    var headline = std.mem.trim(u8, text[0..end], " \t\r");
    headline = std.mem.trimStart(u8, std.mem.trimStart(u8, headline, "#"), " ");
    if (headline.len > 4 and std.mem.startsWith(u8, headline, "**") and std.mem.endsWith(u8, headline, "**")) headline = headline[2 .. headline.len - 2];
    return .{ .headline = if (headline.len > 0) headline else "A comment", .rest = std.mem.trim(u8, text[end..], " \t\r\n") };
}

/// The resource whose login, else ID, is `who`
fn resourceOf(m: *const Model, who: []const u8) ?*const Model.Resource {
    if (who.len == 0) return null;
    for (m.resources) |*res| if (res.login) |l| if (std.mem.eql(u8, l, who)) return res;
    return m.resource(who);
}

/// The entry's lines, indented from the first: the summary between cut
/// marks, else in quotes where it has the closing mark
pub fn entryLines(arena: std.mem.Allocator, at: When, headline: []const u8, author: ?[]const u8, summary: []const u8) ![]const []const u8 {
    var lines: std.ArrayList([]const u8) = .empty;
    const head = try arena.print("journalentry {s}-{d:0>2}:{d:0>2} {s}", .{ at.day, at.minute / 60, at.minute % 60, try plan_task.quoted(arena, headline) });
    if (author == null and summary.len == 0) {
        try lines.append(arena, head);
        return lines.items;
    }
    try lines.append(arena, try arena.print("{s} {{", .{head}));
    if (author) |id| try lines.append(arena, try arena.print("  author {s}", .{id}));
    if (summary.len > 0) {
        if (std.mem.find(u8, summary, "->8-") != null) {
            try lines.append(arena, try arena.print("  summary {s}", .{try plan_task.quoted(arena, summary)}));
        } else {
            try lines.append(arena, "  summary -8<-");
            var it = std.mem.splitScalar(u8, summary, '\n');
            while (it.next()) |l| {
                const line = std.mem.trimEnd(u8, l, " \t\r");
                try lines.append(arena, if (line.len == 0) "" else try arena.print("    {s}", .{line}));
            }
            try lines.append(arena, "  ->8-");
        }
    }
    try lines.append(arena, "}");
    return lines.items;
}

/// `lines` after `lead` (what the editor put before the first), each later
/// one on a line of its own indented as the first
fn indented(arena: std.mem.Allocator, lead: []const u8, lines: []const []const u8) ![]const u8 {
    const nl: []const u8 = if (std.mem.findScalar(u8, lead, '\r') != null) "\r\n" else "\n";
    const indent = if (std.mem.findScalarLast(u8, lead, '\n')) |i| lead[i + 1 ..] else "";
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, lead);
    for (lines, 0..) |l, k| {
        if (k > 0) {
            try out.appendSlice(arena, nl);
            if (l.len > 0) try out.appendSlice(arena, indent);
        }
        try out.appendSlice(arena, l);
    }
    return out.items;
}
