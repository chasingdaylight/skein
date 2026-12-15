//! The plan's workbook (#463): float tasks start by formulas on their
//! links, parents span their parts, other dates are values, and the
//! calendar is named for the formulas; the cost of bookings at rates looked
//! up by person, a Gantt chart by conditional formatting, earned value.

// req: export.xlsx
const std = @import("std");
const testing = std.testing;

const Calendar = @import("../Calendar.zig");
const Item = @import("../../graph/Item.zig");
const Resources = @import("../Resources.zig");
const Work = @import("../Work.zig");
const day = @import("../day.zig");
const earned = @import("../earned.zig");
const schedule = @import("../schedule.zig");
const unzip = @import("../../output/_test/unzip.zig");
const workbook = @import("../workbook.zig");
const xlsx = @import("../../output/xlsx.zig");

const monday = day.parse("2027-03-01") orelse @compileError("not a date");
const item: Item = .{ .id = "t", .type_name = "task", .file = "plan.md", .line = 1, .text = "Build the frame\nmore" };

const calendar: Calendar = .{
    .workdays = .{ true, true, true, true, true, false, false },
    .holidays = &.{monday + 14},
    .absences = &.{.{ .first = monday + 20, .last = monday + 21 }},
};

const works = [_]Work{
    .{ .item = &item, .id = "a", .start = monday, .finish = monday + 1 },
    .{ .item = &item, .id = "b", .after = &.{"a"}, .lag = .days(1) },
    .{ .item = &item, .id = "p" },
    .{ .item = &item, .id = "c", .parents = &.{"p"}, .after = &.{"b"} },
    .{ .item = &item, .id = "d", .parents = &.{"p"}, .bounds = &.{.{ .kind = .start_to_start, .target = "a" }} },
    .{ .item = &item, .id = "e", .bounds = &.{.{ .kind = .finish_to_finish, .target = "a" }} },
};

fn has(text: []const u8, part: []const u8) !void {
    if (std.mem.find(u8, text, part) == null) {
        std.debug.print("missing: {s}\n", .{part});
        return error.TestExpectedEqual;
    }
}

