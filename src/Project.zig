//! A project: what its `.skein/` directory says. The files:
//!
//! - `.skein/config.toml`: the project's name and where its items are
//! - `.skein/types/<name>.toml`: one item type each
//! - `.skein/links/<name>.toml`: one link type each
//! - `.skein/profiles/<name>.toml`: one profile each
//! - `.skein/network.toml`: the recorded state of the other repositories
//!   (`network/record.zig`)

// implements: DES-002
const std = @import("std");
const Io = std.Io;

const Report = @import("Report.zig");
const planning_assign = @import("planning/assign.zig");
const planning_day = @import("planning/day.zig");
const Schema = @import("schema/Schema.zig");

/// The formats `[schedule] also` may name, besides the TOML
pub const schedule_formats = [_][]const u8{ "json", "csv", "xlsx" };
const Workflow = @import("serve/Workflow.zig");
const source_files = @import("sources.zig");
const toml = @import("toml.zig");

const Project = @This();

pub const dir_name = ".skein";
pub const config_file = dir_name ++ "/config.toml";
/// where the templates' documents are, when `[project] documents` names no other place
pub const default_documents = "docs/swe";

name: []const u8 = "",
/// what other projects know this one by, whatever short name they give it
id: ?[]const u8 = null,
/// the directory the templates' documents are written in and looked for in
documents: []const u8 = default_documents,
/// whether `[project] documents` names the place (else the default is used)
documents_given: bool = false,
/// where the templates' standards are copied and read from (`[project]
/// standards`); null when skein provides them and writes nothing (#495)
standards: ?[]const u8 = null,
sources: []const Source = &.{},
citations: []const CitationSet = &.{},
/// the other repositories its items refer to (`name:id`)
repositories: []const Repository = &.{},
/// the results files it keeps, or directories of them, from its root
results: []const []const u8 = &.{},
/// where its issues and pull requests are
forge: ?Forge = null,
/// the templates it uses, with their options
templates: []const template_use.Use = &.{},
/// how mature its documents are expected to be, at which milestone
maturity: Maturity = .{},
/// the planning repository of a project of several repositories (`[planning]
/// repository`): one of `repositories`, whose resources and calendar are
/// used when the project has none of its own
planning_repository: ?[]const u8 = null,
/// whether this project is a planning repository (`[planning] span`): its
/// schedule and views span the work of the repositories it declares
planning_span: bool = false,
/// the TaskJuggler file of the plan (`[schedule] file`), from the root:
/// its tasks are the work items, its resources the people (#473)
schedule_file: ?[]const u8 = null,
/// the formats the schedule is also written in (`[schedule] also`), besides
/// `.skein/schedule.toml`
schedule_also: []const []const u8 = &.{},
/// the minutes of a slot of the schedule (`[schedule] slot`)
schedule_slot: u16 = 60,
/// where float work with nothing else to place it starts (`[schedule] start`), in days since 1970
schedule_start: ?i32 = null,
/// the last day of the plan, where its file gives one, in days since 1970
schedule_end: ?i32 = null,
/// how the schedule picks one of alternatives (`[schedule] select`)
schedule_select: planning_assign.Select = .least_asked,
/// the seed of picks at random (`[schedule] seed`)
schedule_seed: u64 = 0,
/// the day the plan is as of (`[schedule] as_of`): logged hours before it are bookings, and what is left is booked from it on
schedule_as_of: ?i32 = null,
/// the plan's `now`, in minutes from 1970: work begun goes on from it
schedule_now: ?i64 = null,
/// the baseline earned value is reckoned against (`[schedule] baseline`, #462):
/// a scenario of the plan or a baseline's tag
schedule_baseline: ?[]const u8 = null,
schema: Schema = .{},
/// `[serve]`: how a save from `skein serve` reaches git
workflow: Workflow = .{},
/// files whose text is given in place of what is on disk: what is typed
/// in a page of `skein serve` and not saved yet
unsaved: []const Unsaved = &.{},
/// the baseline the project is read as, whose frozen forge values its plan
/// takes (planning/frozen.zig); null for the files as they are
baseline: ?[]const u8 = null,
/// the scenario of the plan read (`--scenario`, #481); null for the first
scenario: ?[]const u8 = null,

