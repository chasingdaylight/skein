//! The generated page `bugs`: every bug of the project's forge, with the
//! items it is against, those against none, and those that name none.

const std = @import("std");

const bugs = @import("../forge/bugs.zig");
const generated = @import("generated.zig");

const Error = generated.Error;

pub fn render(ctx: generated.Context, args: []const []const u8) Error![]const u8 {
    const a = ctx.arena;
    if (args.len > 0) return a.print("> **skein:** 'bugs' takes nothing more, not '{s}'\n", .{args[0]});
    const known = ctx.bugs orelse return a.dupe(u8, "> **skein:** the project names no forge or no bug label, so it has no bugs to list\n");
    if (!known.known) return a.print("> **skein:** the bugs are not known: {s}\n", .{known.why orelse ""});
    if (known.all.len == 0) return a.dupe(u8, "No bugs.\n");
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "| Bug | State | Title | Against |\n| --- | --- | --- | --- |\n");
    for (known.all) |t| {
        try out.print(a, "| [#{d}]({s}) | {s} | ", .{ t.bug.number, t.url, try t.state(a) });
        try generated.cell(a, &out, t.bug.title);
        try out.appendSlice(a, " | ");
        try against(ctx, &out, t);
        try out.appendSlice(a, " |\n");
    }
    return out.items;
}

/// The items `t` names, linked; what it names that is no item, marked
fn against(ctx: generated.Context, out: *std.ArrayList(u8), t: bugs.Traced) Error!void {
    const a = ctx.arena;
    if (t.trace.ids.len == 0) return out.appendSlice(a, if (t.trace.none) "none: a missing requirement" else "*names none*");
    for (t.trace.ids, 0..) |id, n| {
        if (n > 0) try out.appendSlice(a, ", ");
        const item = ctx.graph.find(id) orelse ctx.graph.formerly(id) orelse {
            try out.print(a, "`{s}` *(no such item)*", .{id});
            continue;
        };
        const link = try ctx.href(ctx.href_ctx, item);
        if (link.len == 0) try out.print(a, "`{s}`", .{item.id}) else try out.print(a, "[{s}]({s})", .{ item.id, link });
    }
}