test "float tasks start by formulas on their links" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const entries = [_]schedule.Entry{
        .{ .work = &works[0], .mode = .fixed, .source = .written, .start = monday, .finish = monday + 1 },
        .{ .work = &works[1], .mode = .float, .source = .computed, .start = monday + 3, .finish = monday + 4, .start_minute = 600, .end_minute = 780 },
        .{ .work = &works[2], .mode = .float, .source = .computed, .start = monday, .finish = monday + 7 },
        .{ .work = &works[3], .mode = .float, .source = .computed, .start = monday + 7, .finish = monday + 7 },
        .{ .work = &works[4], .mode = .float, .source = .computed, .start = monday, .finish = monday },
        .{ .work = &works[5], .mode = .float, .source = .computed, .start = monday + 1, .finish = monday + 1 },
    };
    const bytes = try workbook.write(a, .{ .entries = &entries, .resources = &.{ .calendar = calendar } });
    const serial = monday + xlsx.epoch_serial;

    const tasks = try unzip.read(a, bytes, "xl/worksheets/sheet1.xml");
    try has(tasks, "<c r=\"B2\" t=\"inlineStr\"><is><t xml:space=\"preserve\">Build the frame</t>");
    // fixed: values
    try has(tasks, try a.print("<c r=\"E2\" s=\"1\"><v>{d}</v></c><c r=\"F2\" s=\"1\"><v>{d}</v></c>", .{ serial, serial + 1 }));
    // after a, by its link
    try has(tasks, try a.print("<c r=\"D3\"><v>2</v></c><c r=\"E3\" s=\"1\"><f>Links!$F$2</f><v>{d}</v></c>", .{serial + 3}));
    try has(tasks, "<f>IF(D3&lt;1,E3,_xlfn.WORKDAY.INTL(E3,D3-1,Weekend,Holidays))</f>");
    try has(tasks, "<f>OR(E3&lt;&gt;G3,F3&lt;&gt;H3)</f><v>0</v>");
    try has(tasks, "<c r=\"J3\" t=\"inlineStr\"><is><t xml:space=\"preserve\">10:00</t>");
    // a parent spans its parts
    try has(tasks, "<f>MIN(E5,E6)</f>");
    try has(tasks, "<f>MAX(F5,F6)</f>");
    try has(tasks, "<c r=\"E6\" s=\"1\"><f>Links!$F$4</f>");
    // finish to finish: its start is a value, its end follows its length
    try has(tasks, try a.print("<c r=\"E7\" s=\"1\"><v>{d}</v></c>", .{serial + 1}));
    try has(tasks, "<f>IF(D7&lt;1,E7,");

    const links = try unzip.read(a, bytes, "xl/worksheets/sheet2.xml");
    try has(links, "<c r=\"C2\" t=\"inlineStr\"><is><t xml:space=\"preserve\">finish to start</t>");
    try has(links, "<c r=\"D2\"><v>1</v></c><c r=\"E2\"><v>0</v></c>");
    const end_a = "Tasks!$F$2-(Tasks!$K$2&lt;&gt;&quot;&quot;)";
    try has(links, try a.print("<f>IF($D2=0,_xlfn.WORKDAY.INTL({s}+$E2,1,Weekend,Holidays),IF($E2=0,_xlfn.WORKDAY.INTL({s},1+$D2,Weekend,Holidays),MAX(" ++
        "_xlfn.WORKDAY.INTL({s},1+$D2,Weekend,Holidays),_xlfn.WORKDAY.INTL({s}+$E2,1,Weekend,Holidays))))</f><v>{d}</v>", .{ end_a, end_a, end_a, end_a, serial + 3 }));
    // after b, which ends at 13:00 on Friday: that day
    try has(links, try a.print("<f>IF($D3=0,_xlfn.WORKDAY.INTL(Tasks!$F$3-(Tasks!$K$3&lt;&gt;&quot;&quot;)+$E3,1,", .{}));
    try has(links, try a.print("<v>{d}</v></c></row><row r=\"4\">", .{serial + 4}));
    // start to start, from the day before a starts
    try has(links, try a.print("Tasks!$E$2-1+$E4,1,Weekend,Holidays)", .{}));
    try has(links, try a.print("<v>{d}</v></c></row><row r=\"5\">", .{serial}));
    try testing.expect(std.mem.find(u8, links, "r=\"F5\"") == null);

    const cal = try unzip.read(a, bytes, "xl/worksheets/sheet3.xml");
    try has(cal, "<t xml:space=\"preserve\">0000011</t>");
    try has(cal, try a.print("<c r=\"A2\" s=\"1\"><v>{d}</v></c>", .{serial + 14}));
    try has(cal, try a.print("<c r=\"A4\" s=\"1\"><v>{d}</v></c>", .{serial + 21}));
    const book = try unzip.read(a, bytes, "xl/workbook.xml");
    try has(book, "<definedName name=\"Holidays\">Calendar!$A$2:$A$4</definedName>");
    try has(book, "<definedName name=\"Weekend\">Calendar!$C$2</definedName>");
    // no people: no cost
    try testing.expect(std.mem.find(u8, book, "People") == null);
    try testing.expect(std.mem.find(u8, tasks, "Cost") == null);

    // a column a day for a short plan, the bars between the cells of Tasks
    const gantt = try unzip.read(a, bytes, "xl/worksheets/sheet4.xml");
    try has(gantt, try a.print("<c r=\"D1\" s=\"3\"><v>{d}</v></c><c r=\"E1\" s=\"3\"><v>{d}</v></c>", .{ serial, serial + 1 }));
    try has(gantt, try a.print("<c r=\"B3\" s=\"1\"><f>IF(Tasks!E3=&quot;&quot;,&quot;&quot;,Tasks!E3)</f><v>{d}</v></c>", .{serial + 3}));
    // 8 days and a week after
    try has(gantt, "<conditionalFormatting sqref=\"D2:R7\"><cfRule type=\"expression\" dxfId=\"0\" priority=\"1\"><formula>AND(D$1&gt;=$B2,D$1&lt;=$C2)</formula>");
}

