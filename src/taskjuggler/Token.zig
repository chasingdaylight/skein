//! A token of TaskJuggler's language, as tj3's scanner divides the text
//! (#471): of its kinds, with where it is written and the macro call that
//! brought it.

const std = @import("std");

const Source = @import("Source.zig");

const Token = @This();

kind: Kind,
/// an ID's or a literal's text, a string's content, a macro's body
text: []const u8,
at: Source.Position,
/// the macro call that brought it; null in a file's own text
call: ?*const Source.Call = null,
value: Value = .none,

pub const Kind = enum {
    /// `a`
    id,
    /// `plan:` before a scenario's value; the text without the colon
    id_with_colon,
    /// `a.b`
    absolute_id,
    date,
    /// `9:00`
    time,
    /// `1.5`, `.5`
    float,
    integer,
    string,
    /// a character of its own: `{`, `-`, `!`, or one of `<=`, `>=`, `!=`
    literal,
    /// a macro's body, `[ ... ]`
    macro_body,
    /// the end of a file read
    end_of_file,
    /// the end of all the text
    end_of_text,

    /// The kind's name in an error that expects it, as tj3 names it
    pub fn tjName(kind: Kind) []const u8 {
        return switch (kind) {
            .id => ":ID",
            .id_with_colon => ":ID_WITH_COLON",
            .absolute_id => ":ABSOLUTE_ID",
            .date => ":DATE",
            .time => ":TIME",
            .float => ":FLOAT",
            .integer => ":INTEGER",
            .string => ":STRING",
            .literal => ":LITERAL",
            .macro_body => ":MACRO",
            .end_of_file => "<END>",
            .end_of_text => "<EOT>",
        };
    }
};

pub const Value = union(enum) {
    none,
    integer: i64,
    float: f64,
    /// seconds from midnight: `9:00` is 32400, `24:00` 86400
    time: u32,
    date: Date,
};

/// A date as written; the zone, when given, in minutes east of UTC
pub const Date = struct {
    year: u16,
    month: u8,
    day: u8,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
    zone: ?i16 = null,
};

pub fn is(self: Token, kind: Kind, text: []const u8) bool {
    return self.kind == kind and std.mem.eql(u8, self.text, text);
}
