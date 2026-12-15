//! Another repository whose items this project's items refer to
//! (`name:id`), as `.skein/config.toml` declares it under
//! `[[repositories]]`.

const std = @import("std");

const Schema = @import("../schema/Schema.zig");
const address = @import("address.zig");

const Repository = @This();

/// the short name this project gives it, before the colon
name: []const u8,
/// a checkout on disk, from the project's root, with forward slashes
path: ?[]const u8 = null,
/// an address git can fetch from
url: ?[]const u8 = null,
/// the branch or tag `--current` follows for a `url`; its default branch
/// when not given
ref: ?[]const u8 = null,
/// the address of its site, as `skein render --format html` writes it, for
/// links to its items; without it, its items are shown without links
site: ?[]const u8 = null,

/// The repositories declared in `[[repositories]]` of `r`, the root table
/// of the configuration. Mistakes are reported, and those entries left out.
pub fn readAll(r: Schema.Reader) Schema.Reader.Error![]const Repository {
    var out: std.ArrayList(Repository) = .empty;
    for (try r.children("repositories")) |c| {
        try c.known(&.{ "name", "path", "url", "ref", "site" });
        const name = try c.string("name") orelse "";
        const path = try c.string("path");
        const url = try c.string("url");
        const ref = try c.string("ref");
        if (!Schema.names.valid(name)) {
            try c.complain("name", "a repository needs a name: {s}", .{Schema.names.rule});
            continue;
        }
        const bad_url = if (url) |u| (if (address.fetchable(u)) null else u) else null;
        const bad_ref = if (ref) |x| (if (address.isRefName(x)) null else x) else null;
        for (out.items) |other| {
            if (std.mem.eql(u8, other.name, name)) {
                try c.complain("name", "'{s}' is the name of another repository too", .{name});
                break;
            }
        } else if ((path == null) == (url == null)) {
            try c.complain("", "a repository has a path (a checkout on disk) or a url, one of the two", .{});
        } else if (if (path) |had| (std.Io.Dir.path.isAbsolute(had) or std.mem.findScalar(u8, had, '\\') != null) else false) {
            try c.complain("path", "a path is written from the project's root, with forward slashes", .{});
        } else if (bad_url) |u| {
            try c.complain("url", "'{s}' is not an address Skein fetches from: {s}", .{ u, address.rule });
        } else if (bad_ref) |x| {
            try c.complain("ref", "'{s}' is not the name of a branch or tag", .{x});
        } else {
            try out.append(r.arena, .{
                .name = name,
                .path = if (path) |p| std.mem.trimEnd(u8, p, "/") else null,
                .url = url,
                .ref = ref,
                .site = if (try c.string("site")) |s| std.mem.trimEnd(u8, s, "/") else null,
            });
        }
    }
    return out.items;
}
