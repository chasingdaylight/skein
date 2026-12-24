// cspell:ignore Fspec
//! Who is asking `skein serve`: through a proxy, or through the forge,
//! with the forge's answers recorded.

// req: serve.sign-in, serve.local
const std = @import("std");
const testing = std.testing;
const Io = std.Io;

const Forge = @import("../../forge/Forge.zig");
const People = @import("../People.zig");
const github = @import("../../forge/github.zig");
const oauth = @import("../oauth.zig");
const permission = @import("../permission.zig");
const sign_in = @import("../sign_in.zig");

fn ip(text: []const u8) Io.net.IpAddress {
    return Io.net.IpAddress.parse(text, 0) catch unreachable;
}

test "a proxy's header is believed from the proxy alone" {
    var people: People = .init(testing.allocator);
    defer people.deinit();
    const setup: sign_in.Setup = .{ .mode = .proxy, .proxies = &.{ip("10.0.0.2")} };
    const u = sign_in.who(setup, &people, .{ .peer = ip("10.0.0.2"), .user = "ada", .email = "ada@example.invalid", .path = "/" }) orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("ada", u.login);
    try testing.expectEqualStrings("ada@example.invalid", u.email);
    // the same header from anyone else is nobody
    try testing.expect(sign_in.who(setup, &people, .{ .peer = ip("10.0.0.9"), .user = "ada", .path = "/" }) == null);
    try testing.expect(sign_in.who(setup, &people, .{ .peer = ip("10.0.0.2"), .path = "/" }) == null);

    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    // anyone reads; a change needs someone signed in
    try testing.expect(try sign_in.gate(arena.allocator(), testing.io, setup, &people, .{ .path = "/spec/a.html" }, null) == null);
    try testing.expect(try sign_in.gate(arena.allocator(), testing.io, setup, &people, .{ .path = "/_skein/form" }, null) == null);
    const api = (try sign_in.gate(arena.allocator(), testing.io, setup, &people, .{ .path = "/_skein/save", .change = true }, null)) orelse return error.TestUnexpectedNull;
    try testing.expectEqual(.unauthorized, api.status);
    try testing.expect(std.mem.find(u8, api.body, "sign in to change or approve anything") != null);
    try testing.expect(try sign_in.gate(arena.allocator(), testing.io, setup, &people, .{ .path = "/_skein/save", .change = true }, u) == null);
    try testing.expect(try sign_in.gate(arena.allocator(), testing.io, setup, &people, .{ .path = "/" }, u) == null);
}

fn recorded(_: std.mem.Allocator, _: Io, r: oauth.Request) anyerror!github.Reply {
    if (std.mem.endsWith(u8, r.url, "access_token")) return .{ .body = "{\"access_token\":\"t0ken\"}" };
    return .{ .body = "{\"login\":\"ada\",\"name\":\"Ada Lovelace\",\"email\":\"ada@example.invalid\"}" };
}

