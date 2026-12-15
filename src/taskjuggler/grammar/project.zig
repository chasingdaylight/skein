//! The keywords of the project header and of the file's top level, from
//! the syntax TaskJuggler's manual gives each (#471)

const Keyword = @import("Keyword.zig");
const P = @import("Part.zig");

const id = P.id;
const string = P.string;
const optional = P.optional;
const list = P.list;
const block = P.block;
const word = P.word;
const date = P.date;

/// `[<id>] <name>`: the ID is left out when a string comes first
pub const header: []const P.Part = &.{ optional(&.{id("id")}), string("name") };

const weekdays: P.Part = word(&.{ "mon", "tue", "wed", "thu", "fri", "sat", "sun" });
const leave_kinds: P.Part = word(&.{ "project", "annual", "special", "sick", "unpaid", "holiday", "unemployed" });
const number_format: []const P.Part = &.{ string("negativeprefix"), string("negativesuffix"), string("thousandsep"), string("fractionsep"), .{ .integer = "fractiondigits" } };

pub const project: Keyword = .{ .word = "project", .parts = header ++ &[_]P.Part{ optional(&.{string("version")}), .{ .interval = .end_required }, block(.project) } };

// in the project header
pub const alertlevels: Keyword = .{ .word = "alertlevels", .parts = &.{P.set(&.{ id("ID"), string("color name"), string("color") })} };
pub const currency: Keyword = .{ .word = "currency", .parts = &.{string("symbol")} };
pub const currencyformat: Keyword = .{ .word = "currencyformat", .parts = number_format };
pub const dailyworkinghours: Keyword = .{ .word = "dailyworkinghours", .parts = &.{.{ .number = "hours" }} };
pub const extend: Keyword = .{ .word = "extend", .parts = &.{ word(&.{ "task", "resource" }), block(.extend) } };
pub const include_project: Keyword = .{ .word = "include", .id = "include.project", .parts = &.{string("filename")} };
pub const markdate: Keyword = .{ .word = "markdate", .parts = &.{date} };
pub const now: Keyword = .{ .word = "now", .parts = &.{date} };
pub const numberformat: Keyword = .{ .word = "numberformat", .parts = number_format };
pub const outputdir: Keyword = .{ .word = "outputdir", .parts = &.{string("directory")} };
pub const scenario: Keyword = .{ .word = "scenario", .parts = &.{ id("id"), string("name"), block(.scenario) } };
pub const shorttimeformat: Keyword = .{ .word = "shorttimeformat", .parts = &.{string("format")} };
pub const timeformat: Keyword = .{ .word = "timeformat", .parts = &.{string("format")} };
pub const timezone: Keyword = .{ .word = "timezone", .parts = &.{string("zone")} };
pub const timingresolution: Keyword = .{ .word = "timingresolution", .parts = &.{ .{ .integer = "INTEGER" }, word(&.{"min"}) } };
pub const trackingscenario: Keyword = .{ .word = "trackingscenario", .parts = &.{id("scenario")} };
pub const weekstartsmonday: Keyword = .{ .word = "weekstartsmonday" };
pub const weekstartssunday: Keyword = .{ .word = "weekstartssunday" };
/// each sets the days it names, so the values given add up
pub const workinghours: Keyword = .{ .word = "workinghours", .list = true, .parts = &.{
    list(&.{ weekdays, optional(&.{ .{ .literal = "-" }, weekdays }) }),
    .{ .choice = &.{ &.{word(&.{"off"})}, &.{list(&.{ .{ .time = "TIME" }, .{ .literal = "-" }, .{ .time = "TIME" } })} } },
} };
pub const yearlyworkingdays: Keyword = .{ .word = "yearlyworkingdays", .parts = &.{.{ .number = "days" }} };

// scenarios
pub const active: Keyword = .{ .word = "active", .parts = &.{word(&.{ "yes", "no" })} };
pub const disabled: Keyword = .{ .word = "disabled", .support = .deprecated };
pub const enabled: Keyword = .{ .word = "enabled", .support = .deprecated };
pub const projection: Keyword = .{ .word = "projection", .support = .deprecated, .parts = &.{block(.projection)} };
pub const sloppy_projection: Keyword = .{ .word = "sloppy", .id = "sloppy.projection", .support = .deprecated };
pub const strict_projection: Keyword = .{ .word = "strict", .id = "strict.projection", .support = .deprecated };

