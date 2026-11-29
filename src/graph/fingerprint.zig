//! An item's fingerprint: a hash of what it says, which changes when its
//! meaning can have changed and not when it is only laid out differently.
//!
//! Fingerprints form a hash tree, as git's do for files and directories:
//! an item with parts is hashed over its own text and the fingerprints of
//! its parts. So a change to a part changes its whole, and the whole of
//! that, and nothing beside them.

const std = @import("std");

const Graph = @import("Graph.zig");
const Item = @import("Item.zig");
const fence = @import("../markdown/fence.zig");
const markdown = @import("../markdown.zig");
const Schema = @import("../schema/Schema.zig");

/// 128 bits of SHA-256, in hexadecimal
pub const Fingerprint = [32]u8;

/// How a fingerprint is computed. `before_0_2_1` is how Skein did until
/// 0.2.1, hashing a code block's opening line with its marker (#324): kept
/// only so that what was recorded then still counts (`matches`).
pub const Form = enum { current, before_0_2_1 };

/// The fingerprint of `item`: over its type, its category, the attributes
/// its type marks as normative, its own text as `normalize` gives it, and
/// the names and fingerprints of its parts, in order. A part's name is
/// its ID as its whole knows it (`partName`). The item's own status,
/// links and ID are not part of it, as a file's name is not in its hash.
pub fn of(arena: std.mem.Allocator, graph: *const Graph, schema: *const Schema, item: *const Item) std.mem.Allocator.Error!Fingerprint {
    return ofForm(arena, graph, schema, item, .current);
}

/// Whether `recorded` (of a review, an approval or a test result) is the
/// fingerprint of `item` as it is now: as computed now, or as computed
/// before 0.2.1, when the record may have been made
pub fn matches(arena: std.mem.Allocator, graph: *const Graph, schema: *const Schema, item: *const Item, recorded: []const u8) std.mem.Allocator.Error!bool {
    if (std.mem.eql(u8, recorded, &try of(arena, graph, schema, item))) return true;
    return std.mem.eql(u8, recorded, &try ofForm(arena, graph, schema, item, .before_0_2_1));
}

/// Whether `recorded` is the fingerprint of `item` as it is now only as
/// computed before 0.2.1: a record to write again in the current form (#329)
pub fn inEarlierForm(arena: std.mem.Allocator, graph: *const Graph, schema: *const Schema, item: *const Item, recorded: []const u8) std.mem.Allocator.Error!bool {
    if (std.mem.eql(u8, recorded, &try of(arena, graph, schema, item))) return false;
    return std.mem.eql(u8, recorded, &try ofForm(arena, graph, schema, item, .before_0_2_1));
}

/// The fingerprint of `item` computed in `form`
pub fn ofForm(arena: std.mem.Allocator, graph: *const Graph, schema: *const Schema, item: *const Item, form: Form) std.mem.Allocator.Error!Fingerprint {
    var content: std.ArrayList(u8) = .empty;
    try content.print(arena, "type:{s}\ncategory:{s}\n", .{ item.type_name, item.category orelse "" });
    if (schema.itemType(item.type_name)) |item_type| {
        // in the order the type declares them, so the order written does not count
        for (item_type.attributes) |declared| {
            if (!declared.normative) continue;
            const value = item.attribute(declared.name) orelse continue;
            try content.print(arena, "attribute:{s}={s}\n", .{ declared.name, value });
        }
    }
    try content.appendSlice(arena, "text:\n");
    try content.appendSlice(arena, try normalizeForm(arena, item.text, form));
    for (item.parts) |id| {
        const part = graph.find(id) orelse continue;
        try content.print(arena, "\npart:{s}:{s}", .{ partName(item.id, id), &try ofForm(arena, graph, schema, part, form) });
    }

    var digest: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(content.items, &digest, .{});
    return std.fmt.bytesToHex(digest[0..16].*, .lower);
}

