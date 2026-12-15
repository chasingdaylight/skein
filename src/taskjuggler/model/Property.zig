//! A task, a resource, an account, a shift or a report of a TaskJuggler plan,
//! or the top level (#471): its ID, name and place in its tree, and every
//! attribute written for it or inherited, as the parser read it, by scenario.

const std = @import("std");

const Context = @import("../grammar/Context.zig");
const Keyword = @import("../grammar/Keyword.zig");
const Tree = @import("../grammar/Tree.zig");
const Token = @import("../Token.zig");

const Property = @This();

pub const Kind = enum { project, task, resource, account, shift, report };

kind: Kind,
/// the context of its block: which keywords it takes
context: Context.Name,
/// its own ID: `design`, or one made up, `_Task_3`
id: []const u8,
/// a task's or a report's parents' IDs and its own, with dots; the others' own
full_id: []const u8,
name: []const u8,
/// where it is declared
token: Token,
/// the node that declares it; null for the top level
node: ?*const Tree.Node = null,
parent: ?u32 = null,
children: std.ArrayList(u32) = .empty,
/// tasks it adopted (`adopt`): children that keep their own parent
adopted: std.ArrayList(u32) = .empty,
attrs: std.ArrayList(Attr) = .empty,

/// An attribute's value for one scenario, or for all when it is not scenario-specific
pub const Attr = struct {
    keyword: *const Keyword,
    scenario: ?u32,
    /// what was written: one node, or a list attribute's nodes in the order given
    nodes: []const *const Tree.Node,
    /// copied from the parent, the top level or a scenario above, not written for it
    inherited: bool = false,
};

/// The value of the keyword named `name` (`start`, `flags.task`) for `scenario`
pub fn value(self: *const Property, name: []const u8, scenario: ?u32) ?Attr {
    for (self.attrs.items) |a| {
        if (!std.mem.eql(u8, a.keyword.name(), name)) continue;
        if (if (a.scenario) |had| (if (scenario) |want| had == want else true) else true) return a;
    }
    return null;
}

/// The slot of `keyword` for `scenario`
pub fn slot(self: *Property, keyword: *const Keyword, scenario: ?u32) ?*Attr {
    for (self.attrs.items) |*a| if (a.keyword == keyword and a.scenario == scenario) return a;
    return null;
}
