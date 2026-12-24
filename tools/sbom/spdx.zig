//! An SBOM as an SPDX 2.3 document in JSON (#493).

// cspell:ignore SPDXID NOASSERTION
const std = @import("std");
const Allocator = std.mem.Allocator;

const Bom = @import("Bom.zig");

const Checksum = struct { algorithm: []const u8, checksumValue: []const u8 };
const Ref = struct { referenceCategory: []const u8 = "PACKAGE-MANAGER", referenceType: []const u8 = "purl", referenceLocator: []const u8 };

const Package = struct {
    SPDXID: []const u8,
    name: []const u8,
    versionInfo: []const u8,
    supplier: []const u8 = "NOASSERTION",
    downloadLocation: []const u8,
    filesAnalyzed: bool = false,
    licenseConcluded: []const u8,
    licenseDeclared: []const u8,
    copyrightText: []const u8 = "NOASSERTION",
    primaryPackagePurpose: []const u8,
    checksums: ?[]const Checksum = null,
    externalRefs: ?[]const Ref = null,
    comment: ?[]const u8 = null,
};

const Relationship = struct { spdxElementId: []const u8, relationshipType: []const u8, relatedSpdxElement: []const u8 };

const Document = struct {
    spdxVersion: []const u8 = "SPDX-2.3",
    dataLicense: []const u8 = "CC0-1.0",
    SPDXID: []const u8 = "SPDXRef-DOCUMENT",
    name: []const u8,
    documentNamespace: []const u8,
    creationInfo: struct { created: []const u8, creators: []const []const u8 },
    documentDescribes: []const []const u8,
    packages: []const Package,
    relationships: []const Relationship,
};

/// The document of `bom`; `created` is when, as SPDX writes it (`2026-12-15T12:00:00Z`)
pub fn write(arena: Allocator, w: *std.Io.Writer, bom: Bom, commit: []const u8, created: []const u8) (Allocator.Error || std.Io.Writer.Error)!void {
    var packages: std.ArrayList(Package) = .empty;
    var describes: std.ArrayList([]const u8) = .empty;
    for (bom.packages) |p| {
        const id = try ref(arena, p.id);
        if (p.application) try describes.append(arena, id);
        try packages.append(arena, .{
            .SPDXID = id,
            .name = p.name,
            .versionInfo = p.version,
            .downloadLocation = p.download,
            .licenseConcluded = p.license,
            .licenseDeclared = p.license,
            .primaryPackagePurpose = if (p.application) "APPLICATION" else "LIBRARY",
            .supplier = if (p.application) "Organization: chasingdaylight" else "NOASSERTION",
            .checksums = if (p.checksum) |c| try arena.dupe(Checksum, &.{.{ .algorithm = c.algorithm, .checksumValue = c.value }}) else null,
            .externalRefs = if (p.purl) |u| try arena.dupe(Ref, &.{.{ .referenceLocator = u }}) else null,
            .comment = p.comment,
        });
    }
    var relationships: std.ArrayList(Relationship) = .empty;
    for (describes.items) |id| try relationships.append(arena, .{ .spdxElementId = "SPDXRef-DOCUMENT", .relationshipType = "DESCRIBES", .relatedSpdxElement = id });
    for (bom.relationships) |r| try relationships.append(arena, .{ .spdxElementId = try ref(arena, r.from), .relationshipType = r.kind, .relatedSpdxElement = try ref(arena, r.to) });
    const doc: Document = .{
        .name = try arena.print("skein-v{s}", .{bom.version}),
        .documentNamespace = try arena.print("{s}/releases/tag/v{s}/sbom/{s}", .{ Bom.repository, bom.version, commit }),
        .creationInfo = .{ .created = created, .creators = &.{"Tool: skein's tools/sbom"} },
        .documentDescribes = describes.items,
        .packages = packages.items,
        .relationships = relationships.items,
    };
    try w.print("{f}\n", .{std.json.fmt(doc, .{ .whitespace = .indent_2, .emit_null_optional_fields = false })});
}

fn ref(arena: Allocator, id: []const u8) Allocator.Error![]const u8 {
    return arena.print("SPDXRef-{s}", .{id});
}