pub const Unsaved = struct { file: []const u8, text: []const u8 };

/// The text of `file` that is given, when it is
pub fn unsavedText(self: *const Project, file: []const u8) ?[]const u8 {
    for (self.unsaved) |u| if (std.mem.eql(u8, u.file, file)) return u.text;
    return null;
}

/// `[maturity]`: the maturities a document may be at, lowest first
/// (`order = ["D", "P", "B", "U", "F"]`), and the milestone the project is
/// at (`milestone = "pdr"`): a document whose front matter names an item
/// (`item = "PRD-02"`) is expected at least at that item's value of the
/// attribute the milestone names
pub const Maturity = struct {
    order: []const []const u8 = &.{},
    milestone: ?[]const u8 = null,
    /// the statuses of an item not yet decided; the items of the types that
    /// have one are the ones the gates count
    tbd: []const []const u8 = &.{ "tbd", "tbr" },
    /// `[maturity.gates.NAME]`: the numbers each milestone holds them to
    gates: []const Gate = &.{},

    pub const Gate = struct {
        milestone: []const u8,
        /// the most of them that may be undecided, in percent
        tbd: ?i64 = null,
        /// what share of them may have changed since the last baseline:
        /// less than this, in percent
        volatility: ?i64 = null,
    };

    /// The gate of the milestone the project is at; null when it has none
    pub fn gate(self: Maturity) ?Gate {
        const m = self.milestone orelse return null;
        for (self.gates) |g| if (std.mem.eql(u8, g.milestone, m)) return g;
        return null;
    }

    /// The rank of `value` in the order; null for one outside it (X, PPS)
    pub fn rank(self: Maturity, value: []const u8) ?usize {
        for (self.order, 0..) |o, i| if (std.mem.eql(u8, o, value)) return i;
        return null;
    }
};

pub const Repository = @import("network/Repository.zig");
pub const Forge = @import("forge/Forge.zig");
const ForgeMap = @import("forge/Map.zig");
pub const Template = @import("template/Template.zig");
const template_standards = @import("template/standards.zig");
const template_use = @import("template/use.zig");

/// A place whose files cite items in comments
pub const CitationSet = struct {
    /// what the citations are, for coverage: "test", "code"
    name: []const u8,
    /// from the project's root, with forward slashes; "." for all of it
    path: []const u8,
    /// the ends of the names of the files to read: ".zig", "_test.c"
    files: []const []const u8,
    /// what comes before the IDs on a line: "// spec:"
    marker: []const u8,
    /// the item types the citations may name; empty when any
    to: []const []const u8 = &.{},
    /// every item of a `to` type should be cited by the set: coverage
    /// counts the ones that are not
    expected: bool = false,
    /// which of the `to` items it is expected of, when not all
    expected_of: Schema.Profile.Expected = .{},
    /// whether its citations are reviewed, as the links of a reviewed link
    /// type are: one of an item that has changed since is suspect
    review: bool = false,
};

pub fn citationSet(self: *const Project, name: []const u8) ?*const CitationSet {
    for (self.citations) |*c| {
        if (std.mem.eql(u8, c.name, name)) return c;
    }
    return null;
}

/// A place in the repository that holds items
pub const Source = struct {
    /// from the project's root, with forward slashes
    path: []const u8,
    kind: Kind,
    /// items: the type of an item that names none
    item_type: ?[]const u8 = null,
    /// what skein's editing commands do not change: an external standard,
    /// which is imported again, not edited
    read_only: bool = false,
    /// the template whose standard it is: its files are skein's, read from
    /// the template it carries and never from the disk (#495)
    provided_by: ?[]const u8 = null,
    /// items: the attribute whose values give the order the files are
    /// rendered in, such as Doorstop's `level`
    order_by: ?[]const u8 = null,

    pub const Kind = enum {
        /// Markdown documents whose paragraphs can be items
        documents,
        /// Markdown files that are one item each
        items,
    };
};

