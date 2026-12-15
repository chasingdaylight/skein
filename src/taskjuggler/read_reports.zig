//! TaskJuggler's reports read (#482): `taskreport`, `resourcereport`,
//! `textreport`, `accountreport`, `tracereport`, `icalreport` and `export`, each with what it
//! inherits from the report it is in, for `skein render` to write. The
//! other kinds, and what Skein does not render yet, are listed.

// cspell:ignore projecids
const std = @import("std");

const Property = @import("model/Property.zig");
const Tree = @import("grammar/Tree.zig");
const read = @import("read.zig");
const report_model = @import("report_model.zig");
const values = @import("values.zig");

const Error = std.mem.Allocator.Error;
const eql = values.eql;
const Reader = read.Reader;
const Report = report_model.Report;

/// The columns Skein renders, besides the attributes of the plan's own
pub const known_columns = [_][]const u8{
    "alert", "balance", "bsi", "chart", "complete", "completed", "cost", "criticalness", "daily", "duration", "duties", "effort", "effortdone", "effortleft", "efficiency", "end", "flags", "followers", "freetime", "hierarchindex", "hourly", "id", "journal", "line", "maxend", "maxstart", "minend", "minstart", "monthly", "name", "no", "note", "precursors", "priority", "quarterly", "rate", "resources", "scenario", "scheduling", "seqno", "start", "turnover", "wbs", "weekly", "yearly",
};

/// The report `p`, in `out`; null for one of a kind Skein does not render
pub fn report(r: *Reader, p: *const Property, out: *std.ArrayList(Report), index: []?u32, at: u32) Error!void {
    const word = if (p.node) |n| n.keyword.word else return;
    const kind: report_model.Kind = if (eql(word, "taskreport")) .task else if (eql(word, "resourcereport")) .resource else if (eql(word, "textreport")) .text else if (eql(word, "accountreport")) .account else if (eql(word, "tracereport")) .trace else if (eql(word, "icalreport")) .ical else if (eql(word, "export")) .@"export" else {
        return r.skip(p.token, try r.arena.print("reports of the kind {s}", .{word}));
    };
    var rep: Report = .{ .kind = kind, .id = p.full_id, .name = p.name, .file = p.token.at.file, .line = p.token.at.line };
    if (p.parent) |pi| rep.parent = index[pi];
    for (p.attrs.items) |a| if (r.inScenario(a)) {
        const last = a.nodes[a.nodes.len - 1];
        try attribute(r, &rep, a, last);
    };
    if ((rep.formats.len > 0 or kind == .ical or kind == .@"export") and report_model.fileName(rep.name) == null) {
        // zwanzig-disable-next-line optional-unwrap -- a report is declared by a node
        try r.note(p.node.?, "skein_report_name", "the report '{s}' is not written: '{s}' is no file name under the output's reports/", .{ rep.id, rep.name });
    }
    index[at] = @intCast(out.items.len);
    try out.append(r.arena, rep);
}

