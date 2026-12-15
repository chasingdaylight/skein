//! A workbook as an Office Open XML spreadsheet (`.xlsx`, ECMA-376): sheets
//! of cells, values or formulas, with names for ranges (#463). Formulas
//! keep the value Skein gives as their cached one, and the workbook asks to
//! be calculated when opened.

const std = @import("std");

const Zip = @import("Zip.zig");
const xml = @import("../xml.zig");

const Writer = std.Io.Writer;

pub const Value = union(enum) {
    none,
    number: f64,
    text: []const u8,
    boolean: bool,
    /// days since 1970-01-01, shown as `yyyy-mm-dd`
    date: i32,
};

pub const Cell = struct {
    value: Value = .none,
    /// without its `=`; `value` is its cached result
    formula: ?[]const u8 = null,
    style: Style = .auto,
};

/// `auto`: a date as `yyyy-mm-dd`, else plain
pub const Style = enum { auto, bold, month_day };

pub const Sheet = struct {
    name: []const u8,
    rows: []const []const Cell,
    /// the widths of the first columns, in characters
    widths: []const f64 = &.{},
    /// cells filled where a formula holds, such as the bars of a Gantt chart
    conditional: []const Conditional = &.{},
};

/// The cells of `range` (`D2:Z9`) filled where `formula` holds, written
/// for the range's first cell
pub const Conditional = struct { range: []const u8, formula: []const u8 };

/// A name for a range, such as `Holidays` for `Calendar!$A$2:$A$9`
pub const Name = struct { name: []const u8, ref: []const u8 };

/// Days from Excel's day 0 (1899-12-30) to 1970-01-01
pub const epoch_serial = 25569;

const main_ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
const rel_ns = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
const pkg_rel_ns = "http://schemas.openxmlformats.org/package/2006/relationships";
const decl = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n";

pub fn write(arena: std.mem.Allocator, sheets: []const Sheet, names: []const Name) ![]const u8 {
    var zip: Zip = .{ .arena = arena };
    try zip.add("[Content_Types].xml", try contentTypes(arena, sheets.len));
    try zip.add("_rels/.rels", decl ++ "<Relationships xmlns=\"" ++ pkg_rel_ns ++ "\"><Relationship Id=\"rId1\" Type=\"" ++ rel_ns ++ "/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>");
    try zip.add("xl/workbook.xml", try workbook(arena, sheets, names));
    try zip.add("xl/_rels/workbook.xml.rels", try workbookRels(arena, sheets.len));
    try zip.add("xl/styles.xml", styles);
    for (sheets, 1..) |s, i| try zip.add(try arena.print("xl/worksheets/sheet{d}.xml", .{i}), try sheet(arena, s));
    return zip.finish();
}

