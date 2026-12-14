//! The state of a plan being built from the parser's tree (#471): what
//! `build.zig`, `attrs.zig` and `refs.zig` share.

const std = @import("std");
const Allocator = std.mem.Allocator;

const Context = @import("../grammar/Context.zig");
const Message = @import("../Message.zig");
const Token = @import("../Token.zig");
const Plan = @import("Plan.zig");
const Property = @import("Property.zig");

const Builder = @This();

pub const Error = Allocator.Error;

const kinds = @typeInfo(Property.Kind).@"enum".field_names.len;

arena: Allocator,
plan: *Plan,
/// the attributes `extend` declares, of tasks and of resources
extensions: [2][]const Context.Attr,
/// properties of each kind declared so far, for the IDs made up
counts: [kinds]u32 = @splat(0),
/// the parents an include's prefixes give the top-level properties of its file, by kind
prefix: [kinds]?u32 = @splat(null),

pub fn report(b: *Builder, severity: Message.Severity, id: []const u8, t: Token, comptime fmt: []const u8, args: anytype) Error!void {
    try b.plan.messages.append(b.arena, .{ .severity = severity, .id = id, .at = t.at, .call = t.call, .text = try b.arena.print(fmt, args) });
}

/// What the keyword `word` is in a property of `p`'s kind: its own, or the user's (`extend`)
pub fn findAttr(b: *const Builder, p: *const Property, word: []const u8) ?Context.Attr {
    if (Context.find(p.context, word)) |at| return at;
    const e: usize = switch (p.kind) {
        .task => 0,
        .resource => 1,
        else => return null,
    };
    for (b.extensions[e]) |at| if (std.mem.eql(u8, at.keyword.word, word)) return at;
    return null;
}

/// `id`, written in the file being read as a reference to a property of
/// `kind`, under the prefix its include gives that kind, as tj3 reads it
pub fn prefixed(b: *Builder, kind: Property.Kind, id: []const u8) Error![]const u8 {
    const prefix = b.prefix[@backingInt(kind)] orelse return id;
    return b.arena.print("{s}.{s}", .{ b.plan.get(prefix).full_id, id });
}

/// The property of `kind` a reference `id` names, in the file being read
pub fn find(b: *Builder, kind: Property.Kind, id: []const u8) Error!?u32 {
    return b.plan.find(kind, try b.prefixed(kind, id));
}

/// The property of `kind` the reference `t` names, recorded as a use of it;
/// read under a prefix, recorded as such
pub fn ref(b: *Builder, kind: Property.Kind, t: Token) Error!?u32 {
    const full = try b.underPrefix(kind, t);
    const i = b.plan.find(kind, full) orelse return null;
    try b.use(t, i);
    return i;
}

/// `t`, a reference to a property of `kind`, under the prefix of the file
/// it is written in; recorded where there is one
pub fn underPrefix(b: *Builder, kind: Property.Kind, t: Token) Error![]const u8 {
    const full = try b.prefixed(kind, t.text);
    if (b.prefix[@backingInt(kind)] != null) try b.plan.prefixed.append(b.arena, .{ .token = t, .id = full });
    return full;
}

/// Records that `t` names the property `i`
pub fn use(b: *Builder, t: Token, i: u32) Error!void {
    try b.plan.uses.append(b.arena, .{ .token = t, .property = i });
}

/// The task an absolute ID names, under the task prefix of the file it is written in
pub fn task(b: *Builder, id: []const u8) Error!?u32 {
    return b.find(.task, id);
}

/// Why a reference of `kind` in the file being read finds nothing, where
/// its include's prefix is the reason; else nothing
pub fn whyNot(b: *const Builder, kind: Property.Kind) []const u8 {
    if (kind != .resource and kind != .account) return "";
    if (b.prefix[@backingInt(kind)] == null) return "";
    return " (tj3 puts the include's prefix before it, and resource and account IDs are not nested)";
}
