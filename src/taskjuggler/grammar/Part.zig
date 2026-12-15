//! What a keyword of TaskJuggler's language takes after it, one part at a
//! time, in Skein's own notation: the table of what tj3 accepts, written
//! from the syntax the manual gives each keyword (#471).

// cspell:ignore isleaf

const Context = @import("Context.zig").Name;

pub const Part = union(enum) {
    /// an ID, named for an error that expects it: `resource`
    id: []const u8,
    /// `a.b` or `a`
    absolute_id: []const u8,
    /// a task from where it is referenced: `!a`, `a.b`, `a`
    task_ref: []const u8,
    string: []const u8,
    integer: []const u8,
    /// an integer or a float
    number: []const u8,
    /// a date, or one reckoned from a date: `%{2027-03-01 + 5d}`
    date: []const u8,
    /// `9:00`
    time: []const u8,
    /// one of these words
    word: []const []const u8,
    /// a literal: `-`, `%`, `*`
    literal: []const u8,
    /// a number and a unit of these: `5 d`
    duration: []const []const u8,
    /// a duration that may be negative, a lead: `-2 d`, Skein's extension (#461)
    gap: []const []const u8,
    /// `<date> - <date>` or `<date> + <duration>`; `.end_optional` the date alone too
    interval: enum { end_required, end_optional },
    /// a logical expression: `@all`, `isleaf()`, `a & ~b`
    expression,
    /// flags joined by `|` and `&`
    flag_expression,
    /// these parts, or none; the first decides
    optional: []const Part,
    /// these parts, then `,` and them again, as often as written
    list: []const Part,
    /// a list in which tj3 refuses its first item written again, `duplicate_in_list`
    set: []const Part,
    /// one of these, by its first part
    choice: []const []const Part,
    /// `{ ... }`: the keywords of a context, in braces; `.optional` or not
    block: Block,
    /// a macro's body, `[ ... ]`
    macro_body,
    /// `plan:`, a scenario's ID and a colon
    scenario,

    pub const Block = struct { context: Context, optional: bool = true };
};

/// The units of a duration, as most keywords take them
pub const units: []const []const u8 = &.{ "min", "h", "d", "w", "m", "y" };

pub fn id(comptime name: []const u8) Part {
    return .{ .id = name };
}

pub fn string(comptime name: []const u8) Part {
    return .{ .string = name };
}

pub fn word(comptime words: []const []const u8) Part {
    return .{ .word = words };
}

pub fn optional(comptime parts: []const Part) Part {
    return .{ .optional = parts };
}

pub fn list(comptime parts: []const Part) Part {
    return .{ .list = parts };
}

pub fn set(comptime parts: []const Part) Part {
    return .{ .set = parts };
}

pub fn block(comptime context: Context) Part {
    return .{ .block = .{ .context = context } };
}

pub fn required(comptime context: Context) Part {
    return .{ .block = .{ .context = context, .optional = false } };
}

pub const duration: Part = .{ .duration = units };
pub const gap: Part = .{ .gap = units };
pub const date: Part = .{ .date = "date" };
