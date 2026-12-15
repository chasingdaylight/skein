//! An error or a warning about a TaskJuggler file (#471): with tj3's ID for
//! it where tj3 gives one, and Skein's (`skein_...`) where Skein alone does.

const std = @import("std");

const Source = @import("Source.zig");

const Message = @This();

severity: Severity,
/// `undefined_macro`, `runaway_token`, `skein_environment`
id: []const u8,
at: Source.Position,
/// the macro call that brought the text; its outer calls are the call history
call: ?*const Source.Call = null,
text: []const u8,

pub const Severity = enum { @"error", warning };

/// Where the file has it: at the call when a macro brought the text (#480)
pub fn place(self: Message) Source.Position {
    return if (self.call) |c| c.site() else self.at;
}

/// The text and the ID, naming the macro and where its text is written when
/// a macro brought it
pub fn describe(self: Message, arena: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
    const c = self.call orelse return arena.print("{s} ({s})", .{ self.text, self.id });
    var top = c;
    while (top.outer) |o| top = o;
    return arena.print("{s} ({s}; through the macro '{s}', at {s}:{d})", .{ self.text, self.id, top.name, self.at.file, self.at.line });
}

/// `file:line: severity: text (id)` and a newline, as the commands print it
pub fn line(self: Message, arena: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
    const at = self.place();
    return arena.print("{s}:{d}: {t}: {s}\n", .{ at.file, at.line, self.severity, try self.describe(arena) });
}
