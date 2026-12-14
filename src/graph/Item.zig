//! One item, as its file or its marker gives it.

const std = @import("std");

const Schema = @import("../schema/Schema.zig");

const Item = @This();

id: []const u8,
type_name: []const u8,
/// the IDs it had before, which still name it (`aliases`)
aliases: []const []const u8 = &.{},
/// as written; null when the item names none (`effectiveStatus`)
status: ?[]const u8 = null,
category: ?[]const u8 = null,
/// the verification method the item names
verification: ?[]const u8 = null,
attributes: []const Attribute = &.{},
links: []const Link = &.{},
references: []const Reference = &.{},
/// the item's own Markdown, without that of its parts; empty for a
/// removed item
text: []const u8 = "",
/// the item this one is a part of: the item whose list it is an entry of
parent: ?[]const u8 = null,
/// the IDs of its parts, in order
parts: []const []const u8 = &.{},
/// from the project's root, with forward slashes
file: []const u8,
/// where the item is declared: its marker, or 1 for an item file
line: u32,
/// the last line of the item in its file, its parts included: the line
/// of its marker for a removed item
last_line: u32 = 0,
/// whether the item is a paragraph of a document, not a file of its own
in_document: bool = true,
/// its task in the plan (`Graph.plan`), the other half of a work item
task: ?u32 = null,

pub const Attribute = struct {
    name: []const u8,
    /// for an attribute with several values (`list = true`), them joined by ", "
    value: []const u8,
    /// an attribute with several values: each; empty for one with one
    values: []const []const u8 = &.{},
    /// 0 when the place is not known (front matter)
    line: u32 = 0,
};

pub const Link = struct {
    type_name: []const u8,
    target: []const u8,
    line: u32 = 0,
};

/// A reference to another item in the item's text
pub const Reference = struct {
    target: []const u8,
    line: u32,
    column: u32,
};

/// Whether the item is written in the plan's files only: a task with no
/// document of its own
pub fn inPlan(self: *const Item) bool {
    return self.task != null and (std.mem.endsWith(u8, self.file, ".tjp") or std.mem.endsWith(u8, self.file, ".tji"));
}

/// The item's status: the one it names, else the first of its type's
pub fn effectiveStatus(self: *const Item, item_type: *const Schema.ItemType) []const u8 {
    return self.status orelse item_type.statuses[0];
}

/// Whether the item is removed: its ID stays taken and nothing may point to it
pub fn isTombstone(self: *const Item, item_type: *const Schema.ItemType) bool {
    const tombstone = item_type.tombstone orelse return false;
    return std.mem.eql(u8, self.effectiveStatus(item_type), tombstone);
}

pub fn attribute(self: *const Item, name: []const u8) ?[]const u8 {
    for (self.attributes) |a| {
        if (std.mem.eql(u8, a.name, name)) return a.value;
    }
    return null;
}

/// Whether the attribute `name` has the value `value`: is it, or, for one
/// with several values, has it among them
pub fn hasValue(self: *const Item, name: []const u8, value: []const u8) bool {
    for (self.attributes) |a| {
        if (!std.mem.eql(u8, a.name, name)) continue;
        if (a.values.len == 0) return std.mem.eql(u8, a.value, value);
        for (a.values) |v| if (std.mem.eql(u8, v, value)) return true;
        return false;
    }
    return false;
}
