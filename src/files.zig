//! Finding a project's files.

const std = @import("std");
const Io = std.Io;

/// Directories that hold no sources: build outputs and caches. Directories
/// whose names start with a dot are not entered either.
const skipped = [_][]const u8{ "zig-out", "zig-pkg", "node_modules" };

/// The files under `dir` (a path from `root`) whose names end in one of
/// `suffixes`, as paths from `root` with forward slashes, in order. Links
/// under it are not followed; `dir` itself, when a link takes it out of
/// `root`, is `error.OutsideRoot` (#505).
pub fn list(io: Io, arena: std.mem.Allocator, root: Io.Dir, dir: []const u8, suffixes: []const []const u8) ![]const []const u8 {
    if (!try staysInside(io, arena, root, dir)) return error.OutsideRoot;
    var d = try root.openDir(io, dir, .{ .iterate = true });
    defer d.close(io);
    var walker = try d.walkSelectively(arena);
    defer walker.deinit();
    var out: std.ArrayList([]const u8) = .empty;
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory) {
            if (!skip(entry.basename)) try walker.enter(io, entry);
            continue;
        }
        if (entry.kind != .file or !endsWithAny(entry.basename, suffixes)) continue;
        const path = if (std.mem.eql(u8, dir, ".")) try arena.dupe(u8, entry.path) else try arena.print("{s}/{s}", .{ dir, entry.path });
        std.mem.replaceScalar(u8, path, '\\', '/');
        try out.append(arena, path);
    }
    std.mem.sort([]const u8, out.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lt);
    return out.items;
}

/// Whether `path` (from `root`), every link in it followed, is still under
/// `root`: a link committed to a repository may point anywhere (#505). A
/// path that is not there is: opening it says so.
pub fn staysInside(io: Io, arena: std.mem.Allocator, root: Io.Dir, path: []const u8) !bool {
    const real = root.realPathFileAlloc(io, path, arena) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return true,
    };
    const top = root.realPathFileAlloc(io, ".", arena) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return false,
    };
    if (!std.mem.startsWith(u8, real, top)) return false;
    if (real.len == top.len) return true;
    const last = top[top.len - 1];
    return last == '/' or last == '\\' or real[top.len] == '/' or real[top.len] == '\\';
}

/// Whether a directory named `name` is left out: a build output, a cache, or
/// hidden
pub fn skip(name: []const u8) bool {
    if (name.len > 0 and name[0] == '.') return true;
    for (skipped) |s| {
        if (std.mem.eql(u8, name, s)) return true;
    }
    return false;
}

fn endsWithAny(name: []const u8, suffixes: []const []const u8) bool {
    for (suffixes) |s| {
        if (std.ascii.endsWithIgnoreCase(name, s)) return true;
    }
    return false;
}

// req: items.sources
const testing = std.testing;

test "files are listed in order, without caches and hidden directories" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    for ([_][]const u8{ "src/b", "src/.cache", "src/zig-out", "other" }) |path| try tmp.dir.createDirPath(io, path);
    for ([_][]const u8{ "src/z.zig", "src/b/a.ZIG", "src/b/notes.md", "src/.cache/x.zig", "src/zig-out/y.zig", "other/o.zig", "top.c" }) |path| {
        try tmp.dir.writeFile(io, .{ .sub_path = path, .data = "" });
    }
    const in_src = try list(io, arena.allocator(), tmp.dir, "src", &.{".zig"});
    try testing.expectEqual(2, in_src.len);
    try testing.expectEqualStrings("src/b/a.ZIG", in_src[0]);
    try testing.expectEqualStrings("src/z.zig", in_src[1]);

    const everywhere = try list(io, arena.allocator(), tmp.dir, ".", &.{ ".zig", ".c" });
    try testing.expectEqual(4, everywhere.len);
    try testing.expectEqualStrings("other/o.zig", everywhere[0]);
    try testing.expectEqualStrings("top.c", everywhere[3]);
}

test "a source that a link takes out of the root is refused (#505)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    for ([_][]const u8{ "p/docs", "outside" }) |path| try tmp.dir.createDirPath(io, path);
    try tmp.dir.writeFile(io, .{ .sub_path = "outside/secret.md", .data = "" });
    try tmp.dir.writeFile(io, .{ .sub_path = "p/docs/a.md", .data = "" });
    var p = try tmp.dir.openDir(io, "p", .{});
    defer p.close(io);
    try testing.expect(try staysInside(io, a, p, "docs"));
    try testing.expect(try staysInside(io, a, p, "docs/a.md"));
    try testing.expect(!try staysInside(io, a, p, ".."));
    try testing.expect(!try staysInside(io, a, p, "../outside/secret.md"));
    // a link: made only where the system lets this user make one
    p.symLink(io, "../outside", "linked", .{ .is_directory = true }) catch return error.SkipZigTest;
    try testing.expect(!try staysInside(io, a, p, "linked"));
    try testing.expectError(error.OutsideRoot, list(io, a, p, "linked", &.{".md"}));
}

/// Writes `data` to `path` (from `root`) when there is no file there; false
/// when there is one, which is left as it is
pub fn writeNew(io: Io, root: Io.Dir, path: []const u8, data: []const u8) !bool {
    if (root.access(io, path, .{})) |_| return false else |_| {}
    if (Io.Dir.path.dirnamePosix(path)) |d| try root.createDirPath(io, d);
    try root.writeFile(io, .{ .sub_path = path, .data = data });
    return true;
}
