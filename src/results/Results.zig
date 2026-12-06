//! Test results, and what they say of the items. They come from the
//! results files the project keeps (`[results] paths`) and the ones a
//! command is given (`--results FILE`). A result belongs to items:
//!
//! - by the file of its test (`file`): the items cited in that file;
//! - by an item it names (`item`), such as a procedure of a test plan run
//!   by a person: that item, and the items its links point to;
//! - by the items it names (`items`).
//!
//! Per implementation, an item passes when every result that belongs to it
//! passed, fails when one failed, and is untested when none belongs to it
//! or all were skipped.

// implements: DES-016
const std = @import("std");
const Io = std.Io;

const Graph = @import("../graph/Graph.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const Reviews = @import("../graph/Reviews.zig");
const Schema = @import("../schema/Schema.zig");
const files = @import("../files.zig");
const read = @import("read.zig");

const Results = @This();

all: []const Result = &.{},

pub const Outcome = enum { pass, fail, skip };

pub const Result = struct {
    /// the test's name
    name: ?[]const u8 = null,
    /// the file of the test, from the project's root
    file: ?[]const u8 = null,
    /// an item it is the result of: a procedure, say
    item: ?[]const u8 = null,
    /// items it names directly
    items: []const []const u8 = &.{},
    outcome: Outcome,
    /// "" when the result names none
    implementation: []const u8 = "",
    version: ?[]const u8 = null,
    note: ?[]const u8 = null,
    /// for a result a person recorded: who, when, at which commit
    by: ?[]const u8 = null,
    date: ?[]const u8 = null,
    commit: ?[]const u8 = null,
    /// "ID=fingerprint" of what it verified, when it was recorded
    fingerprints: []const []const u8 = &.{},
    /// the files that show it, from the project's root: a report, a log
    evidence: []const []const u8 = &.{},
    /// the item that has changed since, which makes it stale; a stale
    /// result belongs to no item
    stale: ?[]const u8 = null,
    /// the results file it is in, and its place there (1-based)
    source: []const u8,
    index: usize,

    /// The test's name, or its file, or what it is of, for a list
    pub fn label(self: *const Result) []const u8 {
        return self.name orelse self.file orelse self.item orelse "a result";
    }
};

pub const extensions = [_][]const u8{ ".toml", ".json", ".yaml", ".yml", ".xml", ".tap" };

/// The results files a command is given besides the project's own
/// (`--results`), and what produced those of their results that name
/// nothing (`--implementation`, `--implementation-version`): JUnit XML and
/// TAP have no place for it
pub const Given = struct {
    files: []const []const u8 = &.{},
    implementation: ?[]const u8 = null,
    version: ?[]const u8 = null,
};

/// The results of the project's results paths, and of the files `extra`
/// (paths from the current directory). Files that cannot be read, and
/// results that are not well formed, are reported.
pub fn load(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, graph: *const Graph, extra: Given, report: *Report) !Results {
    var out = try loadFiles(io, arena, root, project, extra, report);
    try out.markStale(arena, graph, &project.schema);
    return out;
}

fn loadFiles(io: Io, arena: std.mem.Allocator, root: Io.Dir, project: *const Project, extra: Given, report: *Report) !Results {
    var out: std.ArrayList(Result) = .empty;
    for (project.results) |path| {
        const found = if (read.formatOf(path) != null) &.{path} else files.list(io, arena, root, path, &extensions) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                try report.add(Project.config_file, 0, 0, "results: cannot read '{s}' ({s})", .{ path, @errorName(e) });
                continue;
            },
        };
        for (found) |file| try readFile(io, arena, root, file, .{}, &out, report);
    }
    for (extra.files) |file| try readFile(io, arena, Io.Dir.cwd(), file, extra, &out, report);
    return .{ .all = out.items };
}

fn readFile(io: Io, arena: std.mem.Allocator, dir: Io.Dir, file: []const u8, told: Given, out: *std.ArrayList(Result), report: *Report) !void {
    const format = read.formatOf(file) orelse return report.add(file, 0, 0, "a results file is .toml, .json, .yaml, .yml, .xml (JUnit) or .tap", .{});
    const text = dir.readFileAlloc(io, file, arena, .limited(1 << 26)) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return report.add(file, 0, 0, "cannot read the file ({s})", .{@errorName(e)}),
    };
    var why: []const u8 = "";
    const records = read.records(arena, format, text, &why) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return report.add(file, 0, 0, "{s}", .{why}),
    };
    for (records, 1..) |*r, n| {
        const given = r.get("result") orelse {
            try report.add(file, 0, 0, "result {d}: it says nothing of how it went ('result' = pass, fail or skip)", .{n});
            continue;
        };
        const outcome = std.meta.stringToEnum(Outcome, given) orelse {
            try report.add(file, 0, 0, "result {d}: '{s}' is not pass, fail or skip", .{ n, given });
            continue;
        };
        try out.append(arena, .{
            .name = r.get("test"),
            .file = r.get("file"),
            .item = r.get("item"),
            .items = r.list("items"),
            .fingerprints = r.list("fingerprints"),
            .evidence = r.list("evidence"),
            .by = r.get("by"),
            .date = r.get("date"),
            .commit = r.get("commit"),
            .outcome = outcome,
            // one that names nothing: what the command was told produced it
            .implementation = r.get("implementation") orelse told.implementation orelse "",
            .version = r.get("version") orelse if (r.get("implementation") == null) told.version else null,
            .note = r.get("note"),
            .source = file,
            .index = n,
        });
    }
}

