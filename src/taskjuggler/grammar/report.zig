//! The keywords of reports, their columns, and exports, from the syntax
//! TaskJuggler's manual gives each (#471)

// cspell:ignore columnid ical icalreport mspxml niku nikureport projecids rollupaccount rollupresource rolluptask

const Keyword = @import("Keyword.zig");
const P = @import("Part.zig");
const project = @import("project.zig");

const id = P.id;
const string = P.string;
const optional = P.optional;
const list = P.list;
const block = P.block;
const word = P.word;
const date = P.date;

const interval2: P.Part = .{ .interval = .end_required };
const text: P.Part = string("text");

fn report(comptime w: []const u8) Keyword {
    return .{ .word = w, .parts = project.header ++ &[_]P.Part{block(.report)} };
}
pub const accountreport = report("accountreport");
pub const resourcereport = report("resourcereport");
pub const taskreport = report("taskreport");
pub const textreport = report("textreport");
pub const tracereport = report("tracereport");
pub const export_: Keyword = .{ .word = "export", .parts = project.header ++ &[_]P.Part{block(.@"export")} };
pub const icalreport: Keyword = .{ .word = "icalreport", .parts = project.header ++ &[_]P.Part{block(.icalreport)} };
pub const nikureport: Keyword = .{ .word = "nikureport", .parts = project.header ++ &[_]P.Part{P.required(.nikureport)} };
pub const statussheetreport: Keyword = .{ .word = "statussheetreport", .parts = project.header ++ &[_]P.Part{block(.sheetreport)} };
pub const timesheetreport: Keyword = .{ .word = "timesheetreport", .parts = project.header ++ &[_]P.Part{block(.sheetreport)} };
pub const tagfile: Keyword = .{ .word = "tagfile", .parts = project.header ++ &[_]P.Part{block(.tagfile)} };

fn strings(comptime w: []const u8) Keyword {
    // zwanzig-disable-next-line stack-escape-engine -- called only at compile time: the list is static
    return .{ .word = w, .parts = &.{string("STRING")} };
}
fn expression(comptime w: []const u8) Keyword {
    return .{ .word = w, .list = true, .parts = &.{.expression} };
}
/// `*`, `-`, or a list of these words
fn selection(comptime w: []const u8, comptime words: []const []const u8) Keyword {
    // zwanzig-disable-next-line stack-escape-engine -- called only at compile time: the list is static
    return .{ .word = w, .parts = &.{.{ .choice = &.{ &.{.{ .literal = "*" }}, &.{.{ .literal = "-" }}, &.{P.set(&.{word(words)})} } }} };
}

pub const accountroot: Keyword = .{ .word = "accountroot", .parts = &.{.{ .absolute_id = "ID" }} };
pub const auxdir_report: Keyword = .{ .word = "auxdir", .id = "auxdir.report", .parts = &.{string("STRING")} };
pub const caption = strings("caption");
pub const center = strings("center");
pub const columns: Keyword = .{ .word = "columns", .list = true, .parts = &.{list(&.{ id("columnid"), block(.column) })} };
pub const end_report: Keyword = .{ .word = "end", .id = "end.report", .parts = &.{date} };
pub const epilog = strings("epilog");
pub const flags_report: Keyword = .{ .word = "flags", .id = "flags.report", .list = true, .parts = &.{P.set(&.{id("ID")})} };
pub const footer = strings("footer");
pub const formats: Keyword = .{ .word = "formats", .list = true, .parts = &.{list(&.{word(&.{ "csv", "html", "niku" })})} };
pub const header = strings("header");
pub const headline = strings("headline");
pub const height: Keyword = .{ .word = "height", .parts = &.{.{ .integer = "INTEGER" }} };
pub const hideaccount = expression("hideaccount");
pub const hidejournalentry: Keyword = .{ .word = "hidejournalentry", .parts = &.{.flag_expression} };
pub const hidereport = expression("hidereport");
pub const hideresource = expression("hideresource");
pub const hidetask = expression("hidetask");
pub const journalattributes = selection("journalattributes", &.{ "alert", "author", "date", "details", "flags", "headline", "property", "propertyid", "summary", "timesheet" });
pub const journalmode: Keyword = .{ .word = "journalmode", .parts = &.{word(&.{ "journal", "journal_sub", "status_dep", "status_down", "status_up", "alerts_dep", "alerts_down" })} };
pub const left = strings("left");
pub const loadunit: Keyword = .{ .word = "loadunit", .parts = &.{word(&.{ "days", "hours", "longauto", "minutes", "months", "quarters", "shortauto", "weeks", "years" })} };
/// a task, and a resource after a colon written apart; a lone `-` is none
pub const opennodes: Keyword = .{ .word = "opennodes", .parts = &.{.{ .choice = &.{ &.{.{ .literal = "-" }}, &.{P.set(&.{ .{ .absolute_id = "task" }, optional(&.{ .{ .literal = ":" }, id("resource") }) })} } }} };
pub const period_report: Keyword = .{ .word = "period", .id = "period.report", .parts = &.{interval2} };
pub const prolog = strings("prolog");
pub const rawhtmlhead = strings("rawhtmlhead");
pub const resourceroot: Keyword = .{ .word = "resourceroot", .parts = &.{id("resource")} };
pub const right = strings("right");
pub const rollupaccount = expression("rollupaccount");
pub const rollupresource = expression("rollupresource");
pub const rolluptask = expression("rolluptask");
pub const scenarios: Keyword = .{ .word = "scenarios", .list = true, .parts = &.{P.set(&.{id("ID")})} };
pub const selfcontained: Keyword = .{ .word = "selfcontained", .parts = &.{word(&.{ "yes", "no" })} };
pub const sortaccounts: Keyword = .{ .word = "sortaccounts", .parts = &.{list(&.{.{ .absolute_id = "criteria" }})} };
pub const sortjournalentries: Keyword = .{ .word = "sortjournalentries", .parts = &.{list(&.{.{ .absolute_id = "ABSOLUTE_ID" }})} };
pub const sortresources: Keyword = .{ .word = "sortresources", .parts = &.{list(&.{.{ .absolute_id = "criteria" }})} };
pub const sorttasks: Keyword = .{ .word = "sorttasks", .parts = &.{list(&.{.{ .absolute_id = "criteria" }})} };
pub const start_report: Keyword = .{ .word = "start", .id = "start.report", .parts = &.{date} };
pub const taskroot: Keyword = .{ .word = "taskroot", .parts = &.{.{ .absolute_id = "task" }} };
pub const timeformat = strings("timeformat");
pub const timezone_report: Keyword = .{ .word = "timezone", .id = "timezone.report", .parts = &.{string("STRING")} };
pub const title = strings("title");
pub const width: Keyword = .{ .word = "width", .parts = &.{.{ .integer = "INTEGER" }} };

