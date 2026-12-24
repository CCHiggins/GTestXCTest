#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FIXTURE_DIR="${ROOT_DIR}/Fixtures/SampleTestPackage"

WORK_DIR="$(mktemp -d /tmp/gx-e2e.XXXXXX)"
trap 'rm -rf "${WORK_DIR}"' EXIT

SCRATCH_DIR="${WORK_DIR}/build"

# Optional extra swift build flags (for example in sandboxed environments).
EXTRA_BUILD_ARGS=()
if [[ -n "${GX_SWIFT_BUILD_ARGS:-}" ]]; then
  # shellcheck disable=SC2206
  EXTRA_BUILD_ARGS=(${GX_SWIFT_BUILD_ARGS})
fi

echo "==> Building SampleTestPackage fixture..."
swift build \
  --package-path "${FIXTURE_DIR}" \
  --build-tests \
  --scratch-path "${SCRATCH_DIR}" \
  "${EXTRA_BUILD_ARGS[@]}"

BIN_DIR="$(swift build \
  --package-path "${FIXTURE_DIR}" \
  --scratch-path "${SCRATCH_DIR}" \
  "${EXTRA_BUILD_ARGS[@]}" \
  --show-bin-path)"

XCTEST_BIN="$(xcrun --find xctest)"
BUNDLE_PATH="${BIN_DIR}/SampleTestPackagePackageTests.xctest"
if [[ ! -d "${BUNDLE_PATH}" ]]; then
  BUNDLE_PATH="$(find "${SCRATCH_DIR}" -maxdepth 5 -name 'SampleTestPackagePackageTests.xctest' -type d | head -n 1 || true)"
fi
if [[ -z "${BUNDLE_PATH}" || ! -d "${BUNDLE_PATH}" ]]; then
  echo "error: could not locate built SampleTestPackagePackageTests.xctest" >&2
  exit 1
fi

DYLIB_PATH=""
DYLIB_RPATH=""
if [[ -f "${BIN_DIR}/libGTestXCTest.dylib" ]]; then
  DYLIB_PATH="${BIN_DIR}/libGTestXCTest.dylib"
  DYLIB_RPATH="${BIN_DIR}"
elif [[ -f "${BIN_DIR}/PackageFrameworks/GTestXCTest.framework/GTestXCTest" ]]; then
  DYLIB_PATH="${BIN_DIR}/PackageFrameworks/GTestXCTest.framework/GTestXCTest"
  DYLIB_RPATH="${BIN_DIR}/PackageFrameworks"
else
  DYLIB_PATH="$(find "${SCRATCH_DIR}" -maxdepth 5 \( -name 'libGTestXCTest.dylib' -o -path '*/GTestXCTest.framework/GTestXCTest' \) -type f | head -n 1 || true)"
  DYLIB_RPATH="$(dirname "${DYLIB_PATH}")"
fi

if [[ -z "${DYLIB_PATH}" || ! -f "${DYLIB_PATH}" ]]; then
  echo "error: could not locate built GTestXCTest dynamic binary" >&2
  exit 1
fi

PYTHON_BIN="/usr/bin/python3"
if [[ ! -x "${PYTHON_BIN}" ]]; then
  PYTHON_BIN="python3"
fi

echo "==> Running E2E discovery, filtering, Swift async/throws, DISABLED_, sharding & failure scenarios..."
"${PYTHON_BIN}" - "${XCTEST_BIN}" "${BUNDLE_PATH}" << 'PYEOF'
import os
import re
import subprocess
import sys
import tempfile

xctest_bin = sys.argv[1]
bundle_path = sys.argv[2]

ENABLED_SWIFT = {
    "SampleSwiftTests.SampleMathTests.testAdd",
    "SampleSwiftTests.SampleMathTests.testSlowMultiply",
    "SampleSwiftTests.SampleMathTests.testThrowsExample",
    "SampleSwiftTests.SampleMathTests.testAsyncThrowsExample",
    "SampleSwiftTests.SampleStringTests.testTrim",
    "SampleSwiftTests.SampleStringTests.testSplit",
}

