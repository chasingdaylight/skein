//! A TaskJuggler file read whole (#471): parsed as tj3 parses it, its plan
//! built, and what the plan means to Skein, with every error and warning.

const std = @import("std");

const Message = @import("Message.zig");
const Model = @import("Model.zig");
const Parser = @import("grammar/Parser.zig");
const Plan = @import("model/Plan.zig");
const build = @import("model/build.zig");
const read = @import("read.zig");

pub const Loaded = struct {
    model: Model,
    /// the plan's scenarios, the first the top one
    scenarios: []const Plan.Scenario,
    messages: []const Message,
    /// whether a message is an error: tj3 would not schedule the plan
    failed: bool,
};

pub fn load(arena: std.mem.Allocator, file: []const u8, text: []const u8, options: Parser.Options, how: read.How) Parser.Error!Loaded {
    const parsed = try Parser.parse(arena, file, text, options);
    const plan = try build.build(arena, parsed);
    var failed = false;
    for (plan.messages.items) |m| if (m.severity == .@"error") {
        failed = true;
    };
    const model = try read.read(arena, plan, how);
    const messages = try std.mem.concat(arena, Message, &.{ plan.messages.items, model.messages });
    return .{ .model = model, .scenarios = plan.scenarios.items, .messages = messages, .failed = failed };
}