fn contentTypes(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var buf: Writer.Allocating = .init(arena);
    const w = &buf.writer;
    try w.writeAll(decl ++ "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">");
    try w.writeAll("<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>");
    try w.writeAll("<Default Extension=\"xml\" ContentType=\"application/xml\"/>");
    try w.writeAll("<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>");
    try w.writeAll("<Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>");
    for (1..count + 1) |i| try w.print("<Override PartName=\"/xl/worksheets/sheet{d}.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>", .{i});
    try w.writeAll("</Types>");
    return buf.written();
}

fn workbook(arena: std.mem.Allocator, sheets: []const Sheet, names: []const Name) ![]const u8 {
    var buf: Writer.Allocating = .init(arena);
    const w = &buf.writer;
    try w.writeAll(decl ++ "<workbook xmlns=\"" ++ main_ns ++ "\" xmlns:r=\"" ++ rel_ns ++ "\"><sheets>");
    for (sheets, 1..) |s, i| {
        try w.writeAll("<sheet name=\"");
        try xml.escape(w, s.name);
        try w.print("\" sheetId=\"{d}\" r:id=\"rId{d}\"/>", .{ i, i });
    }
    try w.writeAll("</sheets>");
    if (names.len > 0) {
        try w.writeAll("<definedNames>");
        for (names) |n| {
            try w.writeAll("<definedName name=\"");
            try xml.escape(w, n.name);
            try w.writeAll("\">");
            try xml.escape(w, n.ref);
            try w.writeAll("</definedName>");
        }
        try w.writeAll("</definedNames>");
    }
    try w.writeAll("<calcPr fullCalcOnLoad=\"1\"/></workbook>");
    return buf.written();
}

fn workbookRels(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var buf: Writer.Allocating = .init(arena);
    const w = &buf.writer;
    try w.writeAll(decl ++ "<Relationships xmlns=\"" ++ pkg_rel_ns ++ "\">");
    for (1..count + 1) |i| try w.print("<Relationship Id=\"rId{d}\" Type=\"" ++ rel_ns ++ "/worksheet\" Target=\"worksheets/sheet{d}.xml\"/>", .{ i, i });
    try w.print("<Relationship Id=\"rId{d}\" Type=\"" ++ rel_ns ++ "/styles\" Target=\"styles.xml\"/>", .{count + 1});
    try w.writeAll("</Relationships>");
    return buf.written();
}

/// Style 0 is plain, 1 a date, 2 bold, 3 a month and day; one fill for
/// conditional formatting
const styles = decl ++ "<styleSheet xmlns=\"" ++ main_ns ++ "\">" ++
    "<numFmts count=\"2\"><numFmt numFmtId=\"164\" formatCode=\"yyyy-mm-dd\"/><numFmt numFmtId=\"165\" formatCode=\"mm-dd\"/></numFmts>" ++
    "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>" ++
    "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" ++
    "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>" ++
    "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>" ++
    "<cellXfs count=\"4\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>" ++
    "<xf numFmtId=\"164\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/>" ++
    "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/>" ++
    "<xf numFmtId=\"165\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/></cellXfs>" ++
    "<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles>" ++
    "<dxfs count=\"1\"><dxf><fill><patternFill patternType=\"solid\"><bgColor rgb=\"FF4472C4\"/></patternFill></fill></dxf></dxfs></styleSheet>";

/// The sheet, its first row frozen as headings
fn sheet(arena: std.mem.Allocator, s: Sheet) ![]const u8 {
    var buf: Writer.Allocating = .init(arena);
    const w = &buf.writer;
    try w.writeAll(decl ++ "<worksheet xmlns=\"" ++ main_ns ++ "\">");
    try w.writeAll("<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>");
    if (s.widths.len > 0) {
        try w.writeAll("<cols>");
        for (s.widths, 1..) |width, i| try w.print("<col min=\"{d}\" max=\"{d}\" width=\"{d}\" customWidth=\"1\"/>", .{ i, i, width });
        try w.writeAll("</cols>");
    }
    try w.writeAll("<sheetData>");
    for (s.rows, 1..) |row, r| {
        try w.print("<row r=\"{d}\">", .{r});
        for (row, 0..) |cell, c| try cellXml(w, cell, try ref(arena, c, r));
        try w.writeAll("</row>");
    }
    try w.writeAll("</sheetData>");
    for (s.conditional, 1..) |c, i| {
        try w.print("<conditionalFormatting sqref=\"{s}\"><cfRule type=\"expression\" dxfId=\"0\" priority=\"{d}\"><formula>", .{ c.range, i });
        try xml.escape(w, c.formula);
        try w.writeAll("</formula></cfRule></conditionalFormatting>");
    }
    try w.writeAll("</worksheet>");
    return buf.written();
}

fn cellXml(w: *Writer, cell: Cell, at: []const u8) !void {
    if (cell.value == .none and cell.formula == null) return;
    const style: u8 = switch (cell.style) {
        .auto => if (cell.value == .date) 1 else 0,
        .bold => 2,
        .month_day => 3,
    };
    try w.print("<c r=\"{s}\"", .{at});
    if (style != 0) try w.print(" s=\"{d}\"", .{style});
    switch (cell.value) {
        .boolean => try w.writeAll(" t=\"b\""),
        .text => try w.writeAll(if (cell.formula == null) " t=\"inlineStr\"" else " t=\"str\""),
        else => {},
    }
    try w.writeAll(">");
    if (cell.formula) |f| {
        try w.writeAll("<f>");
        try xml.escape(w, f);
        try w.writeAll("</f>");
    }
    switch (cell.value) {
        .none => {},
        .number => |n| try w.print("<v>{d}</v>", .{n}),
        .date => |d| try w.print("<v>{d}</v>", .{@as(i64, d) + epoch_serial}),
        .boolean => |b| try w.print("<v>{d}</v>", .{@intFromBool(b)}),
        .text => |t| if (cell.formula == null) {
            try w.writeAll("<is><t xml:space=\"preserve\">");
            try text(w, t);
            try w.writeAll("</t></is>");
        } else {
            try w.writeAll("<v>");
            try text(w, t);
            try w.writeAll("</v>");
        },
    }
    try w.writeAll("</c>");
}

/// `t` escaped, without the control characters XML 1.0 does not allow
fn text(w: *Writer, t: []const u8) !void {
    var start: usize = 0;
    for (t, 0..) |c, i| {
        if (c >= 0x20 or c == '\t' or c == '\n' or c == '\r') continue;
        try xml.escape(w, t[start..i]);
        start = i + 1;
    }
    try xml.escape(w, t[start..]);
}

/// A row of bold headings
pub fn headings(arena: std.mem.Allocator, names: []const []const u8) ![]Cell {
    const row = try arena.alloc(Cell, names.len);
    for (row, names) |*c, n| c.* = .{ .value = .{ .text = n }, .style = .bold };
    return row;
}

/// The column's letters: 0 is `A`, 26 is `AA`
pub fn column(buf: *[4]u8, c: usize) []const u8 {
    var n = c + 1;
    var i: usize = buf.len;
    while (n > 0) {
        n -= 1;
        i -= 1;
        buf[i] = @intCast('A' + n % 26);
        n /= 26;
    }
    return buf[i..];
}

/// The reference of the cell at column `c` (from 0) and row `r` (from 1)
pub fn ref(arena: std.mem.Allocator, c: usize, r: usize) ![]const u8 {
    var buf: [4]u8 = undefined;
    return arena.print("{s}{d}", .{ column(&buf, c), r });
}

test {
    _ = @import("_test/xlsx.zig");
}
