//! Who is asking `skein serve`, when it serves a team (#281):
//!
//! - `--sign-in proxy`: a reverse proxy in front signs people in and names
//!   them in a header (`X-Forwarded-User`, and `X-Forwarded-Email`), which
//!   is believed only from the proxy's own addresses (`--proxy`, by
//!   default this computer's)
//! - `--sign-in forge`: the project's forge, through OAuth (serve/oauth.zig);
//!   a session is a cookie
//! - `--sign-in oidc --issuer URL`: any OpenID Connect provider, the same
//!   way; it can also be asked to make the person sign in again, for an
//!   approval that must be signed (`[serve] approve_sign_in = "again"`, #288)
//!
//! Anyone may read; changing or approving anything needs someone signed
//! in (emanspeaks, 2026-11-27, #288), whom the forge lets push when they
//! signed in through it (serve/access.zig, #497).

const std = @import("std");
const Io = std.Io;

const Forge = @import("../forge/Forge.zig");
const People = @import("People.zig");
const answer = @import("answer.zig");
const cli = @import("../cli.zig");
const inline_html = @import("../html/inline.zig");
const oauth = @import("oauth.zig");
const permission = @import("permission.zig");
const query = @import("query.zig");

pub const cookie_name = "skein-session";
/// the `state` of a sign-in begun in this browser: one that comes back
/// without it was begun in another (#505)
pub const state_cookie = "skein-sign-in";
pub const sign_in_path = "/_skein/sign-in";
pub const back_path = "/_skein/oauth";

/// How people sign in, as `skein serve` was started
pub const Setup = struct {
    mode: cli.Serve.SignIn = .none,
    /// the address people reach it at (`--url`), without a trailing slash
    url: []const u8 = "",
    user_header: []const u8 = "X-Forwarded-User",
    email_header: []const u8 = "X-Forwarded-Email",
    /// the addresses a proxy's header is believed from
    proxies: []const Io.net.IpAddress = &.{},
    /// with `forge` and `oidc`: where people sign in
    provider: ?oauth.Provider = null,
    app: ?oauth.App = null,
    /// with `forge`: the project's, asked whether each person may push
    forge: ?Forge = null,
};

/// How long a sign-in asked for again counts as fresh, in seconds
pub const fresh_seconds = 300;

/// What a request shows of who sent it
pub const Seen = struct {
    peer: ?Io.net.IpAddress = null,
    cookie: ?[]const u8 = null,
    user: ?[]const u8 = null,
    email: ?[]const u8 = null,
    path: []const u8,
    query: []const u8 = "",
    /// whether it would change something (a POST)
    change: bool = false,
    /// when it came, in seconds: sessions and sign-ins under way end (#303)
    now: i64 = 0,
};

/// Who sent the request; null when nobody signed in, or nobody signs in,
/// or their session has ended
pub fn who(setup: Setup, people: *People, seen: Seen) ?People.User {
    switch (setup.mode) {
        .none => return null,
        .proxy => {
            const peer = seen.peer orelse return null;
            if (!trusted(setup.proxies, peer)) return null;
            const login = std.mem.trim(u8, seen.user orelse return null, " ");
            if (login.len == 0) return null;
            return .{ .login = login, .name = login, .email = if (seen.email) |e| std.mem.trim(u8, e, " ") else login, .provider = "proxy", .subject = login };
        },
        .forge, .oidc => return people.session(cookieValue(seen.cookie orelse return null) orelse return null, seen.now),
    }
}

/// The answer for someone who has not signed in, and to the sign-in's own
/// requests; null when the request goes on to be answered
pub fn gate(arena: std.mem.Allocator, io: Io, setup: Setup, people: *People, seen: Seen, user: ?People.User) !?answer.Answer {
    if (setup.mode == .none) return null;
    if (setup.mode == .forge or setup.mode == .oidc) {
        if (std.mem.eql(u8, seen.path, sign_in_path)) {
            const back = try query.param(arena, seen.query, "back") orelse "/";
            const again = std.mem.eql(u8, try query.param(arena, seen.query, "again") orelse "", "1");
            const state = try people.begin(io, if (ownPage(back)) back else "/", again, seen.now);
            // zwanzig-disable-next-line optional-unwrap -- serve sets the provider and the app for these modes
            const provider, const app = .{ setup.provider.?, setup.app.? };
            return .{
                .status = .found,
                .body = "",
                .location = try oauth.authorizeUrl(arena, provider, app, try backUrl(arena, setup), state, again),
                .set_cookie = try arena.print("{s}={s}; Path={s}; Max-Age={d}; HttpOnly; SameSite=Lax{s}", .{ state_cookie, state, back_path, people.limits.pending, secure(setup) }),
            };
        }
        if (std.mem.eql(u8, seen.path, back_path)) return try comeBack(arena, io, setup, people, seen);
    }
    // reading needs nobody to sign in; changing or approving anything does
    if (user != null or !seen.change) return null;
    return .{ .status = .unauthorized, .content_type = "application/json", .body = switch (setup.mode) {
        .forge, .oidc => "{\"error\":\"skein serve: sign in to change or approve anything\",\"signIn\":true}",
        else => "{\"error\":\"skein serve: sign in to change or approve anything: nobody is signed in on this request (the proxy names nobody)\"}",
    } };
}

