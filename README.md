# GTestXCTest

[![Swift Versions](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FCCHiggins%2FGTestXCTest%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/CCHiggins/GTestXCTest)
[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FCCHiggins%2FGTestXCTest%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/CCHiggins/GTestXCTest)

GoogleTest-style test filtering, `DISABLED_` test handling, deterministic test sharding, and xUnit XML / GoogleTest JSON report generation for Apple `XCTest`-based test targets (both Swift and Objective-C), packaged as a Swift Package Manager (SPM) library.

`GTestXCTest` swizzles `XCTestSuite` (`-addTest:` and `-tests`) and installs a runtime-only `XCTestObservation` observer so Xcode, `xcodebuild`, and `swift test` only discover and run the tests matching your GoogleTest filter and shard assignment—and optionally emit GoogleTest-compatible XML or JSON test reports. Under the hood, it delegates filtering, sharding, and output configuration directly to a pinned upstream snapshot of [GoogleTest](https://github.com/google/googletest) compiled with hidden symbol visibility so it stays up to date, works with Swift Package Registry / source archives, and never collides with a host project's own GoogleTest dependency.

## Features

- **Zero-boilerplate activation**: Add `GTestXCTest` as a dependency of your test target — automatic `+load` swizzling (with `NSBundleDidLoadNotification` retry if `XCTest.framework` loads later).
- **Exact GoogleTest filter & sharding semantics**: Delegates directly to upstream GoogleTest (`FilterMatchesTest`, `ShouldShard`, `ShouldRunTestOnShard`, `WriteToShardStatusFileIfNeeded`), including unconditional `GTEST_SHARD_STATUS_FILE` protocol acknowledgement even when `GTEST_TOTAL_SHARDS=1` or sharding is disabled.
- **Single-pass tree caching**: Tracks weak parent pointers across `XCTestSuite` hierarchies, walks up to the root suite, evaluates filtering and sharding **once** per tree, and reuses cached results across repeated `XCTestSuite.tests` queries during discovery and execution.
- **Swift `throws` & `async` support**: Normalizes Swift `throws` and `async` test method names so exact GoogleTest filters like `MyModule.MyTests.testFetch` match cleanly.
- **Deterministic sharding**: Sorts surviving tests lexicographically before assigning sequential shard indices so parallel CI shards always produce mutually disjoint, complete partitions.
- **Empty-suite pruning**: Prunes class suites with zero selected tests so XCTest does not run `+setUp` / `+tearDown` on skipped classes.
- **`DISABLED_` test support**: Excludes `DISABLED_` classes (including Swift module-prefixed `MyModule.DISABLED_FooTests`) and `testDISABLED_` / `DISABLED_` methods by default without consuming shard slots; re-enable with `GTEST_ALSO_RUN_DISABLED_TESTS=1` or `--gtest_also_run_disabled_tests`.
- **xUnit XML & GoogleTest JSON reports**: Captures test lifecycle events (`XCTIssue` failures with `XCTIssueType`, `XCTSkip`, `XCTExpectFailure`, suite `+setUp`/`+tearDown` failures, empty shards, and suppressed `DISABLED_` tests matching upstream GoogleTest `is_reportable()`) via `GTEST_OUTPUT`, `--gtest_output`, or Bazel's `XML_OUTPUT_FILE`, with race-free atomic directory-mode file publishing for parallel runners.
- **Safe symbol isolation**: Builds as a `type: .dynamic` library with zero `.unsafeFlags` and zero exported `testing::*` symbols, so consumers can safely link another version of GoogleTest in the same test bundle.

## Installation

### Swift Package Manager (`Package.swift`)

Add `GTestXCTest` to your package dependencies and link it to your `.testTarget`:

```swift
dependencies: [
    .package(url: "https://github.com/CCHiggins/GTestXCTest.git", from: "0.2.0"),
],
targets: [
    .testTarget(
        name: "MyAppTests",
        dependencies: [
            "MyApp",
            .product(name: "GTestXCTest", package: "GTestXCTest"),
        ]
    ),
]
```

### Xcode Project (macOS, iOS, tvOS, watchOS)

1. Add the package in **File → Add Package Dependencies…**.
2. Add the `GTestXCTest` product to your **Test Target** under **Build Phases → Link Binary With Libraries**.
3. **iOS / tvOS / watchOS targets**: Because `GTestXCTest` is a dynamic library product, ensure it is embedded & signed in the test bundle (Xcode handles this automatically for SPM dynamic products added under **Frameworks and Libraries**, and requires `@loader_path/Frameworks` in `LD_RUNPATH_SEARCH_PATHS`).
4. **Linker `-dead_strip_dylibs` / Static Linking Caveat**: If your build enables `-dead_strip_dylibs` (`LD_DEAD_STRIP_DYLIBS = YES` in Xcode or Bazel) and your test code references no symbols from `GTestXCTest`, the linker may drop `libGTestXCTest.dylib` silently (causing every shard to run all tests). To guarantee loading under strict dead-stripping, either:
   - Pass `-Wl,-needed-lGTestXCTest` (or disable `LD_DEAD_STRIP_DYLIBS` on the test target), **or**
   - Reference `GXInstallXCTestSuiteFilter()` once from a test target setup file (`import GTestXCTest`).

## Usage

### Test Naming Format

`GTestXCTest` preserves Swift module prefixes and uses flat class names for Objective-C, matching GoogleTest's `<SuiteName>.<TestName>` convention:

| Language | Class / Method | Full Name Matched by GoogleTest | Example Filters |
| :--- | :--- | :--- | :--- |
| Swift | `MyModule.MathTests.testAdd` | `MyModule.MathTests.testAdd` | `MyModule.*`, `MyModule.MathTests.*`, `*.MathTests.testAdd` |
| Swift `throws` / `async` | `func testFetch() async throws` | `MyModule.NetTests.testFetch` | `MyModule.NetTests.testFetch` |
| Objective-C | `LegacyMathTests.testAdd` | `LegacyMathTests.testAdd` | `LegacyMathTests.*`, `LegacyMathTests.testAdd` |
| Exclusions | Any | Any | `MyModule.*:-*Slow*:MyModule.FlakyTests.*` |

### `DISABLED_` Tests

Because Apple's XCTest only discovers methods whose selector begins with `test`, `GTestXCTest` recognizes all of the following as disabled by default:

- Swift disabled class: `final class DISABLED_NetworkTests: XCTestCase` (`MyModule.DISABLED_NetworkTests`)
- Objective-C disabled class: `@interface DISABLED_NetworkTests : XCTestCase`
- XCTest disabled method: `func testDISABLED_FlakyCase()` / `- (void)testDISABLED_flakyCase`
- Dynamic invocation method: `DISABLED_...`

Set `GTEST_ALSO_RUN_DISABLED_TESTS=1` (or pass `--gtest_also_run_disabled_tests`) to include them.

### Supported Environment Variables & Flags

| Variable / Flag | Description |
| :--- | :--- |
| `GTEST_FILTER` / `--gtest_filter=<pattern>` | Colon-separated positive/negative glob filter (CLI flag overrides env var). |
| `GTEST_ALSO_RUN_DISABLED_TESTS` / `--gtest_also_run_disabled_tests` | Run `DISABLED_` / `testDISABLED_` tests when enabled. |
| `GTEST_TOTAL_SHARDS` / `--gtest_total_shards=<N>` | Total number of parallel shards (`>= 1`). |
| `GTEST_SHARD_INDEX` / `--gtest_shard_index=<I>` | Zero-based shard index (`0 <= I < N`). |
| `GTEST_SHARD_STATUS_FILE` | File path created/touched to acknowledge GoogleTest sharding protocol support. |
| `GTEST_OUTPUT` / `--gtest_output=<fmt>[:<path>]` | Generate GoogleTest-compatible `xml` or `json` reports (e.g. `xml:/tmp/report.xml`, `json:/tmp/report.json`, or trailing `/` directory `xml:/tmp/reports/` for race-free parallel output). |
| `XML_OUTPUT_FILE` | Bazel/CI convention for writing an xUnit XML report (overridden by `GTEST_OUTPUT` / `--gtest_output`). |
| `GTEST_XCTEST_VERBOSE=1` | Prints root suite discovery, filter, shard, and report diagnostics to `stderr`. |

> **CLI flags vs. env vars**: Standalone `xctest` / `swift test` rejects unrecognized command-line arguments, so use `GTEST_*` environment variables when running from the terminal. In Xcode Scheme **Launch Arguments** (app-hosted tests), `--gtest_*` flags are also parsed from `NSProcessInfo.processInfo.arguments` and override environment variables.

> **Invalid sharding env vars**: Matching upstream GoogleTest, non-integer `GTEST_TOTAL_SHARDS` / `GTEST_SHARD_INDEX` values fail fast via `exit(EXIT_FAILURE)` during GoogleTest static initialization, and inconsistent ranges (e.g., `GTEST_SHARD_INDEX >= GTEST_TOTAL_SHARDS`) fail fast on evaluation.

> **Multi-bundle & parallel report output**: Explicit file paths (e.g. `GTEST_OUTPUT=xml:/tmp/report.xml`) atomically replace the target file per bundle run. When running multiple `.xctest` bundles in one process, parallel shards, or `xcodebuild -parallel-testing-enabled YES`, pass a directory with a trailing slash (e.g. `GTEST_OUTPUT=xml:/tmp/reports/` or `json:/tmp/reports/`) so each bundle/worker publishes a unique, race-free report file.

### Examples

#### `swift test`

```bash
# Filter to a Swift module, excluding slow tests
GTEST_FILTER="MyModule.*:-*Slow*" swift test

# Run shard 0 of 4 and write a race-free xUnit XML report into /tmp/reports/
GTEST_TOTAL_SHARDS=4 GTEST_SHARD_INDEX=0 GTEST_OUTPUT="xml:/tmp/reports/" swift test

# Write a GoogleTest JSON report
GTEST_OUTPUT="json:/tmp/report.json" swift test
```

#### `xcodebuild test` (macOS & iOS Simulator)

Prefix environment variables with `TEST_RUNNER_` so `xcodebuild` forwards them into the test runner process (automatically stripping `TEST_RUNNER_`):

```bash
TEST_RUNNER_GTEST_FILTER="MyModule.*:-*Slow*" \
TEST_RUNNER_GTEST_TOTAL_SHARDS=4 \
TEST_RUNNER_GTEST_SHARD_INDEX=0 \
TEST_RUNNER_GTEST_SHARD_STATUS_FILE="/tmp/shard_0.status" \
TEST_RUNNER_XML_OUTPUT_FILE="/tmp/shard_0.xml" \
xcodebuild test -scheme MyApp -destination 'platform=iOS Simulator,name=iPhone 16'
```

## Development & Verification

```bash
# Build & run unit tests (GTestBridgeTests + GTestXCTestTests)
swift build
swift test

# Run under Thread Sanitizer and Address Sanitizer
swift test --sanitize=thread
swift test --sanitize=address

# Audit libGTestXCTest.dylib for leaked GoogleTest (testing::*) symbols
./Scripts/audit_symbols.sh

# Run full E2E macOS Swift + ObjC fixture tests, CLI flag test & host GoogleTest coexistence verification
./Scripts/run_e2e_tests.sh

# Run real xcodebuild + iOS Simulator app-hosted E2E smoke tests (filters, DISABLED_, sharding)
./Scripts/run_ios_e2e_tests.sh
```

### Updating Vendored GoogleTest

`Sources/GTestBridge/third_party/googletest` contains a pinned upstream snapshot (currently `v1.18.0`, tracked in `VERSION.txt`) so the package works seamlessly with Swift Package Registry and source archives without submodule cloning. To update to a newer upstream release:

```bash
./Scripts/update_googletest.sh v1.18.0
swift test && ./Scripts/audit_symbols.sh && ./Scripts/run_e2e_tests.sh
```

## License

MIT — see [LICENSE](LICENSE). Upstream GoogleTest is distributed under its BSD 3-Clause license in `Sources/GTestBridge/third_party/googletest/LICENSE`.
