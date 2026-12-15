//! A redirect from where Jekyll put a page before #322 (`quickstart.html`)
//! to where it is now (`guides/quickstart/`): a small page, with relative
//! addresses since the site is served under more than one domain (#331).

// cspell:ignore noindex

const std = @import("std");
const content = @import("content.zig");
const portable = @import("portable.zig");

/// The address of `page` seen from `from`, a file's path on the site:
/// `../skein/requirements/` from `requirements/index.html`
pub fn relative(arena: std.mem.Allocator, from: []const u8, page: content.Page) error{OutOfMemory}![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (from) |c| {
        if (c == '/') try out.appendSlice(arena, "../");
    }
    const slug = portable.siteSlug(page);
    try out.appendSlice(arena, slug);
    if (slug.len > 0) try out.append(arena, '/');
    // the home page, seen from the root
    if (out.items.len == 0) try out.appendSlice(arena, "./");
    return out.items;
}

/// The redirect page at `former`, the page's old address; the fragment of
/// the address is kept where scripts run
pub fn render(arena: std.mem.Allocator, former: []const u8, page: content.Page) error{OutOfMemory}![]const u8 {
    const to = try relative(arena, former, page);
    var title: std.Io.Writer.Allocating = .init(arena);
    escape(&title.writer, page.title) catch return error.OutOfMemory;
    return std.fmt.allocPrint(arena,
        \\<!doctype html>
        \\<html lang="en">
        \\<head>
        \\<meta charset="utf-8">
        \\<title>{[title]s} · Skein</title>
        \\<link rel="canonical" href="{[to]s}">
        \\<meta name="robots" content="noindex">
        \\<meta http-equiv="refresh" content="0; url={[to]s}">
        \\<script>location.replace("{[to]s}" + location.hash);</script>
        \\</head>
        \\<body>
        \\<p>This page is now at <a href="{[to]s}">{[title]s}</a>.</p>
        \\</body>
        \\</html>
        \\
    , .{ .title = title.written(), .to = to });
}

fn escape(w: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
    for (text) |c| switch (c) {
        '&' => try w.writeAll("&amp;"),
        '<' => try w.writeAll("&lt;"),
        '>' => try w.writeAll("&gt;"),
        '"' => try w.writeAll("&quot;"),
        else => try w.writeByte(c),
    };
}
