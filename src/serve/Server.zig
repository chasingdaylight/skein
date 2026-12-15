//! What `skein serve` holds while it serves, and how it answers a
//! connection: the request checked (serve/guard.zig), who sent it
//! (serve/sign_in.zig), then their site's page or an editing request,
//! one at a time behind one lock.

// implements: DES-009
const std = @import("std");
const Io = std.Io;

const Context = @import("Context.zig");
const People = @import("People.zig");
const Site = @import("Site.zig");
const Sites = @import("Sites.zig");
const answer = @import("answer.zig");
const csp = @import("../render/csp.zig");
const edit_api = @import("edit_api.zig");
const guard = @import("guard.zig");
const layout = @import("../render/layout.zig");
const sign_in = @import("sign_in.zig");
const stdio = @import("../stdio.zig");

const Server = @This();

io: Io,
gpa: std.mem.Allocator,
/// the checkout that serves
main: *Site,
people: People,
sites: Sites,
setup: sign_in.Setup,
/// the host people reach it at, from `--url`
public_host: ?[]const u8,
mutex: Io.Mutex = .init,

/// How long a client has to send its request, and to take the answer,
/// before its connection is shut (#500): a slow client holds a worker no
/// longer than this
pub const read_seconds = 30;
pub const write_seconds = 120;

/// The most a request's body may be: a file's text for the requests that
/// carry one, little for the others
pub const file_body_most = 1 << 26;
pub const body_most = 1 << 16;

/// Answers connections on `listener` until canceled
pub fn work(self: *Server, listener: *Io.net.Server) Io.Cancelable!void {
    var arena: std.heap.ArenaAllocator = .init(self.gpa);
    defer arena.deinit();
    while (true) {
        _ = arena.reset(.retain_capacity);
        const stream = listener.accept(self.io) catch |e| switch (e) {
            error.Canceled => return error.Canceled,
            else => continue,
        };
        defer stream.close(self.io);
        self.connection(arena.allocator(), stream) catch |e| switch (e) {
            error.Canceled => return error.Canceled,
            else => {},
        };
    }
}

/// What was read of a request
const Got = struct {
    request: std.http.Server.Request = undefined,
    target: []const u8 = "",
    path: []const u8 = "",
    seen: sign_in.Seen = .{ .path = "" },
    allowed: guard.Allowed = .{ .method = .get, .api = false },
    body: []const u8 = "",
    /// the answer already, nothing more read: a refusal, or the sign-in's
    early: ?answer.Answer = null,
};

/// Answers one request on `stream`: a client that takes longer than
/// `read_seconds` to send it, or `write_seconds` to take the answer, has
/// its connection shut (#500)
fn connection(self: *Server, arena: std.mem.Allocator, stream: Io.net.Stream) !void {
    const io = self.io;
    var in_buf: [16 * 1024]u8 = undefined;
    var reader = stream.reader(io, &in_buf);
    var out_buf: [16 * 1024]u8 = undefined;
    var writer = stream.writer(io, &out_buf);
    var http: std.http.Server = .init(&reader.interface, &writer.interface);
    var got: Got = .{};
    try within(io, read_seconds, readRequest, .{ self, arena, stream, &http, &got });
    const a = got.early orelse try self.answerOf(arena, &got);
    try within(io, write_seconds, respond, .{ arena, io, &got.request, a });
}

/// Reads the request on `http` into `got`, and its body unless it is
/// answered without: who sent it is known before the body is read
fn readRequest(self: *Server, arena: std.mem.Allocator, stream: Io.net.Stream, http: *std.http.Server, got: *Got) anyerror!void {
    const io = self.io;
    got.request = try http.receiveHead();
    const target = try arena.dupe(u8, got.request.head.target);
    got.target = target;
    got.path = target[0 .. std.mem.findScalar(u8, target, '?') orelse target.len];
    got.seen = .{ .peer = stream.socket.address, .path = got.path, .query = if (std.mem.findScalar(u8, target, '?')) |at| target[at + 1 ..] else "", .now = Io.Clock.real.now(io).toSeconds() };
    var host: ?[]const u8 = null;
    var skein_header = false;
    var it = got.request.iterateHeaders();
    while (it.next()) |h| {
        if (std.ascii.eqlIgnoreCase(h.name, "host")) host = try arena.dupe(u8, h.value);
        if (std.ascii.eqlIgnoreCase(h.name, "x-skein")) skein_header = true;
        if (std.ascii.eqlIgnoreCase(h.name, "cookie")) got.seen.cookie = try arena.dupe(u8, h.value);
        if (std.ascii.eqlIgnoreCase(h.name, self.setup.user_header)) got.seen.user = try arena.dupe(u8, h.value);
        if (std.ascii.eqlIgnoreCase(h.name, self.setup.email_header)) got.seen.email = try arena.dupe(u8, h.value);
    }
    got.allowed = switch (guard.check(.{ .method = got.request.head.method, .path = got.path, .host = host, .skein_header = skein_header }, self.main.options.port, self.public_host)) {
        .refused => |r| {
            got.early = .{ .status = r.status, .content_type = "text/plain", .body = r.text };
            return;
        },
        .allowed => |x| x,
    };
    got.seen.change = got.allowed.method == .post;
    // who it is, and the sign-in's own requests, before any body is read
    got.early = blk: {
        try self.mutex.lock(io);
        defer self.mutex.unlock(io);
        break :blk try sign_in.gate(arena, io, self.setup, &self.people, got.seen, sign_in.who(self.setup, &self.people, got.seen));
    };
    if (got.early != null or got.allowed.method != .post) return;
    var body_buf: [16 * 1024]u8 = undefined;
    const r = try got.request.readerExpectContinue(&body_buf);
    const most: usize = if (carriesFile(got.path[guard.api_prefix.len..])) file_body_most else body_most;
    got.body = r.allocRemaining(arena, .limited(most)) catch |e| switch (e) {
        error.StreamTooLong => {
            got.early = .{ .status = .payload_too_large, .content_type = "text/plain", .body = "skein serve: the request is too large\n" };
            return;
        },
        else => return e,
    };
}

