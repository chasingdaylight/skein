//! Any bytes sent to `skein serve` are a request it answers or refuses:
//! never a panic or a leak, and never a page from outside the project
//! (#494).

// req: principle.any-input, serve.site, serve.local
const std = @import("std");
const testing = std.testing;
const Io = std.Io;

const Site = @import("../Site.zig");
const answer = @import("../answer.zig");
const fuzz = @import("../../_test/fuzz.zig");
const guard = @import("../guard.zig");
const query = @import("../query.zig");
const sign_in = @import("../sign_in.zig");

const port = 8080;

const corpus = [_][]const u8{
    "GET /spec/a.html?x=1 HTTP/1.1\r\nHost: localhost:8080\r\nCookie: a=b; skein_session=xyz\r\n\r\n",
    "GET /../secret.txt HTTP/1.1\r\nHost: 127.0.0.1:8080\r\n\r\n",
    "GET /spec/%2e%2e/%2e%2e/secret.txt HTTP/1.1\r\nHost: localhost:8080\r\n\r\n",
    "POST /_skein/save?file=spec%2Fa.md HTTP/1.1\r\nHost: localhost:8080\r\nx-skein: 1\r\nContent-Length: 2\r\n\r\n{}",
    "GET /_skein/sign-in?back=//evil.example HTTP/1.1\r\nHost: evil.example\r\n\r\n",
    "GET / HTTP/1.0\r\n\r\n",
};

test "fuzz: requests to skein serve" {
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    // beside the project: no answer may hold it
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "secret.txt", .data = "not served" });
    try tmp.dir.createDirPath(testing.io, "p/.skein/types");
    try tmp.dir.createDirPath(testing.io, "p/spec");
    var dir = try tmp.dir.openDir(testing.io, "p", .{ .iterate = true });
    defer dir.close(testing.io);
    try dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = "[project]\nname = \"Fuzz\"\n[[sources]]\npath = \"spec\"\n" });
    try dir.writeFile(testing.io, .{ .sub_path = ".skein/types/rule.toml", .data = "" });
    try dir.writeFile(testing.io, .{ .sub_path = "spec/a.md", .data = "# A\n\n%rule[a.b] The text.\n" });
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const project = try dir.realPathFileAlloc(testing.io, ".", arena.allocator());
    // the site lives across inputs, so it is not on the allocator each input checks
    var site: Site = .init(std.heap.smp_allocator, testing.io, .{ .common = .{ .root = project } }, dir);
    defer site.deinit();
    try testing.fuzz(&site, one, .{ .corpus = &corpus });
}

fn one(site: *Site, smith: *testing.Smith) !void {
    var buf: [fuzz.most]u8 = undefined;
    var in: Io.Reader = .fixed(fuzz.input(smith, &buf));
    var out_buf: [256]u8 = undefined;
    var out: Io.Writer = .fixed(&out_buf);
    var http: std.http.Server = .init(&in, &out);
    const request = http.receiveHead() catch return;
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const target = request.head.target;
    const path = target[0 .. std.mem.findScalar(u8, target, '?') orelse target.len];
    const q = if (std.mem.findScalar(u8, target, '?')) |at| target[at + 1 ..] else "";
    var host: ?[]const u8 = null;
    var it = request.iterateHeaders();
    while (it.next()) |h| {
        if (std.ascii.eqlIgnoreCase(h.name, "host")) host = h.value;
        if (std.ascii.eqlIgnoreCase(h.name, "cookie")) _ = sign_in.cookieValue(h.value);
    }
    if (try query.param(a, q, "back")) |back| {
        if (sign_in.ownPage(back)) try testing.expect(back[0] == '/' and !std.mem.startsWith(u8, back, "//"));
    }
    const allowed = switch (guard.check(.{ .method = request.head.method, .path = path, .host = host, .skein_header = false }, port, null)) {
        .refused => return,
        .allowed => |x| x,
    };
    if (allowed.api) return;
    const got = try answer.get(a, site, target);
    try testing.expect(std.mem.find(u8, got.body, "not served") == null);
}
