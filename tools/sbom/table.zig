//! The SBOM against the components table of docs/swe/sdp.md (#493): each
//! component that needs a row has one, and each row names a component.

const std = @import("std");
const Allocator = std.mem.Allocator;

const Bom = @import("Bom.zig");

const heading = "### Components";

/// What does not match, one line each; none when all do
pub fn check(arena: Allocator, bom: Bom, sdp: []const u8) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    const rows = try firstCells(arena, sdp);
    if (rows.len == 0) {
        try out.append(arena, "docs/swe/sdp.md has no components table under " ++ heading);
        return out.items;
    }
    for (bom.packages) |p| {
        const row = p.row orelse continue;
        for (rows) |cell| {
            if (std.mem.startsWith(u8, cell, row)) break;
        } else try out.append(arena, try arena.print("{s} {s} has no row in the components table of docs/swe/sdp.md (one beginning with {s})", .{ p.name, p.version, row }));
    }
    for (rows) |cell| {
        for (bom.packages) |p| {
            const row = p.row orelse continue;
            if (std.mem.startsWith(u8, cell, row)) break;
        } else try out.append(arena, try arena.print("the row \"{s}\" of the components table of docs/swe/sdp.md names no component of the release", .{cell}));
    }
    return out.items;
}

/// The first cell of each row of the table under the heading
fn firstCells(arena: Allocator, sdp: []const u8) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    const after = if (std.mem.startsWith(u8, sdp, heading ++ "\n"))
        heading.len + 1
    else if (std.mem.find(u8, sdp, "\n" ++ heading ++ "\n")) |at| at + heading.len + 2 else return out.items;
    var lines = std.mem.splitScalar(u8, sdp[after..], '\n');
    var in_table = false;
    var header = true;
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (std.mem.startsWith(u8, line, "#")) break;
        if (!std.mem.startsWith(u8, line, "|")) {
            if (in_table) break;
            continue;
        }
        in_table = true;
        // the header and the line under it
        if (header or std.mem.startsWith(u8, line, "| ---")) {
            header = false;
            continue;
        }
        const end = std.mem.findPos(u8, line, 1, " | ") orelse line.len;
        try out.append(arena, std.mem.trim(u8, line[1..end], " "));
    }
    return out.items;
}
