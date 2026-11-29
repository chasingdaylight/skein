//! `skein rewrite-fingerprints`: writes again, in the current form, the
//! records made with a fingerprint as Skein computed it before 0.2.1 (#324,
//! #329), of items that have not changed since: reviews of links and of
//! citations, approvals, test results and pins. A signed approval is left
//! as it is: its signature is that of the commit that recorded its line.
//! `skein check` says how many there are.

const std = @import("std");
const Io = std.Io;

const Approvals = @import("../graph/Approvals.zig");
const Network = @import("../network/Network.zig");
const Results = @import("../results/Results.zig");
const Reviews = @import("../graph/Reviews.zig");
const Schema = @import("../schema/Schema.zig");
const Workspace = @import("Workspace.zig");
const cli = @import("../cli.zig");
const fingerprint = @import("../graph/fingerprint.zig");
const record = @import("../network/record.zig");
const signatures = @import("../graph/signatures.zig");

/// How many records are in the earlier form, by kind
pub const Counts = struct {
    links: usize = 0,
    citations: usize = 0,
    approvals: usize = 0,
    results: usize = 0,
    pins: usize = 0,
    /// signed approvals in the earlier form, which are left as they are
    signed: usize = 0,

    /// the records that are rewritten
    pub fn total(self: Counts) usize {
        return self.links + self.citations + self.approvals + self.results + self.pins;
    }

    /// "2 reviews of links, 1 approval", of those there are
    pub fn describe(self: Counts, arena: std.mem.Allocator) ![]const u8 {
        var parts: std.ArrayList([]const u8) = .empty;
        const kinds = [_]struct { n: usize, one: []const u8, many: []const u8 }{
            .{ .n = self.links, .one = "review of a link", .many = "reviews of links" },
            .{ .n = self.citations, .one = "review of a citation", .many = "reviews of citations" },
            .{ .n = self.approvals, .one = "approval", .many = "approvals" },
            .{ .n = self.results, .one = "test result", .many = "test results" },
            .{ .n = self.pins, .one = "pin", .many = "pins" },
        };
        for (kinds) |k| {
            if (k.n > 0) try parts.append(arena, try arena.print("{d} {s}", .{ k.n, if (k.n == 1) k.one else k.many }));
        }
        return std.mem.join(arena, ", ", parts.items);
    }
};

/// The records a project keeps, as read
pub const Records = struct {
    reviews: *Reviews,
    approvals: *Approvals,
    results: *const Results,
};

pub fn run(io: Io, arena: std.mem.Allocator, options: cli.RewriteFingerprints) !Workspace.Outcome {
    var ws = switch (try Workspace.open(io, arena, options.common)) {
        .ok => |ws| ws,
        .failed => |outcome| return outcome,
    };
    defer ws.close();
    if (!ws.items_read) return ws.problems();
    // the records must be readable, or writing them again would lose some
    const before = ws.report.problems.items.len;
    var reviews = try Reviews.load(io, arena, ws.root, &ws.report);
    var approvals = try Approvals.load(io, arena, ws.root, &ws.report);
    const results = try Results.load(io, arena, ws.root, &ws.project, &ws.graph, .{}, &ws.report);
    if (ws.report.problems.items.len > before) return ws.problems();

    const found = try find(arena, &ws, .{ .reviews = &reviews, .approvals = &approvals, .results = &results });
    if (!options.dry_run) try write(io, arena, &ws, .{ .reviews = &reviews, .approvals = &approvals, .results = &results }, found);
    const counts = found.counts;
    var out: std.ArrayList(u8) = .empty;
    if (counts.total() == 0) {
        try out.appendSlice(arena, "skein: no record is in the form of before 0.2.1\n");
    } else {
        try out.print(arena, "skein: {s} in the current form: {s}\n", .{ if (options.dry_run) "would write" else "wrote", try counts.describe(arena) });
    }
    if (counts.signed > 0) try out.print(arena, "skein: left {d} signed approval{s} as {s}: a signature covers the record as it was committed\n", .{ counts.signed, if (counts.signed == 1) "" else "s", if (counts.signed == 1) "it is" else "they are" });
    return .{ .text = out.items };
}

/// The records in the earlier form, made current in `records`, and the
/// files `write` is to write again
pub const Found = struct {
    counts: Counts,
    reviews: []const []const u8,
    citations: []const []const u8,
    approvals: []const []const u8,
    /// by results file: each "ID=fingerprint" there, and what replaces it
    results: std.array_hash_map.String(std.ArrayList([2][]const u8)),
    /// the pins, as they are to be written
    pins: []const record.Entry,
};

