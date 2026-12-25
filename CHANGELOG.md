# Changelog

All notable changes to `GTestXCTest` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.1] - 2026-12-24

### Fixed
- Fixed `Undefined symbols: ___llvm_profile_runtime` linker error when building `GTestXCTest` directly via `xcodebuild` on macOS (e.g., Swift Package Index `macOS (Xcode)` builds and macOS Xcode schemes with Code Coverage enabled) by adding a minimal `GTestXCTestSwift` target to the dynamic `GTestXCTest` library product.

### Changed
- Improved iOS Simulator E2E test execution speed by pre-booting the simulator in parallel with `xcodebuild build-for-testing` and running scenarios via `-xctestrun`, and added `xcodebuild -scheme GTestXCTest` macOS build verification + job timeouts to CI workflows.

## [0.1.0] - 2026-12-23

### Added
- **XCTestSuite runtime swizzling**: Swizzles `-[XCTestSuite addTest:]` and `-[XCTestSuite tests]` automatically via `+load` (with `NSBundleDidLoadNotification` retry if `XCTest.framework` loads after `libGTestXCTest.dylib`), with zero compile-time `XCTest.framework` dependency.
- **Upstream GoogleTest filtering & sharding**: Vendors a pinned snapshot of `google/googletest` (`v1.18.0`, updatable via `Scripts/update_googletest.sh`) compiled inside `#pragma GCC visibility push(hidden)` with zero `.unsafeFlags` and zero exported `testing::*` symbols.
- **Single-pass tree caching**: Weak pointer-identity parent tracking (`NSMapTable`), root suite traversal, `addTest:` / re-parenting cache invalidation, bottom-up construction sharding guard, empty child suite pruning, and deterministic lexicographical shard ordering.
- **Swift & Objective-C naming support**: Preserves Swift module prefixes (`MyModule.MathTests.testAdd`), normalizes Swift `throws` and `async` test method names (`AndReturnError:` / `WithCompletionHandler:`), and supports flat Objective-C class names (`LegacyTests.testAlpha`).
- **`DISABLED_` test support**: Excludes `DISABLED_` classes (including Swift `MyModule.DISABLED_FooTests`), `testDISABLED_` methods, and `DISABLED_` dynamic invocations by default without consuming shard slots; re-enabled via `GTEST_ALSO_RUN_DISABLED_TESTS=1` or `--gtest_also_run_disabled_tests`.
- **Sharding protocol compliance**: Unconditionally writes `GTEST_SHARD_STATUS_FILE` when set (including when `GTEST_TOTAL_SHARDS=1` or sharding is disabled), matching upstream GoogleTest and Bazel sharding expectations.
- **Verification & CI**: Unit tests (`GTestBridgeTests`, `GTestXCTestTests`), Thread/Address Sanitizer coverage, symbol export audit (`Scripts/audit_symbols.sh`), macOS E2E Swift/ObjC fixture + CLI flag + host GoogleTest coexistence harness (`Scripts/run_e2e_tests.sh`), real `xcodebuild` + iOS Simulator app-hosted E2E harness (`Fixtures/SampleiOSApp`, `Scripts/run_ios_e2e_tests.sh`), and GitHub Actions CI + release workflows.

[Unreleased]: https://github.com/CCHiggins/GTestXCTest/compare/0.1.1...HEAD
[0.1.1]: https://github.com/CCHiggins/GTestXCTest/compare/0.1.0...0.1.1
[0.1.0]: https://github.com/CCHiggins/GTestXCTest/releases/tag/0.1.0