fn attribute(r: *Reader, rep: *Report, a: Property.Attr, n: *const Tree.Node) Error!void {
    const k = n.keyword.word;
    const v = n.values;
    const texts = [_]struct { []const u8, *[]const u8 }{
        .{ "headline", &rep.headline }, .{ "caption", &rep.caption }, .{ "prolog", &rep.prolog },
        .{ "epilog", &rep.epilog },     .{ "header", &rep.header },   .{ "footer", &rep.footer },
        .{ "left", &rep.left },         .{ "center", &rep.center },   .{ "right", &rep.right },
    };
    for (texts) |t| if (eql(k, t[0])) {
        t[1].* = v[0].token.text;
        return;
    };
    if (eql(k, "formats")) {
        var formats: std.ArrayList(report_model.Format) = .empty;
        for (a.nodes) |x| for (x.values[0].list) |item| {
            const w = item.group[0].token.text;
            if (eql(w, "html")) try formats.append(r.arena, .html) else if (eql(w, "csv")) try formats.append(r.arena, .csv) else if (eql(w, "tjp")) try formats.append(r.arena, .tjp) else if (eql(w, "mspxml")) try formats.append(r.arena, .mspxml) else if (!a.inherited) try r.skip(item.group[0].token, try r.arena.print("the report format {s}", .{w}));
        };
        rep.formats = formats.items;
    } else if (eql(k, "columns")) {
        rep.columns = try columns(r, a);
    } else if (eql(k, "hidetask")) {
        rep.hidetask = exprOf(v);
    } else if (eql(k, "hideresource")) {
        rep.hideresource = exprOf(v);
    } else if (eql(k, "rolluptask")) {
        rep.rolluptask = exprOf(v);
    } else if (eql(k, "rollupresource")) {
        rep.rollupresource = exprOf(v);
    } else if (eql(k, "definitions") or eql(k, "taskattributes") or eql(k, "resourceattributes")) {
        const chosen = try selection(r, v);
        if (eql(k, "definitions")) rep.definitions = chosen else if (eql(k, "taskattributes")) rep.taskattributes = chosen else rep.resourceattributes = chosen;
        if (!a.inherited) if (chosen) |list| for (list) |w| {
            if (eql(w, "projecids") or eql(w, "responsible")) try r.skip(n.token, try r.arena.print("an export's {s}", .{w}));
        };
    } else if (eql(k, "hidejournalentry")) {
        rep.hidejournalentry = exprOf(v);
    } else if (eql(k, "novevents")) {
        rep.novevents = true;
    } else if (eql(k, "scenario")) {
        // an iCalendar report's: Skein schedules one
        if (!eql(v[0].token.text, r.model.scenario) and !a.inherited) try r.skip(n.token, "a report's scenarios");
    } else if (eql(k, "hideaccount")) {
        rep.hideaccount = exprOf(v);
    } else if (eql(k, "rollupaccount")) {
        rep.rollupaccount = exprOf(v);
    } else if (eql(k, "sortaccounts")) {
        rep.sortaccounts = try sorts(r, n);
    } else if (eql(k, "accountroot")) {
        rep.accountroot = v[0].token.text;
    } else if (eql(k, "balance")) {
        rep.balance = balanceOf(v);
        rep.no_balance = rep.balance == null;
    } else if (eql(k, "sorttasks")) {
        rep.sorttasks = try sorts(r, n);
    } else if (eql(k, "sortresources")) {
        rep.sortresources = try sorts(r, n);
    } else if (eql(k, "taskroot")) {
        rep.taskroot = v[0].token.text;
    } else if (eql(k, "resourceroot")) {
        rep.resourceroot = v[0].token.text;
    } else if (eql(k, "start")) {
        rep.start = values.momentOf(v[0]);
    } else if (eql(k, "end")) {
        rep.end = values.momentOf(v[0]);
    } else if (eql(k, "period")) {
        if (values.momentsOf(v[0])) |m| {
            rep.start = m.from;
            rep.end = m.to;
        }
    } else if (eql(k, "loadunit")) {
        rep.loadunit = v[0].token.text;
    } else if (eql(k, "timeformat")) {
        rep.timeformat = v[0].token.text;
    } else if (eql(k, "title") or eql(k, "flags") or eql(k, "scenarios")) {
        // the title names it elsewhere; flags and scenarios select nothing Skein shows yet
        if (eql(k, "scenarios") and !a.inherited) try r.skip(n.token, "a report's scenarios");
    } else if (!a.inherited) try r.skip(n.token, try r.arena.print("report {s}", .{k}));
}

/// `balance COST REVENUE`; null for `balance -`
pub fn balanceOf(v: []const Tree.Value) ?report_model.Balance {
    const g = v[0].group;
    if (g.len != 2) return null;
    return .{ .cost = g[0].token.text, .revenue = g[1].token.text };
}

/// `*` (null: all), `-` (none) or the words chosen
fn selection(r: *Reader, v: []const Tree.Value) Error!?[]const []const u8 {
    var words: std.ArrayList([]const u8) = .empty;
    try collect(r, v, &words);
    if (words.items.len == 1 and eql(words.items[0], "*")) return null;
    if (words.items.len == 1 and eql(words.items[0], "-")) return &.{};
    return words.items;
}

