//! `skein coverage`: of the items that should be linked to or cited, how
//! many are, and which are not.

// implements: DES-007
const std = @import("std");
const Io = std.Io;

const cli = @import("../cli.zig");
const Json = @import("../output/Json.zig");
const Workspace = @import("Workspace.zig");
const coverage = @import("../graph/coverage.zig");
const Results = @import("../results/Results.zig");
const summary = @import("../results/summary.zig");
const gitlab_requirements = @import("../forge/gitlab_requirements.zig");
const maturity = @import("../graph/maturity.zig");
const Project = @import("../Project.zig");
const bugs = @import("../forge/bugs.zig");

pub fn run(arena: std.mem.Allocator, io: Io, options: cli.Coverage) !Workspace.Outcome {
    var ws = switch (try Workspace.open(arena, io, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    if (!ws.items_read) return ws.problems();

    const profile = if (options.profile) |name| ws.project.schema.profile(name) orelse return .{
        .text = try arena.print("skein: there is no profile '{s}'\n", .{name}),
        .status = .misuse,
    } else null;
    const expectations = try coverage.compute(arena, &ws.project, &ws.graph, &ws.citations, profile);
    // results that cannot be read are the command's to report
    const before = ws.report.problems.items.len;
    const results = try Results.load(arena, io, ws.root, &ws.project, &ws.graph, options.results, &ws.report);
    if (ws.report.problems.items.len > before) return ws.problems();
    const idx = try results.index(arena, &ws.graph, &ws.citations);
    const summaries = try summary.compute(arena, &results, &idx, &ws.project, &ws.graph, profile);
    const methods = try summary.byMethod(arena, &results, &idx, &ws.project, &ws.graph, profile);
    // the gate of the milestone the project is at, when it has one
    const measured = try maturity.measure(arena, io, ws.root, &ws.project, &ws.graph);
    // the items of the profile with open bugs; null without a forge or a bug label
    const known = try bugs.read(arena, io, ws.root, ws.project.forge, options.common.offline);
    var open: std.ArrayList(bugs.Open) = .empty;
    if (known) |*k| for (try bugs.openByItem(k, arena, &ws.graph)) |o| {
        const item = ws.graph.find(o.id) orelse continue;
        if (profile) |p| if (!coverage.inProfile(p, &ws.project.schema, &ws.graph, item)) continue;
        try open.append(arena, o);
    };
    if (options.gitlab_requirements) |path| {
        const map = try gitlab_requirements.loadMap(arena, io, ws.root);
        if (map.len == 0) return .{ .text = try arena.print("skein: {s} maps no item to a GitLab requirement: run skein import gitlab-requirements first\n", .{gitlab_requirements.map_file}), .status = .misuse };
        Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = try gitlab_requirements.report(arena, map, &results, &idx, &ws.graph) }) catch |e|
            return .{ .text = try arena.print("skein: cannot write '{s}' ({s})\n", .{ path, @errorName(e) }), .status = .misuse };
    }

    if (options.json) {
        var j: Json = .{ .arena = arena };
        try j.beginObject();
        try j.key("profile");
        try j.optional(options.profile);
        try j.key("expectations");
        try j.beginArray();
        for (expectations) |e| {
            try j.beginObject();
            try j.key("kind");
            try j.string(@tagName(e.kind));
            try j.key("name");
            try j.string(e.name);
            try j.key("type");
            try j.string(e.item_type);
            try j.key("total");
            try j.integer(@intCast(e.total));
            try j.key("covered");
            try j.integer(@intCast(e.covered));
            try j.key("categories");
            try j.beginArray();
            for (e.categories) |c| {
                try j.beginObject();
                try j.key("category");
                try j.string(c.name);
                try j.key("total");
                try j.integer(@intCast(c.total));
                try j.key("covered");
                try j.integer(@intCast(c.covered));
                try j.endObject();
            }
            try j.endArray();
            try j.key("uncovered");
            try j.strings(e.uncovered);
            try j.key("waived");
            try j.strings(e.waived);
            try j.endObject();
        }
        try j.endArray();
        try j.key("results");
        try j.beginArray();
        for (summaries) |s| {
            try j.beginObject();
            try j.key("implementation");
            try j.string(s.implementation);
            try j.key("label");
            try j.string(s.label);
            try j.key("total");
            try j.integer(@intCast(s.total));
            try j.key("passed");
            try j.integer(@intCast(s.passed));
            try j.key("failed");
            try j.strings(s.failed);
            try j.key("untested");
            try j.strings(s.untested);
            try j.endObject();
        }
        try j.endArray();
        try j.key("unmatched");
        try j.integer(@intCast(idx.unmatched.len));
        try j.key("verification");
        try j.beginArray();
        for (methods) |m| {
            try j.beginObject();
            try j.key("method");
            try j.string(m.method);
            try j.key("total");
            try j.integer(@intCast(m.total));
            try j.key("verified");
            try j.integer(@intCast(m.verified));
            try j.key("unverified");
            try j.strings(m.unverified);
            try j.endObject();
        }
        try j.endArray();
        try j.key("gate");
        if (measured) |g| {
            try j.beginObject();
            try j.key("milestone");
            try j.string(g.gate.milestone);
            try j.key("items");
            try j.integer(@intCast(g.items));
            try j.key("undecided");
            try j.integer(@intCast(g.tbd));
            try j.key("baseline");
            try j.optional(g.baseline);
            try j.key("changed");
            try j.integer(@intCast(g.changed));
            try j.key("baseline_items");
            try j.integer(@intCast(g.baseline_items));
            try j.endObject();
        } else try j.optional(null);
        try j.key("open_bugs");
        if (if (known) |k| k.known else false) {
            try j.beginArray();
            for (open.items) |o| {
                try j.beginObject();
                try j.key("item");
                try j.string(o.id);
                try j.key("bugs");
                try j.beginArray();
                for (o.numbers) |n| try j.integer(@intCast(n));
                try j.endArray();
                try j.endObject();
            }
            try j.endArray();
        } else try j.optional(null);
        try j.endObject();
        return .{ .text = try j.finish() };
    }

    if (options.markdown) {
        var md: std.ArrayList(u8) = .empty;
        try md.appendSlice(arena, try markdown(arena, ws.name(), options.profile, expectations));
        if (summaries.len > 0) try md.appendSlice(arena, "\n| Results | Passed | Failed | Untested |\n| --- | ---: | ---: | ---: |\n");
        for (summaries) |s| try md.print(arena, "| {s} | {d} of {d} | {d} | {d} |\n", .{ s.label, s.passed, s.total, s.failed.len, s.untested.len });
        if (methods.len > 0) try md.appendSlice(arena, "\n| Verified by | Verified |\n| --- | ---: |\n");
        for (methods) |m| try md.print(arena, "| {s} | {d} of {d} |\n", .{ m.method, m.verified, m.total });
        for (summaries) |s| {
            if (s.failed.len == 0) continue;
            try md.print(arena, "\n<details>\n<summary>{d} failed in {s}</summary>\n\n", .{ s.failed.len, s.label });
            for (s.failed) |id| try md.print(arena, "- `{s}`\n", .{id});
            try md.appendSlice(arena, "\n</details>\n");
        }
        if (open.items.len > 0) {
            try md.print(arena, "\n<details>\n<summary>{d} item{s} with open bugs</summary>\n\n", .{ open.items.len, if (open.items.len == 1) "" else "s" });
            for (open.items) |o| try md.print(arena, "- `{s}`: {s}\n", .{ o.id, try numbers(arena, o.numbers) });
            try md.appendSlice(arena, "\n</details>\n");
        }
        if (measured) |g| try md.print(arena, "\n{s}", .{try gateText(arena, g, &ws.project)});
        return .{ .text = md.items };
    }

    var out: std.ArrayList(u8) = .empty;
    try out.print(arena, "Coverage of {s}", .{ws.name()});
    if (options.profile) |name| try out.print(arena, ", profile {s}", .{name});
    try out.appendSlice(arena, "\n");
    if (expectations.len == 0) {
        try out.appendSlice(arena, "\nNothing is expected: no link type and no citation set has 'expected = true'.\n");
    }
    for (expectations) |e| {
        const what = switch (e.kind) {
            .link => "links to",
            .citation => "citations of",
        };
        try out.print(arena, "\n{s} {s} {s} items: ", .{ e.name, what, e.item_type });
        try ratio(arena, &out, e.covered, e.total);
        if (e.waived.len > 0) try out.print(arena, ", {d} waived", .{e.waived.len});
        try out.append(arena, '\n');
        for (e.categories) |c| {
            if (c.total == 0) continue;
            try out.print(arena, "  {s}: ", .{c.name});
            try ratio(arena, &out, c.covered, c.total);
            try out.append(arena, '\n');
        }
        if (e.uncovered.len > 0) try out.appendSlice(arena, "  without:\n");
        for (e.uncovered) |id| try out.print(arena, "    {s}\n", .{id});
        if (e.waived.len > 0) try out.appendSlice(arena, "  waived:\n");
        for (e.waived) |id| try out.print(arena, "    {s}\n", .{id});
    }
    for (summaries) |s| {
        try out.print(arena, "\nresults ({s}): {d} of {d} passed, {d} failed, {d} untested\n", .{ s.label, s.passed, s.total, s.failed.len, s.untested.len });
        if (s.failed.len > 0) try out.appendSlice(arena, "  failed:\n");
        for (s.failed) |id| try out.print(arena, "    {s}\n", .{id});
        if (s.untested.len > 0) try out.appendSlice(arena, "  untested:\n");
        for (s.untested) |id| try out.print(arena, "    {s}\n", .{id});
    }
    if (methods.len > 0) try out.appendSlice(arena, "\nverified as their method requires:\n");
    for (methods) |m| {
        try out.print(arena, "  {s}: ", .{m.method});
        try ratio(arena, &out, m.verified, m.total);
        try out.append(arena, '\n');
        if (m.unverified.len > 0) try out.appendSlice(arena, "    not verified:\n");
        for (m.unverified) |id| try out.print(arena, "      {s}\n", .{id});
    }
    if (idx.unmatched.len > 0) try out.print(arena, "\n{d} {s} to no item:\n", .{ idx.unmatched.len, if (idx.unmatched.len == 1) "result that belongs" else "results that belong" });
    for (idx.unmatched) |i| {
        const r = results.all[i];
        try out.print(arena, "  {s}  ({s}, result {d})\n", .{ r.label(), r.source, r.index });
    }
    if (known) |k| {
        if (!k.known) {
            try out.print(arena, "\nopen bugs: not known ({s})\n", .{k.why orelse ""});
        } else {
            try out.print(arena, "\nitems with open bugs: {d}\n", .{open.items.len});
            for (open.items) |o| try out.print(arena, "    {s}  {s}\n", .{ o.id, try numbers(arena, o.numbers) });
        }
    }
    if (measured) |g| try out.print(arena, "\n{s}", .{try gateText(arena, g, &ws.project)});
    return .{ .text = out.items };
}

