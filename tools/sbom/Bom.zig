//! What a release holds, from the files that pin it (#493): Skein's
//! program with Zig's standard library and mermaid.js, and the VS Code
//! extension with the npm packages its lock file installs for production.

// cspell:ignore NOASSERTION
const std = @import("std");
const Allocator = std.mem.Allocator;
const json = std.json;

const Bom = @This();

pub const Checksum = struct { algorithm: []const u8, value: []const u8 };

pub const Package = struct {
    /// what follows `SPDXRef-` in its SPDX identifier
    id: []const u8,
    name: []const u8,
    version: []const u8,
    license: []const u8,
    download: []const u8,
    purl: ?[]const u8 = null,
    checksum: ?Checksum = null,
    comment: ?[]const u8 = null,
    application: bool = false,
    /// how its row of the components table in docs/swe/sdp.md begins; null
    /// for Skein's own and a package that comes with another's row
    row: ?[]const u8 = null,
};

pub const Relationship = struct { from: []const u8, kind: []const u8, to: []const u8 };

/// The files that pin the components, as text
pub const Inputs = struct {
    commit: []const u8,
    /// build.zig.zon
    zon: []const u8,
    /// vendor/mermaid/VERSION and vendor/mermaid/mermaid.min.js
    mermaid_version: []const u8,
    mermaid_js: []const u8,
    /// editors/vscode/package.json and package-lock.json
    package_json: []const u8,
    lock_json: []const u8,
};

pub const Error = error{ NoVersion, BadPackageFile, BadLockFile } || Allocator.Error;

pub const repository = "https://github.com/chasingdaylight/skein";

version: []const u8,
packages: []const Package,
relationships: []const Relationship,

pub fn collect(arena: Allocator, in: Inputs) Error!Bom {
    const version = zonString(in.zon, ".version") orelse return error.NoVersion;
    const zig = zonString(in.zon, ".minimum_zig_version") orelse return error.NoVersion;
    const mermaid = std.mem.trim(u8, in.mermaid_version, " \t\r\n");
    var packages: std.ArrayList(Package) = .empty;
    var relationships: std.ArrayList(Relationship) = .empty;

    try packages.append(arena, .{
        .id = "skein",
        .name = "skein",
        .version = version,
        .license = "MIT",
        .download = try arena.print("git+{s}.git@{s}", .{ repository, in.commit }),
        .purl = try arena.print("pkg:github/chasingdaylight/skein@v{s}", .{version}),
        .application = true,
    });
    try packages.append(arena, .{
        .id = "zig-std",
        .name = "Zig standard library",
        .version = zig,
        .license = "MIT",
        .download = try arena.print("https://ziglang.org/download/{s}/", .{zig}),
        .purl = try arena.print("pkg:generic/zig@{s}", .{zig}),
        .row = "Zig's standard library",
    });
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(in.mermaid_js, &digest, .{});
    try packages.append(arena, .{
        .id = "npm-mermaid",
        .name = "mermaid",
        .version = mermaid,
        .license = "MIT",
        .download = try arena.print("https://registry.npmjs.org/mermaid/-/mermaid-{s}.tgz", .{mermaid}),
        .purl = try arena.print("pkg:npm/mermaid@{s}", .{mermaid}),
        .comment = try arena.print("Its dist/mermaid.min.js is built into skein and written beside the pages it renders; SHA-256 {x}.", .{&digest}),
        .row = "mermaid.js",
    });
    try relationships.append(arena, .{ .from = "skein", .kind = "CONTAINS", .to = "zig-std" });
    try relationships.append(arena, .{ .from = "skein", .kind = "CONTAINS", .to = "npm-mermaid" });

    try extension(arena, in, &packages, &relationships);
    return .{ .version = version, .packages = packages.items, .relationships = relationships.items };
}