/// The name of the part `id` in the item `whole`: what follows the whole's
/// ID when the part's ID continues it (`.as`), else the ID. So a whole
/// that is itself renamed keeps its fingerprint.
fn partName(whole: []const u8, id: []const u8) []const u8 {
    const continues = id.len > whole.len + 1 and std.mem.startsWith(u8, id, whole) and id[whole.len] == '.';
    return if (continues) id[whole.len..] else id;
}

/// `text` (Markdown) with its layout taken out: each block's runs of
/// spaces, tabs and line ends become one space, and blocks are separated
/// by one empty line. Code blocks keep their lines, which can matter, and
/// lose only the spaces at their ends; a code block's opening line keeps
/// its fence and language and loses its marker, which says what kind of
/// item the block is, as a paragraph's marker does and is not hashed (#324).
pub fn normalize(arena: std.mem.Allocator, text: []const u8) std.mem.Allocator.Error![]const u8 {
    return normalizeForm(arena, text, .current);
}

fn normalizeForm(arena: std.mem.Allocator, text: []const u8, form: Form) std.mem.Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (try markdown.scan(arena, text)) |block| {
        if (out.items.len > 0) try out.appendSlice(arena, "\n\n");
        if (block.kind == .code) {
            const code = if (form == .current) try withoutMarker(arena, block.text) else block.text;
            var lines = std.mem.splitScalar(u8, code, '\n');
            var first = true;
            while (lines.next()) |line| {
                if (!first) try out.append(arena, '\n');
                first = false;
                try out.appendSlice(arena, std.mem.trimEnd(u8, line, " \t\r"));
            }
            continue;
        }
        var words = std.mem.tokenizeAny(u8, block.text, " \t\r\n");
        var first = true;
        while (words.next()) |word| {
            if (!first) try out.append(arena, ' ');
            first = false;
            try out.appendSlice(arena, word);
        }
    }
    return out.items;
}

/// A fenced code block with its opening line up to the language: the
/// marker after it goes, or the line is the fence alone when the marker
/// stands in the language's place (```%example)
fn withoutMarker(arena: std.mem.Allocator, block: []const u8) std.mem.Allocator.Error![]const u8 {
    const info = fence.read(block) orelse return block;
    const marker = info.marker orelse return block;
    const at = @intFromPtr(marker.ptr) - @intFromPtr(block.ptr);
    const line_end = std.mem.findScalar(u8, block, '\n') orelse block.len;
    return std.mem.concat(arena, u8, &.{ std.mem.trimEnd(u8, block[0..at], " \t"), block[line_end..] });
}

// req: fingerprint.content, fingerprint.layout, fingerprint.parts, markdown.line-ends, fingerprint.normative, fingerprint.earlier-form
const testing = std.testing;
const Report = @import("../Report.zig");

const test_schema: Schema = .{
    .types = &.{.{
        .name = "rule",
        .attributes = &.{ .{ .name = "stage", .normative = true }, .{ .name = "note" } },
    }},
};

/// The fingerprint of the first of `items`, which are a graph
fn firstOf(arena: std.mem.Allocator, items: []const Item) !Fingerprint {
    var report: Report = .{ .arena = arena };
    const graph = try Graph.init(arena, items, &report);
    return of(arena, &graph, &test_schema, &graph.items[0]);
}

fn rule(text: []const u8) Item {
    return .{ .id = "a", .type_name = "rule", .file = "x", .line = 1, .text = text };
}

test "layout does not change a fingerprint" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const one = try firstOf(a, &.{rule("The keywords are:\n\n- `as`\n- `fn`\n\n```text\nk = \"as\"\n  | \"fn\"\n```")});
    var other = rule("The   keywords\r\nare:\r\n\r\n\r\n-   `as`\r\n-   `fn`\r\n\r\n```text\r\nk = \"as\"  \r\n  | \"fn\"\r\n```");
    other.file = "y";
    other.line = 9;
    try testing.expectEqualStrings(&one, &try firstOf(a, &.{other}));
}

