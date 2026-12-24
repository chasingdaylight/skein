//! What Skein's own exports wrote before #536 and #540 that tj3 refuses:
//! `extend` at the top level, `balance` in the project header, the
//! attribute `skein` in lowercase. Skein reads them, with a warning, so
//! that a plan it exported then still comes back.

const std = @import("std");

const Context = @import("Context.zig");
const Keyword = @import("Keyword.zig");
const Parser = @import("Parser.zig");
const Token = @import("../Token.zig");
const project = @import("project.zig");

const Error = Parser.Error;

/// The keyword `t` names where an old export wrote it, warned of; null when it is none
pub fn keyword(p: *Parser, context: Context.Name, t: Token) Error!?*const Keyword {
    if (context == .properties and t.is(.id, "extend")) {
        try p.scanner.report(.warning, "skein_old_export", t.at, t.call, "tj3 takes 'extend' only in the project header; Skein's exports before #540 wrote it here", .{});
        return &project.extend;
    }
    if (context == .project and t.is(.id, "balance")) {
        try p.scanner.report(.warning, "skein_old_export", t.at, t.call, "tj3 takes 'balance' only outside the project header; Skein's exports before #540 wrote it here", .{});
        return &project.balance;
    }
    return null;
}

/// Whether the attribute ID `id`, refused for its lowercase letter, is the one old exports wrote, warned of
pub fn lowercaseId(p: *Parser, id: Token) Error!bool {
    if (!std.mem.eql(u8, id.text, "skein")) return false;
    try p.scanner.report(.warning, "skein_old_export", id.at, id.call, "tj3 refuses an attribute ID that starts with a lowercase letter; Skein's exports before #536 wrote 'skein'", .{});
    return true;
}
