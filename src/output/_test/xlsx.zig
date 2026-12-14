//! A workbook: its parts are well-formed XML, its cells as written.

// req: export.xlsx
const std = @import("std");
const testing = std.testing;

const unzip = @import("unzip.zig");
const xlsx = @import("../xlsx.zig");
const xml = @import("../../xml.zig");

test "column letters" {
    var buf: [4]u8 = undefined;
    try testing.expectEqualStrings("A", xlsx.column(&buf, 0));
    try testing.expectEqualStrings("Z", xlsx.column(&buf, 25));
    try testing.expectEqualStrings("AA", xlsx.column(&buf, 26));
    try testing.expectEqualStrings("AZ", xlsx.column(&buf, 51));
    try testing.expectEqualStrings("BA", xlsx.column(&buf, 52));
}

test "a workbook of values, a formula and a name" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const rows = [_][]const xlsx.Cell{
        &.{ .{ .value = .{ .text = "ID" }, .style = .bold }, .{ .value = .{ .text = "Start" }, .style = .bold }, .{ .value = .{ .date = 2 }, .style = .month_day } },
        &.{ .{ .value = .{ .text = "A & <B>\x01" } }, .{ .value = .{ .date = 0 } }, .{ .value = .{ .number = 2.5 } } },
        &.{ .{}, .{ .value = .{ .date = 1 }, .formula = "WORKDAY.INTL(B2,1,Weekend,Holidays)" }, .{ .value = .{ .boolean = true }, .formula = "B3>B2" } },
    };
    const bytes = try xlsx.write(a, &.{.{ .name = "Tasks", .rows = &rows, .widths = &.{ 12, 10 }, .conditional = &.{.{ .range = "C2:C3", .formula = "C$1<=$B2" }} }}, &.{.{ .name = "Holidays", .ref = "Calendar!$A$2:$A$3" }});
    for ([_][]const u8{ "[Content_Types].xml", "_rels/.rels", "xl/workbook.xml", "xl/_rels/workbook.xml.rels", "xl/styles.xml", "xl/worksheets/sheet1.xml" }) |name| {
        var diag: xml.Diagnostic = .{};
        _ = try xml.parse(a, try unzip.read(a, bytes, name), &diag);
    }
    const s = try unzip.read(a, bytes, "xl/worksheets/sheet1.xml");
    try testing.expect(std.mem.find(u8, s, "<c r=\"A2\" t=\"inlineStr\"><is><t xml:space=\"preserve\">A &amp; &lt;B&gt;</t></is></c>") != null);
    try testing.expect(std.mem.find(u8, s, "<c r=\"B2\" s=\"1\"><v>25569</v></c>") != null);
    try testing.expect(std.mem.find(u8, s, "<c r=\"C2\"><v>2.5</v></c>") != null);
    try testing.expect(std.mem.find(u8, s, "<c r=\"B3\" s=\"1\"><f>WORKDAY.INTL(B2,1,Weekend,Holidays)</f><v>25570</v></c>") != null);
    try testing.expect(std.mem.find(u8, s, "<c r=\"C3\" t=\"b\"><f>B3&gt;B2</f><v>1</v></c>") != null);
    try testing.expect(std.mem.find(u8, s, "A3") == null);
    try testing.expect(std.mem.find(u8, s, "<c r=\"C1\" s=\"3\"><v>25571</v></c>") != null);
    try testing.expect(std.mem.find(u8, s, "</sheetData><conditionalFormatting sqref=\"C2:C3\"><cfRule type=\"expression\" dxfId=\"0\" priority=\"1\"><formula>C$1&lt;=$B2</formula></cfRule></conditionalFormatting></worksheet>") != null);
    const book = try unzip.read(a, bytes, "xl/workbook.xml");
    try testing.expect(std.mem.find(u8, book, "<definedName name=\"Holidays\">Calendar!$A$2:$A$3</definedName>") != null);
    try testing.expect(std.mem.find(u8, book, "fullCalcOnLoad=\"1\"") != null);
}
