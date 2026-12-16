# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- The x86_64 runtime dispatch gets CPUID/XCR0 facts and the x86-64-v3/v4
  feature sets from `arch` instead of the in-tree decoder. The new `arch`
  dependency is pinned to `75cd1b8`; there is no public API change.

## [0.3.0] - 2026-11-16

### Changed

- fastmem builds with Zig 0.17 only. `minimum_zig_version` is `0.17.0`, the
  `zig-old` shell and CI lane are gone, and the 0.16 compatibility shims are
  removed. No public API or behavior changes.

## [0.2.0] - 2026-11-02

### Changed

- fastmem builds with Zig 0.16 and 0.17. `minimum_zig_version` stays
  `0.16.0`, and CI runs the per-version gate on both.

## [0.1.1] - 2026-10-31

### Changed

- `x86_64/tuning.zig`'s `Tuning` requires every field; a table row starts from
  `Tuning.init` and overrides the knobs its model changes.

## [0.1.0] - 2026-10-26

### Added

- `copy`, `move`, and `set`, generic over the element type, with per-target
  kernels selected at compile time or, on x86_64 without AVX2, at run time.
- The opt-in `exportSymbols()` layer: strong, hidden `memcpy`, `memmove`, and
  `memset` definitions for ELF programs and shared libraries.
- The guard-page correctness suite and the per-target codegen gates.
- The benchmark adapter under `bench/`, with the fleet and harness in
  `baskingspot/infra`, and the measurement record.

### Fixed

- Two fastmem package copies in one link no longer collide on the hidden
  aarch64 kernel symbols. A consumer copy exports no kernel entry, and every
  kernel assembly label carries the package instance id.
