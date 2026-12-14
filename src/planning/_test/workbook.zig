//! The plan's workbook (#463): float tasks start by formulas on their
//! links, parents span their parts, other dates are values, and the
//! calendar is named for the formulas.

// req: export.xlsx
const std = @import("std");
const testing = std.testing;

const Calendar = @import("../Calendar.zig");
const Item = @import("../../graph/Item.zig");
const Work = @import("../Work.zig");
const day = @import("../day.zig");
const schedule = @import("../schedule.zig");
const unzip = @import("../../output/_test/unzip.zig");
const workbook = @import("../workbook.zig");
const xlsx = @import("../../output/xlsx.zig");

const monday = day.parse("2027-03-01").?;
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
    const bytes = try workbook.write(a, &entries, &calendar);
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
}
