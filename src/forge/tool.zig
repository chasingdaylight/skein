//! What the adapters share: asking a forge's own program (`gh`, `glab`)
//! for a request, and asking its API over HTTPS.

const std = @import("std");
const Io = std.Io;

const env = @import("../env.zig");
const github = @import("github.zig");

/// How long a forge's program may take to answer
pub const idle_seconds = 30;

/// What a forge's program is run with, besides its arguments
pub const Child = struct {
    /// the server for `glab`, given as `GITLAB_HOST`: its `--hostname`
    /// refuses a host with a port
    gitlab_host: ?[]const u8 = null,
    /// variables left out of its environment: tokens that may not go to the
    /// server it is sent to (`token.heldFromProgram`, #503)
    withhold: []const []const u8 = &.{},
};

/// The environment of a program run as `child` says; null for skein's own
fn environOf(arena: std.mem.Allocator, child: Child) !?std.process.Environ.Map {
    if (child.gitlab_host == null and child.withhold.len == 0) return null;
    var environ: std.process.Environ.Map = if (env.map) |m| try m.clone(arena) else .init(arena);
    if (child.gitlab_host) |h| try environ.put("GITLAB_HOST", h);
    for (child.withhold) |name| _ = environ.swapRemove(name);
    return environ;
}

/// Runs `argv` (a forge's program, `argv[0]`) as `child` says; null when it
/// is not installed
pub fn cli(arena: std.mem.Allocator, io: Io, argv: []const []const u8, child: Child) !?github.Reply {
    var environ = try environOf(arena, child);
    const result = std.process.run(arena, io, .{
        .argv = argv,
        .environ_map = if (environ) |*e| e else null,
        .stdout_limit = .limited(1 << 22),
        .timeout = .{ .duration = .{ .raw = .fromSeconds(idle_seconds), .clock = .awake } },
    }) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileNotFound => return null,
        error.Timeout => return .{ .unreachable_ = try arena.print("{s} did not answer in time", .{argv[0]}) },
        else => return .{ .unreachable_ = try arena.print("{s} could not be run ({t})", .{ argv[0], e }) },
    };
    if (result.term.success()) return .{ .body = result.stdout };
    if (notFound(result.stderr)) return .missing;
    // the forge's answer says why (`gh` prints only "Validation Failed" of an `already_exists`)
    const answer = std.mem.trim(u8, result.stdout, " \r\n");
    const why = try oneLine(arena, result.stderr);
    if (answer.len == 0) return .{ .unreachable_ = try arena.print("{s}: {s}", .{ argv[0], why }) };
    return .{ .unreachable_ = try arena.print("{s}: {s}: {s}", .{ argv[0], why, answer[0..@min(answer.len, 400)] }) };
}

/// `text` with each run of white space one space: `glab` boxes its errors
/// over several lines
fn oneLine(arena: std.mem.Allocator, text: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.tokenizeAny(u8, text, " \t\r\n");
    while (it.next()) |word| {
        if (out.items.len > 0) try out.append(arena, ' ');
        try out.appendSlice(arena, word);
    }
    return out.items;
}

/// Whether a program's error says 404: `gh: Not Found (HTTP 404)`, `glab:
/// 404 Not found (HTTP 404)` (#406)
fn notFound(stderr: []const u8) bool {
    return std.mem.find(u8, stderr, "(HTTP 404)") != null;
}

/// Sends `json` with `method` (POST, PUT, PATCH) to `path` through a forge's
/// program (`gh`, `glab`), which holds the sign-in; `body_path` is a file skein
/// may write the request in. `hostname` is for a server other than the public
/// one (`gh --hostname`), `child` what the program runs with, `headers` extra
/// header arguments (`-H`, text).
pub fn send(arena: std.mem.Allocator, io: Io, program: []const u8, hostname: ?[]const u8, child: Child, headers: []const []const u8, method: []const u8, path: []const u8, json: []const u8, body_path: []const u8) !github.Reply {
    if (Io.Dir.path.dirname(body_path)) |d| Io.Dir.cwd().createDirPath(io, d) catch return .{ .unreachable_ = "the request could not be written" };
    Io.Dir.cwd().writeFile(io, .{ .sub_path = body_path, .data = json }) catch return .{ .unreachable_ = "the request could not be written" };
    defer Io.Dir.cwd().deleteFile(io, body_path) catch {};
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(arena, &.{ program, "api", "--method", method, path, "--input", body_path });
    for (headers) |h| try argv.appendSlice(arena, &.{ "-H", h });
    if (hostname) |h| try argv.appendSlice(arena, &.{ "--hostname", h });
    return (try cli(arena, io, argv.items, child)) orelse .{ .unreachable_ = try arena.print("{s} is not installed: writing to the forge needs it, signed in", .{program}) };
}

/// Where a write goes over HTTPS when the forge's program is not installed
pub const Fallback = struct {
    /// the full address of the request
    url: []const u8,
    /// the forge's headers, with its token when there is one
    headers: []const std.http.Header,
    /// whether there is a token among them: no sign-in otherwise
    has_token: bool,
    /// what to name the token in the reason
    token_names: []const u8,
    /// why a token that is set was not sent (`token.withheld`)
    withheld: ?[]const u8 = null,
    host: []const u8,
    name: []const u8,
};

