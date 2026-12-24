//! A trace report (#482): a line of values of the plan as of its `now`,
//! added to the lines its CSV file had from earlier renders, so that the
//! file follows the values over time. It follows the tasks, resources and
//! accounts that `hidetask`, `hideresource` and `hideaccount` show, each
//! only where written, each with every column. Skein's own rules until
//! #457 says what tj3 does: a column without a title is titled by the ID
//! of what it follows and its own title (`rel.design End`); a line of the
//! same date as the new one is replaced; an earlier line's values go
//! under the titles they had, and are empty under new titles. Its page
//! draws each column of numbers over the dates (#607), a chart each.

// cspell:ignore nxychart
const std = @import("std");

const Data = @import("Data.zig");
const Tree = @import("../../taskjuggler/grammar/Tree.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const rows = @import("rows.zig");

const Error = Data.Error;
const eql = std.mem.eql;

/// What a trace report follows: a task, a resource or an account
pub const Followed = struct { kind: Data.Kind, i: usize };

/// What `rep` follows, tasks first, each in the model's order
pub fn followed(d: *const Data, rep: *const report_model.Report) Error![]const Followed {
    var out: std.ArrayList(Followed) = .empty;
    const hides = [_]struct { Data.Kind, ?*const Tree.Expr }{
        .{ .task, rep.hidetask }, .{ .resource, rep.hideresource }, .{ .account, rep.hideaccount },
    };
    for (hides) |h| {
        const expr = h[1] orelse continue;
        for (0..d.count(h[0])) |i| if (!try rows.isTrue(d, h[0], i, expr)) try out.append(d.arena, .{ .kind = h[0], .i = i });
    }
    return out.items;
}

/// The lines of the trace: `header` and the lines of `earlier` (a CSV
/// file) under it, by their titles, and `line`, ordered by date
pub fn merge(a: std.mem.Allocator, earlier: ?[]const u8, header: []const []const u8, line: []const []const u8) Error![]const []const []const u8 {
    var out: std.ArrayList([]const []const u8) = .empty;
    try out.append(a, header);
    if (earlier) |text| {
        const old = try parse(a, text);
        if (old.len > 0) {
            const titles = old[0];
            for (old[1..]) |fields| {
                if (fields.len == 0 or eql(u8, fields[0], line[0])) continue;
                const moved = try a.alloc([]const u8, header.len);
                for (header, moved) |h, *m| {
                    m.* = "";
                    for (titles, 0..) |t, k| if (eql(u8, t, h) and k < fields.len) {
                        m.* = fields[k];
                        break;
                    };
                }
                try out.append(a, moved);
            }
        }
    }
    try out.append(a, line);
    std.mem.sort([]const []const u8, out.items[1..], {}, struct {
        fn lt(_: void, x: []const []const u8, y: []const []const u8) bool {
            return std.mem.order(u8, x[0], y[0]) == .lt;
        }
    }.lt);
    return out.items;
}

/// A Mermaid line chart of each column of `lines` whose values are all
/// numbers, over the dates of the lines with one; "" when there is none
pub fn charts(a: std.mem.Allocator, lines: []const []const []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    if (lines.len < 2) return "";
    column: for (lines[0][1..], 1..) |title, k| {
        var dates: std.ArrayList(u8) = .empty;
        var values: std.ArrayList(u8) = .empty;
        for (lines[1..]) |line| {
            if (k >= line.len or line[k].len == 0) continue;
            // zwanzig-disable-next-line swallowed-error -- not a number: not a column of numbers
            _ = std.fmt.parseFloat(f64, line[k]) catch continue :column;
            const sep = if (values.items.len > 0) ", " else "";
            try dates.print(a, "{s}\"{s}\"", .{ sep, line[0] });
            try values.print(a, "{s}{s}", .{ sep, line[k] });
        }
        if (values.items.len == 0) continue;
        const name = try a.dupe(u8, title);
        std.mem.replaceScalar(u8, name, '"', '\'');
        try out.print(a, "```mermaid\nxychart-beta\n  title \"{s}\"\n  x-axis [{s}]\n  line [{s}]\n```\n\n", .{ name, dates.items, values.items });
    }
    return out.items;
}

/// The lines of a CSV file, each its fields; quotes as `report.zig` writes them
pub fn parse(a: std.mem.Allocator, text: []const u8) Error![]const []const []const u8 {
    var lines: std.ArrayList([]const []const u8) = .empty;
    var fields: std.ArrayList([]const u8) = .empty;
    var f: std.ArrayList(u8) = .empty;
    var quoted = false;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        if (quoted) {
            if (c != '"') {
                try f.append(a, c);
            } else if (i + 1 < text.len and text[i + 1] == '"') {
                try f.append(a, '"');
                i += 1;
            } else quoted = false;
            continue;
        }
        switch (c) {
            '"' => quoted = true,
            ',' => {
                try fields.append(a, try f.toOwnedSlice(a));
            },
            '\r' => {},
            '\n' => {
                try fields.append(a, try f.toOwnedSlice(a));
                try lines.append(a, try fields.toOwnedSlice(a));
            },
            else => try f.append(a, c),
        }
    }
    if (f.items.len > 0 or fields.items.len > 0) {
        try fields.append(a, try f.toOwnedSlice(a));
        try lines.append(a, try fields.toOwnedSlice(a));
    }
    return lines.items;
}