/// The forge sent the person back with a code: who they are, a session,
/// and the page they began on
fn comeBack(arena: std.mem.Allocator, io: Io, setup: Setup, people: *People, seen: Seen) !answer.Answer {
    const state = try query.param(arena, seen.query, "state") orelse "";
    // zwanzig-disable-next-line optional-unwrap -- serve sets the provider and the app for these modes
    const provider_setup, const app = .{ setup.provider.?, setup.app.? };
    const provider = provider_setup.name;
    const pending = try people.finish(arena, state, seen.now) orelse return failed(arena, provider, "state", "this sign-in was not begun here, was used already, or was begun more than ten minutes ago; sign in again");
    // a link that brings someone else's sign-in to this browser (login CSRF)
    const begun_here = cookieNamed(seen.cookie orelse "", state_cookie) orelse "";
    if (!std.mem.eql(u8, begun_here, state)) return failed(arena, provider, "state", "this sign-in was begun in another browser; sign in again");
    const code = try query.param(arena, seen.query, "code") orelse {
        // the provider says why in `error` (`access_denied`), which is no secret
        const raw = try query.param(arena, seen.query, "error") orelse "";
        // an error code, `access_denied`; anything else in a link is not repeated
        const said = for (raw) |c| {
            if (!std.ascii.isAlphanumeric(c) and c != '_') break "";
        } else raw[0..@min(raw.len, 64)];
        return failed(arena, provider, "authorization", if (said.len > 0) try arena.print("the provider gave no code ({s})", .{said}) else "the provider gave no code (was access refused?)");
    };
    const now = seen.now;
    return switch (try oauth.exchange(arena, io, provider_setup, app, try backUrl(arena, setup), code, now, pending.again)) {
        .failed => |f| failed(arena, provider, f.step, f.why),
        .user => |signed| blk: {
            var u = signed;
            // asked for again: the provider must say it was just now
            if (pending.again) {
                if (u.at_unix < now - fresh_seconds) break :blk failed(arena, provider, "sign-in again", "the provider did not ask you to sign in again (its sign-in is older than five minutes)");
                u.again = true;
            }
            if (setup.forge) |f| switch (try permission.mayPush(arena, io, &f, u)) {
                .yes => {},
                .no => |why| {
                    u.may_change = false;
                    u.refused = why;
                },
            };
            break :blk .{
                .status = .found,
                .body = "",
                .location = pending.page,
                .set_cookie = try arena.print("{s}={s}; Path=/; HttpOnly; SameSite=Lax{s}", .{ cookie_name, try people.signIn(io, u, now), secure(setup) }),
            };
        },
    };
}

/// The page of a failed sign-in, and its line for the server's output:
/// the provider, the step and why, never the code or a token (#408)
fn failed(arena: std.mem.Allocator, provider: []const u8, step: []const u8, why: []const u8) !answer.Answer {
    var page: std.ArrayList(u8) = .empty;
    try page.appendSlice(arena, "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n<title>Not signed in</title>\n</head>\n<body>\n<h1>Not signed in</h1>\n<p>");
    try inline_html.escape(arena, &page, why);
    try page.print(arena, "</p>\n<p><a href=\"{s}\">Sign in again</a>.</p>\n</body>\n</html>\n", .{sign_in_path});
    const log = try arena.print("sign-in failed: {s}, {s}: {s}", .{ provider, step, why });
    // one line: what a provider answered may span several
    for (log) |*c| if (c.* < ' ') {
        c.* = ' ';
    };
    return .{ .status = .unauthorized, .body = page.items, .log = log };
}

/// Whether `back` is a page of this server's to return to after a sign-in:
/// one `/` first, never `//` or `/\\` (which a browser takes to another
/// host), no backslash or control character (#500)
pub fn ownPage(back: []const u8) bool {
    if (back.len == 0 or back[0] != '/') return false;
    if (std.mem.startsWith(u8, back, "//") or std.mem.startsWith(u8, back, "/\\")) return false;
    for (back) |c| if (c < ' ' or c == 0x7f or c == '\\') return false;
    return true;
}

// req: serve.sign-in
test ownPage {
    for ([_][]const u8{ "/", "/spec/a.html", "/spec/a.html?x=1#y" }) |b| try std.testing.expect(ownPage(b));
    for ([_][]const u8{ "", "spec", "//evil.example", "/\\evil.example", "/a\\b", "/a\r\nSet-Cookie: x=1", "/\t/evil.example", "https://evil.example" }) |b| try std.testing.expect(!ownPage(b));
}

/// A cookie's attribute when people reach the server over https
fn secure(setup: Setup) []const u8 {
    return if (std.mem.startsWith(u8, setup.url, "https:")) "; Secure" else "";
}

fn backUrl(arena: std.mem.Allocator, setup: Setup) ![]const u8 {
    return arena.print("{s}{s}", .{ std.mem.trimEnd(u8, setup.url, "/"), back_path });
}

fn trusted(proxies: []const Io.net.IpAddress, peer: Io.net.IpAddress) bool {
    for (proxies) |p| {
        switch (p) {
            .ip4 => |x| if (peer == .ip4 and std.mem.eql(u8, &x.bytes, &peer.ip4.bytes)) return true,
            .ip6 => |x| if (peer == .ip6 and std.mem.eql(u8, &x.bytes, &peer.ip6.bytes)) return true,
        }
    }
    return false;
}

/// The session's token in a `Cookie` header
pub fn cookieValue(header: []const u8) ?[]const u8 {
    return cookieNamed(header, cookie_name);
}

/// The value of the cookie `name` in a `Cookie` header
fn cookieNamed(header: []const u8, name: []const u8) ?[]const u8 {
    var it = std.mem.splitScalar(u8, header, ';');
    while (it.next()) |part| {
        const kv = std.mem.trim(u8, part, " ");
        if (kv.len > name.len and std.mem.startsWith(u8, kv, name) and kv[name.len] == '=') return kv[name.len + 1 ..];
    }
    return null;
}

test {
    _ = @import("_test/sign_in.zig");
}