/// As `send`, and when the program is not installed, over HTTPS with the
/// forge's token (`forge.write.fallback`); without one, the reason says what
/// would do. Reads have the same fallback.
pub fn sendOrHttps(arena: std.mem.Allocator, io: Io, program: []const u8, hostname: ?[]const u8, child: Child, headers: []const []const u8, method: []const u8, path: []const u8, json: []const u8, body_path: []const u8, fallback: Fallback) !github.Reply {
    const reply = try send(arena, io, program, hostname, child, headers, method, path, json, body_path);
    const missing_program = switch (reply) {
        .unreachable_ => |why| std.mem.startsWith(u8, why, try arena.print("{s} is not installed", .{program})),
        else => false,
    };
    if (!missing_program) return reply;
    if (!fallback.has_token) {
        if (fallback.withheld) |why| return .{ .unreachable_ = try arena.print("writing to {s} needs {s}, signed in, or a token: {s}", .{ fallback.name, program, why }) };
        return .{ .unreachable_ = try arena.print("writing to {s} needs {s}, signed in, or a token in {s}", .{ fallback.name, program, fallback.token_names }) };
    }
    const verb = std.meta.stringToEnum(std.http.Method, method) orelse return .{ .unreachable_ = try arena.print("{s}: no such method '{s}'", .{ fallback.name, method }) };
    return httpsSend(arena, io, verb, fallback.url, fallback.headers, json, fallback.host, fallback.name);
}

/// GET `url` with `headers`; `host` and `name` are for the reasons
pub fn https(arena: std.mem.Allocator, io: Io, url: []const u8, headers: []const std.http.Header, host: []const u8, name: []const u8) !github.Reply {
    return httpsSend(arena, io, .GET, url, headers, null, host, name);
}

/// `method` to `url` with `headers` and the JSON `payload`, for a forge
/// that has no program of its own to send through (Forgejo)
pub fn httpsSend(arena: std.mem.Allocator, io: Io, method: std.http.Method, url: []const u8, headers: []const std.http.Header, payload: ?[]const u8, host: []const u8, name: []const u8) !github.Reply {
    return httpsSendAs(arena, io, method, url, headers, payload, "application/json", host, name);
}

/// As `httpsSend`, with the payload of the type `content_type`
pub fn httpsSendAs(arena: std.mem.Allocator, io: Io, method: std.http.Method, url: []const u8, headers: []const std.http.Header, payload: ?[]const u8, content_type: []const u8, host: []const u8, name: []const u8) !github.Reply {
    var client: std.http.Client = .{ .allocator = arena, .io = io };
    defer client.deinit();
    var body: Io.Writer.Allocating = .init(arena);
    const result = client.fetch(.{
        .location = .{ .url = url },
        .method = method,
        .payload = payload,
        .headers = .{ .content_type = if (payload != null) .{ .override = content_type } else .default },
        .response_writer = &body.writer,
        // Zig 0.17.1 never sends privileged headers (#398): the token goes as an
        // extra one, which a redirect to another domain keeps, so none is followed
        .extra_headers = headers,
        .redirect_behavior = .unhandled,
    }) catch |e| return .{ .unreachable_ = try arena.print("{s} could not be reached ({t})", .{ host, e }) };
    return switch (result.status) {
        .ok, .created, .no_content => .{ .body = body.written() },
        .not_found, .gone => .missing,
        else => .{ .unreachable_ = try arena.print("{s} answered {d}", .{ name, @backingInt(result.status) }) },
    };
}

// req: forge.check
test "a 404 from gh or glab, as they print it, and nothing else" {
    try std.testing.expect(notFound("gh: Not Found (HTTP 404)"));
    try std.testing.expect(notFound("glab: 404 Not found (HTTP 404)"));
    try std.testing.expect(!notFound("gh: Bad credentials (HTTP 401)"));
    try std.testing.expect(!notFound("glab: 401 Unauthorized (HTTP 401)"));
    try std.testing.expect(!notFound("ERROR  Unauthenticated."));
}

// req: forge.token-host
test "a token is left out of the program's environment where it may not go" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var m: std.process.Environ.Map = .init(a);
    try m.put("GITLAB_TOKEN", "g");
    try m.put("PATH", "/bin");
    const saved = env.map;
    env.map = &m;
    defer env.map = saved;
    try std.testing.expect(try environOf(a, .{}) == null);
    const kept = (try environOf(a, .{ .gitlab_host = "https://gitlab.com" })) orelse return error.TestUnexpectedNull;
    try std.testing.expectEqualStrings("g", kept.get("GITLAB_TOKEN") orelse return error.TestUnexpectedNull);
    const held = (try environOf(a, .{ .gitlab_host = "https://gitlab.example.com", .withhold = &.{ "GITLAB_TOKEN", "OAUTH_TOKEN" } })) orelse return error.TestUnexpectedNull;
    try std.testing.expect(held.get("GITLAB_TOKEN") == null);
    try std.testing.expectEqualStrings("/bin", held.get("PATH") orelse return error.TestUnexpectedNull);
    try std.testing.expectEqualStrings("https://gitlab.example.com", held.get("GITLAB_HOST") orelse return error.TestUnexpectedNull);
}

test "a program's error on one line" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("ERROR Unauthenticated.", try oneLine(arena.allocator(), "          \n   ERROR  \n          \n  Unauthenticated.   \n"));
}
