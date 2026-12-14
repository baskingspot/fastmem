//! Focused class, overlap, and dispatch regressions supplement the guard matrix.

const std = @import("std");
const testing = std.testing;

const compact = @import("compact.zig");
const move = @import("move.zig");
const set = @import("set.zig");

fn pattern(bytes: []u8) void {
    @disableIntrinsics();
    for (bytes, 0..) |*byte, i| {
        var value: u64 = i +% 0x9e3779b97f4a7c15;
        value = (value ^ (value >> 30)) *% 0xbf58476d1ce4e5b9;
        value = (value ^ (value >> 27)) *% 0x94d049bb133111eb;
        byte.* = @truncate(value ^ (value >> 31));
    }
}

const lengths = [_]u32{
    // Scalar and vector classes.
    0,    1,    2,    3,    4,     7,     8,     15,    16,   31,   32,
    63,   64,   65,   127,  128,   129,   255,   256,   257,
    // Loop and string thresholds.
     383,  384,
    385,  511,  512,  513,  767,   768,   769,   1023,  1024, 1025, 2048,
    2049, 4095, 4096, 4097, 16383, 16384, 16385, 32768,
};
const gaps = [_]u32{
    0,    1,    31,   33,   63,   64,   128,  255,  256,
    // Aliasing residues must not override a required forward direction.
    3840, 3841, 3968, 4000, 4095, 4096, 4097, 8192,
};
const capacity = 32768 + 8192 + 64;

test "x86: class edges and 4K alias overlap in both directions" {
    var original: [capacity]u8 align(64) = undefined;
    pattern(&original);
    for (lengths) |n| {
        for (gaps) |gap| {
            for ([_]u32{ 0, 1, 31, 63 }) |offset| {
                for ([_]bool{ false, true }) |backward| {
                    var got = original;
                    var expected = original;
                    const source = offset + if (backward) @as(u32, 0) else gap;
                    const dest = offset + if (backward) gap else @as(u32, 0);
                    for (0..n) |i| expected[dest + i] = original[source + i];
                    const result = move.moveKernel(got[dest..].ptr, got[source..].ptr, n);
                    try testing.expectEqual(@as(?*anyopaque, @ptrCast(got[dest..].ptr)), result);
                    try testing.expectEqualSlices(u8, &expected, &got);
                }
            }
        }
    }
}

test "x86: disjoint alias residues and libc memset byte conversion" {
    var original: [capacity]u8 align(4096) = undefined;
    pattern(&original);
    var got: [capacity]u8 align(4096) = undefined;
    for (lengths) |n| {
        for ([_]u32{ 0, 1, 255, 256, 511, 512, 1024 }) |offset| {
            @memset(&got, 0xa5); // Synthetic canaries contain no secrets.
            _ = move.kernel(got[offset..].ptr, &original, n);
            try testing.expectEqualSlices(u8, original[0..n], got[offset..][0..n]);
            for (got[0..offset]) |byte| try testing.expectEqual(@as(u8, 0xa5), byte);
            for (got[offset + n ..]) |byte| try testing.expectEqual(@as(u8, 0xa5), byte);
            for ([_]c_int{ 0, -1, 0x12345a }) |value| {
                @memset(&got, 0xa5); // Synthetic canaries contain no secrets.
                const result = set.kernel(got[offset..].ptr, value, n);
                try testing.expectEqual(@as(?*anyopaque, @ptrCast(got[offset..].ptr)), result);
                for (got[offset..][0..n]) |byte| {
                    try testing.expectEqual(@as(u8, @truncate(@as(c_uint, @bitCast(value)))), byte);
                }
                for (got[0..offset]) |byte| try testing.expectEqual(@as(u8, 0xa5), byte);
                for (got[offset + n ..]) |byte| try testing.expectEqual(@as(u8, 0xa5), byte);
            }
        }
    }
    try testing.expectEqual(@as(?*anyopaque, null), move.kernel(null, null, 0));
    try testing.expectEqual(@as(?*anyopaque, null), set.kernel(null, -1, 0));
}

test "x86: every ABI length through 1 KiB and overlapping vector fragment" {
    var original: [1280]u8 = undefined;
    pattern(&original);
    for (0..1025) |n| {
        for ([_]u32{ 0, 1, 15, 16, 31, 32, 63, 64, 127 }) |gap| {
            for ([_]bool{ false, true }) |backward| {
                inline for (.{ move.moveKernel, move.kernel }) |kernel| {
                    var got = original;
                    var expected = original;
                    const source = 1 + if (backward) @as(u32, 0) else gap;
                    const dest = 1 + if (backward) gap else @as(u32, 0);
                    for (0..n) |i| expected[dest + i] = original[source + i];
                    _ = kernel(got[dest..].ptr, got[source..].ptr, n);
                    try testing.expectEqualSlices(u8, &expected, &got);
                }
            }
        }
    }
}

test "x86: compiler-rt compact fragments cover every short overlap and offset" {
    var original: [128]u8 = undefined;
    pattern(&original);
    for (1..64) |n| {
        for (0..64) |source| {
            for (0..64) |dest| {
                var got = original;
                var expected = original;
                for (0..n) |i| expected[dest + i] = original[source + i];
                if (n < 4) {
                    compact.bytes(got[dest..].ptr, got[source..].ptr, n);
                } else if (n < 16) {
                    compact.quad(u32, got[dest..].ptr, got[source..].ptr, n);
                } else {
                    compact.quad(@Vector(16, u8), got[dest..].ptr, got[source..].ptr, n);
                }
                try testing.expectEqualSlices(u8, &expected, &got);
            }
        }
    }
}
