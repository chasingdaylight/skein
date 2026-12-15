//! The redirects from where Jekyll put the pages (#331).

const std = @import("std");
const testing = std.testing;

const content = @import("../content.zig");
const pages = @import("../pages.zig");
const redirects = @import("../redirects.zig");

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

test "each old address redirects to the page's new one, relatively" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const groups = try pages.parse(a, "guides Guides\n  quickstart Quickstart\nskein Skein itself\n  requirements/readme Requirements\n  requirements/items Items\n");
    var found = [_]content.Page{
        content.parse("index", "# Skein\n"),
        content.parse("quickstart", "# Quickstart & more\n"),
        content.parse("requirements/readme", "# The requirements\n"),
        content.parse("requirements/items", "# Items\n"),
        content.parse("v0.2.0/quickstart", "# Quickstart\n"),
    };
    const placed = try pages.place(a, groups, &found);
    var seen: usize = 0;
    for (placed) |page| {
        const former = page.former orelse continue;
        seen += 1;
        const html = try redirects.render(a, former, page);
        const want: []const u8 = if (std.mem.eql(u8, former, "quickstart.html"))
            "guides/quickstart/"
        else if (std.mem.eql(u8, former, "requirements/index.html"))
            "../skein/requirements/"
        else if (std.mem.eql(u8, former, "requirements/items.html"))
            "../skein/requirements/items/"
        else
            return error.TestUnexpectedResult;
        try expectContains(html, try std.fmt.allocPrint(a, "<link rel=\"canonical\" href=\"{s}\">", .{want}));
        try expectContains(html, try std.fmt.allocPrint(a, "<meta http-equiv=\"refresh\" content=\"0; url={s}\">", .{want}));
        // no domain: the site is served under more than one
        try testing.expect(std.mem.find(u8, html, "://") == null);
    }
    // the home page and the earlier editions' pages have no old address
    try testing.expectEqual(3, seen);
    for (placed) |page| if (std.mem.eql(u8, page.slug, "quickstart")) try expectContains(try redirects.render(a, page.former orelse return error.TestUnexpectedNull, page), "Quickstart &amp; more");
}
