//! What a repository's `url` and `ref` may be: never something git would
//! read as an option, or as a transport that runs a command (`ext::`).

const std = @import("std");

/// The forms of `url` that `fetchable` takes, for messages
pub const rule = "https://, http://, ssh://, git://, file://, USER@HOST:PATH or a path";

const schemes = [_][]const u8{ "https://", "http://", "ssh://", "git://", "file://" };

/// Whether git may be given `url` to fetch from
pub fn fetchable(url: []const u8) bool {
    if (url.len == 0 or url[0] == '-') return false;
    for (url) |c| if (c < ' ' or c == 0x7f) return false;
    for (schemes) |scheme| {
        if (std.ascii.startsWithIgnoreCase(url, scheme)) {
            const rest = url[scheme.len..];
            return rest.len > 0 and rest[0] != '-';
        }
    }
    if (std.mem.find(u8, url, "://") != null or std.mem.find(u8, url, "::") != null) return false;
    // a drive letter makes a Windows path, which git reads as one
    if (url.len >= 3 and std.ascii.isAlphabetic(url[0]) and url[1] == ':' and (url[2] == '/' or url[2] == '\\')) return true;
    const colon = std.mem.findScalar(u8, url, ':') orelse return true;
    // git's short form of ssh, USER@HOST:PATH, with no slash before the colon
    const login = url[0..colon];
    if (std.mem.findScalar(u8, login, '/') != null) return true;
    const at = std.mem.findScalar(u8, login, '@') orelse return false;
    return at > 0 and at + 1 < login.len and login[at + 1] != '-';
}

/// Whether `ref` can name a branch or tag to fetch
pub fn isRefName(ref: []const u8) bool {
    if (ref.len == 0 or ref[0] == '-' or ref[0] == '+') return false;
    for (ref) |c| if (c <= ' ' or c == 0x7f or c == ':' or c == '~' or c == '^' or c == '?' or c == '*' or c == '[' or c == '\\') return false;
    return std.mem.find(u8, ref, "..") == null;
}

test fetchable {
    for ([_][]const u8{ "https://example.com/a.git", "HTTP://x/y", "ssh://git@example.com/a.git", "git@example.com:org/a.git", "file:///srv/a.git", "/srv/a.git", "../a", "C:/repos/a", "a/b:c" }) |url| {
        try std.testing.expect(fetchable(url));
    }
    for ([_][]const u8{ "", "--upload-pack=touch x", "-u", "ext::sh -c touch% x", "fd::3", "https://-oProxyCommand=x", "ssh://-oProxyCommand=x/a", "host:path", "@host:path", "git@-oProxyCommand=x:a", "foo://x", "a\nb" }) |url| {
        try std.testing.expect(!fetchable(url));
    }
}

test isRefName {
    for ([_][]const u8{ "main", "v1.2.3", "release/2026" }) |ref| try std.testing.expect(isRefName(ref));
    for ([_][]const u8{ "", "-x", "--upload-pack=x", "+main", "a:b", "a..b", "a b", "a^", "a~1" }) |ref| try std.testing.expect(!isRefName(ref));
}
