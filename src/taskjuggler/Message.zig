//! An error or a warning about a TaskJuggler file (#471): with tj3's ID for
//! it where tj3 gives one, and Skein's (`skein_...`) where Skein alone does.

const Source = @import("Source.zig");

severity: Severity,
/// `undefined_macro`, `runaway_token`, `skein_environment`
id: []const u8,
at: Source.Position,
/// the macro call that brought the text; its outer calls are the call history
call: ?*const Source.Call = null,
text: []const u8,

pub const Severity = enum { @"error", warning };
