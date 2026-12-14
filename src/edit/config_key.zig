//! Sets or removes one key of a table in the text of a TOML file, as a
//! person would: the line that gives it is replaced, else it is added
//! after the last line of the table, which is added at the end of the file
//! when there is none; or the line is taken out. The rest of the text is
//! kept as it is.

const std = @import("std");

const Error = std.mem.Allocator.Error;

/// `text` with `key = value` in `[table]`; `value` is TOML as written
pub fn set(arena: std.mem.Allocator, text: []const u8, table: []const u8, key: []const u8, value: []const u8) Error![]const u8 {
    const header = try arena.print("[{s}]", .{table});
    const line = try arena.print("{s} = {s}", .{ key, value });
    var lines: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |l| try lines.append(arena, l);
    // a text that ends in a newline gives an empty last line
    const ends = lines.items.len > 0 and lines.items[lines.items.len - 1].len == 0;
    if (ends) _ = lines.pop();

    const at = for (lines.items, 0..) |l, i| {
        if (std.mem.eql(u8, std.mem.trim(u8, l, " \t\r"), header)) break i;
    } else {
        var out: std.ArrayList(u8) = .empty;
        try out.appendSlice(arena, text);
        if (text.len > 0 and !ends) try out.append(arena, '\n');
        if (text.len > 0) try out.append(arena, '\n');
        try out.print(arena, "{s}\n{s}\n", .{ header, line });
        return out.items;
    };
    var last = at;
    var i = at + 1;
    while (i < lines.items.len) : (i += 1) {
        const t = std.mem.trim(u8, lines.items[i], " \t\r");
        if (std.mem.startsWith(u8, t, "[")) break;
        if (gives(t, key)) {
            lines.items[i] = line;
            return join(arena, lines.items);
        }
        if (t.len > 0) last = i;
    }
    try lines.insert(arena, last + 1, line);
    return join(arena, lines.items);
}

/// `text` without the line of `key` in `[table]`, a value on one line; as
/// it is where there is none
pub fn remove(arena: std.mem.Allocator, text: []const u8, table: []const u8, key: []const u8) Error![]const u8 {
    const header = try arena.print("[{s}]", .{table});
    var lines: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |l| try lines.append(arena, l);
    const ends = lines.items.len > 0 and lines.items[lines.items.len - 1].len == 0;
    if (ends) _ = lines.pop();
    var in_table = false;
    for (lines.items, 0..) |l, i| {
        const t = std.mem.trim(u8, l, " \t\r");
        if (std.mem.startsWith(u8, t, "[")) {
            in_table = std.mem.eql(u8, t, header);
        } else if (in_table and gives(t, key)) {
            _ = lines.orderedRemove(i);
            return join(arena, lines.items);
        }
    }
    return text;
}

/// Whether the line gives `key`
fn gives(t: []const u8, key: []const u8) bool {
    if (!std.mem.startsWith(u8, t, key)) return false;
    return std.mem.startsWith(u8, std.mem.trimStart(u8, t[key.len..], " \t"), "=");
}

fn join(arena: std.mem.Allocator, lines: []const []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (lines) |l| try out.print(arena, "{s}\n", .{l});
    return out.items;
}

const testing = std.testing;

test "a key set in its table: replaced, added after the table's last line, or with a table of its own" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings("[schedule]\nslot = 30\nas_of = 2027-03-08\n\n[serve]\nport = 1\n", try set(a, "[schedule]\nslot = 30\nas_of = 2027-03-01\n\n[serve]\nport = 1\n", "schedule", "as_of", "2027-03-08"));
    try testing.expectEqualStrings("[schedule]\nslot = 30\nas_of = 2027-03-08\n\n[serve]\n", try set(a, "[schedule]\nslot = 30\n\n[serve]\n", "schedule", "as_of", "2027-03-08"));
    try testing.expectEqualStrings("[[sources]]\npath = \"docs\"\n\n[schedule]\nas_of = 2027-03-08\n", try set(a, "[[sources]]\npath = \"docs\"", "schedule", "as_of", "2027-03-08"));
    try testing.expectEqualStrings("[schedule]\nas_of = 2027-03-08\n", try set(a, "", "schedule", "as_of", "2027-03-08"));
    // a key that only begins with the name is another key
    try testing.expectEqualStrings("[schedule]\nas_of_old = 1\nas_of = 2\n", try set(a, "[schedule]\nas_of_old = 1\n", "schedule", "as_of", "2"));
}

test "a key removed from its table, and from no other" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings("[schedule]\nfile = \"p.tjp\"\n\n[serve]\nslot = 1\n", try remove(a, "[schedule]\nfile = \"p.tjp\"\nslot = 30\n\n[serve]\nslot = 1\n", "schedule", "slot"));
    try testing.expectEqualStrings("[serve]\nslot = 1\n", try remove(a, "[serve]\nslot = 1\n", "schedule", "slot"));
    try testing.expectEqualStrings("[planning]\nstart = \"s\"\n", try remove(a, "[planning]\nstart_charge = \"c\"\nstart = \"s\"\n", "planning", "start_charge"));
}
