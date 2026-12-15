//! Any text read by an importer or as test results is what it holds or an
//! error that says why: never a panic or a leak (#494).

// req: principle.any-input
const std = @import("std");
const testing = std.testing;

const convert = @import("../doorstop/convert.zig");
const csv = @import("../csv.zig");
const fuzz = @import("../../_test/fuzz.zig");
const junit = @import("../../results/junit.zig");
const reqif = @import("../reqif.zig");
const tap = @import("../../results/tap.zig");

const corpus = [_][]const u8{
    "settings:\n  digits: 3\n  prefix: SRS\n  sep: '-'\nattributes:\n  reviewed:\n  - type\n",
    "active: true\nheader: |\n  Title\nlevel: 1.2\nlinks:\n- SYS-001: abc123\nnormative: true\ntext: >\n  Folded\n  text \"q\"\n",
    "id,text,parent\nSRS-1,\"a, \"\"quoted\"\" \ntext\",SYS-1\n",
    "<?xml version=\"1.0\"?>\n<REQ-IF><CORE-CONTENT><REQ-IF-CONTENT><SPEC-OBJECTS><SPEC-OBJECT IDENTIFIER=\"a\"><VALUES><ATTRIBUTE-VALUE-XHTML><THE-VALUE><xhtml:div>&lt;x&#65;<![CDATA[y]]></xhtml:div></THE-VALUE></ATTRIBUTE-VALUE-XHTML></VALUES></SPEC-OBJECT></SPEC-OBJECTS></REQ-IF-CONTENT></CORE-CONTENT></REQ-IF>\n",
    "<testsuites><testsuite name=\"s\" file=\"a.zig\"><properties><property name=\"item\" value=\"R-1\"/></properties><testcase name=\"t\"><failure/></testcase></testsuite></testsuites>\n",
    "TAP version 14\n1..2\nok 1 - a # item R-1\nnot ok 2 - b # SKIP\n  ---\n  x: 1\n  ...\n",
};

test "fuzz: importers and test results" {
    try testing.fuzz({}, one, .{ .corpus = &corpus });
}

fn one(_: void, smith: *testing.Smith) !void {
    var buf: [fuzz.most]u8 = undefined;
    const text = fuzz.input(smith, &buf);
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var line: u32 = 0;
    _ = convert.readDocument(a, text, &line) catch |e| try refused(e);
    _ = convert.readItem(a, "SRS-001", text, true, &line) catch |e| try refused(e);
    _ = convert.readItem(a, "SRS-001", text, false, &line) catch |e| try refused(e);
    _ = csv.parse(a, text) catch |e| try refused(e);
    _ = try reqif.rows(a, text, "in.reqif");
    var why: []const u8 = "";
    _ = junit.records(a, text, &why) catch |e| try refused(e);
    _ = tap.records(a, text, &why) catch |e| try refused(e);
}

/// An error that says the input is not what was wanted passes; running out of memory does not
fn refused(e: anyerror) !void {
    if (e == error.OutOfMemory) return e;
}
