//! A TaskJuggler project's calendar, resources and accounts as
//! `.skein/resources.toml` (planning/Resources.zig, planning/accounts.zig):
//! its working days and hours, holidays, currency and rate; each resource
//! that is no group a person, with its rate (a day's), efficiency, limits,
//! leaves and own week; each group a team of the people in it; its
//! accounts as a tree.

const std = @import("std");

const Model = @import("Model.zig");
const day = @import("../planning/day.zig");
const values = @import("values.zig");
const write = @import("../toml/write.zig");

const Error = std.mem.Allocator.Error;

pub fn text(arena: std.mem.Allocator, m: *const Model) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "# From TaskJuggler's project");
    if (m.name.len > 0) try out.print(arena, " {s}", .{try write.string(arena, m.name)});
    try out.appendSlice(arena, " ('skein import taskjuggler').\n\n[calendar]\n");
    try out.print(arena, "workdays = {s}\nhours = {d}\n", .{ try workdays(arena, &m.week), m.hours_a_day });
    if (m.holidays.len > 0) {
        try out.appendSlice(arena, "holidays = [");
        var first = true;
        for (m.holidays) |r| {
            var d = r.first;
            while (d <= r.last) : (d += 1) {
                try out.print(arena, "{s}{s}", .{ if (first) "" else ", ", &day.format(d) });
                first = false;
            }
        }
        try out.appendSlice(arena, "]\n");
    }
    if (m.currency.len > 0 or m.rate != null) {
        try out.appendSlice(arena, "\n[cost]\n");
        if (m.currency.len > 0) try out.print(arena, "currency = {s}\n", .{try write.string(arena, m.currency)});
        // Skein's default rate is an hour's
        if (m.rate) |r| try out.print(arena, "rate = {d}\n", .{r / m.hours_a_day});
    }
    for (m.resources) |r| {
        if (m.isGroup(r.id)) continue;
        try out.print(arena, "\n[people.{s}]\n", .{try key(arena, m.handle(r.id))});
        if (r.name.len > 0 and !std.mem.eql(u8, r.name, r.id)) try out.print(arena, "name = {s}\n", .{try write.string(arena, r.name)});
        if (r.week) |*w| {
            if (!std.meta.eql(dayMask(w), dayMask(&m.week))) try out.print(arena, "workdays = {s}\n", .{try workdays(arena, w)});
            // hours a week, when its days are not the calendar's
            var own: f64 = 0;
            var usual: f64 = 0;
            for (0..7) |d| {
                const h = w.hours(d);
                own += h;
                if (h > 0) usual += m.hours_a_day;
            }
            if (@abs(own - usual) > 1e-9) try out.print(arena, "hours = {d}\n", .{own});
        }
        if (r.rate) |rate| try out.print(arena, "day_rate = {d}\n", .{rate});
        if (r.efficiency) |e| try out.print(arena, "efficiency = {d}\n", .{e});
        if (r.limits[0] != null or r.limits[1] != null or r.limits[2] != null) {
            try out.appendSlice(arena, "limits = {");
            var first = true;
            for (r.limits, [_][]const u8{ "day", "week", "month" }) |l, name| if (l) |h| {
                try out.print(arena, "{s} {s} = {d}", .{ if (first) "" else ",", name, h });
                first = false;
            };
            try out.appendSlice(arena, " }\n");
        }
        if (r.absent.len > 0) {
            try out.appendSlice(arena, "absent = [");
            for (r.absent, 0..) |a, i| {
                const sep = if (i > 0) ", " else "";
                if (a.first == a.last) try out.print(arena, "{s}{s}", .{ sep, &day.format(a.first) }) else try out.print(arena, "{s}[{s}, {s}]", .{ sep, &day.format(a.first), &day.format(a.last) });
            }
            try out.appendSlice(arena, "]\n");
        }
    }
    for (m.resources) |r| {
        if (!m.isGroup(r.id)) continue;
        try out.print(arena, "\n[teams.{s}]\nmembers = {s}\n", .{ try key(arena, r.id), try write.strings(arena, try m.members(arena, r.id)) });
    }
    for (m.accounts) |a| {
        try out.print(arena, "\n[accounts.{s}]\n", .{try key(arena, a.id)});
        if (a.name.len > 0 and !std.mem.eql(u8, a.name, a.id)) try out.print(arena, "name = {s}\n", .{try write.string(arena, a.name)});
        if (a.parent) |p| try out.print(arena, "parent = {s}\n", .{try write.string(arena, p)});
        if (a.revenue) try out.appendSlice(arena, "revenue = true\n");
        if (a.credits.len > 0) {
            try out.appendSlice(arena, "credits = [");
            for (a.credits, 0..) |c, i| try out.print(arena, "{s}{{ on = {s}, text = {s}, amount = {d} }}", .{ if (i > 0) ", " else "", &day.format(c.on), try write.string(arena, c.text), c.amount });
            try out.appendSlice(arena, "]\n");
        }
    }
    return out.items;
}

fn dayMask(week: *const values.Week) [7]bool {
    var out: [7]bool = undefined;
    for (&out, 0..) |*o, d| o.* = week.hours(d) > 0;
    return out;
}

fn workdays(arena: std.mem.Allocator, week: *const values.Week) Error![]const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    for (values.day_names, 0..) |name, d| if (week.hours(d) > 0) try names.append(arena, name);
    return write.strings(arena, names.items);
}

/// A TOML key: bare when it can be
fn key(arena: std.mem.Allocator, id: []const u8) Error![]const u8 {
    for (id) |c| if (!std.ascii.isAlphanumeric(c) and c != '_' and c != '-') return write.string(arena, id);
    return id;
}
