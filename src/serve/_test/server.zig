//! `skein serve`'s server on a port of its own: requests sent over a socket
//! are answered, or refused, as `serve` sets it up (#467).

// req: serve.site, serve.local
const std = @import("std");
const testing = std.testing;
const Io = std.Io;

const Server = @import("../Server.zig");
const Site = @import("../Site.zig");
const cli = @import("../../cli.zig");
const serve_command = @import("../../commands/serve.zig");

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

/// The answer to `request`, sent to the server at `port`
fn send(a: std.mem.Allocator, io: Io, port: u16, request: []const u8) ![]const u8 {
    const address = try Io.net.IpAddress.parse("127.0.0.1", port);
    const stream = try address.connect(io, .{ .mode = .stream });
    defer stream.close(io);
    var out_buf: [1024]u8 = undefined;
    var w = stream.writer(io, &out_buf);
    try w.interface.writeAll(request);
    try w.interface.flush();
    var in_buf: [4096]u8 = undefined;
    var r = stream.reader(io, &in_buf);
    return r.interface.allocRemaining(a, .limited(1 << 20));
}

test "skein serve answers requests on its port" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, ".skein/types");
    try tmp.dir.createDirPath(io, "spec");
    try tmp.dir.writeFile(io, .{ .sub_path = ".skein/config.toml", .data = "[project]\nname = \"Served\"\n[[sources]]\npath = \"spec\"\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = ".skein/types/rule.toml", .data = "" });
    try tmp.dir.writeFile(io, .{ .sub_path = "spec/a.md", .data = "# A\n\n%rule[a.b] The text.\n" });
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(io, ".", a);

    // a port of its own: the system's choice
    const any = try Io.net.IpAddress.parse("127.0.0.1", 0);
    var listener = try any.listen(io, .{ .reuse_address = true });
    defer listener.deinit(io);
    const port = listener.socket.address.getPort();
    const options: cli.Serve = .{ .common = .{ .root = root }, .port = port };

    var site: Site = .init(testing.allocator, io, options, tmp.dir);
    defer site.deinit();
    try site.refresh();
    const setup = switch (try serve_command.setUp(a, io, options)) {
        .ok => |s| s,
        .failed => |why| {
            std.debug.print("{s}\n", .{why});
            return error.TestUnexpectedResult;
        },
    };
    var server: Server = .{ .io = io, .gpa = testing.allocator, .main = &site, .people = .init(testing.allocator), .sites = .init(testing.allocator, io), .setup = setup, .public_host = null };
    defer server.people.deinit();
    defer server.sites.deinit();
    // a test Io with no concurrency to spare cannot serve and ask at once
    var worker = io.concurrent(Server.work, .{ &server, &listener }) catch return error.SkipZigTest;
    defer worker.cancel(io) catch |e| switch (e) {
        error.Canceled => {},
    };

    const page = try send(a, io, port, try a.print("GET /spec/a.html HTTP/1.1\r\nHost: 127.0.0.1:{d}\r\n\r\n", .{port}));
    try expectContains(page, "HTTP/1.1 200 OK");
    try expectContains(page, "content-security-policy: ");
    try expectContains(page, "The text.");
    const elsewhere = try send(a, io, port, "GET /spec/a.html HTTP/1.1\r\nHost: evil.example\r\n\r\n");
    try expectContains(elsewhere, "HTTP/1.1 421 ");
    const posted = try send(a, io, port, try a.print("POST /_skein/save HTTP/1.1\r\nHost: localhost:{d}\r\nContent-Length: 0\r\n\r\n", .{port}));
    try expectContains(posted, "HTTP/1.1 403 ");
}

test "how serve sets up sign-in, or why it cannot" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(testing.io, ".skein");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = "[project]\nname = \"Served\"\n" });
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    switch (try serve_command.setUp(a, testing.io, .{ .common = .{ .root = root }, .sign_in = .proxy })) {
        .ok => |s| try testing.expectEqual(2, s.proxies.len),
        .failed => return error.TestUnexpectedResult,
    }
    switch (try serve_command.setUp(a, testing.io, .{ .common = .{ .root = root }, .sign_in = .proxy, .proxies = &.{"not-an-address"} })) {
        .ok => return error.TestUnexpectedResult,
        .failed => |why| try testing.expectEqualStrings("serve --proxy: 'not-an-address' is not an IP address", why),
    }
}
