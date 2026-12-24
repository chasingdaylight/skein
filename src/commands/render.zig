//! `skein render`: the project's documents and item files as Markdown
//! for a site generator, written to a directory under their own paths,
//! or, with `--format html`, the static site itself (render/site.zig).
//! With `--editions`, each baseline is rendered too, under
//! `editions/NAME/`, with a page that lists them, so that readers can pick
//! the edition that matches a release.

// implements: DES-008
const std = @import("std");
const Io = std.Io;

const cli = @import("../cli.zig");
const Workspace = @import("Workspace.zig");
const context = @import("../render/context.zig");
const files = @import("../files.zig");
const Report = @import("../Report.zig");
const sources = @import("../sources.zig");
const history = @import("../history.zig");
const markdown = @import("../render/markdown.zig");
const order = @import("../render/order.zig");
const site = @import("../render/site.zig");
const tj_report = @import("../render/tj_report/report.zig");
const edit_mode = @import("../render/edit_mode.zig");
const xml = @import("../xml.zig");
const Results = @import("../results/Results.zig");

pub fn run(arena: std.mem.Allocator, io: Io, options: cli.Render) !Workspace.Outcome {
    // a module that cannot be used is refused before anything is written
    const wasm: ?[]const u8 = if (options.wasm) |path| switch (try edit_mode.read(arena, io, path)) {
        .ok => |bytes| bytes,
        .failed => |why| return .{ .text = try arena.print("skein: {s}\n", .{why}), .status = .misuse },
    } else null;
    var ws = switch (try Workspace.open(arena, io, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    const current = try renderInto(arena, io, &ws, options, options.out, wasm);
    if (!options.editions or current.status != .ok) return current;
    return editions(arena, io, &ws, options, current.text);
}

/// The project of `ws`, rendered to `out_path`; with the edit mode where
/// `wasm_module` is skein for WebAssembly
fn renderInto(arena: std.mem.Allocator, io: Io, ws: *Workspace, options: cli.Render, out_path: []const u8, wasm_module: ?[]const u8) !Workspace.Outcome {
    const ctx = switch (try prepare(arena, io, ws, options.profile, options.results)) {
        .ok => |c| c,
        .failed => |outcome| return outcome,
    };
    // the files left out, each said after what was rendered (#451)
    const warned = ws.report.warnings.items.len;
    var outcome = try renderWith(arena, io, ws, ctx, options, out_path, wasm_module);
    if (ws.report.warnings.items.len > warned) {
        var left_out: Report = .{ .arena = arena };
        try left_out.warnings.appendSlice(arena, ws.report.warnings.items[warned..]);
        outcome.text = try std.mem.concat(arena, u8, &.{ outcome.text, try left_out.render(arena) });
    }
    return outcome;
}

fn renderWith(arena: std.mem.Allocator, io: Io, ws: *Workspace, ctx: markdown.Context, options: cli.Render, out_path: []const u8, wasm_module: ?[]const u8) !Workspace.Outcome {
    var out = Io.Dir.cwd().createDirPathOpen(io, out_path, .{}) catch |e| return .{
        .text = try arena.print("skein: cannot make the directory '{s}' ({s})\n", .{ out_path, @errorName(e) }),
        .status = .misuse,
    };
    defer out.close(io);

    if (options.format == .document) {
        const written = try site.documents(arena, io, ws, ctx, out, options.controlled);
        return .{ .text = try arena.print("skein: {d} document{s} rendered to {s}\n", .{ written, if (written == 1) "" else "s", out_path }) };
    }
    if (options.format == .html) {
        const pages = try site.build(arena, io, ws, ctx, .{ .dir = out });
        const said = try arena.print("skein: {d} page{s} rendered to {s}\n", .{ pages, if (pages == 1) "" else "s", out_path });
        const wasm = wasm_module orelse return .{ .text = said };
        const html = try files.list(arena, io, out, ".", &.{".html"});
        return switch (try edit_mode.write(arena, io, ws, out, wasm, html)) {
            .ok => |c| .{ .text = try arena.print("{s}skein: the pages edit {d} file{s} ({s}, in _skein/files.json), with skein for WebAssembly\n", .{ said, c.count, if (c.count == 1) "" else "s", try sizeOf(arena, c.bytes) }) },
            .failed => |why| .{ .text = try arena.print("skein: {s}\n", .{why}), .status = .misuse },
        };
    }

    var count: usize = 0;
    for (ws.project.sources, 0..) |source, i| {
        // zwanzig-disable-next-line swallowed-error -- a source that cannot be read was reported when the items were
        const listed = sources.filesOf(arena, io, ws.root, &ws.project, i) catch continue;
        const paths = if (source.order_by) |attribute| try order.sortFiles(arena, &ws.graph, listed, attribute) else listed;
        for (paths) |file| {
            if (source.kind == .items and !markdown.fileIncluded(ctx, file)) continue;
            const text = try sources.readOrWarn(arena, io, ws.root, &ws.project, file, .limited(1 << 26), &ws.report, "it is not rendered") orelse continue;
            const rendered = switch (source.kind) {
                .documents => try markdown.document(ctx, file, text),
                .items => try markdown.itemFile(ctx, file, text),
            };
            if (std.Io.Dir.path.dirnamePosix(file)) |parent| try out.createDirPath(io, parent);
            try out.writeFile(io, .{ .sub_path = file, .data = rendered });
            count += 1;
        }
    }
    // the plan's TaskJuggler reports (#482)
    const before: tj_report.FromDir = .{ .io = io, .dir = out, .arena = arena };
    for (try tj_report.outputs(arena, &ws.graph, ctx.planning, before.earlier())) |o| {
        if (std.Io.Dir.path.dirnamePosix(o.path)) |parent| try out.createDirPath(io, parent);
        try out.writeFile(io, .{ .sub_path = o.path, .data = o.text });
        count += 1;
    }
    return .{
        .text = try arena.print("skein: {d} file{s} rendered to {s}\n", .{ count, if (count == 1) "" else "s", out_path }),
    };
}

/// A size for people: bytes, KB or MB
fn sizeOf(arena: std.mem.Allocator, bytes: usize) ![]const u8 {
    if (bytes < 1024) return arena.print("{d} bytes", .{bytes});
    if (bytes < 1024 * 1024) return arena.print("{d:.1} KB", .{@as(f64, @floatFromInt(bytes)) / 1024});
    return arena.print("{d:.1} MB", .{@as(f64, @floatFromInt(bytes)) / (1024 * 1024)});
}

/// What the pages of `ws` are rendered with: the profile named, the
/// results; or why they cannot be
pub fn prepare(arena: std.mem.Allocator, io: Io, ws: *Workspace, profile_name: ?[]const u8, results: Results.Given) !union(enum) { ok: markdown.Context, failed: Workspace.Outcome } {
    // what is wrong with the items is for `check`; the schema must be sound
    if (!ws.items_read) return .{ .failed = try ws.problems() };
    const profile = if (profile_name) |name| ws.project.schema.profile(name) orelse return .{ .failed = .{
        .text = try arena.print("skein: there is no profile '{s}'\n", .{name}),
        .status = .misuse,
    } } else null;
    // results that cannot be read are the command's to report
    const before = ws.report.problems.items.len;
    const ctx = try context.build(arena, io, ws, .{ .profile = profile, .results = results, .offline = ws.common.offline });
    if (ws.report.problems.items.len > before) return .{ .failed = try ws.problems() };
    return .{ .ok = ctx };
}

/// Each baseline, rendered from its snapshot under `editions/NAME/`, and
/// the page that lists them; results are of the files now, so an edition
/// has none, and it is not edited, so it has no edit mode
fn editions(arena: std.mem.Allocator, io: Io, ws: *Workspace, options: cli.Render, current: []const u8) !Workspace.Outcome {
    var text: std.ArrayList(u8) = .empty;
    try text.appendSlice(arena, current);
    const list = try history.baselines(arena, io, ws.root);
    var rendered: std.ArrayList(history.Baseline) = .empty;
    for (list) |b| {
        var snap = history.snapshot(arena, io, ws.root, b.name) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                try text.print(arena, "skein: edition {s}: could not take it out of git ({t})\n", .{ b.name, e });
                continue;
            },
        };
        defer snap.deinit();
        var old = switch (try Workspace.open(arena, io, .{ .root = snap.path, .offline = true, .baseline = b.name })) {
            .ok => |w| w,
            .failed => |outcome| {
                try text.print(arena, "skein: edition {s} cannot be rendered:\n{s}", .{ b.name, outcome.text });
                continue;
            },
        };
        defer old.close();
        var o = options;
        o.results = .{};
        const sub = try Io.Dir.path.join(arena, &.{ options.out, "editions", b.name });
        // an edition is a baseline as it was: read only, no edit mode
        const r = try renderInto(arena, io, &old, o, sub, null);
        if (r.status != .ok) {
            try text.print(arena, "skein: edition {s} cannot be rendered:\n{s}", .{ b.name, r.text });
            continue;
        }
        try text.appendSlice(arena, r.text);
        try rendered.append(arena, b);
    }
    const page = try indexPage(arena, ws.name(), options.format, rendered.items);
    const index_path = try Io.Dir.path.join(arena, &.{ options.out, "editions", if (options.format == .markdown) "index.md" else "index.html" });
    if (Io.Dir.path.dirname(index_path)) |parent| try Io.Dir.cwd().createDirPath(io, parent);
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = index_path, .data = page });
    try text.print(arena, "skein: {d} edition{s} listed in {s}\n", .{ rendered.items.len, if (rendered.items.len == 1) "" else "s", index_path });
    return .{ .text = text.items };
}