/// What `root`'s `.skein/` declares. Everything is allocated in `arena`.
/// Mistakes go to `report`, and what could be read is still returned.
pub fn load(arena: std.mem.Allocator, io: Io, root: Io.Dir, report: *Report) std.mem.Allocator.Error!Project {
    var out: Project = .{};
    if (try readToml(arena, io, root, config_file, report)) |table| {
        try out.readConfig(.{ .report = report, .arena = arena, .file = config_file, .table = table });
    }
    // the standards of the templates it names, which skein provides
    try template_standards.provide(arena, io, root, &out, report);
    if (out.forge) |*f| if (f.formerly.len > 0) {
        f.moved = try ForgeMap.load(arena, io, root);
    };
    out.schema = .{
        .types = try loadEach(Schema.ItemType, arena, io, root, "types", out.templates, report),
        .links = try loadEach(Schema.LinkType, arena, io, root, "links", out.templates, report),
        .profiles = try loadEach(Schema.Profile, arena, io, root, "profiles", out.templates, report),
    };
    try out.schema.validate(report, dir_name);
    for (out.sources) |s| {
        const t = s.item_type orelse continue;
        if (out.schema.itemType(t) == null) try report.add(config_file, 0, 0, "sources: there is no item type '{s}'", .{t});
    }
    for (out.citations) |c| {
        for (c.to) |t| {
            if (out.schema.itemType(t) == null) try report.add(config_file, 0, 0, "citations: there is no item type '{s}'", .{t});
        }
    }
    if (out.planning_repository) |name| {
        const declared = for (out.repositories) |repo| {
            if (std.mem.eql(u8, repo.name, name)) break true;
        } else false;
        if (!declared) try report.add(config_file, 0, 0, "planning: '{s}' is no repository declared under [[repositories]]", .{name});
    }
    return out;
}

