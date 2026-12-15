//! A source inside another, and a source that is one file.

// req: items.sources.nested
const std = @import("std");
const testing = std.testing;

const Graph = @import("../graph/Graph.zig");
const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const sources = @import("../sources.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

test "a source inside another, or naming one of its files, holds its own files" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();

    // a specification with its proposals and its charter, as item files, among its chapters
    try write(tmp.dir, ".skein/config.toml",
        \\[[sources]]
        \\path = "spec"
        \\[[sources]]
        \\path = "spec/proposals"
        \\kind = "items"
        \\type = "proposal"
        \\[[sources]]
        \\path = "spec/charter.md"
        \\kind = "items"
        \\type = "proposal"
        \\read_only = true
    );
    try write(tmp.dir, ".skein/types/rule.toml", "");
    try write(tmp.dir, ".skein/types/proposal.toml", "id = \"numbered\"\nprefix = \"P\"\n");
    try write(tmp.dir, "spec/lexical.md", "%rule[lex.a] A rule.\n");
    try write(tmp.dir, "spec/charter.md", "+++\nid = \"P-0001\"\n+++\nThe charter.\n");
    try write(tmp.dir, "spec/proposals/0002-x.md", "+++\nid = \"P-0002\"\n+++\nA proposal.\n");

    var report: Report = .{ .arena = a };
    const project = try Project.load(a, testing.io, tmp.dir, &report);
    const graph = try Graph.load(a, testing.io, tmp.dir, &project, &report);
    try testing.expectEqualStrings("", try report.render(a));
    try testing.expectEqual(3, graph.items.len);
    try testing.expectEqualStrings("lex.a", graph.items[0].id);
    try testing.expectEqualStrings("P-0002", graph.items[1].id);
    try testing.expectEqualStrings("P-0001", graph.items[2].id);

    try testing.expectEqual(0, sources.holding(&project, "spec/lexical.md") orelse return error.TestUnexpectedNull);
    try testing.expectEqual(1, sources.holding(&project, "spec/proposals/0002-x.md") orelse return error.TestUnexpectedNull);
    try testing.expectEqual(2, sources.holding(&project, "spec/charter.md") orelse return error.TestUnexpectedNull);
    try testing.expectEqual(null, sources.holding(&project, "specs/other.md"));
    try testing.expectEqualStrings("spec/charter.md", (project.readOnlySource("spec/charter.md") orelse return error.TestUnexpectedNull).path);
    try testing.expectEqual(null, project.readOnlySource("spec/lexical.md"));
}