fn collect(r: *Reader, v: []const Tree.Value, out: *std.ArrayList([]const u8)) Error!void {
    for (v) |x| switch (x) {
        .token => |t| try out.append(r.arena, t.text),
        .group, .list => |g| try collect(r, g, out),
        else => {},
    };
}

fn exprOf(v: []const Tree.Value) ?*const Tree.Expr {
    return if (v.len > 0 and v[0] == .expression) v[0].expression else null;
}

/// `columns name, start { title "Begins" }, ...`: each column; one Skein
/// does not render is listed
fn columns(r: *Reader, a: Property.Attr) Error![]const report_model.Column {
    var out: std.ArrayList(report_model.Column) = .empty;
    for (a.nodes) |n| for (n.values[0].list) |item| {
        const g = item.group;
        const id = g[0].token;
        var c: report_model.Column = .{ .id = id.text };
        var texts: std.ArrayList(report_model.CellText) = .empty;
        var styles: [4]std.ArrayList(report_model.CellText) = @splat(.empty);
        const style_words = [_][]const u8{ "cellcolor", "fontcolor", "halign", "tooltip" };
        if (g.len > 1 and g[1] == .block) for (g[1].block) |*x| {
            const w = x.keyword.word;
            const v = x.values;
            if (eql(w, "title")) {
                c.title = v[0].token.text;
            } else if (eql(w, "celltext")) {
                if (v[0] == .expression) try texts.append(r.arena, .{ .expr = v[0].expression, .text = v[1].token.text });
            } else if (eql(w, "start")) {
                c.start = values.momentOf(v[0]);
            } else if (eql(w, "end")) {
                c.end = values.momentOf(v[0]);
            } else if (eql(w, "period")) {
                if (values.momentsOf(v[0])) |m| {
                    c.start = m.from;
                    c.end = m.to;
                }
            } else if (eql(w, "timeformat1")) {
                c.timeformat1 = v[0].token.text;
            } else if (eql(w, "timeformat2")) {
                c.timeformat2 = v[0].token.text;
            } else if (for (style_words, 0..) |s, k| {
                if (eql(w, s)) break k;
            } else null) |k| {
                if (v[0] == .expression) try styles[k].append(r.arena, .{ .expr = v[0].expression, .text = v[1].token.text });
            } else if (eql(w, "listtype")) {
                c.listtype = v[0].token.text;
            } else if (eql(w, "listitem")) {
                c.listitem = v[0].token.text;
            } else if (eql(w, "width")) {
                c.width = values.number(v[0]);
            } else if (eql(w, "scale")) {
                // the chart's scale: Mermaid chooses its own
            } else if (!a.inherited) try r.skip(x.token, try r.arena.print("column {s}", .{w}));
        };
        c.celltext = texts.items;
        c.cellcolor = styles[0].items;
        c.fontcolor = styles[1].items;
        c.halign = styles[2].items;
        c.tooltip = styles[3].items;
        if (!isKnown(r, id.text)) {
            if (!a.inherited) try r.skip(id, try r.arena.print("the report column {s}", .{id.text}));
        }
        try out.append(r.arena, c);
    };
    return out.items;
}

fn isKnown(r: *const Reader, id: []const u8) bool {
    for (known_columns) |c| if (eql(c, id)) return true;
    for (r.plan.extensions) |list| for (list) |x| if (eql(x.keyword.word, id)) return true;
    return false;
}

/// `sorttasks tree, plan.start.up`: each criterion, its scenario left off
fn sorts(r: *Reader, n: *const Tree.Node) Error![]const report_model.Sort {
    var out: std.ArrayList(report_model.Sort) = .empty;
    for (n.values[0].list) |item| {
        const t = item.group[0].token;
        if (eql(t.text, "tree")) {
            try out.append(r.arena, .{ .tree = true });
            continue;
        }
        var parts = std.mem.splitBackwardsScalar(u8, t.text, '.');
        const dir = parts.first();
        const by = parts.next() orelse "";
        if (by.len == 0 or !(eql(dir, "up") or eql(dir, "down"))) {
            try r.skip(t, "a sort criterion that is no column ID with .up or .down");
            continue;
        }
        try out.append(r.arena, .{ .by = by, .down = eql(dir, "down") });
    }
    return out.items;
}