// attributes of a user's own, `extend task { text ... }`; their values in Parser.zig
fn extension(comptime w: []const u8) Keyword {
    // zwanzig-disable-next-line stack-escape-engine -- called only at compile time: the list is static
    return .{ .word = w, .id = w ++ ".extend", .parts = &.{ id("id"), string("name"), block(.extension) } };
}
pub const date_extend = extension("date");
pub const number_extend = extension("number");
pub const reference_extend = extension("reference");
pub const richtext_extend = extension("richtext");
pub const text_extend = extension("text");
pub const inherit_extend: Keyword = .{ .word = "inherit", .id = "inherit.extend" };
pub const scenariospecific_extend: Keyword = .{ .word = "scenariospecific", .id = "scenariospecific.extend" };
/// in the block after a `reference` attribute's URL
pub const label_reference: Keyword = .{ .word = "label", .id = "label.reference", .parts = &.{string("label")} };

// the file's top level
pub const auxdir: Keyword = .{ .word = "auxdir", .parts = &.{string("STRING")} };
pub const balance: Keyword = .{ .word = "balance", .parts = &.{.{ .choice = &.{ &.{.{ .literal = "-" }}, &.{ id("cost account"), id("revenue account") } } }} };
pub const copyright: Keyword = .{ .word = "copyright", .parts = &.{string("STRING")} };
pub const flags: Keyword = .{ .word = "flags", .parts = &.{P.set(&.{id("ID")})} };
pub const include_properties: Keyword = .{ .word = "include", .id = "include.properties", .parts = &.{ string("filename"), block(.include) } };
pub const include_macro: Keyword = .{ .word = "include", .id = "include.macro", .parts = &.{string("filename")} };
pub const leaves: Keyword = .{ .word = "leaves", .list = true, .parts = &.{list(&.{ leave_kinds, optional(&.{string("name")}), .{ .interval = .end_optional } })} };
pub const limits: Keyword = .{ .word = "limits", .parts = &.{block(.limits)} };
pub const macro: Keyword = .{ .word = "macro", .parts = &.{ id("ID"), .macro_body } };
pub const navigator: Keyword = .{ .word = "navigator", .parts = &.{ id("ID"), block(.navigator) } };
pub const projectid: Keyword = .{ .word = "projectid", .parts = &.{id("ID")} };
pub const projectids: Keyword = .{ .word = "projectids", .parts = &.{list(&.{id("ID")})} };
pub const rate: Keyword = .{ .word = "rate", .parts = &.{.{ .number = "rate" }} };
pub const supplement: Keyword = .{ .word = "supplement", .parts = &.{.{ .choice = &.{
    &.{ word(&.{"account"}), id("account ID"), block(.account) },
    &.{ word(&.{"report"}), .{ .absolute_id = "report ID" }, block(.report) },
    &.{ word(&.{"resource"}), id("resource ID"), block(.resource) },
    &.{ word(&.{"task"}), .{ .absolute_id = "task ID" }, block(.task) },
} }} };
pub const vacation: Keyword = .{ .word = "vacation", .parts = &.{ string("name"), P.set(&.{.{ .interval = .end_optional }}) } };

// in an include's block
pub const accountprefix: Keyword = .{ .word = "accountprefix", .parts = &.{.{ .absolute_id = "account ID" }} };
pub const reportprefix: Keyword = .{ .word = "reportprefix", .parts = &.{.{ .absolute_id = "report ID" }} };
pub const resourceprefix: Keyword = .{ .word = "resourceprefix", .parts = &.{.{ .absolute_id = "resource ID" }} };
pub const taskprefix: Keyword = .{ .word = "taskprefix", .parts = &.{.{ .absolute_id = "task ID" }} };

// the journal
pub const journalentry: Keyword = .{ .word = "journalentry", .parts = &.{ date, string("headline"), block(.journalentry) } };
pub const alert: Keyword = .{ .word = "alert", .parts = &.{id("alert level")} };
pub const author: Keyword = .{ .word = "author", .parts = &.{id("resource")} };
pub const details: Keyword = .{ .word = "details", .parts = &.{string("text")} };
pub const summary: Keyword = .{ .word = "summary", .parts = &.{string("text")} };
pub const flags_journalentry: Keyword = .{ .word = "flags", .id = "flags.journalentry", .parts = &.{P.set(&.{id("ID")})} };