// in a column
fn colored(comptime w: []const u8, comptime last: P.Part) Keyword {
    // zwanzig-disable-next-line stack-escape-engine -- called only at compile time: the list is static
    return .{ .word = w, .id = w ++ ".column", .list = true, .parts = &.{ .expression, last } };
}
pub const cellcolor = colored("cellcolor", string("color"));
pub const celltext = colored("celltext", text);
pub const fontcolor = colored("fontcolor", string("color"));
pub const halign = colored("halign", word(&.{ "center", "left", "right" }));
pub const tooltip = colored("tooltip", text);
pub const end_column: Keyword = .{ .word = "end", .id = "end.column", .parts = &.{date} };
pub const listitem: Keyword = .{ .word = "listitem", .id = "listitem.column", .parts = &.{string("STRING")} };
pub const listtype: Keyword = .{ .word = "listtype", .id = "listtype.column", .parts = &.{word(&.{ "bullets", "comma", "numbered" })} };
pub const period_column: Keyword = .{ .word = "period", .id = "period.column", .parts = &.{interval2} };
pub const scale: Keyword = .{ .word = "scale", .id = "scale.column", .parts = &.{word(&.{ "hour", "day", "week", "month", "quarter", "year" })} };
pub const start_column: Keyword = .{ .word = "start", .id = "start.column", .parts = &.{date} };
pub const timeformat1: Keyword = .{ .word = "timeformat1", .parts = &.{string("format")} };
pub const timeformat2: Keyword = .{ .word = "timeformat2", .parts = &.{string("format")} };
pub const title_column: Keyword = .{ .word = "title", .id = "title.column", .parts = &.{text} };
pub const width_column: Keyword = .{ .word = "width", .id = "width.column", .parts = &.{.{ .number = "width" }} };

// in an export, a calendar or a Niku report
pub const definitions = selection("definitions", &.{ "flags", "project", "projecids", "tasks", "resources" });
pub const formats_export: Keyword = .{ .word = "formats", .id = "formats.export", .parts = &.{list(&.{word(&.{ "tjp", "mspxml" })})} };
pub const resourceattributes = selection("resourceattributes", &.{ "booking", "leaves", "workinghours" });
pub const scenarios_export: Keyword = .{ .word = "scenarios", .id = "scenarios.export", .parts = &.{P.set(&.{id("ID")})} };
pub const taskattributes = selection("taskattributes", &.{ "booking", "complete", "depends", "flags", "maxend", "maxstart", "minend", "minstart", "note", "priority", "responsible" });
pub const taskroot_export: Keyword = .{ .word = "taskroot", .id = "taskroot.export", .parts = &.{.{ .absolute_id = "task" }} };
pub const timezone_export: Keyword = .{ .word = "timezone", .id = "timezone.export", .parts = &.{string("STRING")} };
pub const novevents: Keyword = .{ .word = "novevents" };
pub const scenario_ical: Keyword = .{ .word = "scenario", .id = "scenario.ical", .parts = &.{id("scenario")} };
pub const timeoff: Keyword = .{ .word = "timeoff", .id = "timeoff.nikureport", .parts = &.{ string("ID"), string("Name") } };
