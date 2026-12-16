//! Level selection for the x86_64 runtime dispatch, from the CPU facts
//! that `arch.x86_64.detect()` provides. This file is pure logic: it compiles
//! and tests on every host with synthetic facts. dispatch.zig calls arch for
//! the real CPUID and XCR0 values.
//!
//! The model table covers the models that fastmem tunes. A level is the
//! -Dcpu of one kernel object. A host runs the object that a comptime build
//! for its own model selects in tuning.zig.

const std = @import("std");
const testing = std.testing;

const arch = @import("arch");

pub const Level = enum(u8) {
    /// The generic Zig kernels, compiled for the consumer CPU.
    generic,
    /// The AVX2 kernels. Also the 32-byte-vector row of tuning.zig for
    /// Skylake-SP, Cascade Lake, and Ice Lake.
    x86_64_v3,
    /// The AVX-512 kernels without model tuning: no REP, no NT stores.
    x86_64_v4,
    sapphirerapids,
    graniterapids,
    znver4,
    znver5,

    /// The CPU features that the kernel object of this level requires.
    pub fn requires(level: Level) Isa {
        @disableIntrinsics();
        return switch (level) {
            .generic => .baseline,
            .x86_64_v3 => .v3,
            else => .v4,
        };
    }
};

/// The instruction-set levels that the dispatcher checks. A model object
/// requires v4. The model match comes from the vendor, family, and model.
pub const Isa = enum { baseline, v3, v4 };

pub const Vendor = arch.Vendor;

pub const Info = struct {
    vendor: Vendor,
    /// The display family (base plus extended fields).
    family: u32,
    /// The display model (base plus extended fields).
    model: u32,
    raw: *const arch.x86_64.Info,

    /// Build a fastmem view from arch's decoded facts.
    pub fn fromArch(raw: *const arch.x86_64.Info) Info {
        return .{
            .vendor = raw.vendor,
            .family = raw.family,
            .model = raw.model,
            .raw = raw,
        };
    }

    fn hasAll(info: *const Info, features: []const std.Target.x86.Feature) bool {
        return info.raw.hasAll(features);
    }

    pub fn has(info: *const Info, isa: Isa) bool {
        @disableIntrinsics();
        return switch (isa) {
            .baseline => true,
            .v3 => info.hasAll(arch.x86_64.v3.need),
            .v4 => info.hasAll(arch.x86_64.v4.need),
        };
    }

    pub fn supports(info: *const Info, level: Level) bool {
        @disableIntrinsics();
        return info.has(level.requires());
    }

    pub fn select(info: *const Info) Level {
        @disableIntrinsics();
        if (!info.has(.v3)) return .generic;
        if (!info.has(.v4)) return .x86_64_v3;
        return switch (info.vendor) {
            .intel => if (info.family != 6) .x86_64_v4 else switch (info.model) {
                0x8f => .sapphirerapids,
                0xad => .graniterapids,
                // skylake_avx512, cascadelake, cooperlake (0x55), and
                // icelake_server/client: tuning.zig uses 32-byte vectors.
                // The dispatcher does not read the stepping, so Cooper Lake
                // also takes this row.
                0x55, 0x6a, 0x6c, 0x7d, 0x7e => .x86_64_v3,
                else => .x86_64_v4,
            },
            .amd => switch (info.family) {
                0x19 => switch (info.model) {
                    0x10...0x1f, 0x60...0x6f, 0x70...0x7f, 0xa0...0xaf => .znver4,
                    else => .x86_64_v4,
                },
                0x1a => .znver5,
                else => .x86_64_v4,
            },
            .other => .x86_64_v4,
        };
    }
};

// Synthetic hosts. The model numbers of the fleet come from
// docs/slop/research/hosts/*/lscpu.txt.
const Host = struct {
    raw: arch.x86_64.Info,

    fn init(vendor: Vendor, family: u32, model: u32) Host {
        return .{ .raw = .{
            .features = std.Target.x86.featureSet(arch.x86_64.v4.need),
            .vendor = vendor,
            .family = family,
            .model = model,
        } };
    }

    fn info(self: *Host) Info {
        return Info.fromArch(&self.raw);
    }

    fn remove(self: *Host, features: []const std.Target.x86.Feature) void {
        for (features) |feature| {
            self.raw.features.removeFeature(@intCast(@backingInt(feature)));
        }
    }

    fn setFeatures(self: *Host, features: []const std.Target.x86.Feature) void {
        self.raw.features = std.Target.x86.featureSet(features);
    }
};

