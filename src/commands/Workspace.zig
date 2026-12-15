//! What every command that works on a project starts with: the project's
//! root, its configuration and schema, and its items.

const std = @import("std");
const Io = std.Io;

const cli = @import("../cli.zig");
const Graph = @import("../graph/Graph.zig");
const Network = @import("../network/Network.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");

const Workspace = @This();

/// What a command gives back: text for standard output and exit status
/// 0, or text for standard error and a status that says what kind of
/// failure it was.
pub const Outcome = struct {
    text: []const u8,
    status: Status = .ok,
    /// whether the text goes to standard output whatever the status: what
    /// a CI system reads there (annotations, a report)
    to_stdout: bool = false,

    pub const Status = enum(u8) {
        ok = 0,
        /// the project has problems
        problems = 1,
        /// the command was not used as it must be
        misuse = 2,
    };
};

io: Io,
arena: std.mem.Allocator,
root: Io.Dir,
root_path: []const u8,
project: Project,
graph: Graph,
citations: Graph.Citations = .{},
/// the options the command was given
common: cli.Common = .{},
/// the other repositories, in the state the command asks for
network: Network = .{},
/// whether the configuration and schema were sound, so the items were read
items_read: bool = false,
report: Report,

pub const Opened = union(enum) {
    ok: Workspace,
    /// there is no project to open; say this and stop
    failed: Outcome,
};

/// Finds the project from `common.root` and reads its configuration,
/// schema and items. Their problems are in the workspace's report; the
/// items are read only when the configuration and schema have none.
pub fn open(io: Io, arena: std.mem.Allocator, common: cli.Common) !Opened {
    const found = Project.findRoot(arena, io, common.root) catch |e| return .{ .failed = .{
        .text = try arena.print("skein: cannot look for a project from '{s}' ({s})\n", .{ common.root, @errorName(e) }),
        .status = .misuse,
    } };
    const root_path = found orelse return .{ .failed = .{
        .text = try arena.print("skein: no project here: no '{s}' directory in '{s}' or above it\n", .{ Project.dir_name, common.root }),
        .status = .misuse,
    } };
    var self: Workspace = .{
        .io = io,
        .arena = arena,
        .root = try Io.Dir.cwd().openDir(io, root_path, .{}),
        .root_path = root_path,
        .project = undefined,
        .graph = .{},
        .report = .{ .arena = arena },
        .common = common,
    };
    self.project = try Project.load(arena, io, self.root, &self.report);
    self.project.unsaved = common.unsaved;
    self.project.baseline = common.baseline;
    self.project.scenario = common.scenario;
    // items are read against the schema: a broken one would only add noise
    if (self.report.ok()) {
        self.items_read = true;
        self.graph = try Graph.load(arena, io, self.root, &self.project, &self.report);
        if (self.graph.plan) |*plan| plan.settle(&self.project);
        self.citations = try Graph.Citations.load(arena, io, self.root, &self.project, &self.report);
        self.network = try Network.load(io, arena, self.root, root_path, &self.project, .{ .state = common.state, .offline = common.offline }, &self.report);
        // the workspace is returned by value: the graph points at a copy that stays put
        const others = try arena.create(Network);
        others.* = self.network;
        self.graph.others = others;
        if (common.scenario) |id| if (try self.scenarioProblem(id)) |text| return .{ .failed = .{ .text = text, .status = .misuse } };
    }
    return .{ .ok = self };
}

/// Why the plan cannot be read as the scenario `id`; null when it can
fn scenarioProblem(self: *Workspace, id: []const u8) !?[]const u8 {
    const plan = if (self.graph.plan) |*p| p else return try self.arena.print("skein: --scenario: the project's plan is not in TaskJuggler's language ([schedule] file), which has the scenarios\n", .{});
    const s = plan.scenario(id) orelse {
        var ids: std.ArrayList([]const u8) = .empty;
        for (plan.scenarios) |x| try ids.append(self.arena, x.id);
        return try self.arena.print("skein: --scenario: the plan has no scenario '{s}'; it has {s}\n", .{ id, try std.mem.join(self.arena, ", ", ids.items) });
    };
    if (!s.active) return try self.arena.print("skein: --scenario: the scenario '{s}' is not active, so it is not scheduled\n", .{id});
    return null;
}

pub fn close(self: *Workspace) void {
    self.root.close(self.io);
}

/// The project's name, for messages
pub fn name(self: *const Workspace) []const u8 {
    return if (self.project.name.len > 0) self.project.name else self.root_path;
}

/// The problems found so far, as a command's outcome
pub fn problems(self: *Workspace) !Outcome {
    const text = try self.report.render(self.arena);
    const n = self.report.problems.items.len;
    return .{
        .text = try self.arena.print("{s}skein: {d} problem{s}{s}\n", .{ text, n, if (n == 1) "" else "s", try self.warningCount() }),
        .status = .problems,
    };
}

/// ", 2 warnings", or nothing when there are none
pub fn warningCount(self: *const Workspace) ![]const u8 {
    const w = self.report.warnings.items.len;
    if (w == 0) return "";
    return self.arena.print(", {d} warning{s}", .{ w, if (w == 1) "" else "s" });
}
