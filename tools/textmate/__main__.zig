//! Writes the TextMate grammar of TaskJuggler's language into the VS Code
//! extension (`zig build textmate`), from Skein's keyword tables (#480).

const std = @import("std");

const skein = @import("skein");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const text = try skein.taskjuggler_textmate.grammar(arena);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = skein.taskjuggler_textmate.path, .data = text });
}
