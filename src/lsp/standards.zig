//! `skein/standardText`: the text of a standard Skein provides, for the
//! editor's read-only view of its `skein-standard` URI (#495;
//! standard_uri.zig). Null for a file that is no such standard.

const std = @import("std");
const Allocator = std.mem.Allocator;
const json = std.json;

const Server = @import("Server.zig");
const protocol = @import("protocol.zig");
const sources = @import("../sources.zig");

pub fn text(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!void {
    const uri = Server.field(params, "uri");
    if (uri != .string) return s.respondError(a, id, protocol.error_codes.invalid_params, "skein/standardText: no uri");
    var ws = s.open(a, params) orelse return s.respond(a, id, null);
    defer ws.close();
    const file = try s.fileOf(a, &ws, uri.string) orelse return s.respond(a, id, null);
    try s.respond(a, id, sources.provided(&ws.project, file));
}