/// The extension, and the packages of its lock file that are not for development
fn extension(arena: Allocator, in: Inputs, packages: *std.ArrayList(Package), relationships: *std.ArrayList(Relationship)) Error!void {
    const manifest = json.parseFromSliceLeaky(json.Value, arena, in.package_json, .{}) catch return error.BadPackageFile;
    const name = stringIn(manifest, "name") orelse return error.BadPackageFile;
    const publisher = stringIn(manifest, "publisher") orelse return error.BadPackageFile;
    try packages.append(arena, .{
        .id = "skein-vscode",
        .name = try arena.print("{s}.{s}", .{ publisher, name }),
        .version = stringIn(manifest, "version") orelse return error.BadPackageFile,
        .license = stringIn(manifest, "license") orelse "NOASSERTION",
        .download = try arena.print("git+{s}.git@{s}#editors/vscode", .{ repository, in.commit }),
        .application = true,
    });
    const lock = json.parseFromSliceLeaky(json.Value, arena, in.lock_json, .{}) catch return error.BadLockFile;
    if (lock != .object) return error.BadLockFile;
    const all = (lock.object.get("packages") orelse return error.BadLockFile);
    if (all != .object) return error.BadLockFile;
    for (all.object.keys(), all.object.values()) |path, p| {
        const at = std.mem.findLast(u8, path, "node_modules/") orelse continue;
        if (p != .object or isTrue(p.object.get("dev"))) continue;
        const npm = path[at + "node_modules/".len ..];
        const version = stringIn(p, "version") orelse return error.BadLockFile;
        try packages.append(arena, .{
            .id = try npmId(arena, npm),
            .name = npm,
            .version = version,
            .license = stringIn(p, "license") orelse "NOASSERTION",
            .download = stringIn(p, "resolved") orelse "NOASSERTION",
            .purl = try arena.print("pkg:npm/{s}@{s}", .{ try purlName(arena, npm), version }),
            .checksum = try checksumOf(arena, stringIn(p, "integrity")),
        });
        if (p.object.get("dependencies")) |deps| if (deps == .object) for (deps.object.keys()) |dep| {
            try relationships.append(arena, .{ .from = try npmId(arena, npm), .kind = "DEPENDS_ON", .to = try npmId(arena, dep) });
        };
    }
    // the direct dependencies, each with its row of the table
    if (manifest.object.get("dependencies")) |deps| if (deps == .object) for (deps.object.keys()) |dep| {
        try relationships.append(arena, .{ .from = "skein-vscode", .kind = "DEPENDS_ON", .to = try npmId(arena, dep) });
        for (packages.items) |*p| {
            if (std.mem.eql(u8, p.name, dep)) p.row = try arena.print("`{s}`", .{dep});
        }
    };
}

/// The string of `key = "..."` in a ZON file
fn zonString(zon: []const u8, key: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, zon, '\n');
    while (lines.next()) |line| {
        const t = std.mem.trim(u8, line, " \t\r");
        if (!std.mem.startsWith(u8, t, key)) continue;
        const rest = std.mem.trim(u8, t[key.len..], " ");
        if (!std.mem.startsWith(u8, rest, "= \"")) continue;
        const end = std.mem.findScalarPos(u8, rest, 3, '"') orelse continue;
        return rest[3..end];
    }
    return null;
}

fn stringIn(v: json.Value, key: []const u8) ?[]const u8 {
    if (v != .object) return null;
    const s = v.object.get(key) orelse return null;
    return if (s == .string) s.string else null;
}

fn isTrue(v: ?json.Value) bool {
    const b = v orelse return false;
    return b == .bool and b.bool;
}

/// An SPDX identifier's letters, digits, `.` and `-` for an npm name
fn npmId(arena: Allocator, npm: []const u8) Allocator.Error![]const u8 {
    const out = try arena.print("npm-{s}", .{std.mem.trimStart(u8, npm, "@")});
    for (out) |*c| {
        if (!std.ascii.isAlphanumeric(c.*) and c.* != '.' and c.* != '-') c.* = '-';
    }
    return out;
}

/// A scoped name's `@` encoded, as a purl has it
fn purlName(arena: Allocator, npm: []const u8) Allocator.Error![]const u8 {
    return if (std.mem.startsWith(u8, npm, "@")) arena.print("%40{s}", .{npm[1..]}) else npm;
}

/// npm's `sha512-BASE64` as SPDX's algorithm and hex digest
fn checksumOf(arena: Allocator, integrity: ?[]const u8) Error!?Checksum {
    const s = integrity orelse return null;
    const prefix = "sha512-";
    if (!std.mem.startsWith(u8, s, prefix)) return null;
    var raw: [64]u8 = undefined;
    const decoder = std.base64.standard.Decoder;
    const n = decoder.calcSizeForSlice(s[prefix.len..]) catch return error.BadLockFile;
    if (n != raw.len) return error.BadLockFile;
    decoder.decode(&raw, s[prefix.len..]) catch return error.BadLockFile;
    return .{ .algorithm = "SHA512", .value = try arena.print("{x}", .{&raw}) };
}
