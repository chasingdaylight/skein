//! Finding a project's files, and reading them without taking a file that
//! cannot be read for one that is not there (#451).

const std = @import("std");
const Io = std.Io;

const Report = @import("Report.zig");

/// Directories that hold no sources: build outputs and caches. Directories
/// whose names start with a dot are not entered either.
const skipped = [_][]const u8{ "zig-out", "zig-pkg", "node_modules" };

/// The files under `dir` (a path from `root`) whose names end in one of
/// `suffixes`, as paths from `root` with forward slashes, in order. Links
/// under it are not followed; `dir` itself, when a link takes it out of
/// `root`, is `error.OutsideRoot` (#505).
pub fn list(arena: std.mem.Allocator, io: Io, root: Io.Dir, dir: []const u8, suffixes: []const []const u8) ![]const []const u8 {
    if (!try staysInside(arena, io, root, dir)) return error.OutsideRoot;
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
pub fn staysInside(arena: std.mem.Allocator, io: Io, root: Io.Dir, path: []const u8) !bool {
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
    const in_src = try list(arena.allocator(), io, tmp.dir, "src", &.{".zig"});
    try testing.expectEqual(2, in_src.len);
    try testing.expectEqualStrings("src/b/a.ZIG", in_src[0]);
    try testing.expectEqualStrings("src/z.zig", in_src[1]);

    const everywhere = try list(arena.allocator(), io, tmp.dir, ".", &.{ ".zig", ".c" });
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
    try testing.expect(try staysInside(a, io, p, "docs"));
    try testing.expect(try staysInside(a, io, p, "docs/a.md"));
    try testing.expect(!try staysInside(a, io, p, ".."));
    try testing.expect(!try staysInside(a, io, p, "../outside/secret.md"));
    // a link: made only where the system lets this user make one
    p.symLink(io, "../outside", "linked", .{ .is_directory = true }) catch return error.SkipZigTest;
    try testing.expect(!try staysInside(a, io, p, "linked"));
    try testing.expectError(error.OutsideRoot, list(a, io, p, "linked", &.{".md"}));
}

/// What the file `path` (from `root`) holds; empty when there is none. A
/// file that is there and cannot be read is an error, never an empty file,
/// so that what is written back from it does not lose what it holds
pub fn readOrEmpty(arena: std.mem.Allocator, io: Io, root: Io.Dir, path: []const u8, limit: Io.Limit) Io.Dir.ReadFileAllocError![]const u8 {
    return root.readFileAlloc(io, path, arena, limit) catch |e| switch (e) {
        error.FileNotFound => "",
        else => return e,
    };
}

/// What the file `path` (from `root`) holds; null when it cannot be read,
/// with a warning in `report` that names it, why, and what is left undone
/// (`undone`, such as "it is not rendered"): output left incomplete says so
pub fn readOrWarn(arena: std.mem.Allocator, io: Io, root: Io.Dir, path: []const u8, limit: Io.Limit, report: *Report, undone: []const u8) std.mem.Allocator.Error!?[]const u8 {
    return root.readFileAlloc(io, path, arena, limit) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {
            try report.warn(path, 0, 0, "cannot read the file ({t}); {s}", .{ e, undone });
            return null;
        },
    };
}

/// Writes `data` to `path` (from `root`) when there is no file there; false
/// when there is one, which is left as it is
pub fn writeNew(io: Io, root: Io.Dir, path: []const u8, data: []const u8) !bool {
    if (root.access(io, path, .{})) |_| return false else |_| {}
    if (Io.Dir.path.dirnamePosix(path)) |d| try root.createDirPath(io, d);
    try root.writeFile(io, .{ .sub_path = path, .data = data });
    return true;
}

// req: principle.no-silent-mistakes
test "a file that cannot be read is neither empty nor left out without a word (#451)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    try tmp.dir.writeFile(io, .{ .sub_path = "config.toml", .data = "x = 1\n" });
    // a directory in a file's place: there, and not readable as a file
    try tmp.dir.createDirPath(io, "locked.md");
    try testing.expectEqualStrings("x = 1\n", try readOrEmpty(a, io, tmp.dir, "config.toml", .limited(1 << 10)));
    try testing.expectEqualStrings("", try readOrEmpty(a, io, tmp.dir, "gone.toml", .limited(1 << 10)));
    if (readOrEmpty(a, io, tmp.dir, "locked.md", .limited(1 << 10))) |_| return error.TestUnexpectedResult else |_| {}

    var report: Report = .{ .arena = a };
    try testing.expectEqualStrings("x = 1\n", (try readOrWarn(a, io, tmp.dir, "config.toml", .limited(1 << 10), &report, "it is not rendered")) orelse return error.TestUnexpectedNull);
    try testing.expectEqual(null, try readOrWarn(a, io, tmp.dir, "locked.md", .limited(1 << 10), &report, "it is not rendered"));
    try testing.expectEqual(1, report.warnings.items.len);
    try testing.expectEqualStrings("locked.md", report.warnings.items[0].file);
    try testing.expect(std.mem.startsWith(u8, report.warnings.items[0].message, "cannot read the file ("));
    try testing.expect(std.mem.endsWith(u8, report.warnings.items[0].message, "); it is not rendered"));
    try testing.expect(report.ok());
}