test "what an item says does change it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const base = rule("A comment starts with `//`.\n\n```text\n  indented\n```");
    const fp = try firstOf(a, &.{base});

    var changed = base;
    changed.text = "A comment starts with `#`.\n\n```text\n  indented\n```";
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{changed})));

    // the lines of a code block are part of what it says
    changed = base;
    changed.text = "A comment starts with `//`.\n\n```text\nindented\n```";
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{changed})));

    changed = base;
    changed.category = "syntax";
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{changed})));

    changed = base;
    changed.attributes = &.{.{ .name = "stage", .value = "s0" }};
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{changed})));
}

test "the status, the links, the ID and other attributes do not" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const base = rule("Text.");
    var changed = base;
    changed.id = "b";
    changed.status = "approved";
    changed.links = &.{.{ .type_name = "see", .target = "c" }};
    changed.attributes = &.{.{ .name = "note", .value = "not normative" }};
    try testing.expectEqualStrings(&try firstOf(a, &.{base}), &try firstOf(a, &.{changed}));
}

test "a whole's fingerprint is over its parts' fingerprints" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var whole = rule("The keywords are:");
    whole.parts = &.{ "p1", "p2" };
    var p1 = rule("`as`");
    p1.id = "p1";
    var p2 = rule("`fn`");
    p2.id = "p2";
    const fp = try firstOf(a, &.{ whole, p1, p2 });

    // a part says something else: its whole does too
    var p2_changed = p2;
    p2_changed.text = "`func`";
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{ whole, p1, p2_changed })));
    // and the part itself, but not its sibling
    try testing.expect(!std.mem.eql(u8, &try firstOf(a, &.{p2}), &try firstOf(a, &.{p2_changed})));

    // a part's category is part of what the whole says, through the part
    p2_changed = p2;
    p2_changed.category = "syntax";
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{ whole, p1, p2_changed })));

    // a part more or fewer, or in another order
    var fewer = whole;
    fewer.parts = &.{"p1"};
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{ fewer, p1, p2 })));
    var swapped = whole;
    swapped.parts = &.{ "p2", "p1" };
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{ swapped, p1, p2 })));

    // a part with another status says the same
    var p2_status = p2;
    p2_status.status = "final";
    try testing.expectEqualStrings(&fp, &try firstOf(a, &.{ whole, p1, p2_status }));

    // a part renamed changes its whole, as a file's name does its
    // directory, and not the part itself
    var renamed = whole;
    renamed.parts = &.{ "p1", "other" };
    var p2_renamed = p2;
    p2_renamed.id = "other";
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{ renamed, p1, p2_renamed })));
    try testing.expectEqualStrings(&try firstOf(a, &.{p2}), &try firstOf(a, &.{p2_renamed}));

    // a whole renamed keeps its fingerprint when its parts' IDs continue its own
    var dotted = whole;
    dotted.parts = &.{ "a.x", "a.y" };
    var x = p1;
    x.id = "a.x";
    var y = p2;
    y.id = "a.y";
    var moved = dotted;
    moved.id = "b";
    moved.parts = &.{ "b.x", "b.y" };
    var moved_x = x;
    moved_x.id = "b.x";
    var moved_y = y;
    moved_y.id = "b.y";
    try testing.expectEqualStrings(&try firstOf(a, &.{ dotted, x, y }), &try firstOf(a, &.{ moved, moved_x, moved_y }));

    // the same words as one item without parts are not the same item
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{rule("The keywords are:\n\n`as`\n\n`fn`")})));
}

/// A tested example as a code block, its marker on the opening line
fn example(opening: []const u8, code: []const u8) Item {
    var item = rule("");
    item.text = std.mem.concat(testing.allocator, u8, &.{ "```", opening, "\n", code, "\n```" }) catch unreachable;
    item.category = "rejects";
    return item;
}