/// The answer to the request `got`, behind the server's lock
fn answerOf(self: *Server, arena: std.mem.Allocator, got: *const Got) !answer.Answer {
    const io = self.io;
    try self.mutex.lock(io);
    defer self.mutex.unlock(io);
    const user = sign_in.who(self.setup, &self.people, got.seen);
    if (try sign_in.gate(arena, io, self.setup, &self.people, got.seen, user)) |g| return g;
    var c = try Context.of(arena, self.main, &self.people, &self.sites, user);
    if ((self.setup.mode == .forge or self.setup.mode == .oidc) and user == null) c.sign_in = sign_in.sign_in_path;
    if (got.seen.cookie) |cookie| c.session = sign_in.cookieValue(cookie);
    if (got.allowed.api) return edit_api.handle(arena, &c, got.allowed.method, got.path[guard.api_prefix.len..], got.seen.query, got.body);
    return answer.get(arena, c.site, got.target);
}

/// Calls `function` with `args`, canceled once it has taken `seconds`, which
/// is then `error.Timeout`. Where the Io has no concurrency to spare, it is
/// called with no deadline.
fn within(io: Io, seconds: i64, function: anytype, args: std.meta.ArgsTuple(@TypeOf(function))) anyerror!void {
    const Done = union(enum) { done: anyerror!void, late: Io.Cancelable!void };
    var buf: [2]Done = undefined;
    var select: Io.Select(Done) = .init(io, &buf);
    select.concurrent(.done, function, args) catch return @call(.auto, function, args);
    // zwanzig-disable-next-line swallowed-error -- with no concurrency, there is no deadline
    select.concurrent(.late, sleep, .{ io, seconds }) catch |e| switch (e) {
        error.ConcurrencyUnavailable => {},
    };
    const first = try select.await();
    select.cancelDiscard();
    return switch (first) {
        .done => |r| r,
        .late => error.Timeout,
    };
}

fn sleep(io: Io, seconds: i64) Io.Cancelable!void {
    return io.sleep(.fromSeconds(seconds), .awake);
}

/// Whether the edit request `name` carries a file's text
fn carriesFile(name: []const u8) bool {
    for ([_][]const u8{ "source", "save", "check", "preview" }) |n| if (std.mem.eql(u8, name, n)) return true;
    return false;
}

fn respond(arena: std.mem.Allocator, io: Io, request: *std.http.Server.Request, a: answer.Answer) anyerror!void {
    // ziglint-ignore: Z026 the log is best effort: a line that cannot be written must not lose the answer
    // zwanzig-disable-next-line empty-catch-engine -- the log is best effort
    if (a.log) |line| stdio.stderr().writeStreamingAll(io, try arena.print("skein serve: {s}\n", .{line})) catch {};
    var headers: std.ArrayList(std.http.Header) = .empty;
    try headers.append(arena, .{ .name = "content-type", .value = a.content_type });
    try headers.append(arena, .{ .name = "cache-control", .value = "no-store" });
    // a page's policy, which no other site may frame; a file's runs nothing (#499)
    try headers.append(arena, .{ .name = "content-security-policy", .value = a.csp orelse try std.mem.concat(arena, u8, &.{ try layout.pagePolicy(arena), csp.no_framing }) });
    try headers.append(arena, .{ .name = "x-content-type-options", .value = "nosniff" });
    if (a.location) |l| try headers.append(arena, .{ .name = "location", .value = l });
    if (a.set_cookie) |cookie| try headers.append(arena, .{ .name = "set-cookie", .value = cookie });
    try request.respond(a.body, .{ .status = a.status, .keep_alive = false, .extra_headers = headers.items });
}