fn readConfig(self: *Project, r: Schema.Reader) Schema.Reader.Error!void {
    try r.known(&.{ "project", "sources", "citations", "repositories", "results", "forge", "template", "maturity", "schedule", "planning", "serve" });
    self.workflow = try Workflow.read(r);
    if (try r.child("planning")) |p| {
        try p.known(&.{ "repository", "span" });
        self.planning_repository = try p.string("repository");
        self.planning_span = try p.boolean("span", false);
    }
    self.templates = try template_use.readAll(r);
    self.forge = try Forge.read(r);
    if (try r.child("maturity")) |m| {
        try m.known(&.{ "order", "milestone", "tbd", "gates" });
        self.maturity = .{ .order = try m.strings("order"), .milestone = try m.string("milestone") };
        if (m.table.get("tbd") != null) self.maturity.tbd = try m.strings("tbd");
        if (try m.child("gates")) |gates| {
            var list: std.ArrayList(Maturity.Gate) = .empty;
            for (gates.table.keys()) |name| {
                const g = try gates.child(name) orelse continue;
                try g.known(&.{ "tbd", "volatility" });
                const gate: Maturity.Gate = .{ .milestone = name, .tbd = try g.integer("tbd"), .volatility = try g.integer("volatility") };
                for ([_]?i64{ gate.tbd, gate.volatility }, [_][]const u8{ "tbd", "volatility" }) |v, key| {
                    if (v) |n| if (n < 0 or n > 100) try g.complain(key, "a share in percent, 0 to 100", .{});
                }
                try list.append(r.arena, gate);
            }
            self.maturity.gates = list.items;
        }
    }
    if (try r.child("schedule")) |s| {
        try s.known(&.{ "file", "also", "slot", "start", "select", "seed", "as_of", "baseline" });
        self.schedule_baseline = try s.string("baseline");
        if (try s.string("file")) |f| {
            if (try pathOk(s, f)) self.schedule_file = f;
        }
        if (s.table.get("as_of")) |v| {
            const date = if (v == .datetime and v.datetime.time == null) v.datetime.date else null;
            if (date) |d| self.schedule_as_of = planning_day.fromCivil(d.year, d.month, d.day) else try s.complain("as_of", "a date, like 2027-03-01: the day the plan is as of", .{});
        }
        if (try s.string("select")) |text| {
            if (planning_assign.Select.parse(text)) |sel| self.schedule_select = sel else try s.complain("select", "how one of alternatives is picked: " ++ planning_assign.Select.expected, .{});
        }
        if (try s.integer("seed")) |seed| {
            if (seed >= 0) self.schedule_seed = @intCast(seed) else try s.complain("seed", "a whole number from 0: the seed of picks at random", .{});
        }
        if (try s.integer("slot")) |minutes| switch (minutes) {
            5, 10, 15, 20, 30, 60 => self.schedule_slot = @intCast(minutes),
            else => try s.complain("slot", "the minutes of a slot of the schedule: 5, 10, 15, 20, 30 or 60", .{}),
        };
        if (s.table.get("start")) |v| {
            const date = if (v == .datetime and v.datetime.time == null) v.datetime.date else null;
            if (date) |d| self.schedule_start = planning_day.fromCivil(d.year, d.month, d.day) else try s.complain("start", "a date, like 2027-03-01: where work with nothing else to place it starts", .{});
        }
        self.schedule_also = try s.strings("also");
        for (self.schedule_also) |f| {
            if (!Schema.names.contains(&schedule_formats, f)) try s.complain("also", "'{s}' is no format skein writes the schedule in: \"json\", \"csv\" or \"xlsx\"", .{f});
        }
    }
    if (try r.child("results")) |results| {
        try results.known(&.{"paths"});
        for (try results.strings("paths")) |p| {
            if (!try pathOk(results, p)) continue;
            const kept = try r.arena.alloc([]const u8, self.results.len + 1);
            @memcpy(kept[0..self.results.len], self.results);
            kept[self.results.len] = std.mem.trimEnd(u8, p, "/");
            self.results = kept;
        }
    }
    if (try r.child("project")) |project| {
        try project.known(&.{ "name", "id", "documents", "standards" });
        self.name = try project.string("name") orelse "";
        self.id = try project.string("id");
        if (try project.string("documents")) |d| {
            self.documents = std.mem.trimEnd(u8, d, "/");
            self.documents_given = true;
        }
        if (try project.string("standards")) |d| {
            if (std.Io.Dir.path.isAbsolute(d) or std.mem.find(u8, d, "..") != null or std.mem.findScalar(u8, d, '\\') != null or d.len == 0) {
                try project.complain("standards", "a path is written from the project's root, with forward slashes", .{});
            } else self.standards = std.mem.trimEnd(u8, d, "/");
        }
    }
    self.repositories = try Repository.readAll(r);
    var sources: std.ArrayList(Source) = .empty;
    for (try r.children("sources")) |s| {
        try s.known(&.{ "path", "kind", "type", "read_only", "order_by" });
        const path = try s.string("path") orelse {
            try s.complain("path", "a source needs a path", .{});
            continue;
        };
        const kind_name = try s.string("kind") orelse "documents";
        const kind = std.meta.stringToEnum(Source.Kind, kind_name) orelse {
            try s.complain("kind", "expected \"documents\" or \"items\"", .{});
            continue;
        };
        if (!try pathOk(s, path)) continue;
        try sources.append(r.arena, .{
            .path = std.mem.trimEnd(u8, path, "/"),
            .kind = kind,
            .item_type = try s.string("type"),
            .read_only = try s.boolean("read_only", false),
            .order_by = try s.string("order_by"),
        });
    }
    self.sources = sources.items;

    var citations: std.ArrayList(CitationSet) = .empty;
    for (try r.children("citations")) |c| {
        try c.known(&.{ "name", "path", "files", "marker", "to", "expected", "review" });
        const expected = try Schema.Profile.readExpected(c);
        const name = try c.string("name") orelse "";
        const path = try c.string("path") orelse "";
        const marker = try c.string("marker") orelse "";
        const files = try c.strings("files");
        if (!Schema.names.valid(name)) try c.complain("name", "citations need a name: {s}", .{Schema.names.rule});
        if (path.len == 0) try c.complain("path", "citations need a path", .{});
        if (std.mem.trim(u8, marker, " \t").len == 0) try c.complain("marker", "citations need a marker, the text that comes before the IDs", .{});
        if (files.len == 0) try c.complain("files", "citations need the ends of the names of the files to read, like [\".zig\"]", .{});
        for (citations.items) |other| {
            if (std.mem.eql(u8, other.name, name)) try c.complain("name", "'{s}' is the name of other citations too", .{name});
        }
        if (!Schema.names.valid(name) or path.len == 0 or std.mem.trim(u8, marker, " \t").len == 0 or files.len == 0) continue;
        if (!try pathOk(c, path)) continue;
        try citations.append(r.arena, .{
            .name = name,
            .path = if (std.mem.eql(u8, path, ".")) path else std.mem.trimEnd(u8, path, "/"),
            .files = files,
            .marker = marker,
            .to = try c.strings("to"),
            .expected = expected.on,
            .expected_of = expected,
            .review = try c.boolean("review", false),
        });
    }
    self.citations = citations.items;
}

