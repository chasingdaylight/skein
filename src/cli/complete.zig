//! What a shell may complete the last word of a skein command line with
//! (`skein __complete`, `cli.completion`): the commands, a command's options
//! as its parser allows them, an option's values, and a command's arguments.
//! The project's own names (item IDs, types) are filled in by the caller.

const std = @import("std");

const help = @import("help.zig");
const opts = @import("options.zig");
const parse = @import("parse.zig");
const Results = @import("../results/Results.zig");

/// A list the caller takes from the project or from Skein
pub const Need = enum { none, files, items, item_types, link_types, profiles, templates };

/// The candidates known here, or the list the caller fills in
pub const Plan = struct {
    words: []const []const u8 = &.{},
    need: Need = .none,
};

/// An argument of a command: a list to fill in, or fixed choices
const Arg = union(enum) { need: Need, choices: []const []const u8 };

/// The arguments of the commands that take any, in order; with `rest`, the
/// last one repeats
const arguments = [_]struct { command: []const u8, args: []const Arg, rest: bool = false }{
    .{ .command = "trace", .args = &.{.{ .need = .items }} },
    .{ .command = "approve", .args = &.{.{ .need = .items }}, .rest = true },
    .{ .command = "review", .args = &.{.{ .need = .items }}, .rest = true },
    .{ .command = "clear", .args = &.{.{ .need = .items }}, .rest = true },
    .{ .command = "move", .args = &.{.{ .need = .items }} },
    .{ .command = "link", .args = &.{ .{ .need = .items }, .{ .need = .link_types }, .{ .need = .items } } },
    .{ .command = "result", .args = &.{ .{ .need = .items }, .{ .choices = namesOf(Results.Outcome) } } },
    .{ .command = "new", .args = &.{.{ .need = .item_types }} },
    .{ .command = "time", .args = &.{.{ .need = .items }} },
    .{ .command = "template", .args = &.{ .{ .choices = namesOf(opts.TemplateCommand.What) }, .{ .need = .templates } } },
    .{ .command = "migrate", .args = &.{.{ .choices = namesOf(opts.Migrate.What) }} },
    .{ .command = "export", .args = &.{.{ .choices = namesOf(opts.Export.What) }} },
    .{ .command = "import", .args = &.{ .{ .choices = namesOf(opts.Import.Format) }, .{ .need = .files } }, .rest = true },
    .{ .command = "completion", .args = &.{.{ .choices = namesOf(opts.Shell) }} },
};

/// The values of the options that take a name Skein knows
fn valuesOf(command: []const u8, option: []const u8) Arg {
    const eql = std.mem.eql;
    if (eql(u8, option, "--profile")) return .{ .need = .profiles };
    if (eql(u8, option, "--type")) return .{ .need = .item_types };
    if (eql(u8, option, "--template")) return .{ .need = .templates };
    if (eql(u8, option, "--sign-in")) return .{ .choices = namesOf(opts.Serve.SignIn) };
    if (eql(u8, option, "--format")) {
        if (eql(u8, command, "check")) return .{ .choices = namesOf(opts.Check.Format) };
        if (eql(u8, command, "render")) return .{ .choices = namesOf(opts.Render.Format) };
    }
    for ([_][]const u8{ "--root", "--out", "--file", "--wasm", "--to", "--evidence", "--results" }) |path| {
        if (eql(u8, option, path)) return .{ .need = .files };
    }
    return .{ .need = .none };
}

/// What the last of `line` (the words after `skein`, the last the one being
/// completed, maybe empty) may be
pub fn plan(arena: std.mem.Allocator, line: []const []const u8) std.mem.Allocator.Error!Plan {
    if (line.len <= 1) return .{ .words = try help.commandNames(arena) };
    const current = line[line.len - 1];
    const command = line[0];

    // the words before the current one: options with their values, and the arguments
    var given: std.ArrayList([]const u8) = .empty;
    try given.append(arena, command);
    var value_of: ?[]const u8 = null;
    for (line[1 .. line.len - 1]) |word| {
        if (value_of != null) {
            value_of = null;
            continue;
        }
        if (std.mem.startsWith(u8, word, "--")) {
            if (parse.takesValue(word) orelse false) value_of = word;
            continue;
        }
        try given.append(arena, word);
    }
    if (value_of) |option| return fromArg(valuesOf(command, option));

    if (std.mem.startsWith(u8, current, "-")) {
        // `import csv` allows other options than `import doorstop`
        const named = given.items[0..@min(given.items.len, 2)];
        var words: std.ArrayList([]const u8) = .empty;
        try words.appendSlice(arena, try parse.optionsOf(arena, named));
        try words.append(arena, "--help");
        return .{ .words = words.items };
    }

    const at = given.items.len - 1;
    for (arguments) |a| {
        if (!std.mem.eql(u8, a.command, command)) continue;
        if (at < a.args.len) return fromArg(a.args[at]);
        if (a.rest) return fromArg(a.args[a.args.len - 1]);
        return .{};
    }
    return .{};
}

fn fromArg(arg: Arg) Plan {
    return switch (arg) {
        .need => |n| .{ .need = n },
        .choices => |c| .{ .words = c },
    };
}

/// The words of `candidates` that start with `prefix`
pub fn matching(arena: std.mem.Allocator, candidates: []const []const u8, prefix: []const u8) std.mem.Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (candidates) |c| {
        if (std.mem.startsWith(u8, c, prefix)) try out.append(arena, c);
    }
    return out.items;
}

/// The names of an enum's tags, as a slice of strings
fn namesOf(comptime E: type) []const []const u8 {
    return comptime blk: {
        const fields = @typeInfo(E).@"enum".field_names;
        var out: [fields.len][]const u8 = undefined;
        for (fields, 0..) |f, i| out[i] = f;
        const final = out;
        break :blk &final;
    };
}