test "through the forge: the authorize page, the way back, the session" {
    var people: People = .init(testing.allocator);
    defer people.deinit();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const before = oauth.call;
    defer oauth.call = before;
    oauth.call = recorded;
    const setup: sign_in.Setup = .{ .mode = .forge, .url = "https://reqs.example.com", .provider = try oauth.ofForge(a, &.{ .kind = .github, .repository = "example/spec" }), .app = .{ .id = "abc", .secret = "s" } };

    // nobody signed in: a change is refused, and says to sign in
    try testing.expect(std.mem.find(u8, ((try sign_in.gate(a, testing.io, setup, &people, .{ .path = "/_skein/save", .change = true }, null)) orelse return error.TestUnexpectedNull).body, "\"signIn\":true") != null);

    const go = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path, .query = "back=%2Fspec%2Fa.html" }, null)) orelse return error.TestUnexpectedNull;
    try testing.expectEqual(.found, go.status);
    const location = go.location orelse return error.TestUnexpectedNull;
    try testing.expect(std.mem.startsWith(u8, location, "https://github.com/login/oauth/authorize?"));
    const state = location[(std.mem.find(u8, location, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
    try testing.expectEqualStrings(try a.print("skein-sign-in={s}; Path=/_skein/oauth; Max-Age=600; HttpOnly; SameSite=Lax; Secure", .{state}), go.set_cookie orelse return error.TestUnexpectedNull);

    // a state not begun here is refused, and the server says so on its output (#408)
    const stray = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .query = "code=c&state=nope" }, null)) orelse return error.TestUnexpectedNull;
    try testing.expectEqual(.unauthorized, stray.status);
    try testing.expectEqualStrings("sign-in failed: forge:github, state: this sign-in was not begun here, was used already, or was begun more than ten minutes ago; sign in again", stray.log orelse return error.TestUnexpectedNull);
    const back = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = try a.print("skein-sign-in={s}", .{state}), .query = try a.print("code=c0de&state={s}", .{state}) }, null)) orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("/spec/a.html", back.location orelse return error.TestUnexpectedNull);
    const cookie = back.set_cookie orelse return error.TestUnexpectedNull;
    try testing.expect(std.mem.endsWith(u8, cookie, "; Path=/; HttpOnly; SameSite=Lax; Secure"));
    const token = cookie["skein-session=".len..][0..64];

    const u = sign_in.who(setup, &people, .{ .cookie = try a.print("other=1; skein-session={s}", .{token}), .path = "/" }) orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("Ada Lovelace", u.name);
    try testing.expect(sign_in.who(setup, &people, .{ .cookie = "skein-session=forged", .path = "/" }) == null);

    // refused at the provider: its error code is logged, a line of anything else is not
    const again = ((try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path }, null)) orelse return error.TestUnexpectedNull).location orelse return error.TestUnexpectedNull;
    const state2 = again[(std.mem.find(u8, again, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
    const refused = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = try a.print("skein-sign-in={s}", .{state2}), .query = try a.print("error=access_denied&state={s}", .{state2}) }, null)) orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("sign-in failed: forge:github, authorization: the provider gave no code (access_denied)", refused.log orelse return error.TestUnexpectedNull);
    const again3 = ((try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path }, null)) orelse return error.TestUnexpectedNull).location orelse return error.TestUnexpectedNull;
    const state3 = again3[(std.mem.find(u8, again3, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
    const crafted = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = try a.print("skein-sign-in={s}", .{state3}), .query = try a.print("error=x%0A+serve%3A+fake&state={s}", .{state3}) }, null)) orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("sign-in failed: forge:github, authorization: the provider gave no code (was access refused?)", crafted.log orelse return error.TestUnexpectedNull);

    // a failed token exchange: the step and why, never the code
    oauth.call = noToken;
    const again4 = ((try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path }, null)) orelse return error.TestUnexpectedNull).location orelse return error.TestUnexpectedNull;
    const state4 = again4[(std.mem.find(u8, again4, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
    const lost = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = try a.print("skein-sign-in={s}", .{state4}), .query = try a.print("code=c0de4&state={s}", .{state4}) }, null)) orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("sign-in failed: forge:github, token exchange: the provider gave no token (the code may have expired: sign in again)", lost.log orelse return error.TestUnexpectedNull);
    try testing.expect(std.mem.find(u8, lost.log orelse return error.TestUnexpectedNull, "c0de4") == null);
}

// req: serve.sign-in
test "a sign-in comes back only to the browser that began it (#505)" {
    var people: People = .init(testing.allocator);
    defer people.deinit();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const before = oauth.call;
    defer oauth.call = before;
    oauth.call = recorded;
    const setup: sign_in.Setup = .{ .mode = .forge, .url = "https://reqs.example.com", .provider = try oauth.ofForge(a, &.{ .kind = .github, .repository = "example/spec" }), .app = .{ .id = "abc", .secret = "s" } };
    // someone begins a sign-in and sends its way back, with their code, to another
    for ([_]?[]const u8{ null, "skein-sign-in=other", "skein-sign-in-x=1" }) |cookie| {
        const go = ((try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path }, null)) orelse return error.TestUnexpectedNull).location orelse return error.TestUnexpectedNull;
        const state = go[(std.mem.find(u8, go, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
        const back = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = cookie, .query = try a.print("code=c0de&state={s}", .{state}) }, null)) orelse return error.TestUnexpectedNull;
        try testing.expectEqual(.unauthorized, back.status);
        try testing.expect(back.set_cookie == null);
        try testing.expectEqualStrings("sign-in failed: forge:github, state: this sign-in was begun in another browser; sign in again", back.log orelse return error.TestUnexpectedNull);
    }
}

