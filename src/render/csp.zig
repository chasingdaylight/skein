//! The Content-Security-Policy of Skein's pages (#499; emanspeaks,
//! 2026-12-11). Raw HTML in a project's Markdown is kept, as CommonMark
//! keeps it; this is what stops its scripts, event handlers and
//! `javascript:` links from running for whoever reads the pages. Skein's
//! own scripts are files of the site (`'self'`); a script inside a page
//! runs only when its hash is listed. Styles inline stay allowed: pages
//! carry theirs, and mermaid's drawings theirs.

const std = @import("std");

/// The policy of a page whose own inline scripts are `inline_scripts`
pub fn policy(arena: std.mem.Allocator, inline_scripts: []const []const u8) std.mem.Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    // the edit mode's skein.wasm is compiled in the page
    try out.appendSlice(arena, "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'");
    for (inline_scripts) |s| try out.print(arena, " 'sha256-{s}'", .{&hash(s)});
    // the edit mode asks the forge's API; images may be anywhere on the web
    try out.appendSlice(arena, "; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; connect-src 'self' https:; object-src 'none'; base-uri 'none'; form-action 'self'");
    return out.items;
}

/// `policy` as a page's `<meta>`, for a page read from disk or any server
pub fn meta(arena: std.mem.Allocator, inline_scripts: []const []const u8) std.mem.Allocator.Error![]const u8 {
    return arena.print("<meta http-equiv=\"Content-Security-Policy\" content=\"{s}\">\n", .{try policy(arena, inline_scripts)});
}

/// What `skein serve` adds to a page's policy: no other site frames it
pub const no_framing = "; frame-ancestors 'none'";

/// The policy of a file of the site that is not a page (a source's SVG):
/// nothing in it runs, and it is an origin of its own
pub const sandboxed = "sandbox; default-src 'none'; img-src 'self' data:; style-src 'unsafe-inline'";

/// The SHA-256 of `script`, in base64, as a policy lists it
pub fn hash(script: []const u8) [44]u8 {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(script, &digest, .{});
    var out: [44]u8 = undefined;
    _ = std.base64.standard.Encoder.encode(&out, &digest);
    return out;
}

test hash {
    // `echo -n "alert(1)" | openssl sha256 -binary | base64`
    try std.testing.expectEqualStrings("bhHHL3z2vDgxUt0W3dWQOrprscmda2Y5pLsLg4GF+pI=", &hash("alert(1)"));
}
