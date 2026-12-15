//! Where keywords may be written: the file's top level, the project's
//! block, a task's, and so on, each with the keywords it takes and what the
//! manual says of each there (#471): scenario-specific (`s`), inherited from
//! the top level (`g`), inherited from the enclosing property (`p`).

// cspell:ignore ical icalreport nikureport onend rollupaccount rollupresource rolluptask

const std = @import("std");

const Keyword = @import("Keyword.zig");
const project = @import("project.zig");
const task = @import("task.zig");
const resource = @import("resource.zig");
const report = @import("report.zig");
const sheet = @import("sheet.zig");

pub const Name = enum {
    properties,
    project,
    scenario,
    projection,
    extend,
    extension,
    reference,
    include,
    account,
    task,
    resource,
    shift,
    allocate,
    dependency,
    booking,
    limits,
    limit,
    journalentry,
    report,
    column,
    @"export",
    icalreport,
    nikureport,
    sheetreport,
    tagfile,
    navigator,
    statussheet,
    statussheet_task,
    statussheet_status,
    timesheet,
    timesheet_task,
    timesheet_status,
};

pub const Attr = struct {
    keyword: *const Keyword,
    /// scenario-specific: `plan:effort 5d`
    scenario: bool = false,
    /// inherited from the top level
    global: bool = false,
    /// inherited from the enclosing property
    parent: bool = false,
};

/// `keyword` with the flags of `flags`, as `"sgp"`
fn a(comptime keyword: *const Keyword, comptime flags: []const u8) Attr {
    var out: Attr = .{ .keyword = keyword };
    for (flags) |f| switch (f) {
        's' => out.scenario = true,
        'g' => out.global = true,
        'p' => out.parent = true,
        else => unreachable,
    };
    return out;
}

/// The keywords of `name`; of the top level, the header, tasks, resources and
/// reports in the order tj3 lists them where one is expected (the fifth
/// reading on #457, question 10)
pub fn attrs(name: Name) []const Attr {
    return switch (name) {
        inline else => |n| comptime table(n),
    };
}

/// Built at compile time, so that each list is static, not on the stack
fn table(comptime name: Name) []const Attr {
    // zwanzig-disable-next-line stack-escape-engine -- called only at compile time: the list is static
    return switch (name) {
        .properties => &properties,
        .project => &project_attrs,
        .scenario => &.{ a(&project.active, "p"), a(&project.disabled, ""), a(&project.enabled, ""), a(&project.projection, ""), a(&project.scenario, "") },
        .projection => &.{ a(&project.sloppy_projection, ""), a(&project.strict_projection, "") },
        .extend => &.{ a(&project.date_extend, ""), a(&project.number_extend, ""), a(&project.reference_extend, ""), a(&project.richtext_extend, ""), a(&project.text_extend, "") },
        .extension => &.{ a(&project.inherit_extend, ""), a(&project.scenariospecific_extend, "") },
        .reference => &.{a(&project.label_reference, "")},
        .include => &.{ a(&project.accountprefix, ""), a(&project.reportprefix, ""), a(&project.resourceprefix, ""), a(&project.taskprefix, "") },
        .account => &.{ a(&resource.account, ""), a(&resource.aggregate, "sp"), a(&resource.credits, "s"), a(&resource.flags_account, "sp") },
        .task => &task_attrs,
        .resource => &resource_attrs,
        .shift => &.{ a(&project.leaves, "sgp"), a(&resource.replace, "sp"), a(&resource.shift, ""), a(&resource.timezone_shift, "sgp"), a(&resource.vacation_shift, "s"), a(&resource.workinghours_shift, "sgp") },
        .allocate => &.{ a(&task.alternative, ""), a(&task.limits_allocate, ""), a(&task.mandatory, ""), a(&task.persistent, ""), a(&task.select, ""), a(&task.shift_allocate, ""), a(&task.shifts_allocate, "") },
        .dependency => &.{ a(&task.gapduration, ""), a(&task.gaplength, ""), a(&task.onend, ""), a(&task.onstart, "") },
        .booking => &.{ a(&task.overtime, ""), a(&task.sloppy, "") },
        .limits => &.{ a(&task.dailymax, ""), a(&task.dailymin, ""), a(&task.maximum, ""), a(&task.minimum, ""), a(&task.monthlymax, ""), a(&task.monthlymin, ""), a(&task.weeklymax, ""), a(&task.weeklymin, "") },
        .limit => &.{ a(&task.end_limit, ""), a(&task.period_limit, ""), a(&task.resources_limit, ""), a(&task.start_limit, "") },
        .journalentry => &.{ a(&project.alert, ""), a(&project.author, ""), a(&project.details, ""), a(&project.flags_journalentry, ""), a(&project.summary, "") },
        .report => &report_attrs,
        .column => &column_attrs,
        .@"export" => &export_attrs,
        .icalreport => &.{ a(&report.end_report, "gp"), a(&report.hidejournalentry, ""), a(&report.hideresource, ""), a(&report.hidetask, ""), a(&report.novevents, ""), a(&report.period_report, ""), a(&report.rollupresource, ""), a(&report.rolluptask, ""), a(&report.scenario_ical, ""), a(&report.start_report, "gp") },
        .nikureport => &.{ a(&report.end_report, "gp"), a(&report.formats, "p"), a(&report.headline, "p"), a(&report.hideresource, ""), a(&report.hidetask, ""), a(&project.numberformat, ""), a(&report.period_report, ""), a(&report.start_report, "gp"), a(&report.timeoff, ""), a(&report.title, "p") },
        .sheetreport => &.{ a(&report.end_report, "gp"), a(&report.hideresource, ""), a(&report.hidetask, ""), a(&report.period_report, ""), a(&report.sortresources, ""), a(&report.sorttasks, ""), a(&report.start_report, "gp") },
        .tagfile => &.{ a(&report.hideresource, ""), a(&report.hidetask, ""), a(&report.rollupresource, ""), a(&report.rolluptask, "") },
        .navigator => &.{a(&report.hidereport, "")},
        .statussheet => &.{a(&sheet.task_statussheet, "")},
        .statussheet_task => &.{ a(&sheet.status_statussheet, ""), a(&sheet.task_statussheet, "") },
        .statussheet_status => &.{ a(&project.author, ""), a(&project.details, ""), a(&sheet.flags_statussheet, ""), a(&project.summary, "") },
        .timesheet => &.{ a(&sheet.newtask, ""), a(&sheet.shift_timesheet, ""), a(&sheet.status_timesheet, ""), a(&sheet.task_timesheet, "") },
        .timesheet_task => &.{ a(&sheet.end_timesheet, ""), a(&sheet.priority_timesheet, ""), a(&sheet.remaining, ""), a(&sheet.status_timesheet, ""), a(&sheet.work, "") },
        .timesheet_status => &.{ a(&project.details, ""), a(&sheet.flags_timesheet, ""), a(&project.summary, "") },
    };
}

