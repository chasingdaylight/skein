//! The plan's journal (#482), as a document asks for it:
//!
//!     ```skein
//!     journal [task=ID] [resource=ID]
//!     ```
//!
//! The entries of a TaskJuggler plan's journal and the statuses of its time
//! and status sheets, by date, under what each is of: the project, a task
//! (linked to its item) or a resource. A task whose `Issue` the mirror
//! (`skein mirror`) holds shows that issue and its comments among its
//! entries. Read only: nothing is written to the plan or the forge.

const std = @import("std");

const Forge = @import("../forge/Forge.zig");
const Mirror = @import("../forge/Mirror.zig");
const Model = @import("../taskjuggler/Model.zig");
const day = @import("../planning/day.zig");
const generated = @import("generated.zig");

const Error = generated.Error;
const eql = std.mem.eql;

/// Reads an issue and its comments from the mirror
pub const IssueOf = struct {
    ctx: *const anyopaque,
    get: *const fn (ctx: *const anyopaque, r: Forge.Ref) Error!?Mirror.Issue,
};

/// What is shown of the journal: when, for the order, and its Markdown
const Line = struct { when: []const u8, text: []const u8 };

pub fn render(ctx: generated.Context, args: []const []const u8) Error![]const u8 {
    const a = ctx.arena;
    const plan = ctx.graph.plan orelse return a.print("> **skein:** the project has no plan, so no journal\n", .{});
    const m = &plan.model;
    var task: ?[]const u8 = null;
    var resource: ?[]const u8 = null;
    for (args) |word| {
        if (std.mem.startsWith(u8, word, "task=")) {
            task = word["task=".len..];
        } else if (std.mem.startsWith(u8, word, "resource=")) {
            resource = word["resource=".len..];
        } else return a.print("> **skein:** journal takes task=ID and resource=ID, not '{s}'\n", .{word});
    }
    if (task) |id| if (taskOf(m, id) == null) return a.print("> **skein:** the plan has no task '{s}'\n", .{id});
    if (resource) |id| if (m.resource(id) == null) return a.print("> **skein:** the plan has no resource '{s}'\n", .{id});

    var out: std.ArrayList(u8) = .empty;
    if (task == null and resource == null) {
        var lines: std.ArrayList(Line) = .empty;
        for (m.journal) |*e| if (e.task == null and e.resource == null) try lines.append(a, try entryLine(a, m, e));
        if (lines.items.len > 0) try group(a, &out, try a.print("**{s}**", .{if (m.name.len > 0) m.name else "The project"}), lines.items);
    }
    if (resource == null) for (m.tasks) |*t| {
        if (task) |id| if (taskOf(m, id) != t) continue;
        var lines: std.ArrayList(Line) = .empty;
        for (m.journal) |*e| if (e.task) |of| if (eql(u8, of, t.id)) try lines.append(a, try entryLine(a, m, e));
        if (lines.items.len == 0 and task == null) continue;
        try issueLines(ctx, &lines, t);
        try group(a, &out, try taskHeading(ctx, t), lines.items);
    };
    if (task == null) for (m.resources) |*r| {
        if (resource) |id| if (!eql(u8, id, r.id)) continue;
        var lines: std.ArrayList(Line) = .empty;
        for (m.journal) |*e| if (e.resource) |of| if (eql(u8, of, r.id)) try lines.append(a, try entryLine(a, m, e));
        if (lines.items.len == 0 and resource == null) continue;
        try group(a, &out, try a.print("**{s}** (resource {s})", .{ r.name, r.id }), lines.items);
    };
    if (out.items.len == 0) return a.print("_The journal has no entries._\n", .{});
    return out.items;
}

/// The task by its full ID or its item's ID
fn taskOf(m: *const Model, id: []const u8) ?*const Model.Task {
    for (m.tasks) |*t| if (eql(u8, t.id, id) or (if (t.skein_id) |had| eql(u8, had, id) else false)) return t;
    return null;
}