/// Whether `path` stays inside the project; reports it when not
fn pathOk(r: Schema.Reader, path: []const u8) Schema.Reader.Error!bool {
    if (!std.Io.Dir.path.isAbsolute(path) and std.mem.find(u8, path, "..") == null and std.mem.findScalar(u8, path, '\\') == null) return true;
    try r.complain("path", "a path is written from the project's root, with forward slashes", .{});
    return false;
}

/// The things declared by the TOML files of `.skein/<sub>/`, and of the
/// templates used, by name: a project's own file of a name replaces a
/// template's, and two templates that declare one name are reported
fn loadEach(
    comptime T: type,
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    comptime sub: []const u8,
    templates: []const template_use.Use,
    report: *Report,
) std.mem.Allocator.Error![]const T {
    const Source_ = struct { name: []const u8, path: []const u8, text: ?[]const u8 };
    var sources: std.ArrayList(Source_) = .empty;
    // a name two templates declare: reported unless the project declares it itself
    const Clash = struct { name: []const u8, first: []const u8, second: []const u8 };
    var clashes: std.ArrayList(Clash) = .empty;
    for (templates) |use| {
        for (try Template.filesOf(arena, use.name, sub ++ "/")) |f| {
            if (!std.mem.endsWith(u8, f.path, ".toml") or std.mem.findScalar(u8, f.path[sub.len + 1 ..], '/') != null) continue;
            const name = f.path[sub.len + 1 .. f.path.len - ".toml".len];
            const path = try arena.print("template {s}: {s}", .{ use.name, f.path });
            const text = try Template.substitute(arena, f.data, use.options);
            for (sources.items) |s| {
                if (std.mem.eql(u8, s.name, name)) {
                    try clashes.append(arena, .{ .name = name, .first = s.path, .second = path });
                    break;
                }
            } else try sources.append(arena, .{ .name = name, .path = path, .text = text });
        }
    }
    const dir_path = dir_name ++ "/" ++ sub;
    if (root.openDir(io, dir_path, .{ .iterate = true })) |opened| {
        var dir = opened;
        defer dir.close(io);
        var it = dir.iterate();
        while (it.next(io) catch null) |entry| {
            if (entry.kind != .file) continue;
            if (!std.mem.endsWith(u8, entry.name, ".toml")) {
                // a misnamed declaration is not dropped silently; `.gitkeep` and the like are no declarations
                if (entry.name.len > 0 and entry.name[0] != '.') try report.warn(try arena.print("{s}/{s}", .{ dir_path, entry.name }), 0, 0, "not read: what .skein/{s}/ declares is in .toml files", .{sub});
                continue;
            }
            const file = try arena.dupe(u8, entry.name);
            const name = file[0 .. file.len - ".toml".len];
            const own: Source_ = .{ .name = name, .path = try arena.print("{s}/{s}", .{ dir_path, file }), .text = null };
            // the project's own file replaces a template's of the same name
            for (sources.items) |*s| {
                if (std.mem.eql(u8, s.name, name)) {
                    s.* = own;
                    break;
                }
            } else try sources.append(arena, own);
        }
    } else |_| {}
    for (clashes.items) |c| {
        const own = for (sources.items) |s| {
            if (std.mem.eql(u8, s.name, c.name)) break s.text == null;
        } else false;
        if (!own) try report.add(config_file, 0, 0, "template: '{s}' is declared by two templates ({s}, and {s}); declare it in .skein/{s}/ to choose", .{ c.name, c.first, c.second, sub });
    }
    // the same order everywhere
    std.mem.sort(Source_, sources.items, {}, struct {
        fn lt(_: void, a: Source_, b: Source_) bool {
            return std.mem.lessThan(u8, a.name, b.name);
        }
    }.lt);

    var out: std.ArrayList(T) = .empty;
    for (sources.items) |s| {
        if (!Schema.names.valid(s.name)) {
            try report.add(s.path, 0, 0, "the file's name is the name it declares: {s}", .{Schema.names.rule});
            continue;
        }
        const table = (if (s.text) |text| try parseToml(arena, s.path, text, report) else try readToml(arena, io, root, s.path, report)) orelse continue;
        try out.append(arena, try T.read(.{ .report = report, .arena = arena, .file = s.path, .table = table }, s.name));
    }
    return out.items;
}