/// The page that lists the editions, newest first, after the files as
/// they are now
fn indexPage(arena: std.mem.Allocator, project: []const u8, format: cli.Render.Format, list: []const history.Baseline) ![]const u8 {
    var buf: Io.Writer.Allocating = .init(arena);
    const w = &buf.writer;
    if (format == .markdown) {
        try w.print("# Editions of {s}\n\n- [Current](../): the files as they are now\n", .{project});
        var i = list.len;
        while (i > 0) : (i -= 1) try w.print("- [{s}]({s}/): baseline of {s}\n", .{ list[i - 1].name, list[i - 1].name, list[i - 1].date });
        return buf.written();
    }
    const entry = if (format == .html) "index.html" else "";
    try w.writeAll("<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n<title>Editions of ");
    try xml.escape(w, project);
    try w.writeAll("</title>\n</head>\n<body>\n<h1>Editions of ");
    try xml.escape(w, project);
    try w.print("</h1>\n<ul>\n<li><a href=\"../{s}\">Current</a>: the files as they are now</li>\n", .{entry});
    var i = list.len;
    while (i > 0) : (i -= 1) {
        try w.writeAll("<li><a href=\"");
        try xml.escape(w, list[i - 1].name);
        try w.print("/{s}\">", .{entry});
        try xml.escape(w, list[i - 1].name);
        try w.print("</a>: baseline of {s}</li>\n", .{list[i - 1].date});
    }
    try w.writeAll("</ul>\n</body>\n</html>\n");
    return buf.written();
}

test {
    _ = @import("_test/render.zig");
}
