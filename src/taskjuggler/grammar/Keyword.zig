//! A keyword of TaskJuggler's language: its word and what follows it (#471)

const Part = @import("Part.zig").Part;

/// as written: `start`
word: []const u8,
/// the manual's name for it where one word has several meanings: `start.report`
id: []const u8 = "",
parts: []const Part = &.{},
/// a list attribute: a value given again adds to it, not in its place
list: bool = false,
/// retired: tj3 warns of a deprecated keyword and refuses a removed one
support: enum { current, deprecated, removed } = .current,

pub fn name(self: @This()) []const u8 {
    return if (self.id.len > 0) self.id else self.word;
}