/// The keyword of `name` written `word`
pub fn find(name: Name, word: []const u8) ?Attr {
    for (attrs(name)) |at| if (std.mem.eql(u8, at.keyword.word, word)) return at;
    return null;
}

const properties = [_]Attr{
    a(&resource.account, ""),   a(&project.auxdir, ""),             a(&project.copyright, ""),        a(&project.balance, ""),
    a(&project.flags, ""),      a(&project.include_properties, ""), a(&project.leaves, "sgp"),        a(&project.limits, ""),
    a(&project.macro, ""),      a(&project.navigator, ""),          a(&project.projectid, ""),        a(&project.projectids, ""),
    a(&project.rate, ""),       a(&report.icalreport, ""),          a(&report.nikureport, ""),        a(&report.accountreport, ""),
    a(&report.export_, ""),     a(&report.resourcereport, ""),      a(&report.taskreport, ""),        a(&report.textreport, ""),
    a(&report.tracereport, ""), a(&report.tagfile, ""),             a(&report.statussheetreport, ""), a(&report.timesheetreport, ""),
    a(&resource.resource, ""),  a(&resource.shift, ""),             a(&sheet.statussheet, ""),        a(&project.supplement, ""),
    a(&task.task, ""),          a(&sheet.timesheet, ""),            a(&project.vacation, ""),
};

const project_attrs = [_]Attr{
    a(&project.alertlevels, ""),       a(&project.currencyformat, ""),   a(&project.currency, ""),         a(&project.dailyworkinghours, ""),
    a(&project.extend, ""),            a(&project.include_project, ""),  a(&project.journalentry, ""),     a(&project.now, ""),
    a(&project.markdate, ""),          a(&project.numberformat, ""),     a(&project.outputdir, ""),        a(&project.scenario, ""),
    a(&project.shorttimeformat, ""),   a(&project.timeformat, ""),       a(&project.timezone, ""),         a(&project.timingresolution, ""),
    a(&project.trackingscenario, ""),  a(&project.weekstartsmonday, ""), a(&project.weekstartssunday, ""), a(&project.workinghours, ""),
    a(&project.yearlyworkingdays, ""),
};

const task_attrs = [_]Attr{
    a(&task.adopt, ""),             a(&project.journalentry, ""), a(&task.note_task, ""),     a(&task.purge, ""),
    a(&task.supplement_task, ""),   a(&task.task, ""),            a(&task.account_task, ""),  a(&task.allocate, "sp"),
    a(&task.booking_task, "s"),     a(&task.charge, "s"),         a(&task.chargeset, "sp"),   a(&task.complete, "s"),
    a(&task.depends, "sp"),         a(&task.duration_task, "s"),  a(&task.effort, "s"),       a(&task.effortdone, "s"),
    a(&task.effortleft, "s"),       a(&task.end, "s"),            a(&task.endcredit, "s"),    a(&task.flags_task, "sp"),
    a(&task.fail, "s"),             a(&task.length, "s"),         a(&task.limits_task, "s"),  a(&task.maxend, "sp"),
    a(&task.maxstart, "s"),         a(&task.milestone, "s"),      a(&task.minend, "s"),       a(&task.minstart, "sp"),
    a(&task.startcredit, "s"),      a(&task.period_task, "s"),    a(&task.precedes, "sp"),    a(&task.priority, "sgp"),
    a(&task.projectid_task, "sgp"), a(&task.responsible, "sp"),   a(&task.scheduled, "sp"),   a(&task.scheduling, "s"),
    a(&task.schedulingmode, "s"),   a(&task.shift_task, "sp"),    a(&task.shifts_task, "sp"), a(&task.start, "s"),
    a(&task.warn, "s"),
};

