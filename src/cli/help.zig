//! `skein CMD --help`: the lines of the usage text (cli/usage.zig) that are
//! the command's, and the options that name it (#412).

const std = @import("std");

const usage = @import("usage.zig").text;

/// The help of `command`: its entries among the commands, and the options
/// whose description names it; the whole usage when it has no entry
pub fn of(arena: std.mem.Allocator, command: []const u8) std.mem.Allocator.Error![]const u8 {
    const options_at = std.mem.find(u8, usage, "\nOptions:\n") orelse return usage;
    const commands = usage[(std.mem.find(u8, usage, "Commands:\n") orelse return usage) + "Commands:\n".len .. options_at];
    const options = usage[options_at + "\nOptions:\n".len ..];

    var out: std.ArrayList(u8) = .empty;
    try out.print(arena, "Usage: skein {s} [options]\n\n", .{command});
    var any = false;
    var entries = Entries{ .text = commands };
    while (entries.next()) |e| {
        var words = std.mem.tokenizeScalar(u8, e, ' ');
        if (!std.mem.eql(u8, words.next() orelse continue, command)) continue;
        try out.appendSlice(arena, e);
        any = true;
    }
    if (!any) return usage;

    var header = false;
    var previous = false;
    var opts = Entries{ .text = options };
    while (opts.next()) |e| {
        const description = std.mem.trimStart(u8, e[@min(e.len, 20)..], " ");
        // `--root` is every command's; "the same" is the option above's commands
        const own = std.mem.startsWith(u8, e, "  --root ") or names(description, command);
        const takes = own or (std.mem.startsWith(u8, description, "the same") and previous);
        previous = takes;
        if (!takes) continue;
        if (!header) try out.appendSlice(arena, "\nOptions:\n");
        header = true;
        try out.appendSlice(arena, e);
    }
    return out.items;
}

/// The names of the commands the usage lists, each once, in its order
pub fn commandNames(arena: std.mem.Allocator) std.mem.Allocator.Error![]const []const u8 {
    const options_at = std.mem.find(u8, usage, "\nOptions:\n") orelse return &.{};
    const start = (std.mem.find(u8, usage, "Commands:\n") orelse return &.{}) + "Commands:\n".len;
    var out: std.ArrayList([]const u8) = .empty;
    var entries = Entries{ .text = usage[start..options_at] };
    next: while (entries.next()) |e| {
        var words = std.mem.tokenizeAny(u8, e, " \n");
        const name = words.next() orelse continue;
        for (out.items) |seen| {
            if (std.mem.eql(u8, seen, name)) continue :next;
        }
        try out.append(arena, name);
    }
    return out.items;
}

/// The entries of a block of the usage: a line indented two spaces, and the
/// lines indented further that go on with it
const Entries = struct {
    text: []const u8,
    at: usize = 0,

    fn next(self: *Entries) ?[]const u8 {
        while (self.at < self.text.len and !startsEntry(self.text[self.at..])) self.at = lineEnd(self.text, self.at);
        if (self.at >= self.text.len) return null;
        const start = self.at;
        self.at = lineEnd(self.text, self.at);
        while (self.at < self.text.len and std.mem.startsWith(u8, self.text[self.at..], "    ")) self.at = lineEnd(self.text, self.at);
        return self.text[start..self.at];
    }

    fn startsEntry(rest: []const u8) bool {
        return rest.len > 2 and std.mem.startsWith(u8, rest, "  ") and rest[2] != ' ';
    }

    fn lineEnd(text: []const u8, from: usize) usize {
        return if (std.mem.findScalarPos(u8, text, from, '\n')) |nl| nl + 1 else text.len;
    }
};

/// Whether an option's description names `command` among those it is for:
/// the command, then `:`, `,` or another option (`serve --sign-in proxy:`)
fn names(description: []const u8, command: []const u8) bool {
    var at: usize = 0;
    while (std.mem.findPos(u8, description, at, command)) |i| : (at = i + 1) {
        const before_ok = i == 0 or description[i - 1] == ' ' or description[i - 1] == '\n';
        const rest = description[i + command.len ..];
        const after_ok = std.mem.startsWith(u8, rest, ":") or std.mem.startsWith(u8, rest, ",") or std.mem.startsWith(u8, rest, " --");
        if (before_ok and after_ok) return true;
    }
    return false;
}

const testing = std.testing;

test "a command's entries, and the options that name it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const baseline = try of(a, "baseline");
    try testing.expect(std.mem.startsWith(u8, baseline, "Usage: skein baseline [options]\n\n  baseline [NAME]   Tag what is committed as a baseline"));
    try testing.expect(std.mem.find(u8, baseline, "  --root DIR") != null);
    try testing.expect(std.mem.find(u8, baseline, "  --message TEXT    baseline:") != null);
    try testing.expect(std.mem.find(u8, baseline, "--offline") != null);
    try testing.expect(std.mem.find(u8, baseline, "--port") == null);
    // more than one entry: template list, show, eject and documents
    const template = try of(a, "template");
    try testing.expect(std.mem.find(u8, template, "  template show NAME\n") != null);
    try testing.expect(std.mem.find(u8, template, "  template eject NAME\n") != null);
    // an option that names it with another option after it
    try testing.expect(std.mem.find(u8, try of(a, "serve"), "  --user-header NAME") != null);
    // "the same" options follow the one above them
    const check = try of(a, "check");
    try testing.expect(std.mem.find(u8, check, "  --working ") != null);
    try testing.expect(std.mem.find(u8, check, "  --format NAME") != null);
    // no such command: the whole usage
    try testing.expectEqualStrings(usage, try of(a, "nonesuch"));
}
