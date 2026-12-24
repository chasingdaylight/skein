//! A project's bugs: the issues of its forge that carry one of its bug labels
//! (`[forge] bug_labels`, `bug` by default), open and closed, each traced to
//! the items it says it is against (`bug_text.zig`). The forge is asked unless
//! `--offline`; what it last said is kept in the cache under the git
//! directory, and used, or else the mirror's, when it cannot be reached.

const std = @import("std");
const Io = std.Io;
const sysinfo = @import("builtin");

const Forge = @import("Forge.zig");
const Graph = @import("../graph/Graph.zig");
const Mirror = @import("Mirror.zig");
const Network = @import("../network/Network.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const bug_text = @import("bug_text.zig");
const github = @import("github.zig");
const history = @import("../history.zig");
const mirror_fetch = @import("mirror_fetch.zig");

pub const Bug = struct {
    number: u64,
    title: []const u8,
    open: bool,
    labels: []const []const u8 = &.{},
    body: []const u8 = "",

    /// Its level, `3` of the label `severity: 3`; null without one
    pub fn severity(self: Bug) ?[]const u8 {
        for (self.labels) |l| {
            if (l.len > "severity:".len and std.ascii.startsWithIgnoreCase(l, "severity:")) return std.mem.trim(u8, l["severity:".len..], " ");
        }
        return null;
    }
};

pub const Fetched = union(enum) {
    bugs: []const Bug,
    /// why the forge could not be read
    failed: []const u8,
};

/// How the bugs are read from the forge; tests have none unless they say so
pub var fetch: *const fn (std.mem.Allocator, Io, *const Forge) anyerror!Fetched = if (sysinfo.is_test) noBugs else fromForge;

fn noBugs(_: std.mem.Allocator, _: Io, _: *const Forge) anyerror!Fetched {
    return .{ .bugs = &.{} };
}

/// A bug and what it is against
pub const Traced = struct {
    bug: Bug,
    trace: bug_text.Trace,
    /// its page on the forge
    url: []const u8,

    /// "open, severity 3" or "closed"
    pub fn state(self: Traced, arena: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
        const open = if (self.bug.open) "open" else "closed";
        const level = self.bug.severity() orelse return open;
        return arena.print("{s}, severity {s}", .{ open, level });
    }
};

pub const Bugs = struct {
    all: []const Traced = &.{},
    /// whether the forge, the cache or the mirror said what the bugs are
    known: bool = true,
    /// why the forge's own answer is not what they are; null when it is
    why: ?[]const u8 = null,

    /// The bugs against the item `id`, through the IDs they name, a former ID included
    pub fn against(self: *const Bugs, arena: std.mem.Allocator, graph: *const Graph, id: []const u8) std.mem.Allocator.Error![]const Traced {
        var out: std.ArrayList(Traced) = .empty;
        for (self.all) |t| {
            for (t.trace.ids) |named| {
                const item = graph.find(named) orelse graph.formerly(named) orelse continue;
                if (std.mem.eql(u8, item.id, id)) {
                    try out.append(arena, t);
                    break;
                }
            }
        }
        return out.items;
    }
};

/// An item with open bugs, and their numbers
pub const Open = struct { id: []const u8, numbers: []const u64 };

/// The items with open bugs against them, in the graph's order
pub fn openByItem(self: *const Bugs, arena: std.mem.Allocator, graph: *const Graph) std.mem.Allocator.Error![]const Open {
    var by: std.StringHashMapUnmanaged(std.ArrayList(u64)) = .empty;
    for (self.all) |t| {
        if (!t.bug.open) continue;
        for (t.trace.ids) |named| {
            const item = graph.find(named) orelse graph.formerly(named) orelse continue;
            const entry = try by.getOrPut(arena, item.id);
            if (!entry.found_existing) entry.value_ptr.* = .empty;
            const list = entry.value_ptr;
            if (list.items.len == 0 or list.items[list.items.len - 1] != t.bug.number) try list.append(arena, t.bug.number);
        }
    }
    var out: std.ArrayList(Open) = .empty;
    for (graph.items) |*item| {
        if (by.get(item.id)) |list| try out.append(arena, .{ .id = item.id, .numbers = list.items });
    }
    return out.items;
}

/// Whether `id`, which a bug names, is an item of the project or of a repository it names
pub fn resolves(graph: *const Graph, id: []const u8) bool {
    if (graph.find(id) != null or graph.formerly(id) != null) return true;
    if (Network.split(id) == null) return false;
    const others = graph.others orelse return false;
    return others.resolve(id) == .item;
}

/// What `skein check` holds the bugs to: each ID a bug names is an item;
/// bugs that nothing can say are a warning
pub fn check(arena: std.mem.Allocator, io: Io, root: Io.Dir, named: ?Forge, graph: *const Graph, offline: bool, report: *Report) !void {
    const b = try read(arena, io, root, named, offline) orelse return;
    if (!b.known) return report.warn(Project.config_file, 0, 0, "forge: the bugs are not traced to the requirements: {s}", .{b.why orelse ""});
    for (b.all) |t| for (t.trace.ids) |id| {
        if (!resolves(graph, id)) try report.add(t.url, 0, 0, "bug #{d} names '{s}', and there is no such item", .{ t.bug.number, id });
    };
}

/// The bugs of the project under `root`, whose forge is `named`; null when it
/// names no forge or no bug label
pub fn read(arena: std.mem.Allocator, io: Io, root: Io.Dir, named: ?Forge, offline: bool) !?Bugs {
    const forge = named orelse return null;
    if (forge.bug_labels.len == 0) return null;
    const git_dir: ?[]const u8 = history.gitDir(arena, io, root) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => null,
    };
    var why: []const u8 = "offline, and neither the cache nor a mirror has them";
    if (!offline) {
        const got = fetch(arena, io, &forge) catch |e| Fetched{ .failed = try arena.print("the forge could not be asked ({t})", .{e}) };
        switch (got) {
            .bugs => |list| {
                if (git_dir) |d| try putCache(arena, io, d, &forge, list);
                return try traced(arena, &forge, list, .{});
            },
            .failed => |reason| why = reason,
        }
    }
    if (git_dir) |d| if (try getCache(arena, io, d, &forge)) |list| return try traced(arena, &forge, list, .{ .why = why });
    if (try fromMirror(arena, io, root, &forge)) |list| return try traced(arena, &forge, list, .{ .why = why });
    return .{ .known = false, .why = why };
}