const resource_attrs = [_]Attr{
    a(&resource.email, ""),              a(&project.journalentry, ""),      a(&task.purge, ""),                        a(&resource.resource, ""),
    a(&task.chargeset, "sp"),            a(&resource.efficiency, "sp"),     a(&resource.flags_resource, "sp"),         a(&resource.booking_resource, "s"),
    a(&task.fail, "s"),                  a(&resource.leaveallowance, "s"),  a(&project.leaves, "sgp"),                 a(&resource.limits_resource, "sgp"),
    a(&resource.managers, "sp"),         a(&resource.rate_resource, "sgp"), a(&resource.shift_resource, "sp"),         a(&resource.shifts_resource, "sp"),
    a(&resource.vacation_resource, "s"), a(&task.warn, "s"),                a(&resource.workinghours_resource, "sgp"), a(&resource.supplement_resource, ""),
};

const report_attrs = [_]Attr{
    a(&report.accountroot, "p"),   a(&report.auxdir_report, "gp"),   a(&project.balance, ""),           a(&report.caption, "p"),
    a(&report.center, "p"),        a(&report.columns, "p"),          a(&project.currencyformat, ""),    a(&report.end_report, "gp"),
    a(&report.epilog, "p"),        a(&report.flags_report, "p"),     a(&report.footer, "p"),            a(&report.formats, "p"),
    a(&report.header, "p"),        a(&report.headline, "p"),         a(&report.hidejournalentry, ""),   a(&report.hideaccount, ""),
    a(&report.hideresource, ""),   a(&report.hidetask, ""),          a(&report.height, ""),             a(&report.journalattributes, ""),
    a(&report.journalmode, ""),    a(&report.left, "p"),             a(&report.loadunit, ""),           a(&project.numberformat, ""),
    a(&report.opennodes, ""),      a(&report.period_report, ""),     a(&report.prolog, "p"),            a(&task.purge, ""),
    a(&report.rawhtmlhead, ""),    a(&report.accountreport, ""),     a(&report.export_, ""),            a(&report.resourcereport, ""),
    a(&report.taskreport, ""),     a(&report.textreport, ""),        a(&report.tracereport, ""),        a(&report.right, "p"),
    a(&report.rollupaccount, ""),  a(&report.rollupresource, ""),    a(&report.rolluptask, ""),         a(&report.scenarios, "p"),
    a(&report.selfcontained, "p"), a(&report.sortaccounts, ""),      a(&report.sortjournalentries, ""), a(&report.sortresources, ""),
    a(&report.sorttasks, ""),      a(&report.start_report, "gp"),    a(&report.resourceroot, "p"),      a(&report.taskroot, "p"),
    a(&report.timeformat, ""),     a(&report.timezone_report, "gp"), a(&report.title, "p"),             a(&report.width, "p"),
};

const column_attrs = [_]Attr{
    a(&report.cellcolor, ""),    a(&report.celltext, ""),     a(&report.end_column, ""),   a(&report.fontcolor, ""),
    a(&report.halign, ""),       a(&report.listitem, ""),     a(&report.listtype, ""),     a(&report.period_column, ""),
    a(&report.scale, ""),        a(&report.start_column, ""), a(&report.timeformat1, ""),  a(&report.timeformat2, ""),
    a(&report.title_column, ""), a(&report.tooltip, ""),      a(&report.width_column, ""),
};

const export_attrs = [_]Attr{
    a(&report.accountreport, ""),   a(&report.definitions, ""),  a(&report.end_report, "gp"),       a(&report.export_, ""),
    a(&report.formats_export, ""),  a(&report.hideresource, ""), a(&report.hidetask, ""),           a(&report.loadunit, ""),
    a(&report.period_report, ""),   a(&task.purge, ""),          a(&report.resourceattributes, ""), a(&report.resourcereport, ""),
    a(&report.rollupresource, ""),  a(&report.rolluptask, ""),   a(&report.scenarios_export, ""),   a(&report.start_report, "gp"),
    a(&report.taskattributes, ""),  a(&report.taskreport, ""),   a(&report.taskroot_export, ""),    a(&report.textreport, ""),
    a(&report.timezone_export, ""), a(&report.tracereport, ""),
};