ENABLED_OBJC = {
    "SampleLegacyTests.testAlpha",
    "SampleLegacyTests.testBetaSlow",
}

ENABLED_ALL = ENABLED_SWIFT | ENABLED_OBJC

DISABLED_ALL = {
    "SampleLegacyTests.testDISABLED_Gamma",
    "DISABLED_SampleLegacyTests.testLegacyDisabled",
    "SampleSwiftTests.SampleMathTests.testDISABLED_Divide",
    "SampleSwiftTests.DISABLED_SampleQuarantinedTests.testQuarantinedOne",
}

ALL_TESTS = ENABLED_ALL | DISABLED_ALL

CASE_RE = re.compile(r"Test Case '-\[([^\s\]]+)\s+([^\s\]]+)\]' passed")
SETUP_RE = re.compile(r"\[SETUP_SPY\]\s+(\S+)")

def run_xctest(env_overrides=None, extra_args=None):
    env = {
        k: v for k, v in os.environ.items()
        if not k.startswith("GTEST_")
    }
    if env_overrides:
        env.update(env_overrides)
    cmd = [xctest_bin]
    if extra_args:
        cmd.extend(extra_args)
    cmd.append(bundle_path)
    proc = subprocess.run(cmd, env=env, capture_output=True, text=True)
    combined = proc.stdout + "\n" + proc.stderr
    executed = {f"{m.group(1)}.{m.group(2)}" for m in CASE_RE.finditer(combined)}
    setups = {m.group(1) for m in SETUP_RE.finditer(combined)}
    return proc.returncode, executed, setups, combined

def check(name, cond, detail=""):
    if not cond:
        print(f"FAIL: {name}\n{detail}", file=sys.stderr)
        sys.exit(1)
    print(f"PASS: {name}")

# 1. Default run: enabled tests only, disabled suites never invoke +setUp
rc, executed, setups, out = run_xctest()
check("default run exits 0", rc == 0, out)
check("default run executes exact 8 enabled tests", executed == ENABLED_ALL, f"got={sorted(executed)}")
check(
    "default run prunes disabled classes (+setUp not invoked)",
    "DISABLED_SampleLegacyTests" not in setups
    and "SampleSwiftTests.DISABLED_SampleQuarantinedTests" not in setups,
    f"setups={sorted(setups)}",
)

# 2. GTEST_ALSO_RUN_DISABLED_TESTS=1
rc, executed, setups, out = run_xctest({"GTEST_ALSO_RUN_DISABLED_TESTS": "1"})
check("also_run_disabled_tests exits 0", rc == 0, out)
check("also_run_disabled_tests executes all 12 tests", executed == ALL_TESTS, f"got={sorted(executed)}")

# 3. Swift throws and async throws exact method filters
rc, executed, _, out = run_xctest({
    "GTEST_FILTER": "SampleSwiftTests.SampleMathTests.testThrowsExample:SampleSwiftTests.SampleMathTests.testAsyncThrowsExample",
})
check("swift throws & async throws exact filter exits 0", rc == 0, out)
check(
    "swift throws & async throws exact filter matches both methods",
    executed == {
        "SampleSwiftTests.SampleMathTests.testThrowsExample",
        "SampleSwiftTests.SampleMathTests.testAsyncThrowsExample",
    },
    f"got={sorted(executed)}",
)

# 4. Swift module filter + negative exclusion + empty-suite +setUp pruning
rc, executed, setups, out = run_xctest({"GTEST_FILTER": "SampleSwiftTests.*:-*Slow*"})
expected_swift_fast = ENABLED_SWIFT - {"SampleSwiftTests.SampleMathTests.testSlowMultiply"}
check("swift module filter + negative exclusion exits 0", rc == 0, out)
check("swift module filter matches exact 5 fast Swift tests", executed == expected_swift_fast, f"got={sorted(executed)}")
check(
    "filtered-out ObjC class +setUp is never invoked",
    "SampleLegacyTests" not in setups,
    f"setups={sorted(setups)}",
)

