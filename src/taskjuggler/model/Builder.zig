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

/// The task an absolute ID names, under the task prefix of the file it is written in
pub fn task(b: *Builder, id: []const u8) Error!?u32 {
    const prefix = b.prefix[@backingInt(Property.Kind.task)] orelse return b.plan.find(.task, id);
    return b.plan.find(.task, try b.arena.print("{s}.{s}", .{ b.plan.get(prefix).full_id, id }));
}