test "people, cost, and earned value" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const resources: Resources = .{
        .calendar = calendar,
        .people = &.{
            .{ .handle = "ann", .name = "Ann", .calendar = calendar, .rate = 100 },
            .{ .handle = "ben", .calendar = calendar },
        },
        .currency = "EUR",
    };
    const entries = [_]schedule.Entry{
        .{ .work = &works[0], .mode = .fixed, .source = .written, .start = monday, .finish = monday + 1, .booked = &.{ .{ .handle = "ann", .hours = 16 }, .{ .handle = "ben", .hours = 4 } } },
        .{ .work = &works[1], .mode = .float, .source = .computed, .start = monday + 3, .finish = monday + 200, .booked = &.{.{ .handle = "ann", .hours = 8 }} },
    };
    const result: earned.Result = .{ .money = true, .as_of = monday + 3, .rows = &.{
        .{ .kind = .task, .id = "a", .figures = .{ .bac = 1600, .pv = 800, .ev = 400, .ac = 500 } },
        .{ .kind = .plan, .id = "plan", .figures = .{ .bac = 1600 } },
    } };
    const bytes = try workbook.write(a, .{ .entries = &entries, .resources = &resources, .earned = .{ .result = result, .baseline = "v1", .unit = "EUR" } });

    const tasks = try unzip.read(a, bytes, "xl/worksheets/sheet1.xml");
    try has(tasks, "<c r=\"L2\"><f>SUMIF(Cost!$A$2:$A$4,A2,Cost!$E$2:$E$4)</f><v>1600</v></c>");
    // a long plan: a column a week, from the Monday
    const gantt = try unzip.read(a, bytes, "xl/worksheets/sheet4.xml");
    try has(gantt, try a.print("<c r=\"D1\" s=\"3\"><v>{d}</v></c><c r=\"E1\" s=\"3\"><v>{d}</v></c>", .{ monday + xlsx.epoch_serial, monday + 7 + xlsx.epoch_serial }));
    try has(gantt, "<formula>AND(D$1+6&gt;=$B2,D$1&lt;=$C2)</formula>");

    const people = try unzip.read(a, bytes, "xl/worksheets/sheet5.xml");
    try has(people, "<t xml:space=\"preserve\">Rate (EUR an hour)</t>");
    try has(people, "<c r=\"C2\"><v>100</v></c></row><row r=\"3\"><c r=\"A3\" t=\"inlineStr\"><is><t xml:space=\"preserve\">ben</t></is></c><c r=\"B3\" t=\"inlineStr\"><is><t xml:space=\"preserve\"></t></is></c></row>");
    const cost = try unzip.read(a, bytes, "xl/worksheets/sheet6.xml");
    try has(cost, "<c r=\"D2\"><f>IFERROR(INDEX(People!$C$2:$C$3,MATCH(B2,People!$A$2:$A$3,0)),0)</f><v>100</v></c><c r=\"E2\"><f>C2*D2</f><v>1600</v></c>");
    try has(cost, "<c r=\"D3\"><f>IFERROR(INDEX(People!$C$2:$C$3,MATCH(B3,People!$A$2:$A$3,0)),0)</f><v>0</v></c>");
    try has(cost, "<c r=\"E5\" s=\"2\"><f>SUM(E2:E4)</f><v>2400</v></c>");

    const ev = try unzip.read(a, bytes, "xl/worksheets/sheet7.xml");
    try has(ev, "<c r=\"C2\"><v>1600</v></c><c r=\"D2\"><v>800</v></c><c r=\"E2\"><v>400</v></c><c r=\"F2\"><v>500</v></c>");
    try has(ev, "<c r=\"G2\"><f>E2-D2</f><v>-400</v></c><c r=\"H2\"><f>E2-F2</f><v>-100</v></c>");
    try has(ev, "<c r=\"I2\"><f>IF(D2&gt;0,E2/D2,&quot;&quot;)</f><v>0.5</v></c><c r=\"J2\"><f>IF(F2&gt;0,E2/F2,&quot;&quot;)</f><v>0.8</v></c>");
    try has(ev, "<c r=\"K2\"><f>IF(N(J2)&gt;0,C2/J2,&quot;&quot;)</f><v>2000</v></c>");
    // nothing planned or spent: no indices
    try has(ev, "<c r=\"I3\" t=\"str\"><f>IF(D3&gt;0,E3/D3,&quot;&quot;)</f><v></v></c>");
    try has(ev, try a.print("<c r=\"B6\" s=\"1\"><v>{d}</v></c>", .{monday + 3 + xlsx.epoch_serial}));
    const book = try unzip.read(a, bytes, "xl/workbook.xml");
    try has(book, "<sheet name=\"Earned value\" sheetId=\"7\" r:id=\"rId7\"/>");
}
