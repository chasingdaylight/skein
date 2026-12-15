//! The command line: which command the arguments ask for. The help text is
//! in cli/usage.zig, what each command takes in cli/options.zig, and the
//! parser in cli/parse.zig.

// implements: DES-001
const options = @import("cli/options.zig");

pub const usage = @import("cli/usage.zig").text;
pub const helpOf = @import("cli/help.zig").of;
pub const parse = @import("cli/parse.zig").parse;

pub const Command = options.Command;
pub const Common = options.Common;
pub const Shell = options.Shell;
pub const TemplateCommand = options.TemplateCommand;
pub const Init = options.Init;
pub const Check = options.Check;
pub const Pin = options.Pin;
pub const Trace = options.Trace;
pub const Coverage = options.Coverage;
pub const Load = options.Load;
pub const GitlabRequirements = options.GitlabRequirements;
pub const Schedule = options.Schedule;
pub const Migrate = options.Migrate;
pub const OverlayCommand = options.OverlayCommand;
pub const Apply = options.Apply;
pub const Journal = options.Journal;
pub const Mirror = options.Mirror;
pub const Sync = options.Sync;
pub const Publish = options.Publish;
pub const RewriteRefs = options.RewriteRefs;
pub const TimeSpent = options.TimeSpent;
pub const Agents = options.Agents;
pub const Diff = options.Diff;
pub const Examples = options.Examples;
pub const Export = options.Export;
pub const Baseline = options.Baseline;
pub const Link = options.Link;
pub const New = options.New;
pub const Move = options.Move;
pub const Render = options.Render;
pub const Serve = options.Serve;
pub const Api = options.Api;
pub const Import = options.Import;
pub const Review = options.Review;
pub const Approve = options.Approve;
pub const Result = options.Result;

test {
    _ = @import("_test/cli.zig");
    _ = @import("cli/help.zig");
}
