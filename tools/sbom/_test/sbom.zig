//! The release's SBOM: what it names, in SPDX, and the components table it
//! must match (#493).

// req: release.sbom
// cspell:ignore SPDXID
const std = @import("std");
const testing = std.testing;

const Bom = @import("../Bom.zig");
const build_options = @import("build_options");
const main = @import("../__main__.zig");
const spdx = @import("../spdx.zig");
const table = @import("../table.zig");

const Value = std.json.Value;

fn get(v: Value, key: []const u8) !Value {
    return v.object.get(key) orelse error.TestUnexpectedNull;
}

const commit = "0123456789abcdef0123456789abcdef01234567";

/// npm's integrity of 64 zero bytes
const zeros = blk: {
    var s: [88]u8 = @splat('A');
    s[86] = '=';
    s[87] = '=';
    break :blk s;
};

const inputs: Bom.Inputs = .{
    .commit = commit,
    .zon = ".{\n    .name = .skein,\n    .version = \"1.2.3\",\n    .minimum_zig_version = \"0.17.1\",\n}\n",
    .mermaid_version = "12.4.0\n",
    .mermaid_js = "x",
    .package_json = "{\"name\":\"skein\",\"publisher\":\"chasingdaylight\",\"version\":\"1.2.3\",\"license\":\"MIT\",\"dependencies\":{\"a\":\"1.0.0\"}}",
    .lock_json =
    \\{"packages":{
    \\  "":{"name":"skein","version":"1.2.3"},
    \\  "node_modules/a":{"version":"1.0.0","license":"MIT","resolved":"https://registry.npmjs.org/a/-/a-1.0.0.tgz","integrity":"sha512-
    ++ zeros ++
        \\","dependencies":{"@s/b":"^2"}},
        \\  "node_modules/@s/b":{"version":"2.0.0","license":"ISC"},
        \\  "node_modules/tool":{"version":"9.0.0","dev":true}
        \\}}
    ,
};

const sdp =
    \\### Components
    \\
    \\| Component | Version |
    \\| --- | --- |
    \\| Zig's standard library | 0.17.1 |
    \\| mermaid.js | VERSION |
    \\| `a`, with what it brings | lock |
    \\
    \\## Next
;

test "the SBOM names the program, its library, mermaid and the extension's packages, not those for development" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const bom = try Bom.collect(a, inputs);
    var names: std.ArrayList([]const u8) = .empty;
    for (bom.packages) |p| try names.append(a, try a.print("{s} {s}", .{ p.name, p.version }));
    try testing.expectEqualStrings("skein 1.2.3|Zig standard library 0.17.1|mermaid 12.4.0|chasingdaylight.skein 1.2.3|a 1.0.0|@s/b 2.0.0", try std.mem.join(a, "|", names.items));
    try testing.expectEqual(@as(usize, 0), (try table.check(a, bom, sdp)).len);
}

test "a component with no row, and a row with no component, are reported" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const bom = try Bom.collect(a, inputs);
    const other = try std.mem.replaceOwned(u8, a, sdp, "| `a`, with what it brings | lock |", "| `c` | lock |");
    const problems = try table.check(a, bom, other);
    try testing.expectEqual(@as(usize, 2), problems.len);
    try testing.expectEqualStrings("a 1.0.0 has no row in the components table of docs/swe/sdp.md (one beginning with `a`)", problems[0]);
    try testing.expectEqualStrings("the row \"`c`\" of the components table of docs/swe/sdp.md names no component of the release", problems[1]);
}

test "the SBOM is an SPDX 2.3 document" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var out: std.Io.Writer.Allocating = .init(a);
    try spdx.write(a, &out.writer, try Bom.collect(a, inputs), commit, "2026-12-15T12:00:00Z");
    const doc = try std.json.parseFromSliceLeaky(Value, a, out.written(), .{});
    try testing.expectEqualStrings("SPDX-2.3", (try get(doc, "spdxVersion")).string);
    try testing.expectEqualStrings("https://github.com/chasingdaylight/skein/releases/tag/v1.2.3/sbom/" ++ commit, (try get(doc, "documentNamespace")).string);
    const packages = (try get(doc, "packages")).array.items;
    try testing.expectEqual(@as(usize, 6), packages.len);
    try testing.expectEqualStrings("SPDXRef-npm-a", (try get(packages[4], "SPDXID")).string);
    const hex: [128]u8 = @splat('0');
    try testing.expectEqualStrings(&hex, (try get((try get(packages[4], "checksums")).array.items[0], "checksumValue")).string);
    try testing.expectEqualStrings("pkg:npm/%40s/b@2.0.0", (try get((try get(packages[5], "externalRefs")).array.items[0], "referenceLocator")).string);
    var found = false;
    for ((try get(doc, "relationships")).array.items) |r| {
        if (std.mem.eql(u8, (try get(r, "spdxElementId")).string, "SPDXRef-npm-a") and std.mem.eql(u8, (try get(r, "relatedSpdxElement")).string, "SPDXRef-npm-s-b")) found = true;
    }
    try testing.expect(found);
}

test "the repository's components each have their row in docs/swe/sdp.md" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var root = try std.Io.Dir.cwd().openDir(testing.io, build_options.root_dir, .{});
    defer root.close(testing.io);
    const bom = try Bom.collect(a, try main.inputsOf(a, testing.io, root, commit));
    const problems = try table.check(a, bom, try main.read(a, testing.io, root, "docs/swe/sdp.md"));
    for (problems) |p| std.debug.print("{s}\n", .{p});
    try testing.expectEqual(@as(usize, 0), problems.len);
}
