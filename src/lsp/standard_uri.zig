//! The URIs of the standards Skein provides (#495): a standard's file is
//! not on disk, so the editor is given a `skein-standard` URI, the `file`
//! URI of the place it would have under the project's root with the scheme
//! changed. VS Code opens it read-only and asks the server for its text
//! (`skein/standardText`); the server reads it as that place in the project.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const scheme = "skein-standard";
const standard = scheme ++ "://";
const file = "file://";

/// Whether `uri` is a standard's
pub fn isStandard(uri: []const u8) bool {
    return uri.len >= standard.len and std.ascii.eqlIgnoreCase(uri[0..standard.len], standard);
}

/// `uri` as a `file` URI: a standard's names the place it would have; any
/// other is itself
pub fn asFile(a: Allocator, uri: []const u8) Allocator.Error![]const u8 {
    if (!isStandard(uri)) return uri;
    return std.mem.concat(a, u8, &.{ file, uri[standard.len..] });
}

/// The standard's URI of the `file` URI `uri`
pub fn asStandard(a: Allocator, uri: []const u8) Allocator.Error![]const u8 {
    std.debug.assert(std.mem.startsWith(u8, uri, file));
    return std.mem.concat(a, u8, &.{ standard, uri[file.len..] });
}

test "a standard's URI is the file URI of its place, with its own scheme" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const at = "file:///c%3A/p/standards/npr7150.2d/chapter-3.md";
    const std_uri = try asStandard(a, at);
    try std.testing.expectEqualStrings("skein-standard:///c%3A/p/standards/npr7150.2d/chapter-3.md", std_uri);
    try std.testing.expect(isStandard(std_uri));
    try std.testing.expectEqualStrings(at, try asFile(a, std_uri));
    try std.testing.expectEqualStrings(at, try asFile(a, at));
}
