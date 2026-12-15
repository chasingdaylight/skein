//! `skein gitlab-requirements [--profile NAME [--archive-outside]] [--dry-run]`: GitLab's
//! requirements brought to the items through GitLab's API
//! (forge/gitlab_publish.zig), and the map of `.skein/gitlab-requirements.toml`
//! kept with them. The project's forge is GitLab (`[forge] kind = "gitlab"`).

const std = @import("std");
const Io = std.Io;

const Schema = @import("../schema/Schema.zig");
const Workspace = @import("Workspace.zig");
const cli = @import("../cli.zig");
const coverage = @import("../graph/coverage.zig");
const history = @import("../history.zig");
const publish = @import("../forge/gitlab_publish.zig");
const requirements = @import("../forge/gitlab_requirements.zig");

pub fn run(io: Io, arena: std.mem.Allocator, options: cli.GitlabRequirements) !Workspace.Outcome {
    var ws = switch (try Workspace.open(io, arena, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    if (!ws.items_read) return ws.problems();
    const forge = ws.project.forge orelse return misuse(arena, "the project names no forge: [forge] kind = \"gitlab\" in .skein/config.toml", .{});
    if (forge.kind != .gitlab) return misuse(arena, "the project's forge is {t}, not GitLab", .{forge.kind});
    const profile = if (options.profile) |name| ws.project.schema.profile(name) orelse return misuse(arena, "there is no profile '{s}'", .{name}) else null;

    var wanted: std.ArrayList(publish.Wanted) = .empty;
    for (ws.graph.items) |*item| {
        const t = ws.project.schema.itemType(item.type_name) orelse continue;
        const removed = item.isTombstone(t);
        // a removed item of a type the profile takes is archived whatever its status
        const in = if (profile) |p| coverage.inProfile(p, &ws.project.schema, &ws.graph, item) or
            (removed and (p.types.len == 0 or Schema.names.contains(p.types, item.type_name))) else true;
        try wanted.append(arena, .{ .id = item.id, .aliases = item.aliases, .item = item, .state = if (!in) (if (options.archive_outside) .excluded else .outside) else if (removed) .removed else .kept });
    }
    const map = try requirements.loadMap(io, arena, ws.root);
    for (map) |e| if (ws.graph.find(e.id) == null and ws.graph.formerly(e.id) == null) {
        try wanted.append(arena, .{ .id = e.id, .item = null, .state = .gone });
    };
    // the request is written in git's directory, never in the project
    const git_dir = history.gitDir(arena, io, ws.root) catch try arena.dupe(u8, ".");
    const body_path = try Io.Dir.path.join(arena, &.{ git_dir, "skein", "forge", "graphql.json" });
    const outcome = try publish.publish(io, arena, &forge, wanted.items, map, options.dry_run, body_path);
    const done = switch (outcome) {
        .done => |d| d,
        .failed => |why| return .{ .text = try arena.print("skein: {s}\n", .{why}), .status = .problems },
    };

    var out: std.ArrayList(u8) = .empty;
    var counts: std.EnumArray(publish.Kind, usize) = .initFill(0);
    var rewritten: usize = 0;
    for (done.actions) |a| {
        counts.getPtr(a.kind).* += 1;
        if (a.was) |w| {
            rewritten += 1;
            try out.print(arena, "{s}: REQ-{d}, which the map had as its work item IID, {d}\n", .{ a.id, a.iid, w });
        }
        switch (a.kind) {
            .same => {},
            .refused => try out.print(arena, "{s}: {s}\n", .{ a.id, a.why }),
            .outside => try out.print(arena, "{s}: REQ-{d} left as it is: the item is not in the profile\n", .{ a.id, a.iid }),
            .archived => try out.print(arena, "{s}: archived (REQ-{d}){s}\n", .{ a.id, a.iid, if (a.gone) ": the item is gone" else if (a.outside) ": the item is not in the profile" else "" }),
            else => if (a.iid == 0) try out.print(arena, "{s}: {t}\n", .{ a.id, a.kind }) else try out.print(arena, "{s}: {t} (REQ-{d})\n", .{ a.id, a.kind, a.iid }),
        }
    }
    if (!options.dry_run) try requirements.saveMap(io, arena, ws.root, done.entries);
    try out.print(arena, "skein: {s}{d} created, {d} updated, {d} reopened, {d} archived, {d} as they are", .{
        if (options.dry_run) "would be: " else "",
        counts.get(.created),
        counts.get(.updated),
        counts.get(.reopened),
        counts.get(.archived),
        counts.get(.same),
    });
    if (counts.get(.refused) > 0) try out.print(arena, ", {d} refused", .{counts.get(.refused)});
    if (counts.get(.outside) > 0) try out.print(arena, ", {d} left as {s}, not in the profile", .{ counts.get(.outside), if (counts.get(.outside) == 1) "it is" else "they are" });
    if (rewritten > 0) try out.print(arena, "; {d} {s} of the map held a work item IID, {s} the requirement IID", .{ rewritten, if (rewritten == 1) "entry" else "entries", if (options.dry_run) "to be rewritten as" else "rewritten as" });
    try out.appendSlice(arena, if (options.dry_run) "; nothing written\n" else try arena.print("; the map is in {s}\n", .{requirements.map_file}));
    return .{ .text = out.items, .status = if (counts.get(.refused) > 0) .problems else .ok };
}

fn misuse(arena: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !Workspace.Outcome {
    return .{ .text = try arena.print("skein: " ++ fmt ++ "\n", args), .status = .misuse };
}
