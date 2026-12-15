//! The workbook's `Earned value` (#462, #463): the budget, planned value,
//! earned value and actual cost of each task and sum as values, and what
//! follows from them as formulas, so that a figure changed in the sheet
//! changes the variances, the indices and the forecasts.

const std = @import("std");

const earned = @import("earned.zig");
const xlsx = @import("../output/xlsx.zig");

const Cell = xlsx.Cell;

pub fn sheet(a: std.mem.Allocator, result: earned.Result, baseline: []const u8, unit: []const u8) !xlsx.Sheet {
    var rows: std.ArrayList([]const Cell) = .empty;
    try rows.append(a, try xlsx.headings(a, &.{ "ID", "Kind", "BAC", "PV", "EV", "AC", "SV", "CV", "SPI", "CPI", "EAC", "ETC", "VAC" }));
    for (result.rows) |row| {
        const r = rows.items.len + 1;
        const f = row.figures;
        const cells = try a.alloc(Cell, 13);
        cells[0] = .{ .value = .{ .text = row.id } };
        cells[1] = .{ .value = .{ .text = @tagName(row.kind) } };
        for (cells[2..6], [_]f64{ f.bac, f.pv, f.ev, f.ac }) |*c, v| c.* = .{ .value = .{ .number = v } };
        const formulas = [_][]const u8{
            "E{0d}-D{0d}",
            "E{0d}-F{0d}",
            "IF(D{0d}>0,E{0d}/D{0d},\"\")",
            "IF(F{0d}>0,E{0d}/F{0d},\"\")",
            "IF(N(J{0d})>0,C{0d}/J{0d},\"\")",
            "IF(K{0d}=\"\",\"\",K{0d}-F{0d})",
            "IF(K{0d}=\"\",\"\",C{0d}-K{0d})",
        };
        const values = [_]?f64{ f.sv(), f.cv(), f.spi(), f.cpi(), f.eac(), f.etc(), f.vac() };
        inline for (formulas, values, 6..) |fmt, v, i| cells[i] = .{
            .value = if (v) |x| .{ .number = x } else .{ .text = "" },
            .formula = try a.print(fmt, .{r}),
        };
        try rows.append(a, cells);
    }
    try rows.append(a, &.{});
    try rows.append(a, try pair(a, "Baseline", .{ .text = baseline }));
    try rows.append(a, try pair(a, "As of", .{ .date = result.as_of }));
    try rows.append(a, try pair(a, "In", .{ .text = unit }));
    return .{ .name = "Earned value", .rows = rows.items, .widths = &.{ 16, 12, 10, 10, 10, 10, 10, 10, 8, 8, 10, 10, 10 } };
}

fn pair(a: std.mem.Allocator, name: []const u8, value: xlsx.Value) ![]const Cell {
    return a.dupe(Cell, &.{ .{ .value = .{ .text = name }, .style = .bold }, .{ .value = value } });
}