/// Finds the records in the earlier form, and makes them current in
/// `records`; nothing is written
pub fn find(arena: std.mem.Allocator, ws: *const Workspace, records: Records) std.mem.Allocator.Error!Found {
    var counts: Counts = .{};
    const schema = &ws.project.schema;
    const graph = &ws.graph;

    // reviews of links, then of citations
    var files: std.ArrayList([]const u8) = .empty;
    for (graph.items) |*item| {
        for (item.links) |link| {
            const link_type = schema.linkType(link.type_name) orelse continue;
            if (!link_type.review) continue;
            const recorded = try records.reviews.get(arena, item.id, link.type_name, link.target) orelse continue;
            if (!try Reviews.targetInEarlierForm(arena, schema, graph, link.target, recorded)) continue;
            const fp = (try Reviews.targetFingerprint(arena, schema, graph, link.target)).?;
            try records.reviews.put(arena, item.id, link.type_name, link.target, &fp);
            try addFile(arena, &files, try Reviews.fileOf(arena, item));
            counts.links += 1;
        }
    }
    var cite_files: std.ArrayList([]const u8) = .empty;
    for (ws.citations.all) |c| {
        const set = ws.project.citationSet(c.set) orelse continue;
        if (!set.review) continue;
        const recorded = try records.reviews.getCitation(arena, c) orelse continue;
        if (!try Reviews.targetInEarlierForm(arena, schema, graph, c.target, recorded)) continue;
        const fp = (try Reviews.targetFingerprint(arena, schema, graph, c.target)).?;
        try records.reviews.putCitation(arena, c, &fp);
        try addFile(arena, &cite_files, try Reviews.citationFileOf(arena, c.file));
        counts.citations += 1;
    }

    // approvals, but for those whose signature covers their line
    var approval_files: std.ArrayList([]const u8) = .empty;
    for (records.approvals.all.items) |*a| {
        const item = graph.find(a.item) orelse continue;
        if (!try fingerprint.inEarlierForm(arena, graph, schema, item, a.fingerprint)) continue;
        if (schema.itemType(item.type_name)) |item_type| if (signatures.needed(item_type, a.as)) {
            counts.signed += 1;
            continue;
        };
        a.fingerprint = try arena.dupe(u8, &try fingerprint.of(arena, graph, schema, item));
        try addFile(arena, &approval_files, try Approvals.fileOf(arena, item));
        counts.approvals += 1;
    }

    // test results, in whichever format their file has: each "ID=fingerprint" in place
    var by_file: std.array_hash_map.String(std.ArrayList([2][]const u8)) = .empty;
    for (records.results.all) |r| {
        var rewritten = false;
        for (r.fingerprints) |pair| {
            const eq = std.mem.findScalar(u8, pair, '=') orelse continue;
            const id = pair[0..eq];
            if (!try Reviews.targetInEarlierForm(arena, schema, graph, id, pair[eq + 1 ..])) continue;
            const fp = (try Reviews.targetFingerprint(arena, schema, graph, id)).?;
            const entry = try by_file.getOrPut(arena, r.source);
            if (!entry.found_existing) entry.value_ptr.* = .empty;
            try entry.value_ptr.append(arena, .{ pair, try arena.print("{s}={s}", .{ id, &fp }) });
            rewritten = true;
        }
        if (rewritten) counts.results += 1;
    }

    // pins of the other repositories, at the commits they name
    const entries = try arena.dupe(record.Entry, ws.network.recorded.entries);
    // pins are read as recorded: `check --current` has no pins to compare
    if (ws.common.state == .recorded) for (entries) |*entry| {
        const m = ws.network.member(entry.name) orelse continue;
        if (m.unavailable != null or m.submodule) continue;
        const now = try Network.ofProject(arena, &m.graph, &m.project.schema);
        if (std.mem.eql(u8, now, entry.fingerprint)) continue;
        if (!std.mem.eql(u8, try Network.ofProjectForm(arena, &m.graph, &m.project.schema, .before_0_2_1), entry.fingerprint)) continue;
        entry.fingerprint = now;
        counts.pins += 1;
    };

    return .{ .counts = counts, .reviews = files.items, .citations = cite_files.items, .approvals = approval_files.items, .results = by_file, .pins = entries };
}

/// Writes again the files of the records `find` made current
pub fn write(io: Io, arena: std.mem.Allocator, ws: *const Workspace, records: Records, found: Found) !void {
    try records.reviews.write(io, arena, ws.root, &ws.project.schema, &ws.graph, found.reviews);
    try records.reviews.writeCitations(io, arena, ws.root, &ws.project, &ws.citations, found.citations);
    try records.approvals.write(io, arena, ws.root, &ws.graph, found.approvals);
    for (found.results.keys(), found.results.values()) |file, pairs| {
        var text = try ws.root.readFileAlloc(io, file, arena, .limited(1 << 26));
        for (pairs.items) |p| text = try std.mem.replaceOwned(u8, arena, text, p[0], p[1]);
        try ws.root.writeFile(io, .{ .sub_path = file, .data = text });
    }
    if (found.counts.pins > 0) try ws.root.writeFile(io, .{ .sub_path = record.file, .data = try record.render(arena, .{ .entries = found.pins, .reached = ws.network.recorded.reached }) });
}

fn addFile(arena: std.mem.Allocator, files: *std.ArrayList([]const u8), file: []const u8) !void {
    if (!Schema.names.contains(files.items, file)) try files.append(arena, file);
}

test {
    _ = @import("_test/rewrite_fingerprints.zig");
}