fn traced(arena: std.mem.Allocator, forge: *const Forge, list: []const Bug, base: Bugs) !Bugs {
    var out: std.ArrayList(Traced) = .empty;
    for (list) |b| {
        if (!labeled(forge, b)) continue;
        try out.append(arena, .{ .bug = b, .trace = try bug_text.parse(arena, b.body), .url = try forge.page(arena, .{ .repository = forge.repository, .number = b.number }) });
    }
    var bugs = base;
    bugs.all = out.items;
    return bugs;
}

fn labeled(forge: *const Forge, b: Bug) bool {
    for (b.labels) |l| for (forge.bug_labels) |want| if (std.mem.eql(u8, l, want)) return true;
    return false;
}

/// The issues with a bug label, read from the forge's REST API
pub fn fromForge(arena: std.mem.Allocator, io: Io, forge: *const Forge) !Fetched {
    const lab = forge.kind == .gitlab;
    const base = try mirror_fetch.baseOf(arena, forge);
    var by: std.array_hash_map.Auto(u64, Bug) = .empty;
    for (forge.bug_labels) |label| {
        var failed: []const u8 = "";
        const path = try arena.print("{s}/issues?state=all&labels={s}{s}", .{ base, try encoded(arena, label), if (forge.kind == .forgejo) "&type=issues" else "" });
        const raw = try mirror_fetch.pages(arena, io, forge, path, &failed);
        if (failed.len > 0) return .{ .failed = failed };
        for (raw) |v| {
            if (v != .object) continue;
            // GitHub's issues include its pull requests; Forgejo says `"pull_request": null`
            if (!lab) if (v.object.get("pull_request")) |p| if (p != .null) continue;
            // GitLab's requirements and test cases are no issues (#407)
            if (lab and github.otherOf(v) != null) continue;
            const i = try mirror_fetch.issueOf(arena, v, false, lab);
            try by.put(arena, i.number, .{ .number = i.number, .title = i.title, .open = i.open, .labels = i.labels, .body = i.body });
        }
    }
    const list = try arena.dupe(Bug, by.values());
    std.mem.sort(Bug, list, {}, byNumber);
    return .{ .bugs = list };
}

fn byNumber(_: void, a: Bug, b: Bug) bool {
    return a.number < b.number;
}

/// `label` as a query's value: `severity%3A%203` of `severity: 3`
fn encoded(arena: std.mem.Allocator, label: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (label) |c| {
        if (std.ascii.isAlphanumeric(c) or c == '-' or c == '.' or c == '_' or c == '~') try out.append(arena, c) else try out.print(arena, "%{X:0>2}", .{c});
    }
    return out.items;
}

/// The bugs of the mirror, when it is of this forge's repository
fn fromMirror(arena: std.mem.Allocator, io: Io, root: Io.Dir, forge: *const Forge) !?[]const Bug {
    const data = try Mirror.load(arena, io, root) orelse return null;
    if (!std.mem.eql(u8, data.repository, forge.repository)) return null;
    var out: std.ArrayList(Bug) = .empty;
    for (data.issues) |i| {
        if (!i.pull) try out.append(arena, .{ .number = i.number, .title = i.title, .open = i.open, .labels = i.labels, .body = i.body });
    }
    return out.items;
}

fn cachePath(arena: std.mem.Allocator, git_dir: []const u8, forge: *const Forge) ![]const u8 {
    return Io.Dir.path.join(arena, &.{ git_dir, "skein", "forge", forge.host(), forge.repository, "bugs.json" });
}

/// Keeps what the forge said; a cache that cannot be written is done without
fn putCache(arena: std.mem.Allocator, io: Io, git_dir: []const u8, forge: *const Forge, list: []const Bug) !void {
    const p = try cachePath(arena, git_dir, forge);
    const text = try arena.print("{f}\n", .{std.json.fmt(list, .{})});
    if (Io.Dir.path.dirname(p)) |d| Io.Dir.cwd().createDirPath(io, d) catch return;
    Io.Dir.cwd().writeFile(io, .{ .sub_path = p, .data = text }) catch return;
}

/// What the cache holds; null when it holds nothing it can read
fn getCache(arena: std.mem.Allocator, io: Io, git_dir: []const u8, forge: *const Forge) !?[]const Bug {
    const p = try cachePath(arena, git_dir, forge);
    const text = Io.Dir.cwd().readFileAlloc(io, p, arena, .limited(1 << 26)) catch return null;
    // zwanzig-disable-next-line swallowed-error -- a cache that cannot be read is none
    return std.json.parseFromSliceLeaky([]const Bug, arena, text, .{ .ignore_unknown_fields = true }) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => null,
    };
}

test {
    _ = @import("_test/bugs.zig");
    _ = @import("_test/bugs_shown.zig");
}
