//! The default slot of a plan in its `timezone` (#457, answer B): an hour,
//! or 30 or 15 minutes in a zone whose offset from UTC is off the hour, so
//! that its hours fall on the edges of TaskJuggler's slots. Never the
//! host's zone.
//!
//! The zones off the hour are those of the IANA time zone database whose
//! standard offset is not a whole number of hours, with their former names,
//! as known in 2026; kept by hand, as the list seldom changes.

// cspell:ignore Eucla Kolkata Yancowinna
const std = @import("std");

/// Zones whose offset is half an hour off the hour
const half = [_][]const u8{
    "America/St_Johns",    "Asia/Calcutta",         "Asia/Colombo",     "Asia/Kabul",
    "Asia/Kolkata",        "Asia/Rangoon",          "Asia/Tehran",      "Asia/Yangon",
    "Australia/Adelaide",  "Australia/Broken_Hill", "Australia/Darwin", "Australia/LHI",
    "Australia/Lord_Howe", "Australia/North",       "Australia/South",  "Australia/Yancowinna",
    "Canada/Newfoundland", "Indian/Cocos",          "Iran",             "Pacific/Marquesas",
};

/// Zones whose offset is a quarter of an hour off the hour
const quarter = [_][]const u8{ "Asia/Kathmandu", "Asia/Katmandu", "Australia/Eucla", "NZ-CHAT", "Pacific/Chatham" };

/// The largest slot, in minutes, whose edges the hours of `zone` fall on
pub fn largestSlot(zone: ?[]const u8) u16 {
    const z = zone orelse return 60;
    for (quarter) |q| if (std.mem.eql(u8, q, z)) return 15;
    for (half) |h| if (std.mem.eql(u8, h, z)) return 30;
    return 60;
}
