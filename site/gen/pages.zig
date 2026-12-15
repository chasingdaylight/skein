//! The tree of pages (pages.txt): each page's place on the site, its order
//! and its title in the tree, and a front page for each group.

const std = @import("std");
const content = @import("content.zig");
const plain = @import("plain.zig");

const Page = content.Page;

pub const Group = struct {
    /// Its directory on the site: `guides`.
    dir: []const u8,
    title: []const u8,
    /// The folder under docs/ its pages are in, `swe/`; empty for docs/ itself.
    /// A page not in it is looked for where it is: the standards beside
    /// docs/, and the editions from before the folder.
    folder: []const u8 = "",
    /// The pages, by their path under the folder: `quickstart`, `requirements/items`.
    pages: []const Entry,
};

pub const Entry = struct { path: []const u8, title: []const u8 };

pub const ParseError = error{ OutOfMemory, PageOutsideGroup, EntryWithoutTitle };

/// pages.txt: `DIR TITLE` at the left starts a group (`DIR FOLDER/ TITLE`
/// for one whose pages are in a folder of docs/), `  PATH TITLE` indented
/// is a page of it; `#` starts a comment line. Allocated from `arena`.
pub fn parse(arena: std.mem.Allocator, text: []const u8) ParseError![]const Group {
    var groups: std.ArrayList(Group) = .empty;
    var entries: std.ArrayList(Entry) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, " \r");
        const trimmed = std.mem.trimStart(u8, line, " ");
        if (trimmed.len == 0 or trimmed[0] == '#') continue;
        const space = std.mem.findScalar(u8, trimmed, ' ') orelse return error.EntryWithoutTitle;
        const name = trimmed[0..space];
        var title = std.mem.trim(u8, trimmed[space..], " ");
        if (line.len == trimmed.len) {
            if (groups.items.len > 0) groups.items[groups.items.len - 1].pages = try entries.toOwnedSlice(arena);
            var folder: []const u8 = "";
            if (std.mem.cutScalar(u8, title, ' ')) |cut| if (std.mem.endsWith(u8, cut[0], "/")) {
                folder = cut[0];
                title = std.mem.trim(u8, cut[1], " ");
            };
            try groups.append(arena, .{ .dir = name, .title = title, .folder = folder, .pages = &.{} });
        } else {
            if (groups.items.len == 0) return error.PageOutsideGroup;
            try entries.append(arena, .{ .path = name, .title = title });
        }
    }
    if (groups.items.len > 0) groups.items[groups.items.len - 1].pages = try entries.toOwnedSlice(arena);
    return groups.items;
}

/// Places each page on the site by `groups` and orders them; adds a front
/// page for each group, in each edition that has a page of it. A page not
/// listed stays where it is under docs/, at the end, with a warning.
/// Returns the pages with the groups' front pages. Allocated from `arena`.
pub fn place(arena: std.mem.Allocator, groups: []const Group, pages: []Page) error{OutOfMemory}![]Page {
    var all: std.ArrayList(Page) = .empty;
    var order: i64 = 0;
    // the order of the groups and pages, the same in every edition
    var orders: std.StringHashMapUnmanaged(i64) = .empty;
    for (groups) |group| {
        order += 1;
        for (group.pages) |entry| {
            order += 1;
            try orders.put(arena, try key(arena, group, entry), order);
        }
    }
    for (pages) |*page| {
        const within = page.withinEdition();
        const prefix = editionPrefix(page.*);
        // its path under its group's folder: its place on the site
        var source = try indexed(arena, within);
        page.site = try std.fmt.allocPrint(arena, "{s}{s}", .{ prefix, source });
        if (find(groups, within)) |found| {
            source = try indexed(arena, found.entry.path);
            page.site = try std.fmt.allocPrint(arena, "{s}{s}/{s}", .{ prefix, found.group.dir, source });
            page.nav_title = found.entry.title;
            page.sortorder = orders.get(try key(arena, found.group, found.entry)) orelse 0;
        } else if (!std.mem.eql(u8, within, "index")) {
            std.debug.print("warning: {s}: not in pages.txt\n", .{page.slug});
        }
        // where Jekyll put the page before (#309), for links from before: a redirect (#331)
        if (page.edition() == null and !std.mem.eql(u8, source, "index")) {
            page.former = try std.fmt.allocPrint(arena, "{s}.html", .{source});
        }
        try all.append(arena, page.*);
    }
    try addFronts(arena, groups, &all);
    content.sort(all.items);
    return all.items;
}

const Found = struct { group: Group, entry: Entry };

