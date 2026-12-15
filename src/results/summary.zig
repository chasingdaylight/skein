//! What the results say of the project, per implementation: of the items
//! tests are expected of, how many passed, failed, or are untested.

const std = @import("std");

const Graph = @import("../graph/Graph.zig");
const Project = @import("../Project.zig");
const Results = @import("Results.zig");
const Schema = @import("../schema/Schema.zig");
const coverage = @import("../graph/coverage.zig");

pub const Summary = struct {
    implementation: []const u8,
    /// "cesium0 0.3.1"
    label: []const u8,
    total: usize = 0,
    passed: usize = 0,
    failed: []const []const u8 = &.{},
    untested: []const []const u8 = &.{},
};

/// How many of the items that name one verification method are verified
pub const ByMethod = struct {
    method: []const u8,
    total: usize = 0,
    verified: usize = 0,
    unverified: []const []const u8 = &.{},
};

/// Of the items that name a verification method, how many are verified as
/// their method requires: `test` by a passing result of a test run, in any
/// implementation (a result recorded by hand does not count); any other
/// method (analysis, inspection, demonstration) by the latest results a
/// person recorded that are not stale, one passing and none failing. In
/// the order the methods are first named.
pub fn byMethod(arena: std.mem.Allocator, results: *const Results, idx: *const Results.Index, project: *const Project, graph: *const Graph, profile: ?*const Schema.Profile) ![]const ByMethod {
    var out: std.ArrayList(ByMethod) = .empty;
    var unverified: std.ArrayList(std.ArrayList([]const u8)) = .empty;
    const implementations = try results.implementations(arena);
    for (graph.items) |*item| {
        const method = item.verification orelse continue;
        const item_type = project.schema.itemType(item.type_name) orelse continue;
        if (item.isTombstone(item_type)) continue;
        if (profile) |p| if (!coverage.inProfile(p, &project.schema, graph, item)) continue;
        const at = for (out.items, 0..) |m, i| {
            if (std.mem.eql(u8, m.method, method)) break i;
        } else blk: {
            try out.append(arena, .{ .method = method });
            try unverified.append(arena, .empty);
            break :blk out.items.len - 1;
        };
        out.items[at].total += 1;
        const verified = if (std.mem.eql(u8, method, "test")) for (implementations) |impl| {
            if (results.verdictAmong(idx, item.id, impl, .runs) == .passed) break true;
        } else false else recorded(results, idx, implementations, item.id);
        if (verified) out.items[at].verified += 1 else try unverified.items[at].append(arena, item.id);
    }
    for (out.items, unverified.items) |*m, list| m.unverified = list.items;
    return out.items;
}

/// Whether the results a person recorded of `id` verify it: the latest of
/// each thing recorded, of which one passed and none failed
fn recorded(results: *const Results, idx: *const Results.Index, implementations: []const []const u8, id: []const u8) bool {
    var passed = false;
    for (implementations) |impl| switch (results.verdictAmong(idx, id, impl, .recorded)) {
        .failed => return false,
        .passed => passed = true,
        .untested => {},
    };
    return passed;
}

/// One summary per implementation, over the items that a citation set
/// expects to be cited (its `to` types, or any type), and those that have
/// results; removed items, and items outside `profile`, are not counted
pub fn compute(arena: std.mem.Allocator, results: *const Results, idx: *const Results.Index, project: *const Project, graph: *const Graph, profile: ?*const Schema.Profile) ![]const Summary {
    var counted: std.ArrayList(*const Graph.Item) = .empty;
    for (graph.items) |*item| {
        const item_type = project.schema.itemType(item.type_name) orelse continue;
        if (item.isTombstone(item_type)) continue;
        if (profile) |p| if (!coverage.inProfile(p, &project.schema, graph, item)) continue;
        const expected = for (project.citations) |set| {
            if (set.expected and (set.to.len == 0 or Schema.names.contains(set.to, item.type_name)) and coverage.expectedOf(set.expected_of, &project.schema, graph, item, item_type)) break true;
        } else false;
        if (expected or idx.by_item.contains(item.id)) try counted.append(arena, item);
    }
    var out: std.ArrayList(Summary) = .empty;
    for (try results.implementations(arena)) |implementation| {
        var s: Summary = .{ .implementation = implementation, .label = try results.implementationName(arena, implementation), .total = counted.items.len };
        var failed: std.ArrayList([]const u8) = .empty;
        var untested: std.ArrayList([]const u8) = .empty;
        for (counted.items) |item| switch (results.verdict(idx, item.id, implementation)) {
            .passed => s.passed += 1,
            .failed => try failed.append(arena, item.id),
            .untested => try untested.append(arena, item.id),
        };
        s.failed = failed.items;
        s.untested = untested.items;
        try out.append(arena, s);
    }
    return out.items;
}
