//! The schedule attributes of the work items, which the plan holds once it
//! is migrated (#479): each attribute of a planning role taken out of its
//! item's marker or front matter, the text, links and status kept.

const std = @import("std");
const Io = std.Io;

const Item = @import("../graph/Item.zig");
const Schema = @import("../schema/Schema.zig");
const attribute = @import("../edit/attribute.zig");

const Error = std.mem.Allocator.Error;

pub const File = struct { path: []const u8, text: []const u8 };

pub const Stripped = struct {
    /// the files changed, with their new text
    files: []const File,
    /// the attributes taken out
    count: usize,
    /// what could not be taken out
    notes: []const []const u8,
};

/// The files of `items` without the attributes of their types' planning roles
pub fn strip(io: Io, arena: std.mem.Allocator, root: Io.Dir, schema: *const Schema, items: []const Item) Error!Stripped {
    var texts: std.array_hash_map.String([]const u8) = .empty;
    var notes: std.ArrayList([]const u8) = .empty;
    var count: usize = 0;
    for (items) |*item| {
        const t = schema.itemType(item.type_name) orelse continue;
        const p = t.planning orelse continue;
        for (item.attributes) |a| {
            if (!isRole(&p.roles.values, a.name)) continue;
            const e = try texts.getOrPut(arena, item.file);
            if (!e.found_existing) e.value_ptr.* = root.readFileAlloc(io, item.file, arena, .limited(1 << 26)) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {
                    _ = texts.swapRemove(item.file);
                    try notes.append(arena, try arena.print("{s}: cannot read it, so its schedule attributes stay", .{item.file}));
                    break;
                },
            };
            const before = e.value_ptr.*;
            var after = before;
            if (a.line > 0) {
                // an attribute with several values may be written once for each
                while (try attribute.markerRemove(arena, after, a.line, a.name)) |less| {
                    if (less.len == after.len) break;
                    after = less;
                }
            } else after = try attribute.frontMatterRemove(arena, before, a.name) orelse before;
            if (std.mem.eql(u8, after, before)) {
                try notes.append(arena, try arena.print("{s}:{d}: {s}: cannot take '{s}' out; take it out by hand", .{ item.file, if (a.line > 0) a.line else item.line, item.id, a.name }));
                continue;
            }
            e.value_ptr.* = after;
            count += 1;
        }
    }
    var files: std.ArrayList(File) = .empty;
    var it = texts.iterator();
    while (it.next()) |e| try files.append(arena, .{ .path = e.key_ptr.*, .text = e.value_ptr.* });
    return .{ .files = files.items, .count = count, .notes = notes.items };
}

fn isRole(roles: []const ?[]const u8, name: []const u8) bool {
    for (roles) |r| if (r) |attr| if (std.mem.eql(u8, attr, name)) return true;
    return false;
}