/// Which results belong to which items
pub const Index = struct {
    /// by item ID: the results that belong to it, by their place in `all`
    by_item: std.array_hash_map.String(std.ArrayList(usize)) = .empty,
    /// the results that belong to no item
    unmatched: []const usize = &.{},
};

/// Marks the results whose recorded fingerprints no longer match what
/// they verified: what was checked has changed since
pub fn markStale(self: *Results, arena: std.mem.Allocator, graph: *const Graph, schema: *const Schema) !void {
    const all = try arena.dupe(Result, self.all);
    for (all) |*r| {
        for (r.fingerprints) |pair| {
            const eq = std.mem.findScalar(u8, pair, '=') orelse continue;
            const id = pair[0..eq];
            const current = try Reviews.targetMatches(arena, schema, graph, id, pair[eq + 1 ..]) orelse false;
            if (!current) {
                r.stale = id;
                break;
            }
        }
    }
    self.all = all;
}

pub fn index(self: *const Results, arena: std.mem.Allocator, graph: *const Graph, citations: *const Graph.Citations) !Index {
    var out: Index = .{};
    var unmatched: std.ArrayList(usize) = .empty;
    // the items cited in each file, so that a result finds its file's at once
    var by_file: std.StringHashMapUnmanaged(std.ArrayList([]const u8)) = .empty;
    for (citations.all) |c| {
        const entry = try by_file.getOrPut(arena, c.file);
        if (!entry.found_existing) entry.value_ptr.* = .empty;
        try entry.value_ptr.append(arena, c.target);
    }
    for (self.all, 0..) |r, i| {
        // what it verified has changed: it says nothing of the item now
        if (r.stale != null) continue;
        var targets: std.ArrayList([]const u8) = .empty;
        try targets.appendSlice(arena, r.items);
        if (r.item) |id| if (graph.find(id) orelse graph.formerly(id)) |item| {
            try targets.append(arena, item.id);
            for (item.links) |l| try targets.append(arena, l.target);
        };
        if (r.file) |file| if (by_file.get(file)) |cited| try targets.appendSlice(arena, cited.items);
        var matched = false;
        for (targets.items) |t| {
            const item = graph.find(t) orelse graph.formerly(t) orelse continue;
            const entry = try out.by_item.getOrPut(arena, item.id);
            if (!entry.found_existing) entry.value_ptr.* = .empty;
            if (std.mem.findScalar(usize, entry.value_ptr.items, i) == null) try entry.value_ptr.append(arena, i);
            matched = true;
        }
        if (!matched) try unmatched.append(arena, i);
    }
    out.unmatched = unmatched.items;
    return out;
}

pub const Verdict = enum { passed, failed, untested };

/// Which results a verdict is drawn from
pub const Which = enum {
    any,
    /// those of a test run
    runs,
    /// those a person recorded
    recorded,
};

/// What the results of `implementation` say of the item `id`
pub fn verdict(self: *const Results, idx: *const Index, id: []const u8, implementation: []const u8) Verdict {
    return self.verdictAmong(idx, id, implementation, .any);
}

/// Whether a later result a person recorded of the same thing, in the
/// same implementation, takes the place of result `i`: the latest wins
/// (#358). A skip takes no result's place.
fn superseded(self: *const Results, i: usize) bool {
    const r = self.all[i];
    if (r.by == null) return false;
    for (self.all, 0..) |other, j| {
        if (j == i or other.by == null or other.stale != null or other.outcome == .skip) continue;
        if (!std.mem.eql(u8, other.implementation, r.implementation)) continue;
        if (!std.mem.eql(u8, other.item orelse other.name orelse "", r.item orelse r.name orelse "")) continue;
        switch (std.mem.order(u8, other.date orelse "", r.date orelse "")) {
            .gt => return true,
            .eq => if (j > i) return true,
            .lt => {},
        }
    }
    return false;
}

/// The verdict of `id` from the results of one kind. Of the results a
/// person recorded of one thing, only the latest counts.
pub fn verdictAmong(self: *const Results, idx: *const Index, id: []const u8, implementation: []const u8, which: Which) Verdict {
    const list = idx.by_item.get(id) orelse return .untested;
    var passed = false;
    for (list.items) |i| {
        const r = self.all[i];
        if (!std.mem.eql(u8, r.implementation, implementation)) continue;
        switch (which) {
            .any => {},
            .runs => if (r.by != null) continue,
            .recorded => if (r.by == null) continue,
        }
        if (self.superseded(i)) continue;
        switch (r.outcome) {
            .fail => return .failed,
            .pass => passed = true,
            .skip => {},
        }
    }
    return if (passed) .passed else .untested;
}

/// The implementations the results name, in order; "" for results that
/// name none
pub fn implementations(self: *const Results, arena: std.mem.Allocator) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (self.all) |r| {
        for (out.items) |have| {
            if (std.mem.eql(u8, have, r.implementation)) break;
        } else try out.append(arena, r.implementation);
    }
    std.mem.sort([]const u8, out.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lt);
    return out.items;
}

/// "cesium0 0.3.1", or "results that name no implementation"
pub fn implementationName(self: *const Results, arena: std.mem.Allocator, implementation: []const u8) ![]const u8 {
    if (implementation.len == 0) return "results that name no implementation";
    for (self.all) |r| {
        if (!std.mem.eql(u8, r.implementation, implementation)) continue;
        if (r.version) |v| return arena.print("{s} {s}", .{ implementation, v });
    }
    return implementation;
}

test {
    _ = read;
    _ = @import("_test/formats.zig");
    _ = @import("_test/results.zig");
}