/// The entry of the page at `path` under docs/, in its group's folder or
/// where it is
fn find(groups: []const Group, path: []const u8) ?Found {
    for (groups) |group| {
        const within = if (group.folder.len > 0 and std.mem.startsWith(u8, path, group.folder)) path[group.folder.len..] else path;
        for (group.pages) |entry| {
            if (std.mem.eql(u8, entry.path, within)) return .{ .group = group, .entry = entry };
        }
    }
    return null;
}

// an entry's key in the order: two groups may list the same path
fn key(arena: std.mem.Allocator, group: Group, entry: Entry) error{OutOfMemory}![]const u8 {
    return std.fmt.allocPrint(arena, "{s}/{s}", .{ group.dir, entry.path });
}

// `requirements/readme` as `requirements/index`: a directory's front page
fn indexed(arena: std.mem.Allocator, path: []const u8) error{OutOfMemory}![]const u8 {
    const slash = std.mem.findScalarLast(u8, path, '/');
    const name = if (slash) |s| path[s + 1 ..] else path;
    if (!content.isIndexName(name) or std.mem.eql(u8, name, "index")) return path;
    if (slash) |s| return std.fmt.allocPrint(arena, "{s}/index", .{path[0..s]});
    return "index";
}

fn editionPrefix(page: Page) []const u8 {
    const release = page.edition() orelse return "";
    return page.slug[0 .. release.len + 2];
}

// a front page per group and edition: the group's title and its pages,
// those at the top of docs/ and the front pages of directories
fn addFronts(arena: std.mem.Allocator, groups: []const Group, all: *std.ArrayList(Page)) error{OutOfMemory}!void {
    var prefixes: std.ArrayList([]const u8) = .empty;
    for (all.items) |page| {
        const prefix = editionPrefix(page);
        for (prefixes.items) |known| {
            if (std.mem.eql(u8, known, prefix)) break;
        } else try prefixes.append(arena, prefix);
    }
    const listed = all.items.len;
    for (prefixes.items) |prefix| {
        var order: i64 = 0;
        for (groups) |group| {
            order += 1;
            var body: std.ArrayList(u8) = .empty;
            for (group.pages) |entry| {
                order += 1;
                const slash = std.mem.findScalar(u8, entry.path, '/');
                if (if (slash) |had| !content.isIndexName(entry.path[had + 1 ..]) else false) continue;
                const page = pageAt(all.items[0..listed], prefix, group, entry) orelse continue;
                try body.print(arena, "- [{s}](../{s}.md)", .{ entry.title, page.withinEdition() });
                const words = try describe(arena, page);
                if (words.len > 0) try body.print(arena, ": {s}", .{words});
                try body.append(arena, '\n');
            }
            if (body.items.len == 0) continue;
            const slug = try std.fmt.allocPrint(arena, "{s}{s}/index", .{ prefix, group.dir });
            try all.append(arena, .{
                .slug = slug,
                .title = group.title,
                .nav_title = group.title,
                .sortorder = order - @as(i64, @intCast(group.pages.len)),
                .site = slug,
                .body = body.items,
            });
        }
    }
}

// the page of `entry` in the edition of `prefix`
fn pageAt(pages: []const Page, prefix: []const u8, group: Group, entry: Entry) ?Page {
    for (pages) |page| {
        if (!std.mem.startsWith(u8, page.slug, prefix)) continue;
        const path = page.slug[prefix.len..];
        if (std.mem.eql(u8, path, entry.path)) return page;
        if (std.mem.startsWith(u8, path, group.folder) and std.mem.eql(u8, path[group.folder.len..], entry.path)) return page;
    }
    return null;
}

/// The first sentence of the page's first paragraph, as plain text (from
/// cesiumlang.org's tools/ai/llms_txt.zig). Allocated from `arena`.
pub fn describe(arena: std.mem.Allocator, page: Page) error{OutOfMemory}![]const u8 {
    if (page.description) |d| return d;
    var paragraph: std.ArrayList(u8) = .empty;
    var in_fence = false;
    var lines = std.mem.splitScalar(u8, page.body, '\n');
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " ");
        if (std.mem.startsWith(u8, trimmed, "```")) in_fence = !in_fence;
        const prose = !in_fence and trimmed.len > 0 and std.mem.findScalar(u8, "#>|-*`<%", trimmed[0]) == null and
            !std.ascii.isDigit(trimmed[0]);
        if (!prose) {
            if (paragraph.items.len > 0) break;
            continue;
        }
        if (paragraph.items.len > 0) try paragraph.append(arena, ' ');
        try paragraph.appendSlice(arena, trimmed);
    }
    const words = try plain.text(arena, paragraph.items);
    const end = if (std.mem.find(u8, words, ". ")) |dot| dot + 1 else words.len;
    return if (end > 240) words[0..240] else words[0..end];
}
