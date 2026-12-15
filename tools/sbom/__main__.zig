//! The software bill of materials of a release (#493), in SPDX 2.3 JSON,
//! from the files that pin its components; it fails when a component and
//! the components table of docs/swe/sdp.md do not match. From the
//! repository's root (CI's release job):
//!
//!     zig build sbom -- OUT.spdx.json COMMIT CREATED
//!
//! CREATED is the commit's time, as SPDX writes it (2026-12-15T12:00:00Z),
//! so that the same commit gives the same file.

const std = @import("std");
const Io = std.Io;

const Bom = @import("Bom.zig");
const spdx = @import("spdx.zig");
const table = @import("table.zig");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 4) {
        try Io.File.stderr().writeStreamingAll(io, "usage: sbom OUT.spdx.json COMMIT CREATED\n");
        std.process.exit(2);
    }
    const root = Io.Dir.cwd();
    const bom = try Bom.collect(arena, try inputsOf(arena, io, root, args[2]));
    const problems = try table.check(arena, bom, try read(arena, io, root, "docs/swe/sdp.md"));
    if (problems.len > 0) {
        for (problems) |p| try Io.File.stderr().writeStreamingAll(io, try arena.print("sbom: {s}\n", .{p}));
        std.process.exit(1);
    }
    var out: Io.Writer.Allocating = .init(arena);
    try spdx.write(arena, &out.writer, bom, args[2], args[3]);
    try root.writeFile(io, .{ .sub_path = args[1], .data = out.written() });
}

/// The files that pin the components, under `root`
pub fn inputsOf(arena: std.mem.Allocator, io: Io, root: Io.Dir, commit: []const u8) !Bom.Inputs {
    return .{
        .commit = commit,
        .zon = try read(arena, io, root, "build.zig.zon"),
        .mermaid_version = try read(arena, io, root, "vendor/mermaid/VERSION"),
        .mermaid_js = try read(arena, io, root, "vendor/mermaid/mermaid.min.js"),
        .package_json = try read(arena, io, root, "editors/vscode/package.json"),
        .lock_json = try read(arena, io, root, "editors/vscode/package-lock.json"),
    };
}

pub fn read(arena: std.mem.Allocator, io: Io, root: Io.Dir, path: []const u8) ![]const u8 {
    return root.readFileAlloc(io, path, arena, .limited(1 << 26));
}

test {
    _ = @import("_test/sbom.zig");
}
