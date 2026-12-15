//! The tree of pages: groups, places on the site, front pages, editions.

const std = @import("std");
const testing = std.testing;

const content = @import("../content.zig");
const pages = @import("../pages.zig");
const portable = @import("../portable.zig");

const tree =
    \\# a comment
    \\guides Guides
    \\  quickstart Quickstart
    \\skein swe/ Skein itself
    \\  requirements/readme Requirements
    \\  requirements/items Items
    \\
;

test "pages.txt gives groups and their pages" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const groups = try pages.parse(arena.allocator(), tree);
    try testing.expectEqual(2, groups.len);
    try testing.expectEqualStrings("skein", groups[1].dir);
    try testing.expectEqualStrings("Skein itself", groups[1].title);
    try testing.expectEqualStrings("swe/", groups[1].folder);
    try testing.expectEqualStrings("", groups[0].folder);
    try testing.expectEqualStrings("requirements/items", groups[1].pages[1].path);
    try testing.expectEqualStrings("Items", groups[1].pages[1].title);
    try testing.expectError(error.PageOutsideGroup, pages.parse(arena.allocator(), "  quickstart Quickstart\n"));
}

test "a page goes to its group, in its folder or (in an older edition) not, a readme is its directory's front page, each edition has its own" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const groups = try pages.parse(a, tree);
    var found = [_]content.Page{
        content.parse("index", "# Skein\n\nHome.\n"),
        content.parse("quickstart", "# Quickstart\n\nFrom nothing to a project. Then more.\n"),
        content.parse("swe/requirements/readme", "# The requirements of Skein\n\nWhat Skein does.\n"),
        content.parse("swe/requirements/items", "# Items\n\nText.\n"),
        content.parse("v0.2.0/quickstart", "# Quickstart\n\nOlder.\n"),
        content.parse("v0.2.0/requirements/items", "# Items\n\nOlder, before the folder.\n"),
        content.parse("stray", "# Stray\n\nNot listed.\n"),
    };
    const placed = try pages.place(a, groups, &found);
    const at = struct {
        fn site(list: []const content.Page, slug: []const u8) ?content.Page {
            for (list) |p| if (std.mem.eql(u8, p.slug, slug)) return p;
            return null;
        }
    };
    try testing.expectEqualStrings("index", (at.site(placed, "index") orelse return error.TestUnexpectedNull).site);
    try testing.expectEqualStrings("guides/quickstart", (at.site(placed, "quickstart") orelse return error.TestUnexpectedNull).site);
    try testing.expectEqualStrings("Quickstart", (at.site(placed, "quickstart") orelse return error.TestUnexpectedNull).title);
    try testing.expectEqualStrings("quickstart.html", (at.site(placed, "quickstart") orelse return error.TestUnexpectedNull).former orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("skein/requirements/index", (at.site(placed, "swe/requirements/readme") orelse return error.TestUnexpectedNull).site);
    try testing.expectEqualStrings("skein/requirements", portable.siteSlug(at.site(placed, "swe/requirements/readme") orelse return error.TestUnexpectedNull));
    try testing.expectEqualStrings("Requirements", (at.site(placed, "swe/requirements/readme") orelse return error.TestUnexpectedNull).nav_title);
    try testing.expectEqualStrings("requirements/index.html", (at.site(placed, "swe/requirements/readme") orelse return error.TestUnexpectedNull).former orelse return error.TestUnexpectedNull);
    try testing.expectEqualStrings("v0.2.0/guides/quickstart", (at.site(placed, "v0.2.0/quickstart") orelse return error.TestUnexpectedNull).site);
    try testing.expectEqual(null, (at.site(placed, "v0.2.0/quickstart") orelse return error.TestUnexpectedNull).former);
    try testing.expectEqualStrings("skein/requirements/items", (at.site(placed, "swe/requirements/items") orelse return error.TestUnexpectedNull).site);
    try testing.expectEqualStrings("v0.2.0/skein/requirements/items", (at.site(placed, "v0.2.0/requirements/items") orelse return error.TestUnexpectedNull).site);
    try testing.expectEqualStrings("stray", (at.site(placed, "stray") orelse return error.TestUnexpectedNull).site);

    // the front pages: the group's pages at the top of docs/ and the front pages of directories
    const guides = at.site(placed, "guides/index") orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("Guides", guides.title);
    try testing.expectEqualStrings("- [Quickstart](../quickstart.md): From nothing to a project.\n", guides.body);
    const skein = at.site(placed, "skein/index") orelse return error.TestUnexpectedNull;
    try testing.expectEqualStrings("- [Requirements](../swe/requirements/readme.md): What Skein does.\n", skein.body);
    try testing.expect(at.site(placed, "v0.2.0/guides/index") != null);
    try testing.expect(at.site(placed, "v0.2.0/skein/index") == null);
    // in the order of pages.txt: a group before its pages
    try testing.expect(guides.sortorder < (at.site(placed, "quickstart") orelse return error.TestUnexpectedNull).sortorder);
    try testing.expect((at.site(placed, "quickstart") orelse return error.TestUnexpectedNull).sortorder < skein.sortorder);
}

test "an edition is a release's directory" {
    try testing.expectEqualStrings("0.2.0", content.editionOf("v0.2.0/quickstart") orelse return error.TestUnexpectedNull);
    try testing.expect(content.editionOf("vscode") == null);
    try testing.expectEqualStrings("requirements/items", content.withoutEdition("v1.10.3/requirements/items"));
}