fn readOnly(_: std.mem.Allocator, _: Io, _: *const Forge, path: []const u8) anyerror!github.Reply {
    try testing.expectEqualStrings("repos/example/spec/collaborators/ada/permission", path);
    return .{ .body = "{\"permission\":\"read\"}" };
}

test "through the forge: whom it does not let push may sign in, and not change anything" {
    var people: People = .init(testing.allocator);
    defer people.deinit();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const before = oauth.call;
    defer oauth.call = before;
    oauth.call = recorded;
    const asked = permission.call;
    defer permission.call = asked;
    permission.call = readOnly;
    const forge: Forge = .{ .kind = .github, .repository = "example/spec" };
    const setup: sign_in.Setup = .{ .mode = .forge, .url = "https://reqs.example.com", .provider = try oauth.ofForge(a, &forge), .app = .{ .id = "abc", .secret = "s" }, .forge = forge };
    const go = ((try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path }, null)) orelse return error.TestUnexpectedNull).location orelse return error.TestUnexpectedNull;
    const state = go[(std.mem.find(u8, go, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
    const back = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = try a.print("skein-sign-in={s}", .{state}), .query = try a.print("code=c0de&state={s}", .{state}) }, null)) orelse return error.TestUnexpectedNull;
    const token = (back.set_cookie orelse return error.TestUnexpectedNull)["skein-session=".len..][0..64];
    const u = sign_in.who(setup, &people, .{ .cookie = try a.print("skein-session={s}", .{token}), .path = "/" }) orelse return error.TestUnexpectedNull;
    try testing.expect(!u.may_change);
    try testing.expectEqualStrings("ada may not push to example/spec, the forge says", u.refused);

    try testing.expect(permission.pushes(a, .github, "{\"permission\":\"write\"}"));
}

fn noToken(_: std.mem.Allocator, _: Io, _: oauth.Request) anyerror!github.Reply {
    return .{ .body = "{\"error\":\"invalid_grant\"}" };
}

test "listening beyond this computer needs a sign-in and the address people use" {
    const cli = @import("../../cli.zig");
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expect(std.mem.find(u8, (try cli.parse(a, &.{ "serve", "--listen", "0.0.0.0" })).misuse, "give --sign-in proxy, forge or oidc") != null);
    // only 127.0.0.1 is this computer's own: serve.local answers no other
    for ([_][]const u8{ "127.0.0.2", "::1" }) |address| {
        try testing.expect(std.mem.find(u8, (try cli.parse(a, &.{ "serve", "--listen", address })).misuse, "give --sign-in") != null);
    }
    try testing.expectEqualStrings("127.0.0.1", (try cli.parse(a, &.{ "serve", "--listen", "127.0.0.1" })).serve.listen);
    try testing.expect(std.mem.find(u8, (try cli.parse(a, &.{ "serve", "--listen", "0.0.0.0", "--sign-in", "proxy" })).misuse, "give --url") != null);
    try testing.expect(std.mem.find(u8, (try cli.parse(a, &.{ "serve", "--sign-in", "forge" })).misuse, "give --url") != null);
    const ok = (try cli.parse(a, &.{ "serve", "--listen", "0.0.0.0", "--sign-in", "proxy", "--url", "https://reqs.example.com", "--proxy", "10.0.0.2" })).serve;
    try testing.expectEqual(.proxy, ok.sign_in);
    try testing.expectEqualStrings("10.0.0.2", ok.proxies[0]);
}

/// when the ID token says the person signed in; null: it does not say
var now_for_test: ?i64 = 0;

fn freshToken(a: std.mem.Allocator, _: Io, r: oauth.Request) anyerror!github.Reply {
    if (!std.mem.endsWith(u8, r.url, "/token")) return .{ .missing = {} };
    const at = if (now_for_test) |t| try a.print(",\"auth_time\":{d}", .{t}) else "";
    const claims = try a.print("{{\"sub\":\"00u1\",\"preferred_username\":\"ada\",\"name\":\"Ada\",\"email\":\"ada@example.gov\"{s}}}", .{at});
    const e = std.base64.url_safe_no_pad.Encoder;
    const enc = try a.alloc(u8, e.calcSize(claims.len));
    return .{ .body = try a.print("{{\"access_token\":\"t\",\"id_token\":\"x.{s}.y\"}}", .{e.encode(enc, claims)}) };
}

