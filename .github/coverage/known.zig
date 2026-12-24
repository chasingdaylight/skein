//! A file of known coverage, for validating kcov and `codestyle --coverage`
//! (#466; .github/workflows/coverage.sh): kcov must report each line marked
//! `kcov: hit` as run and each `kcov: missed` as not, and codestyle must
//! report the function `never`, which no test compiles, and nothing else.

const std = @import("std");

fn sign(x: i32) i32 {
    if (x < 0) {
        return -1; // kcov: missed
    }
    return 1; // kcov: hit
}

fn never(x: i32) i32 {
    return x + 1;
}

test sign {
    var x: i32 = 3;
    _ = &x;
    try std.testing.expectEqual(1, sign(x));
}