fn parseToml(arena: std.mem.Allocator, path: []const u8, text: []const u8, report: *Report) std.mem.Allocator.Error!?*toml.Table {
    var diag: toml.Diagnostic = .{};
    return toml.parse(arena, text, &diag) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidToml => {
            try report.add(path, diag.line, diag.column, "{s}", .{diag.message});
            return null;
        },
    };
}

/// The root table of the TOML file at `path`; null, with the reason
/// reported, when it cannot be read
pub fn readToml(arena: std.mem.Allocator, io: Io, root: Io.Dir, path: []const u8, report: *Report) std.mem.Allocator.Error!?*toml.Table {
    const text = root.readFileAlloc(io, path, arena, .limited(1 << 24)) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {
            try report.add(path, 0, 0, "cannot read the file ({s})", .{@errorName(e)});
            return null;
        },
    };
    var diag: toml.Diagnostic = .{};
    return toml.parse(arena, text, &diag) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidToml => {
            try report.add(path, diag.line, diag.column, "{s}", .{diag.message});
            return null;
        },
    };
}

/// The nearest directory at or above `start` (a path) that has a
/// `.skein/`; null when none has
pub fn findRoot(arena: std.mem.Allocator, io: Io, start: []const u8) !?[]const u8 {
    var at: []const u8 = Io.Dir.cwd().realPathFileAlloc(io, start, arena) catch |e| switch (e) {
        // where there are no real paths (WebAssembly, in a page): the start itself, or none
        error.OperationUnsupported => {
            const candidate = try Io.Dir.path.join(arena, &.{ start, dir_name });
            if (Io.Dir.cwd().access(io, candidate, .{})) |_| return start else |_| return null;
        },
        else => return e,
    };
    while (true) {
        const candidate = try Io.Dir.path.join(arena, &.{ at, dir_name });
        if (Io.Dir.cwd().access(io, candidate, .{})) |_| return at else |_| {}
        at = Io.Dir.path.dirname(at) orelse return null;
    }
}

test {
    _ = @import("_test/project.zig");
}

/// The read-only source the file `file` (a path from the root) is in;
/// null when it is in none
pub fn readOnlySource(self: *const Project, file: []const u8) ?Source {
    const s = self.sources[source_files.holding(self, file) orelse return null];
    return if (s.read_only) s else null;
}
