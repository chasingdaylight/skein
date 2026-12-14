//! `include` (#471; the fourth reading on #457, questions 4 and 14): the
//! file it names is read as a body of its own, in the context the include
//! is written in, and ends with that file, so no block spans two files.
//! The token after the include, if the parser has looked at it already,
//! is read after the included file, as tj3 does; it may be the end of the
//! file the include is written in.

const std = @import("std");

const Context = @import("Context.zig");
const Parser = @import("Parser.zig");
const Tree = @import("Tree.zig");

const Error = Parser.Error;

/// The nodes of the file the include `node` names, as a block; absent when it is not read
pub fn include(p: *Parser, node: Tree.Node, context: Context.Name) Error!Tree.Value {
    const name = node.values[0].token;
    const s = p.scanner;
    if (!std.mem.endsWith(u8, name.text, ".tji")) {
        try s.report(.@"error", "bad_include_suffix", name.at, name.call, "an included file's name ends in .tji: '{s}'", .{name.text});
        return .absent;
    }
    if (!p.has_project) {
        try s.report(.@"error", "include_before_project", name.at, name.call, "a file is included before the project header", .{});
        return .absent;
    }
    const loaded = try p.loader.read(p.loader.ctx, p.arena, name.at.file, name.text) orelse {
        try s.report(.@"error", "bad_include", name.at, name.call, "cannot read the included file '{s}'", .{name.text});
        return .absent;
    };
    for (p.including.items) |f| if (std.mem.eql(u8, f, loaded.path)) {
        try s.report(.@"error", "include_recursion", name.at, name.call, "'{s}' includes itself", .{loaded.path});
        return .absent;
    };
    const held = p.look;
    p.look = null;
    try s.include(loaded.path, loaded.text);
    try p.including.append(p.arena, loaded.path);
    const nodes = try p.body(context, .file);
    _ = p.including.pop();
    p.look = held;
    return .{ .block = nodes };
}