# 5. Objective-C exact filter
rc, executed, setups, out = run_xctest({"GTEST_FILTER": "SampleLegacyTests.testAlpha"})
check("ObjC exact filter exits 0", rc == 0, out)
check("ObjC exact filter matches only SampleLegacyTests.testAlpha", executed == {"SampleLegacyTests.testAlpha"}, f"got={sorted(executed)}")
check(
    "filtered-out Swift classes +setUp are never invoked",
    setups == {"SampleLegacyTests"},
    f"setups={sorted(setups)}",
)

# 6. Composition with xctest -XCTest ('Selected tests' root suite) + GTEST_FILTER
rc, executed, setups, out = run_xctest(
    env_overrides={"GTEST_FILTER": "*-*Slow*"},
    extra_args=["-XCTest", "SampleSwiftTests.SampleMathTests"],
)
check("xctest -XCTest composition exits 0", rc == 0, out)
check(
    "xctest -XCTest composes cleanly with GTEST_FILTER",
    executed == {
        "SampleSwiftTests.SampleMathTests.testAdd",
        "SampleSwiftTests.SampleMathTests.testThrowsExample",
        "SampleSwiftTests.SampleMathTests.testAsyncThrowsExample",
    },
    f"got={sorted(executed)}",
)

# 7. GTEST_SHARD_STATUS_FILE written even when sharding is disabled or total_shards=1
with tempfile.TemporaryDirectory() as tmpdir:
    status_unset = os.path.join(tmpdir, "unset.status")
    rc, executed, _, out = run_xctest({"GTEST_SHARD_STATUS_FILE": status_unset})
    check("unset sharding with status file exits 0", rc == 0, out)
    check("unset sharding still creates GTEST_SHARD_STATUS_FILE", os.path.exists(status_unset), out)

    status_one = os.path.join(tmpdir, "one.status")
    rc, executed, _, out = run_xctest({
        "GTEST_TOTAL_SHARDS": "1",
        "GTEST_SHARD_INDEX": "0",
        "GTEST_SHARD_STATUS_FILE": status_one,
    })
    check("total_shards=1 with status file exits 0", rc == 0, out)
    check("total_shards=1 creates GTEST_SHARD_STATUS_FILE", os.path.exists(status_one), out)
    check("total_shards=1 runs all 8 enabled tests", executed == ENABLED_ALL, f"got={sorted(executed)}")

# 8. Full 3-way sharding + GTEST_SHARD_STATUS_FILE
with tempfile.TemporaryDirectory() as tmpdir:
    shard_sets = []
    for idx in range(3):
        status_file = os.path.join(tmpdir, f"shard_{idx}.status")
        rc, executed, setups, out = run_xctest({
            "GTEST_TOTAL_SHARDS": "3",
            "GTEST_SHARD_INDEX": str(idx),
            "GTEST_SHARD_STATUS_FILE": status_file,
        })
        check(f"shard {idx}/3 exits 0", rc == 0, out)
        check(f"shard {idx}/3 creates status file", os.path.exists(status_file), out)
        expected_size = 3 if idx < 2 else 2
        check(f"shard {idx}/3 runs {expected_size} tests", len(executed) == expected_size, f"got={sorted(executed)}")
        shard_sets.append(executed)

    union_all = set().union(*shard_sets)
    check("union of 3 shards equals all 8 enabled tests", union_all == ENABLED_ALL, f"union={sorted(union_all)}")
    check(
        "all 3 shards are pairwise disjoint",
        len(shard_sets[0] & shard_sets[1]) == 0
        and len(shard_sets[0] & shard_sets[2]) == 0
        and len(shard_sets[1] & shard_sets[2]) == 0,
        f"shards={shard_sets}",
    )

# 9. Combined filter + 2-way sharding
swift_shards = []
for idx in range(2):
    rc, executed, _, out = run_xctest({
        "GTEST_FILTER": "SampleSwiftTests.*",
        "GTEST_TOTAL_SHARDS": "2",
        "GTEST_SHARD_INDEX": str(idx),
    })
    check(f"filter+shard {idx}/2 exits 0", rc == 0, out)
    check(f"filter+shard {idx}/2 runs 3 tests", len(executed) == 3, f"got={sorted(executed)}")
    swift_shards.append(executed)