fn taskHeading(ctx: generated.Context, t: *const Model.Task) Error![]const u8 {
    const name = if (t.name.len > 0) t.name else t.id;
    const item = ctx.graph.find(t.skein_id orelse t.id) orelse return ctx.arena.print("**{s}**", .{name});
    const href = try ctx.href(ctx.href_ctx, item);
    if (href.len == 0) return ctx.arena.print("**{s}**", .{name});
    return ctx.arena.print("**[{s}]({s})**", .{ name, href });
}

/// The heading, then the lines by date, the order written where the same
fn group(a: std.mem.Allocator, out: *std.ArrayList(u8), heading: []const u8, lines: []Line) Error!void {
    std.mem.sort(Line, lines, {}, earlier);
    try out.print(a, "{s}\n\n", .{heading});
    if (lines.len == 0) try out.appendSlice(a, "_No entries._\n\n");
    for (lines) |l| try out.print(a, "{s}\n", .{l.text});
}

fn earlier(_: void, x: Line, y: Line) bool {
    return std.mem.order(u8, x.when, y.when) == .lt;
}

fn entryLine(a: std.mem.Allocator, m: *const Model, e: *const Model.Entry) Error!Line {
    const date = day.format(e.day);
    const when = try a.print("{s}T{d:0>2}:{d:0>2}", .{ &date, e.minute / 60, e.minute % 60 });
    var meta: std.ArrayList([]const u8) = .empty;
    if (!eql(u8, e.alert, m.alert_levels[0])) try meta.append(a, e.alert);
    if (e.author) |who| try meta.append(a, try a.print("by {s}", .{who}));
    switch (e.source) {
        .journal => {},
        .timesheet => try meta.append(a, "time sheet"),
        .statussheet => try meta.append(a, "status sheet"),
    }
    var text: std.ArrayList(u8) = .empty;
    const at = if (e.minute > 0) try a.print("{s} {s}", .{ &date, when[11..] }) else try a.dupe(u8, &date);
    try text.print(a, "- **{s}: {s}**", .{ at, e.headline });
    if (meta.items.len > 0) try text.print(a, " ({s})", .{try std.mem.join(a, "; ", meta.items)});
    try text.append(a, '\n');
    try paragraph(a, &text, e.summary);
    try paragraph(a, &text, e.details);
    return .{ .when = when, .text = text.items };
}

/// `body` as a paragraph of the list item above it
fn paragraph(a: std.mem.Allocator, text: *std.ArrayList(u8), body: []const u8) Error!void {
    const trimmed = std.mem.trim(u8, body, " \t\r\n");
    if (trimmed.len == 0) return;
    try text.append(a, '\n');
    var it = std.mem.splitScalar(u8, trimmed, '\n');
    while (it.next()) |l| {
        const line = std.mem.trimEnd(u8, l, "\r");
        if (line.len == 0) try text.append(a, '\n') else try text.print(a, "  {s}\n", .{line});
    }
}

/// The task's issue, as the mirror holds it, and its comments
fn issueLines(ctx: generated.Context, lines: *std.ArrayList(Line), t: *const Model.Task) Error!void {
    const a = ctx.arena;
    const written = (t.attribute("Issue") orelse return).value;
    const forge = ctx.project.forge orelse return;
    const reader = ctx.mirror orelse return;
    const r = forge.ref(written) orelse return;
    const issue = try reader.get(reader.ctx, r) orelse return;
    try lines.append(a, try forgeLine(a, issue.created, issue.author, try a.print("{s} opened: {s}", .{ written, issue.title }), issue.body));
    for (issue.comments) |c| try lines.append(a, try forgeLine(a, c.created, c.author, try a.print("a comment on {s}", .{written}), c.body));
}

/// A line of the forge, at `created` (`2027-03-05T14:00:00Z`)
fn forgeLine(a: std.mem.Allocator, created: []const u8, author: []const u8, what: []const u8, body: []const u8) Error!Line {
    const at = if (created.len >= 16) try a.print("{s} {s}", .{ created[0..10], created[11..16] }) else created;
    var text: std.ArrayList(u8) = .empty;
    try text.print(a, "- **{s}: {s}**", .{ at, what });
    if (author.len > 0) try text.print(a, " (by {s})", .{author});
    try text.append(a, '\n');
    try paragraph(a, &text, body);
    return .{ .when = if (created.len >= 16) created[0..16] else created, .text = text.items };
}