/// "#3, #9"
fn numbers(arena: std.mem.Allocator, list: []const u64) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (list, 0..) |n, i| try out.print(arena, "{s}#{d}", .{ if (i > 0) ", " else "", n });
    return out.items;
}

/// The numbers of the milestone's gate, a line each
fn gateText(arena: std.mem.Allocator, g: maturity.Measured, project: *const Project) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.print(arena, "gate at {s}:\n", .{g.gate.milestone});
    try out.print(arena, "  undecided ({s}): {d} of {d} ({d}%)", .{ try std.mem.join(arena, ", ", project.maturity.tbd), g.tbd, g.items, maturity.percent(g.tbd, g.items) });
    if (g.gate.tbd) |most| try out.print(arena, ", at most {d}%", .{most});
    try out.append(arena, '\n');
    if (g.gate.volatility) |under| {
        if (g.baseline) |b| {
            try out.print(arena, "  changed since baseline {s}: {d} of {d} ({d}%), under {d}%\n", .{ b, g.changed, g.baseline_items, maturity.percent(g.changed, g.baseline_items), under });
        } else try out.appendSlice(arena, "  changed since the last baseline: there is no baseline yet\n");
    }
    return out.items;
}

/// The coverage as Markdown, for a job summary or a pull request: one
/// table, then the items without, folded away
fn markdown(arena: std.mem.Allocator, name: []const u8, profile: ?[]const u8, expectations: []const coverage.Expectation) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.print(arena, "## Coverage of {s}", .{name});
    if (profile) |p| try out.print(arena, ", profile {s}", .{p});
    try out.appendSlice(arena, "\n\n");
    if (expectations.len == 0) {
        try out.appendSlice(arena, "Nothing is expected: no link type and no citation set has `expected = true`.\n");
        return out.items;
    }
    try out.appendSlice(arena, "| Expected | Of | Covered | |\n| --- | --- | ---: | ---: |\n");
    for (expectations) |e| {
        try out.print(arena, "| `{s}` {s} | `{s}` items | {d} of {d}{s} | {s} |\n", .{ e.name, kindName(e.kind, true), e.item_type, e.covered, e.total, try waivedNote(arena, e), try percent(arena, e.covered, e.total) });
        for (e.categories) |c| {
            if (c.total == 0) continue;
            try out.print(arena, "| | {s} | {d} of {d} | {s} |\n", .{ c.name, c.covered, c.total, try percent(arena, c.covered, c.total) });
        }
    }
    for (expectations) |e| {
        if (e.uncovered.len == 0) continue;
        try out.print(arena, "\n<details>\n<summary>{d} <code>{s}</code> item{s} without a <code>{s}</code> {s}</summary>\n\n", .{
            e.uncovered.len, e.item_type, if (e.uncovered.len == 1) "" else "s", e.name, kindName(e.kind, false),
        });
        for (e.uncovered) |id| try out.print(arena, "- `{s}`\n", .{id});
        try out.appendSlice(arena, "\n</details>\n");
    }
    return out.items;
}

fn kindName(kind: coverage.Expectation.Kind, plural: bool) []const u8 {
    return switch (kind) {
        .link => if (plural) "links" else "link",
        .citation => if (plural) "citations" else "citation",
    };
}

/// ", 5 waived"; nothing when none is
pub fn waivedNote(arena: std.mem.Allocator, e: coverage.Expectation) ![]const u8 {
    return if (e.waived.len == 0) "" else arena.print(", {d} waived", .{e.waived.len});
}

/// "80%"; nothing when there is nothing to cover
fn percent(arena: std.mem.Allocator, covered: usize, total: usize) ![]const u8 {
    return if (total == 0) "" else arena.print("{d}%", .{covered * 100 / total});
}

/// "12 of 15 (80%)"
fn ratio(arena: std.mem.Allocator, out: *std.ArrayList(u8), covered: usize, total: usize) !void {
    try out.print(arena, "{d} of {d}", .{ covered, total });
    if (total > 0) try out.print(arena, " ({d}%)", .{covered * 100 / total});
}
