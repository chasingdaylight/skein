//! TaskJuggler's reports as `skein render` writes them (#482): each report
//! the plan defines with `formats` (its own or the report's it is in),
//! under `reports/` by its name: `html` as a page of the site (a Markdown
//! file in Markdown), `csv` as a table. A task, resource or account report is its
//! prolog, its table, its caption and its epilog; a text report its left,
//! center and right; each under its headline and header, over its
//! footer. A report another's text names (`<[report id="x"]>`) is put
//! in its place. Skein's own rules until #457 says what tj3 does: the
//! columns of a report that gives none are `bsi, name, start, end,
//! effort` of tasks, `no, name, effort` of resources and `bsi, name,
//! turnover` of accounts; CSV is separated by commas; a trace report
//! written in any format is written as CSV too, which keeps its lines.

const std = @import("std");

const Data = @import("Data.zig");
const Graph = @import("../../graph/Graph.zig");
const accounts = @import("accounts.zig");
const calendar = @import("calendar.zig");
const columns = @import("columns.zig");
const day = @import("../../planning/day.zig");
const export_mspxml = @import("export_mspxml.zig");
const export_tjp = @import("export_tjp.zig");
const gantt = @import("../gantt.zig");
const ical = @import("ical.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const richtext = @import("richtext.zig");
const rows = @import("rows.zig");
const trace = @import("trace.zig");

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

/// What a file of the output had before: the text at a path, null for none
pub const Earlier = struct {
    ctx: *const anyopaque,
    read: *const fn (ctx: *const anyopaque, path: []const u8) ?[]const u8,
};

/// What a directory had before, as an `Earlier`
pub const FromDir = struct {
    io: std.Io,
    dir: std.Io.Dir,
    arena: std.mem.Allocator,

    pub fn earlier(self: *const FromDir) Earlier {
        return .{ .ctx = self, .read = read };
    }

    fn read(ctx: *const anyopaque, path: []const u8) ?[]const u8 {
        const self: *const FromDir = @ptrCast(@alignCast(ctx));
        return self.readFile(path);
    }

    /// The text of the file at `path`; null for none, or one that cannot be read
    pub fn readFile(self: FromDir, path: []const u8) ?[]const u8 {
        // zwanzig-disable-next-line swallowed-error -- a file that cannot be read is not there
        return self.dir.readFileAlloc(self.io, path, self.arena, .limited(1 << 26)) catch null;
    }
};

/// The files of the plan's reports; none without a plan. One whose name
/// is no file name under `reports/` is left out, as `skein check` warns.
/// A trace report's lines come after those its file had (`earlier`).
pub fn outputs(arena: std.mem.Allocator, graph: *const Graph, plan: ?*const gantt.Plan, earlier: ?Earlier) Error![]const Output {
    const p = graph.plan orelse return &.{};
    const model = &p.model;
    if (model.reports.len == 0) return &.{};
    const d = try Data.init(arena, model, graph, plan);
    var out: std.ArrayList(Output) = .empty;
    for (model.reports) |*rep| {
        const base = report_model.fileName(rep.name) orelse continue;
        // an iCalendar report has no formats: it is written as one
        if (rep.kind == .ical) {
            try out.append(arena, .{ .path = try arena.print("reports/{s}.ics", .{base}), .text = try ical.write(&d, rep), .page = false });
            continue;
        }
        // an export is a TaskJuggler file unless its formats say otherwise
        if (rep.kind == .@"export") {
            if (rep.formats.len == 0 or std.mem.findScalar(report_model.Format, rep.formats, .tjp) != null) {
                try out.append(arena, .{ .path = try arena.print("reports/{s}{s}", .{ base, export_tjp.extension(rep) }), .text = try export_tjp.write(&d, rep), .page = false });
            }
            if (std.mem.findScalar(report_model.Format, rep.formats, .mspxml) != null) {
                try out.append(arena, .{ .path = try arena.print("reports/{s}.xml", .{base}), .text = try export_mspxml.write(&d, rep), .page = false });
            }
            continue;
        }
        if (rep.formats.len == 0) continue;
        const csv_path = try arena.print("reports/{s}.csv", .{base});
        var w: Writer = .{ .d = &d, .rep = rep, .earlier = if (rep.kind != .trace) null else if (earlier) |e| e.read(e.ctx, csv_path) else null };
        var csv = rep.kind == .trace;
        for (rep.formats) |f| switch (f) {
            .html => try out.append(arena, .{ .path = try arena.print("reports/{s}.md", .{base}), .text = try w.page(), .page = true }),
            .csv => csv = csv or rep.kind != .text,
            .tjp, .mspxml => {},
        };
        if (csv) try out.append(arena, .{ .path = csv_path, .text = try w.csv(), .page = false });
    }
    return out.items;
}

const Writer = struct {
    d: *const Data,
    rep: *const Report,
    /// how deep reports are put in each other's text, against loops
    depth: usize = 0,
    /// a trace report's file as an earlier render wrote it
    earlier: ?[]const u8 = null,
    /// Markdown and HTML in the cells; false for CSV
    markup: bool = true,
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
            .ical, .@"export" => {},
            .text => for ([_][]const u8{ self.rep.left, self.rep.center, self.rep.right }) |t| try out.appendSlice(a, try self.rich(t)),
            .task, .resource, .account, .trace => {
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
            .account => &.{ .{ .id = "bsi" }, .{ .id = "name" }, .{ .id = "turnover" } },
            .trace => &.{},
            else => &.{ .{ .id = "bsi" }, .{ .id = "name" }, .{ .id = "start" }, .{ .id = "end" }, .{ .id = "effort" } },
        };
    }

    fn kind(self: *const Writer) rows.Kind {
        return switch (self.rep.kind) {
            .resource => .resource,
            .account => .account,
            .task, .text, .trace, .ical, .@"export" => .task,
        };
    }

    /// The title of a column as shown
    fn columnTitle(self: *const Writer, s: calendar.Shown) Error![]const u8 {
        const t = s.title orelse try columns.title(self.d.arena, s.column.*);
        const width = s.column.width orelse return t;
        if (!self.markup) return t;
        return self.d.arena.print("<span style=\"display:inline-block;min-width:{d:.0}px\">{s}</span>", .{ width, t });
    }

    /// `text` in a span of the column's colors, alignment and tooltip for the row, where it has any
    fn styled(self: *Writer, s: calendar.Shown, r: rows.Row, text: []const u8) Error![]const u8 {
        if (!self.markup) return text;
        const a = self.d.arena;
        const c = s.column;
        const background = try self.first(c.cellcolor, r);
        const color = try self.first(c.fontcolor, r);
        const alignment = try self.first(c.halign, r);
        const tip = try self.first(c.tooltip, r);
        if (background == null and color == null and alignment == null and tip == null) return text;
        var style: std.ArrayList(u8) = .empty;
        if (background) |x| try style.print(a, "background-color:{s};", .{try htmlValue(a, x)});
        if (color) |x| try style.print(a, "color:{s};", .{try htmlValue(a, x)});
        if (alignment) |x| try style.print(a, "display:block;text-align:{s};", .{try htmlValue(a, x)});
        const title = if (tip) |x| try a.print(" title=\"{s}\"", .{try htmlValue(a, std.mem.trim(u8, x, " \n"))}) else "";
        const open = if (style.items.len > 0) try a.print("<span style=\"{s}\"{s}>", .{ style.items, title }) else try a.print("<span{s}>", .{title});
        return a.print("{s}{s}</span>", .{ open, text });
    }

    /// The value of the first of `list` whose expression is true for the row
    fn first(self: *Writer, list: []const report_model.CellText, r: rows.Row) Error!?[]const u8 {
        for (list) |x| if (try rows.isTrue(self.d, r.kind, r.index, x.expr)) return x.text;
        return null;
    }

    /// What a list column's `listitem` writes for an item, its queries answered from the item
    const ItemText = struct { w: *Writer, text: []const u8 };

    fn itemText(ctx: *const anyopaque, item: columns.Item) Error![]const u8 {
        const it: *const ItemText = @ptrCast(@alignCast(ctx));
        var inner: Writer = .{ .d = it.w.d, .rep = it.w.rep, .depth = it.w.depth, .at = .{ .w = .{ .kind = item.kind, .i = item.i }, .no = 0 } };
        return std.mem.trim(u8, try richtext.spans(it.w.d.arena, it.text, inner.generators()), " \n");
    }

    /// How the column `c` writes its lists
    fn listOf(self: *Writer, c: *const report_model.Column) Error!columns.List {
        var list: columns.List = .{};
        if (!self.markup) return list;
        if (c.listtype) |t| {
            if (eql(u8, t, "bullets")) list.type = .bullets else if (eql(u8, t, "numbered")) list.type = .numbered;
        }
        if (c.listitem) |text| {
            const it = try self.d.arena.create(ItemText);
            it.* = .{ .w = self, .text = text };
            list.item = .{ .ctx = it, .text = itemText };
        }
        return list;
    }

    /// The text of the cell of column `s` on the row `r`, the `no`th
    fn cellText(self: *Writer, s: calendar.Shown, r: rows.Row, no: usize) Error![]const u8 {
        const w: columns.Where = .{ .kind = r.kind, .i = r.index, .scope = r.scope, .days = s.days, .list = try self.listOf(s.column) };
        if (s.minutes) |m| {
            const h = w.hoursWithin(self.d, m.from, m.to);
            return if (h <= 0) "" else columns.load(self.d, self.rep, h);
        }
        if (s.span and r.kind == .account) {
            const x = self.d.turnover(r.index, s.days, null);
            return if (x == 0) "" else accounts.money(self.d.arena, x);
        }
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
        if (self.rep.kind == .trace) return self.traceTable();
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
                    try out.print(a, "| {s} ", .{try escape(a, try self.styled(s, r, text))});
                }
                try out.appendSlice(a, "|\n");
            }
            if (try self.balanceLine(shown)) |cells| {
                for (cells) |c| try out.print(a, "| {s} ", .{try escape(a, c)});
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
        self.markup = false;
        defer self.markup = true;
        if (self.rep.kind == .trace) {
            var out: std.ArrayList(u8) = .empty;
            for (try self.traceLines()) |line| try csvLine(a, &out, line);
            return out.items;
        }
        const shown = try calendar.expand(self.d, self.rep, self.columnList());
        var out: std.ArrayList(u8) = .empty;
        for (shown, 0..) |s, k| try out.print(a, "{s}{s}", .{ if (k > 0) "," else "", try field(a, try self.columnTitle(s)) });
        try out.append(a, '\n');
        for (try rows.of(self.d, self.rep, self.kind()), 1..) |r, no| {
            for (shown, 0..) |s, k| try out.print(a, "{s}{s}", .{ if (k > 0) "," else "", try field(a, try self.cellText(s, r, no)) });
            try out.append(a, '\n');
        }
        if (try self.balanceLine(shown)) |cells| try csvLine(a, &out, cells);
        return out.items;
    }

    /// The cells of the line of an account report's balance; null without one
    fn balanceLine(self: *Writer, shown: []const calendar.Shown) Error!?[]const []const u8 {
        if (self.rep.kind != .account) return null;
        const b = rows.balanceOf(self.d, self.rep) orelse return null;
        const cells = try self.d.arena.alloc([]const u8, shown.len);
        for (shown, cells) |s, *c| c.* = try accounts.balanceCell(self.d, b.cost, b.revenue, s.column.id, s.days, s.span);
        return cells;
    }

    /// A trace report's lines: the titles, then the values, the date first
    fn traceLines(self: *Writer) Error![]const []const []const u8 {
        const a = self.d.arena;
        // values without units
        var plain = self.rep.*;
        plain.loadunit = "";
        var inner: Writer = .{ .d = self.d, .rep = &plain, .depth = self.depth };
        const shown = try calendar.expand(self.d, &plain, self.columnList());
        var header: std.ArrayList([]const u8) = .empty;
        var line: std.ArrayList([]const u8) = .empty;
        try header.append(a, "Date");
        try line.append(a, try a.dupe(u8, &day.format(self.d.today())));
        for (try trace.followed(self.d, self.rep)) |f| for (shown) |s| {
            const r: rows.Row = .{ .kind = f.kind, .index = f.i, .level = 0 };
            try header.append(a, try inner.traceTitle(s, r));
            try line.append(a, try inner.cellText(s, r, 0));
        };
        return trace.merge(a, self.earlier, header.items, line.items);
    }

    /// A trace column's title: its own, its queries of what it follows, else that's ID and the column's title
    fn traceTitle(self: *Writer, s: calendar.Shown, r: rows.Row) Error![]const u8 {
        const a = self.d.arena;
        if (!s.span) if (s.column.title) |t| {
            var at: Writer = .{ .d = self.d, .rep = self.rep, .depth = self.depth, .at = .{ .w = .{ .kind = r.kind, .i = r.index, .days = s.days }, .no = 0 } };
            return std.mem.trim(u8, try richtext.spans(a, t, at.generators()), " \n");
        };
        return a.print("{s} {s}", .{ self.d.idOf(r.kind, r.index), try self.columnTitle(s) });
    }

    /// A trace report's lines as a Markdown table, and its charts
    fn traceTable(self: *Writer) Error![]const u8 {
        const a = self.d.arena;
        const lines = try self.traceLines();
        var out: std.ArrayList(u8) = .empty;
        for (lines, 0..) |line, k| {
            for (line) |c| try out.print(a, "| {s} ", .{try escape(a, c)});
            try out.appendSlice(a, "|\n");
            if (k == 0) {
                for (line) |_| try out.appendSlice(a, "| --- ");
                try out.appendSlice(a, "|\n");
            }
        }
        try out.append(a, '\n');
        try out.appendSlice(a, try trace.charts(a, lines));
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

fn csvLine(a: std.mem.Allocator, out: *std.ArrayList(u8), cells: []const []const u8) Error!void {
    for (cells, 0..) |c, k| try out.print(a, "{s}{s}", .{ if (k > 0) "," else "", try field(a, c) });
    try out.append(a, '\n');
}

/// A value in an HTML attribute
fn htmlValue(a: std.mem.Allocator, s: []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (s) |c| switch (c) {
        '"' => try out.appendSlice(a, "&quot;"),
        '<' => try out.appendSlice(a, "&lt;"),
        '&' => try out.appendSlice(a, "&amp;"),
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