check(
    "filter+shard union equals all 6 enabled Swift tests with zero overlap",
    (swift_shards[0] | swift_shards[1]) == ENABLED_SWIFT
    and len(swift_shards[0] & swift_shards[1]) == 0,
    f"shards={swift_shards}",
)

# 10. Empty shard (total_shards > test_count)
with tempfile.TemporaryDirectory() as tmpdir:
    status_file = os.path.join(tmpdir, "empty_shard.status")
    rc, executed, setups, out = run_xctest({
        "GTEST_TOTAL_SHARDS": "100",
        "GTEST_SHARD_INDEX": "99",
        "GTEST_SHARD_STATUS_FILE": status_file,
    })
    check("empty shard exits 0", rc == 0, out)
    check("empty shard executes 0 tests", len(executed) == 0, f"got={sorted(executed)}")
    check("empty shard still creates status file", os.path.exists(status_file), out)
    check("empty shard invokes no class +setUp", len(setups) == 0, f"setups={sorted(setups)}")

# 11. Invalid shard config fail-fast
rc, _, _, out = run_xctest({"GTEST_TOTAL_SHARDS": "2", "GTEST_SHARD_INDEX": "2"})
check("invalid shard index >= total fails fast", rc != 0 and "Invalid sharding" in out, out)

rc, _, _, out = run_xctest({"GTEST_TOTAL_SHARDS": "2"})
check("unset shard index fails fast", rc != 0 and "Invalid sharding" in out, out)

print("All E2E XCTest discovery/filtering/sharding scenarios passed!")
PYEOF

DEV_DIR="$(xcode-select -p)"
XCTEST_FW_DIR="${DEV_DIR}/Platforms/MacOSX.platform/Developer/Library/Frameworks"

echo "==> Running CLI --gtest_filter E2E test (verifies +load vs C++ static init ordering)..."
cat << 'EOF' > "${WORK_DIR}/cli_flags_test.m"
#import <Foundation/Foundation.h>
#import <XCTest/XCTest.h>
#import "GTestXCTest.h"

@interface CLIHarnessTests : XCTestCase
@end
@implementation CLIHarnessTests
- (void)testMatchedByLongCommandLineFilter {}
- (void)testExcludedByCommandLineFilter {}
@end

int main(int argc, const char *argv[]) {
  @autoreleasepool {
    // GXAutoLoad's +load has already run before C++ static constructors.
    // Querying XCTestSuite.tests now lazily initializes GTestBridge after
    // C++ static constructors so --gtest_filter overrides GTEST_FILTER.
    XCTestSuite *root = [XCTestSuite testSuiteWithName:@"All tests"];
    XCTestSuite *bundle = [XCTestSuite testSuiteWithName:@"CLIHarness.xctest"];
    XCTestSuite *cls = [XCTestSuite testSuiteForTestCaseClass:[CLIHarnessTests class]];
    [bundle addTest:cls];
    [root addTest:bundle];

    NSArray<XCTest *> *selected = cls.tests;
    if (selected.count != 1 ||
        ![selected.firstObject.name containsString:@"testMatchedByLongCommandLineFilter"]) {
      fprintf(stderr, "FAIL: expected only testMatchedByLongCommandLineFilter, got: %s\n",
              selected.description.UTF8String);
      return 1;
    }
    return 0;
  }
}
EOF

clang -fobjc-arc \
  -I"${ROOT_DIR}/Sources/GTestXCTest/include" \
  -F"${XCTEST_FW_DIR}" \
  "${WORK_DIR}/cli_flags_test.m" \
  "${DYLIB_PATH}" \
  -Wl,-rpath,"${DYLIB_RPATH}" \
  -Wl,-rpath,"${XCTEST_FW_DIR}" \
  -framework Foundation \
  -framework XCTest \
  -o "${WORK_DIR}/cli_flags_test"

