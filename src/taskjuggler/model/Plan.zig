//! A TaskJuggler plan as tj3 understands its file (#471): the project, its
//! scenarios, and its tasks, resources, accounts, shifts and reports with
//! every attribute written or inherited, each traced to where it is written.

const std = @import("std");

const Context = @import("../grammar/Context.zig");
const Message = @import("../Message.zig");
const Tree = @import("../grammar/Tree.zig");
const Token = @import("../Token.zig");
const Property = @import("Property.zig");

const Plan = @This();

pub const Scenario = struct {
    id: []const u8,
    name: []const u8,
    parent: ?u32 = null,
    /// where it is declared; null for the one tj3 makes when none is
    token: ?Token = null,
    /// scheduled and reported (`active`, else its parent's; #481)
    active: bool = true,
};

/// A journal entry (`journalentry`) and the property it is written in; null for the project
pub const Journal = struct { node: *const Tree.Node, property: ?u32 };

/// A reference to a property: the token that names it, and which
pub const Use = struct { token: Token, property: u32 };

/// A reference read under an include's prefix: the token, and the full ID it was read as
pub const Prefixed = struct { token: Token, id: []const u8 };

/// the project header's node
header: ?*const Tree.Node = null,
scenarios: std.ArrayList(Scenario) = .empty,
/// the top level: the project header's attributes and those written outside any property
global: Property,
properties: std.ArrayList(Property) = .empty,
/// the references written to properties, each as resolved (#480)
uses: std.ArrayList(Use) = .empty,
/// the references read under an include's prefix, found or not, for an export to write in full (#582)
prefixed: std.ArrayList(Prefixed) = .empty,
/// the flags declared with `flags`
flags: std.ArrayList([]const u8) = .empty,
/// kept but belonging to no property: time and status sheets, navigators, macros
others: std.ArrayList(*const Tree.Node) = .empty,
/// the journal entries, in the order written (#482)
journal: std.ArrayList(Journal) = .empty,
messages: std.ArrayList(Message) = .empty,
/// the attributes `extend` declares, of tasks and of resources
extensions: [2][]const Context.Attr = .{ &.{}, &.{} },

/// Whether `extend task` declares the attribute `name`
pub fn extendsTask(self: *const Plan, name: []const u8) bool {
    for (self.extensions[0]) |a| if (std.mem.eql(u8, a.keyword.word, name)) return true;
    return false;
}

/// The scenario `id`, by index
pub fn scenario(self: *const Plan, id: []const u8) ?u32 {
    for (self.scenarios.items, 0..) |s, i| if (std.mem.eql(u8, s.id, id)) return @intCast(i);
    return null;
}

/// Whether scenario `s` is `of` or derives from it
pub fn derives(self: *const Plan, s: u32, of: u32) bool {
    var c: ?u32 = s;
    while (c) |x| : (c = self.scenarios.items[x].parent) if (x == of) return true;
    return false;
}

/// The property of `kind` with the full ID `full_id`, by index
pub fn find(self: *const Plan, kind: Property.Kind, full_id: []const u8) ?u32 {
    for (self.properties.items, 0..) |p, i| if (p.kind == kind and std.mem.eql(u8, p.full_id, full_id)) return @intCast(i);
    return null;
}

pub fn get(self: *Plan, i: u32) *Property {
    return &self.properties.items[i];
}

/// The property at the top of the tree `i` is in
pub fn root(self: *Plan, i: u32) u32 {
    var r = i;
    while (self.get(r).parent) |p| r = p;
    return r;
}

pub fn hasFlag(self: *const Plan, flag: []const u8) bool {
    for (self.flags.items) |f| if (std.mem.eql(u8, f, flag)) return true;
    return false;
}