test "a code-block example's marker is not hashed, what it gives is" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const base = example("cesium %rule[x rejects]", "x = ;");
    defer testing.allocator.free(base.text);
    const fp = try firstOf(a, &.{base});

    // its status and an attribute that is not normative, in the marker: the same
    var other = example("cesium %rule[x final rejects note=E012]", "x = ;");
    defer testing.allocator.free(other.text);
    other.status = "final";
    other.attributes = &.{.{ .name = "note", .value = "E012" }};
    try testing.expectEqualStrings(&fp, &try firstOf(a, &.{other}));
    // a bare marker in the language's place: the fence alone
    const bare = example("%rule", "x = ;");
    defer testing.allocator.free(bare.text);
    const fenced = example("", "x = ;");
    defer testing.allocator.free(fenced.text);
    try testing.expectEqualStrings(&try firstOf(a, &.{fenced}), &try firstOf(a, &.{bare}));

    // its category, a normative attribute, its code and its language: not the same
    var accepts = base;
    accepts.category = "accepts";
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{accepts})));
    var staged = base;
    staged.attributes = &.{.{ .name = "stage", .value = "s0" }};
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{staged})));
    const other_code = example("cesium %rule[x rejects]", "x = 1;");
    defer testing.allocator.free(other_code.text);
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{other_code})));
    const other_language = example("c %rule[x rejects]", "x = ;");
    defer testing.allocator.free(other_language.text);
    try testing.expect(!std.mem.eql(u8, &fp, &try firstOf(a, &.{other_language})));
}

test "an attribute made normative changes the fingerprints of the items that have it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var noted = rule("Text.");
    noted.attributes = &.{.{ .name = "note", .value = "E012" }};
    const plain = rule("Text.");
    var report: Report = .{ .arena = a };
    const graph = try Graph.init(a, &.{ noted, plain }, &report);
    const before = try of(a, &graph, &test_schema, &graph.items[0]);
    const plain_before = try of(a, &graph, &test_schema, &graph.items[1]);

    const now_normative: Schema = .{
        .types = &.{.{
            .name = "rule",
            .attributes = &.{ .{ .name = "stage", .normative = true }, .{ .name = "note", .normative = true } },
        }},
    };
    try testing.expect(!std.mem.eql(u8, &before, &try of(a, &graph, &now_normative, &graph.items[0])));
    // an item with no value for it says what it said
    try testing.expectEqualStrings(&plain_before, &try of(a, &graph, &now_normative, &graph.items[1]));
}

test "a fingerprint recorded before 0.2.1 still matches while the item is unchanged" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var whole = rule("The rule.");
    whole.parts = &.{"a.example-1"};
    var part = example("cesium %rule[rejects]", "x = ;");
    defer testing.allocator.free(part.text);
    part.id = "a.example-1";
    var report: Report = .{ .arena = a };
    const graph = try Graph.init(a, &.{ whole, part }, &report);
    for (graph.items) |*item| {
        const then = try ofForm(a, &graph, &test_schema, item, .before_0_2_1);
        // the forms differ, through the part for the whole
        try testing.expect(!std.mem.eql(u8, &then, &try of(a, &graph, &test_schema, item)));
        try testing.expect(try matches(a, &graph, &test_schema, item, &then));
        try testing.expect(try matches(a, &graph, &test_schema, item, &try of(a, &graph, &test_schema, item)));
    }

    // the code changed since: neither form matches
    var changed = part;
    changed.text = "```cesium %rule[rejects]\nx = 1;\n```";
    const old_graph = graph;
    const new_graph = try Graph.init(a, &.{ whole, changed }, &report);
    const then = try ofForm(a, &old_graph, &test_schema, &old_graph.items[0], .before_0_2_1);
    try testing.expect(!try matches(a, &new_graph, &test_schema, &new_graph.items[0], &then));
    try testing.expect(!try matches(a, &new_graph, &test_schema, &new_graph.items[0], "0123456789abcdef0123456789abcdef"));
}