env -u GTEST_TOTAL_SHARDS -u GTEST_SHARD_INDEX -u GTEST_SHARD_STATUS_FILE \
  GTEST_FILTER="EnvFilterThatMustBeOverridden.*" \
  "${WORK_DIR}/cli_flags_test" \
  --gtest_filter=CLIHarnessTests.testMatchedByLongCommandLineFilter
echo "PASS: CLI --gtest_filter overrides GTEST_FILTER after +load and C++ static init!"

echo "==> Running Host GoogleTest coexistence test (independent gtest-all.cc + GTestXCTest)..."
cat << 'EOF' > "${WORK_DIR}/coexist_main.mm"
#import <Foundation/Foundation.h>
#import <XCTest/XCTest.h>
#import "GTestXCTest.h"
#include "gtest/gtest.h"

@interface XCTestCoexistSuite : XCTestCase
@end
@implementation XCTestCoexistSuite
- (void)testKeptByXCTest {}
- (void)testExcludedByXCTest {}
@end

TEST(HostSuite, RunsIndependently) {
  EXPECT_EQ(2 + 2, 4);
}

TEST(HostSuite, FilteredOutByHostFlag) {
  FAIL() << "Should have been filtered out by host GTEST_FLAG(filter)";
}

int main(int argc, char** argv) {
  @autoreleasepool {
    // Launched with GTEST_FILTER=XCTestCoexistSuite.testKeptByXCTest in env.
    // Override host GoogleTest's filter via CLI to a completely different pattern.
    int host_argc = 2;
    char arg0[] = "coexist_test";
    char arg1[] = "--gtest_filter=HostSuite.RunsIndependently";
    char* host_argv[] = {arg0, arg1, nullptr};
    ::testing::InitGoogleTest(&host_argc, host_argv);

    if (GTEST_FLAG_GET(filter) != "HostSuite.RunsIndependently") {
      fprintf(stderr, "Host GTest filter corrupted: %s\n", GTEST_FLAG_GET(filter).c_str());
      return 2;
    }

    int host_rc = RUN_ALL_TESTS();
    if (host_rc != 0) {
      return host_rc;
    }

    // Verify libGTestXCTest.dylib retained its own completely isolated filter state!
    GXInstallXCTestSuiteFilter();
    XCTestSuite *root = [XCTestSuite testSuiteWithName:@"All tests"];
    XCTestSuite *bundle = [XCTestSuite testSuiteWithName:@"Coexist.xctest"];
    XCTestSuite *cls = [XCTestSuite testSuiteForTestCaseClass:[XCTestCoexistSuite class]];
    [bundle addTest:cls];
    [root addTest:bundle];

    NSArray<XCTest *> *selected = cls.tests;
    if (selected.count != 1 ||
        ![selected.firstObject.name containsString:@"testKeptByXCTest"]) {
      fprintf(stderr, "GTestXCTest filter was corrupted by host GoogleTest! got: %s\n",
              selected.description.UTF8String);
      return 3;
    }
    return 0;
  }
}
EOF

clang++ -std=c++17 -fobjc-arc \
  -I"${ROOT_DIR}/Sources/GTestXCTest/include" \
  -I"${ROOT_DIR}/Sources/GTestBridge/third_party/googletest/googletest" \
  -I"${ROOT_DIR}/Sources/GTestBridge/third_party/googletest/googletest/include" \
  -F"${XCTEST_FW_DIR}" \
  "${WORK_DIR}/coexist_main.mm" \
  "${ROOT_DIR}/Sources/GTestBridge/third_party/googletest/googletest/src/gtest-all.cc" \
  "${DYLIB_PATH}" \
  -Wl,-rpath,"${DYLIB_RPATH}" \
  -Wl,-rpath,"${XCTEST_FW_DIR}" \
  -framework Foundation \
  -framework XCTest \
  -o "${WORK_DIR}/coexist_test"

env -u GTEST_TOTAL_SHARDS -u GTEST_SHARD_INDEX -u GTEST_SHARD_STATUS_FILE \
  GTEST_FILTER="XCTestCoexistSuite.testKeptByXCTest" \
  "${WORK_DIR}/coexist_test"
echo "PASS: Host GoogleTest coexistence link + runtime isolation verified!"
