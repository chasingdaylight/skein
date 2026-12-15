//! What a forge's API gives for a request: the thing, nothing, or why it failed.

/// `T` found, nothing there, or the request failed with a message
pub fn Found(comptime T: type) type {
    return union(enum) { found: T, missing, failed: []const u8 };
}
