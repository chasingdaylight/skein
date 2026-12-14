//! TaskJuggler's reports as `skein render` writes them (#482): each report
//! the plan defines with `formats` (its own or the report's it is in),
//! under `reports/` by its name: `html` as a page of the site (a Markdown
//! file in Markdown), `csv` as a table. A task or resource report is its
//! prolog, its table, its caption and its epilog; a text report its left,
//! center and right; each under its headline and header, over its
//! footer. A report another's text names (`<[report id="x"]>`) is put
//! in its place. Skein's own rules until #457 says what tj3 does: the
//! columns of a report that gives none are `bsi, name, start, end,
//! effort` of tasks and `no, name, effort` of resources; CSV is separated
//! by commas.

const std = @import("std");

const Data = @import("Data.zig");
const Graph = @import("../../graph/Graph.zig");
const calendar = @import("calendar.zig");
const columns = @import("columns.zig");
const day = @import("../../planning/day.zig");
const gantt = @import("../gantt.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const richtext = @import("richtext.zig");
const rows = @import("rows.zig");

const Error = Data.Error;
const Report = report_model.Report;
const eql = std.mem.eql;

/// A file to write, from the output's root
pub const Output = struct {
    path: []const u8,
    text: []const u8,
    /// a page: Markdown, which the site renders as HTML
    page: bool,
};

/// The files of the plan's reports; none without a plan. One whose name
/// is no file name under `reports/` is left out, as `skein check` warns.
pub fn outputs(arena: std.mem.Allocator, graph: *const Graph, plan: ?*const gantt.Plan) Error![]const Output {
    const p = graph.plan orelse return &.{};
    const model = &p.model;
    if (model.reports.len == 0) return &.{};
    const d = try Data.init(arena, model, graph, plan);
    var out: std.ArrayList(Output) = .empty;
    for (model.reports) |*rep| {
        if (rep.formats.len == 0) continue;
        const base = report_model.fileName(rep.name) orelse continue;
        var w: Writer = .{ .d = &d, .rep = rep };
        for (rep.formats) |f| switch (f) {
            .html => try out.append(arena, .{ .path = try arena.print("reports/{s}.md", .{base}), .text = try w.page(), .page = true }),
            .csv => if (rep.kind == .task or rep.kind == .resource) {
                try out.append(arena, .{ .path = try arena.print("reports/{s}.csv", .{base}), .text = try w.csv(), .page = false });
            },
        };
    }
    return out.items;
}

const Writer = struct {
    d: *const Data,
    rep: *const Report,
    /// how deep reports are put in each other's text, against loops
    depth: usize = 0,
    /// the cell a `celltext` is written for, which its queries answer from
    at: ?At = null,

    const At = struct { w: columns.Where, no: usize };

    fn page(self: *Writer) Error![]const u8 {
        const a = self.d.arena;
        var out: std.ArrayList(u8) = .empty;
        const heading = if (self.rep.headline.len > 0) try richtext.spans(a, std.mem.trim(u8, self.rep.headline, " \n"), self.generators()) else if (self.rep.name.len > 0) self.rep.name else self.rep.id;
        try out.print(a, "# {s}\n\n", .{heading});
        try out.appendSlice(a, try self.rich(self.rep.header));
        try out.appendSlice(a, try self.body());
        try out.appendSlice(a, try self.rich(self.rep.footer));
        return a.print("{s}\n", .{std.mem.trimEnd(u8, out.items, "\n")});
    }

    /// What the report shows between its header and footer
    fn body(self: *Writer) Error![]const u8 {
        const a = self.d.arena;
        var out: std.ArrayList(u8) = .empty;
        switch (self.rep.kind) {
            .text, .account, .trace => for ([_][]const u8{ self.rep.left, self.rep.center, self.rep.right }) |t| try out.appendSlice(a, try self.rich(t)),
            .task, .resource => {
                try out.appendSlice(a, try self.rich(self.rep.prolog));
                try out.appendSlice(a, try self.table());
                if (self.rep.caption.len > 0) try out.print(a, "*{s}*\n\n", .{std.mem.trim(u8, try richtext.spans(a, self.rep.caption, self.generators()), " \n")});
                try out.appendSlice(a, try self.rich(self.rep.epilog));
            },
        }
        return out.items;
    }

    fn rich(self: *Writer, text: []const u8) Error![]const u8 {
        if (text.len == 0) return "";
        return richtext.markdown(self.d.arena, text, self.generators());
    }

    fn generators(self: *Writer) richtext.Generators {
        return .{ .ctx = self, .report = embed, .query = query, .link = link };
    }

    fn of(ctx: *const anyopaque) *Writer {
        return @ptrCast(@alignCast(@constCast(ctx)));
    }

    /// The body of the report `id`, put in this one's text
    fn embed(ctx: *const anyopaque, id: []const u8) Error!?[]const u8 {
        const self = of(ctx);
        if (self.depth > 8) return null;
        const other = find(self.d, id) orelse return null;
        var w: Writer = .{ .d = self.d, .rep = other, .depth = self.depth + 1 };
        return try w.body();
    }

    fn link(ctx: *const anyopaque, id: []const u8) Error!?[]const u8 {
        const other = find(of(ctx).d, id) orelse return null;
        return report_model.fileName(other.name);
    }

    /// The project's attributes a `query` may ask for
    fn query(ctx: *const anyopaque, attribute: []const u8) Error!?[]const u8 {
        const self = of(ctx);
        const m = self.d.model;
        const a = self.d.arena;
        if (self.at) |at| {
            const text = try columns.cell(self.d, self.rep, at.w, at.no, attribute);
            if (text.len > 0) return text;
        }
        if (eql(u8, attribute, "name")) return m.name;
        if (eql(u8, attribute, "projectid")) return m.id;
        if (eql(u8, attribute, "currency")) return m.currency;
        const at: ?day.Day = if (eql(u8, attribute, "now")) self.d.today() else if (eql(u8, attribute, "start")) m.start else if (eql(u8, attribute, "end")) (if (m.last) |l| l + 1 else null) else return null;
        const x = at orelse return null;
        return try a.dupe(u8, &day.format(x));
    }

    /// The columns asked for, else the default ones
    fn columnList(self: *const Writer) []const report_model.Column {
        if (self.rep.columns.len > 0) return self.rep.columns;
        return switch (self.rep.kind) {
            .resource => &.{ .{ .id = "no" }, .{ .id = "name" }, .{ .id = "effort" } },
            else => &.{ .{ .id = "bsi" }, .{ .id = "name" }, .{ .id = "start" }, .{ .id = "end" }, .{ .id = "effort" } },
        };
    }

    fn kind(self: *const Writer) rows.Kind {
        return if (self.rep.kind == .resource) .resource else .task;
    }

    /// The title of a column as shown
    fn columnTitle(self: *const Writer, s: calendar.Shown) Error![]const u8 {
        return s.title orelse columns.title(self.d.arena, s.column.*);
    }

    /// The text of the cell of column `s` on the row `r`, the `no`th
    fn cellText(self: *Writer, s: calendar.Shown, r: rows.Row, no: usize) Error![]const u8 {
        const w: columns.Where = .{ .kind = r.kind, .i = r.index, .scope = r.scope, .days = s.days };
        if (s.span) {
            const h = w.hours(self.d, s.days);
            return if (h <= 0) "" else columns.load(self.d, self.rep, h);
        }
        for (s.column.celltext) |ct| if (try rows.isTrue(self.d, r.kind, r.index, ct.expr)) {
            var inner: Writer = .{ .d = self.d, .rep = self.rep, .depth = self.depth, .at = .{ .w = w, .no = no } };
            return std.mem.trim(u8, try richtext.spans(self.d.arena, ct.text, inner.generators()), " \n");
        };
        return columns.cell(self.d, self.rep, w, no, s.column.id);
    }

    /// The rows as a Markdown table, names indented by their depth, and
    /// the chart under it
    fn table(self: *Writer) Error![]const u8 {
        const a = self.d.arena;
        const shown = try calendar.expand(self.d, self.rep, self.columnList());
        const list = try rows.of(self.d, self.rep, self.kind());
        var out: std.ArrayList(u8) = .empty;
        if (shown.len > 0) {
            for (shown) |s| try out.print(a, "| {s} ", .{try escape(a, try self.columnTitle(s))});
            try out.appendSlice(a, "|\n");
            for (shown) |_| try out.appendSlice(a, "| --- ");
            try out.appendSlice(a, "|\n");
            for (list, 1..) |r, no| {
                for (shown) |s| {
                    var text = try self.cellText(s, r, no);
                    if (eql(u8, s.column.id, "name") and r.level > 0) {
                        var pad: std.ArrayList(u8) = .empty;
                        for (0..r.level) |_| try pad.appendSlice(a, "\u{a0}\u{a0}\u{a0}");
                        text = try a.print("{s}{s}", .{ pad.items, text });
                    }
                    try out.print(a, "| {s} ", .{try escape(a, text)});
                }
                try out.appendSlice(a, "|\n");
            }
            try out.append(a, '\n');
        }
        if (calendar.hasChart(self.columnList())) {
            var tasks: std.ArrayList(usize) = .empty;
            for (list) |r| if (r.kind == .task and std.mem.findScalar(usize, tasks.items, r.index) == null) try tasks.append(a, r.index);
            try out.appendSlice(a, try calendar.chart(self.d, tasks.items));
        }
        return out.items;
    }

    /// The rows as comma-separated values, with a line of titles
    fn csv(self: *Writer) Error![]const u8 {
        const a = self.d.arena;
        const shown = try calendar.expand(self.d, self.rep, self.columnList());
        var out: std.ArrayList(u8) = .empty;
        for (shown, 0..) |s, k| try out.print(a, "{s}{s}", .{ if (k > 0) "," else "", try field(a, try self.columnTitle(s)) });
        try out.append(a, '\n');
        for (try rows.of(self.d, self.rep, self.kind()), 1..) |r, no| {
            for (shown, 0..) |s, k| try out.print(a, "{s}{s}", .{ if (k > 0) "," else "", try field(a, try self.cellText(s, r, no)) });
            try out.append(a, '\n');
        }
        return out.items;
    }
};

/// The report of the full ID `id`
fn find(d: *const Data, id: []const u8) ?*const Report {
    for (d.model.reports) |*r| if (eql(u8, r.id, id)) return r;
    return null;
}

/// A cell of a Markdown table
fn escape(a: std.mem.Allocator, s: []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (s) |c| switch (c) {
        '|' => try out.appendSlice(a, "\\|"),
        '\n', '\r' => try out.append(a, ' '),
        else => try out.append(a, c),
    };
    return out.items;
}

/// A CSV field, quoted where it must be
fn field(a: std.mem.Allocator, s: []const u8) Error![]const u8 {
    if (std.mem.findAny(u8, s, ",\"\n\r") == null) return s;
    var out: std.ArrayList(u8) = .empty;
    try out.append(a, '"');
    for (s) |c| {
        if (c == '"') try out.append(a, '"');
        try out.append(a, c);
    }
    try out.append(a, '"');
    return out.items;
}
