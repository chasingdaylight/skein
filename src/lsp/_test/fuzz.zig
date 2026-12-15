//! Any bytes from an editor are messages, or an error that ends the
//! session; any message gets an answer or none: never a panic or a leak
//! (#494).

// req: principle.any-input
const std = @import("std");
const testing = std.testing;
const Io = std.Io;

const fuzz = @import("../../_test/fuzz.zig");
const jsonrpc = @import("../jsonrpc.zig");
const plan_session = @import("plan_session.zig");

const framing = [_][]const u8{
    "Content-Length: 2\r\n\r\n{}Content-Length: 3\r\nContent-Type: x\r\n\r\n[1]",
    "content-length:   7  \n\n{\"a\":1}",
    "Content-Length: 99999999999999999999\r\n\r\n",
    "Content-Length: 9999999999\r\n\r\n{}",
    "Content-Length: 5\r\n",
};

test "fuzz: JSON-RPC framing" {
    try testing.fuzz({}, frames, .{ .corpus = &framing });
}

fn frames(_: void, smith: *testing.Smith) !void {
    var buf: [fuzz.most]u8 = undefined;
    var r: Io.Reader = .fixed(fuzz.input(smith, &buf));
    while (true) {
        const body = jsonrpc.readMessage(testing.allocator, &r) catch |e| switch (e) {
            error.OutOfMemory => return e,
            else => return,
        } orelse return;
        testing.allocator.free(body);
    }
}

const messages = [_][]const u8{
    "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"textDocument/hover\",\"params\":{\"textDocument\":{\"uri\":\"file:///x/docs/spec.md\"},\"position\":{\"line\":0,\"character\":3}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"skein/items\",\"params\":{}}",
    "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"skein/trace\",\"params\":{\"id\":\"a.b\"}}",
    "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"textDocument/completion\",\"params\":{\"textDocument\":{\"uri\":\"skein-standard:///x\"},\"position\":{\"line\":-1,\"character\":99}}}",
    "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didChange\",\"params\":{\"textDocument\":{\"uri\":\"file:///x/docs/spec.md\",\"version\":2},\"contentChanges\":[{\"text\":\"%req[a.b]{\"}]}}",
    "{\"jsonrpc\":\"2.0\",\"id\":[],\"method\":7,\"params\":null}",
    "[]",
};

test "fuzz: language server messages" {
    try testing.fuzz({}, message, .{ .corpus = &messages });
}

fn message(_: void, smith: *testing.Smith) !void {
    var buf: [fuzz.most]u8 = undefined;
    const body = fuzz.input(smith, &buf);
    var s: plan_session.Session = undefined;
    try s.init(&.{
        .{ .path = ".skein/types/req.toml", .data = "" },
        .{ .path = "docs/spec.md", .data = "%req[a.b] The text, see %[a.c].\n\n%req[a.c] More.\n" },
    });
    defer s.deinit();
    try s.server.handle(s.arena.allocator(), body);
}
