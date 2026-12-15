//! A standard skein provides, opened in the editor: its items are at a
//! `skein-standard` URI, whose text the server gives (#495).

// req: templates.standards-provided, lsp.standards
const std = @import("std");
const testing = std.testing;
const Io = std.Io;
const json = std.json;

const jsonrpc = @import("../jsonrpc.zig");
const plan_session = @import("plan_session.zig");
const Session = plan_session.Session;
const get = plan_session.get;

const files = [_]plan_session.File{
    .{ .path = ".skein/config.toml", .data = "[[sources]]\npath = \"docs\"\n\n[template.se]\nname = \"npr7123.1d\"\n" },
    .{ .path = "docs/plan.md", .data = "We meet %[SE-07].\n" },
};

/// The result of the request `method` with `params` (JSON)
fn request(s: *Session, method: []const u8, params: []const u8) !json.Value {
    const a = s.arena.allocator();
    s.out.clearRetainingCapacity();
    try s.server.handle(a, try a.print("{{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"{s}\",\"params\":{s}}}", .{ method, params }));
    var reader: Io.Reader = .fixed(s.out.written());
    const body = (try jsonrpc.readMessage(a, &reader)) orelse return error.TestUnexpectedNull;
    return (try json.parseFromSliceLeaky(json.Value, a, body, .{})).object.get("result") orelse .null;
}

test "a standard skein provides opens at its own URI, its text from the server" {
    var s: Session = undefined;
    try s.init(&files);
    defer s.deinit();
    const a = s.arena.allocator();

    // go to definition on SE-07: the standard's URI, at the place it would have
    const found = try s.at("definition", "docs/plan.md", 0, 11);
    const uri = (try get(found, "uri")).string;
    const place = try s.uri("standards/npr7123.1d/requirements.md");
    try testing.expectEqualStrings(try std.mem.concat(a, u8, &.{ "skein-standard", place["file".len..] }), uri);
    try testing.expectError(error.FileNotFound, s.tmp.dir.access(testing.io, "standards", .{}));

    // its text, which the editor shows read-only
    const text = try request(&s, "skein/standardText", try a.print("{{\"uri\":\"{s}\"}}", .{uri}));
    try testing.expect(std.mem.find(u8, text.string, "%se[SE-07 ") != null);
    // a file of the project's own is no standard
    try testing.expectEqual(json.Value.null, try request(&s, "skein/standardText", try a.print("{{\"uri\":\"{s}\"}}", .{try s.uri("docs/plan.md")})));

    // hover in the standard itself, on the item it declares
    const line: usize = @intCast((try get(try get(try get(found, "range"), "start"), "line")).integer);
    const hover = try request(&s, "textDocument/hover", try a.print("{{\"textDocument\":{{\"uri\":\"{s}\"}},\"position\":{{\"line\":{d},\"character\":6}}}}", .{ uri, line }));
    try testing.expect(std.mem.find(u8, (try get(try get(hover, "contents"), "value")).string, "SE-07") != null);
}
