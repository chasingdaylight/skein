//! Which entries of the plan's journal are which comments on the forge
//! (#601), kept in `.skein/journal.toml` by `skein journal post` and
//! `take`, so that neither writes an entry or a comment twice, nor back what
//! the other wrote. One sorted line per comment, by its issue and the time
//! the forge gives it:
//!
//!     "example/plan#12"."2027-03-05T14:00:00Z" = { author = "ann", task = "rel.design", entry = "2027-03-05 14:00 Started" }

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const Project = @import("../Project.zig");
const Report = @import("../Report.zig");
const record_files = @import("../graph/record_files.zig");
const toml = @import("../toml.zig");
const write = @import("../toml/write.zig");

const JournalLinks = @This();

pub const file = Project.dir_name ++ "/journal.toml";
const header = "# Which entries of the plan's journal are which comments on the forge, written by skein. Do not edit: use 'skein journal'.\n";

links: std.ArrayList(Link) = .empty,

pub const Link = struct {
    /// `owner/repo#12`
    issue: []const u8,
    /// the comment's time, as the forge gives it
    created: []const u8,
    /// the comment's author on the forge
    author: []const u8,
    /// the task's full ID
    task: []const u8,
    /// the entry, as `entryKey` gives it
    entry: []const u8,
};

/// The links of the file; none where there is none. A file that is no
/// record is reported
pub fn load(io: Io, arena: Allocator, root: Io.Dir, report: *Report) Allocator.Error!JournalLinks {
    var out: JournalLinks = .{};
    const text = root.readFileAlloc(io, file, arena, .limited(1 << 24)) catch return out;
    var diag: toml.Diagnostic = .{};
    const table = toml.parse(arena, text, &diag) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidToml => {
            try report.add(file, diag.line, diag.column, "{s}", .{diag.message});
            return out;
        },
    };
    out.read(arena, table) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.NotRecords => try report.add(file, 0, 0, "this is no record of the journal's comments; skein writes it, with 'skein journal'", .{}),
    };
    return out;
}

fn read(self: *JournalLinks, arena: Allocator, table: *const toml.Table) !void {
    for (table.keys()) |issue| {
        const comments = table.get(issue).?;
        if (comments != .table) return error.NotRecords;
        for (comments.table.keys()) |created| {
            const v = comments.table.get(created).?;
            if (v != .table) return error.NotRecords;
            var fields: [3][]const u8 = undefined;
            for ([_][]const u8{ "author", "task", "entry" }, &fields) |name, *f| {
                const x = v.table.get(name) orelse return error.NotRecords;
                if (x != .string) return error.NotRecords;
                f.* = x.string;
            }
            try self.links.append(arena, .{ .issue = issue, .created = created, .author = fields[0], .task = fields[1], .entry = fields[2] });
        }
    }
}

/// Whether the entry `entry` of the task `task` is linked to a comment
pub fn hasEntry(self: *const JournalLinks, task: []const u8, entry: []const u8) bool {
    for (self.links.items) |l| if (std.mem.eql(u8, l.task, task) and std.mem.eql(u8, l.entry, entry)) return true;
    return false;
}

/// Whether the comment of `issue` made at `created` is linked to an entry
pub fn hasComment(self: *const JournalLinks, issue: []const u8, created: []const u8) bool {
    for (self.links.items) |l| if (std.mem.eql(u8, l.issue, issue) and std.mem.eql(u8, l.created, created)) return true;
    return false;
}

pub fn add(self: *JournalLinks, arena: Allocator, link: Link) Allocator.Error!void {
    try self.links.append(arena, link);
}

/// Writes the file; with no links it is deleted
pub fn save(self: *const JournalLinks, io: Io, arena: Allocator, root: Io.Dir) !void {
    var lines: std.ArrayList([]const u8) = .empty;
    for (self.links.items) |l| {
        try lines.append(arena, try arena.print("\"{s}\".\"{s}\" = {{ author = {s}, task = {s}, entry = {s} }}\n", .{
            try record_files.escape(arena, l.issue), try record_files.escape(arena, l.created),
            try write.string(arena, l.author),       try write.string(arena, l.task),
            try write.string(arena, l.entry),
        }));
    }
    try record_files.write(io, arena, root, file, header, lines.items);
}

/// What tells an entry from the others of its task: its date, time and headline (`2027-03-05 14:00 Started`)
pub fn entryKey(arena: Allocator, on: []const u8, minute: u16, headline: []const u8) Allocator.Error![]const u8 {
    return arena.print("{s} {d:0>2}:{d:0>2} {s}", .{ on, minute / 60, minute % 60, headline });
}

const testing = std.testing;

test "links are written as sorted lines and read back" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var j: JournalLinks = .{};
    try j.add(a, .{ .issue = "example/plan#12", .created = "2027-03-05T14:00:00Z", .author = "ann", .task = "rel.design", .entry = "2027-03-05 14:00 Said \"go\"" });
    try j.add(a, .{ .issue = "example/plan#3", .created = "2027-03-01T09:00:00Z", .author = "bob", .task = "rel", .entry = "2027-03-01 09:00 Begun" });
    try j.save(testing.io, a, tmp.dir);
    var report: Report = .{ .arena = a };
    const again = try load(testing.io, a, tmp.dir, &report);
    try testing.expect(report.ok());
    try testing.expectEqual(2, again.links.items.len);
    try testing.expect(again.hasEntry("rel.design", "2027-03-05 14:00 Said \"go\""));
    try testing.expect(!again.hasEntry("rel", "2027-03-05 14:00 Said \"go\""));
    try testing.expect(again.hasComment("example/plan#3", "2027-03-01T09:00:00Z"));
    try testing.expect(!again.hasComment("example/plan#3", "2027-03-01T09:00:01Z"));
    try testing.expectEqualStrings("2027-03-05 09:05 Begun", try entryKey(a, "2027-03-05", 9 * 60 + 5, "Begun"));
}
