//! Keywords tj3 has retired (#471; the fourth reading on #457, question
//! 11): a deprecated one is read with a warning, a removed one refused.
//! Which keywords are which is in their `support`; deprecated column IDs,
//! which are values and not keywords, are here.

// cspell:ignore hierarchindex

const std = @import("std");

const Keyword = @import("Keyword.zig");
const Parser = @import("Parser.zig");
const Token = @import("../Token.zig");
const Tree = @import("Tree.zig");

const Error = Parser.Error;

const columns = [_][]const u8{ "alertmessages", "alertsummaries", "completed", "hierarchindex", "journal_sub", "journalmessages", "journalsummaries", "wbs" };

/// Reports `kw` written at `t` if retired; whether it is still read
pub fn check(p: *Parser, kw: *const Keyword, t: Token) Error!bool {
    switch (kw.support) {
        .current => return true,
        .deprecated => {
            try p.scanner.report(.warning, "deprecated_keyword", t.at, t.call, "the keyword '{s}' is deprecated", .{t.text});
            return true;
        },
        .removed => {
            try p.scanner.report(.@"error", "removed_keyword", t.at, t.call, "the keyword '{s}' has been removed from the language", .{t.text});
            return false;
        },
    }
}

/// Warns of the deprecated column IDs of a `columns` read
pub fn checkColumns(p: *Parser, n: Tree.Node) Error!void {
    for (n.values[0].list) |item| {
        const t = item.group[0].token;
        for (columns) |c| if (std.mem.eql(u8, c, t.text))
            try p.scanner.report(.warning, "deprecated_keyword", t.at, t.call, "the column '{s}' is deprecated", .{t.text});
    }
}
