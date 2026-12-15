//! `skein __complete` and `skein completion SHELL` (cli.completion): the
//! candidates for the last word of a command line, and the scripts that ask
//! for them. The project is read without its other repositories, so that
//! completing runs no git and reaches no network.

const std = @import("std");
const Io = std.Io;

const cli = @import("../cli.zig");
const complete = @import("../cli/complete.zig");
const Graph = @import("../graph/Graph.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const stdio = @import("../stdio.zig");
const Template = @import("../template/Template.zig");
const Workspace = @import("Workspace.zig");

/// The script of each shell, which `skein completion SHELL` writes
pub fn script(shell: cli.Shell) Workspace.Outcome {
    return .{ .text = switch (shell) {
        .bash => @embedFile("../cli/completion/skein.bash"),
        .zsh => @embedFile("../cli/completion/skein.zsh"),
        .fish => @embedFile("../cli/completion/skein.fish"),
        .powershell => @embedFile("../cli/completion/skein.ps1"),
    } };
}

/// The candidates for the words on standard input
pub fn fromStdin(arena: std.mem.Allocator, io: Io) std.mem.Allocator.Error!Workspace.Outcome {
    var buf: [4096]u8 = undefined;
    var reader = stdio.stdin().readerStreaming(io, &buf);
    // zwanzig-disable-next-line swallowed-error -- standard input that cannot be read completes nothing
    const input = reader.interface.allocRemaining(arena, .limited(1 << 20)) catch "";
    return run(arena, io, try wordsOf(arena, input));
}

/// The words of `input`, one a line (CR LF or LF), the last maybe empty;
/// Windows PowerShell starts what it pipes with a byte order mark
pub fn wordsOf(arena: std.mem.Allocator, input: []const u8) std.mem.Allocator.Error![]const []const u8 {
    var text = input;
    if (std.mem.startsWith(u8, text, "\xEF\xBB\xBF")) text = text[3..];
    if (std.mem.endsWith(u8, text, "\n")) text = text[0 .. text.len - 1];
    var out: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| try out.append(arena, std.mem.trimEnd(u8, line, "\r"));
    return out.items;
}

/// The candidates for the last of `line`, one a line; `:files` when the
/// shell is to complete a path itself. Never fails: a project that cannot
/// be read has no names to offer.
pub fn run(arena: std.mem.Allocator, io: Io, line: []const []const u8) std.mem.Allocator.Error!Workspace.Outcome {
    const plan = try complete.plan(arena, line);
    if (plan.need == .files) return .{ .text = ":files\n" };
    const candidates = switch (plan.need) {
        .none => plan.words,
        .templates => try Template.names(arena),
        .files => unreachable,
        // zwanzig-disable-next-line swallowed-error -- a completion offers nothing where it cannot list
        else => namesIn(arena, io, rootOf(line), plan.need) catch &.{},
    };
    const current = if (line.len > 0) line[line.len - 1] else "";
    var out: std.ArrayList(u8) = .empty;
    for (try complete.matching(arena, candidates, current)) |c| try out.print(arena, "{s}\n", .{c});
    return .{ .text = out.items };
}

/// The project's names of a kind: item IDs, item types, link types, profiles
fn namesIn(arena: std.mem.Allocator, io: Io, from: []const u8, need: complete.Need) ![]const []const u8 {
    const root_path = try Project.findRoot(arena, io, from) orelse return &.{};
    var root = try Io.Dir.cwd().openDir(io, root_path, .{});
    defer root.close(io);
    var report: Report = .{ .arena = arena };
    var project = try Project.load(arena, io, root, &report);
    var out: std.ArrayList([]const u8) = .empty;
    switch (need) {
        .item_types => for (project.schema.types) |t| try out.append(arena, t.name),
        .link_types => for (project.schema.links) |l| try out.append(arena, l.name),
        .profiles => for (project.schema.profiles) |p| try out.append(arena, p.name),
        .items => {
            if (!report.ok()) return &.{};
            const graph = try Graph.load(arena, io, root, &project, &report);
            for (graph.items) |item| try out.append(arena, item.id);
        },
        .none, .files, .templates => {},
    }
    return out.items;
}

/// The directory `--root` names among `line`, or here
fn rootOf(line: []const []const u8) []const u8 {
    if (line.len < 2) return ".";
    for (line[0 .. line.len - 2], line[1 .. line.len - 1]) |word, next| {
        if (std.mem.eql(u8, word, "--root")) return next;
    }
    return ".";
}