// req: serve.approve-sign-in
test "signing in again: asked of the provider, and taken only when it was just now" {
    var people: People = .init(testing.allocator);
    defer people.deinit();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const before = oauth.call;
    defer oauth.call = before;
    oauth.call = freshToken;
    const provider: oauth.Provider = .{ .name = "oidc:https://sso.example.gov", .authorize = "https://sso.example.gov/authorize", .token = "https://sso.example.gov/token", .user = "", .scope = "openid", .host = "sso.example.gov", .reauth = true };
    const setup: sign_in.Setup = .{ .mode = .oidc, .url = "http://127.0.0.1:8080", .provider = provider, .app = .{ .id = "abc", .secret = "s" } };
    const now = Io.Clock.real.now(testing.io).toSeconds();

    const go = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path, .query = "again=1&back=%2Fspec%2Fa.html", .now = now }, null)) orelse return error.TestUnexpectedNull;
    try testing.expect(std.mem.find(u8, go.location orelse return error.TestUnexpectedNull, "&prompt=login&max_age=0") != null);
    const state = (go.location orelse return error.TestUnexpectedNull)[(std.mem.find(u8, go.location orelse return error.TestUnexpectedNull, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
    now_for_test = now;
    const back = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = try a.print("skein-sign-in={s}", .{state}), .query = try a.print("code=c&state={s}", .{state}), .now = now }, null)) orelse return error.TestUnexpectedNull;
    const token = (back.set_cookie orelse return error.TestUnexpectedNull)["skein-session=".len..][0..64];
    const u = people.session(token, now) orelse return error.TestUnexpectedNull;
    try testing.expect(u.again);
    try testing.expectEqualStrings("00u1", u.subject);
    people.usedAgain(token);
    try testing.expect(!(people.session(token, now) orelse return error.TestUnexpectedNull).again);

    // the provider's sign-in is an hour old: it did not ask
    const go2 = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path, .query = "again=1", .now = now }, null)) orelse return error.TestUnexpectedNull;
    const state2 = (go2.location orelse return error.TestUnexpectedNull)[(std.mem.find(u8, go2.location orelse return error.TestUnexpectedNull, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
    now_for_test = now - 3600;
    const stale = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = try a.print("skein-sign-in={s}", .{state2}), .query = try a.print("code=c&state={s}", .{state2}), .now = now }, null)) orelse return error.TestUnexpectedNull;
    try testing.expectEqual(.unauthorized, stale.status);
    try testing.expect(std.mem.find(u8, stale.body, "did not ask you to sign in again") != null);

    // the ID token does not say when: refused, and said on the output (#445)
    const go3 = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path, .query = "again=1", .now = now }, null)) orelse return error.TestUnexpectedNull;
    const state3 = (go3.location orelse return error.TestUnexpectedNull)[(std.mem.find(u8, go3.location orelse return error.TestUnexpectedNull, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
    now_for_test = null;
    const unsaid = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = try a.print("skein-sign-in={s}", .{state3}), .query = try a.print("code=c&state={s}", .{state3}), .now = now }, null)) orelse return error.TestUnexpectedNull;
    try testing.expectEqual(.unauthorized, unsaid.status);
    try testing.expectEqualStrings("sign-in failed: oidc:https://sso.example.gov, sign-in again: the provider did not say when you signed in (no auth_time)", unsaid.log orelse return error.TestUnexpectedNull);

    // an ordinary sign-in without it is when it came back
    const go4 = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.sign_in_path, .now = now }, null)) orelse return error.TestUnexpectedNull;
    const state4 = (go4.location orelse return error.TestUnexpectedNull)[(std.mem.find(u8, go4.location orelse return error.TestUnexpectedNull, "state=") orelse return error.TestUnexpectedNull) + 6 ..][0..64];
    const plain = (try sign_in.gate(a, testing.io, setup, &people, .{ .path = sign_in.back_path, .cookie = try a.print("skein-sign-in={s}", .{state4}), .query = try a.print("code=c&state={s}", .{state4}), .now = now }, null)) orelse return error.TestUnexpectedNull;
    const ordinary = people.session((plain.set_cookie orelse return error.TestUnexpectedNull)["skein-session=".len..][0..64], now) orelse return error.TestUnexpectedNull;
    try testing.expect(!ordinary.again);
    try testing.expectEqual(now, ordinary.at_unix);
}