fn selectHost(host: *Host) Level {
    var info = host.info();
    return info.select();
}

test "dispatch: the fleet models select their comptime tuning rows" {
    var c7i: Host = Host.init(.intel, 6, 143);
    try testing.expectEqual(Level.sapphirerapids, selectHost(&c7i));
    var c8i: Host = Host.init(.intel, 6, 173);
    try testing.expectEqual(Level.graniterapids, selectHost(&c8i));
    var c7a: Host = Host.init(.amd, 25, 17);
    try testing.expectEqual(Level.znver4, selectHost(&c7a));
    var c8a: Host = Host.init(.amd, 26, 2);
    try testing.expectEqual(Level.znver5, selectHost(&c8a));
}

test "dispatch: other AVX-512 models take the untuned or 32-byte rows" {
    var emerald: Host = Host.init(.intel, 6, 0xcf); // Emerald Rapids
    try testing.expectEqual(Level.x86_64_v4, selectHost(&emerald));
    var granite_d: Host = Host.init(.intel, 6, 0xae); // Granite Rapids-D
    try testing.expectEqual(Level.x86_64_v4, selectHost(&granite_d));
    var future: Host = Host.init(.intel, 19, 1); // a future family
    try testing.expectEqual(Level.x86_64_v4, selectHost(&future));
    var skylake: Host = Host.init(.intel, 6, 0x55); // Skylake-SP
    try testing.expectEqual(Level.x86_64_v3, selectHost(&skylake));
    var icelake: Host = Host.init(.intel, 6, 0x6a); // Ice Lake-SP
    try testing.expectEqual(Level.x86_64_v3, selectHost(&icelake));
    // A Zen 3 model number with the AVX-512 bits set.
    var zen3: Host = Host.init(.amd, 25, 0x01);
    try testing.expectEqual(Level.x86_64_v4, selectHost(&zen3));
    var amd_future: Host = Host.init(.amd, 27, 0);
    try testing.expectEqual(Level.x86_64_v4, selectHost(&amd_future));
    var other: Host = Host.init(.other, 6, 0x8f);
    try testing.expectEqual(Level.x86_64_v4, selectHost(&other));
}

test "dispatch: a missing feature lowers the level" {
    // AVX512VL off (the high-register kernels use ymm16-31).
    var zen5: Host = Host.init(.amd, 26, 2);
    zen5.remove(&.{.avx512vl});
    try testing.expectEqual(Level.x86_64_v3, selectHost(&zen5));
    // BMI2 off: the v3 objects can contain BMI2 instructions.
    var spr: Host = Host.init(.intel, 6, 143);
    spr.remove(&.{.bmi2});
    try testing.expectEqual(Level.generic, selectHost(&spr));
    // No AVX: v3 is unavailable even if the model is new.
    var no_avx: Host = Host.init(.intel, 6, 143);
    no_avx.remove(&.{.avx});
    try testing.expectEqual(Level.generic, selectHost(&no_avx));
    // No LZCNT (CPUID.80000001H:ECX.ABM).
    var zen4: Host = Host.init(.amd, 25, 17);
    zen4.remove(&.{.lzcnt});
    var info = zen4.info();
    try testing.expectEqual(Level.generic, info.select());
    try testing.expect(!info.supports(.x86_64_v3));
    try testing.expect(info.supports(.generic));
}

test "dispatch: AVX2 hosts without AVX-512 select x86_64_v3" {
    var alder: Host = Host.init(.intel, 6, 0x97); // Alder Lake
    alder.setFeatures(arch.x86_64.v3.need);
    try testing.expectEqual(Level.x86_64_v3, selectHost(&alder));
    var info = alder.info();
    try testing.expect(info.supports(.x86_64_v3));
    try testing.expect(!info.supports(.sapphirerapids));
    var zen3: Host = Host.init(.amd, 25, 0x21); // Zen 3
    zen3.setFeatures(arch.x86_64.v3.need);
    try testing.expectEqual(Level.x86_64_v3, selectHost(&zen3));
}
