#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT_PATH="${ROOT_DIR}/Fixtures/SampleiOSApp/SampleiOSApp.xcodeproj"
SCHEME="SampleiOSApp"

PYTHON_BIN="/usr/bin/python3"
if [[ ! -x "${PYTHON_BIN}" ]]; then
  PYTHON_BIN="python3"
fi

WORK_DIR="$(mktemp -d /tmp/gx-ios-e2e.XXXXXX)"
trap 'rm -rf "${WORK_DIR}"' EXIT
DERIVED_DATA="${WORK_DIR}/DerivedData"

SIM_UDID="${IOS_SIMULATOR_UDID:-}"
if [[ -z "${SIM_UDID}" ]]; then
  SIM_UDID="$("${PYTHON_BIN}" - << 'PYEOF'
import json, subprocess, sys

raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)
candidates = []
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    # Extract numeric version tuple from runtime identifier (e.g. SimRuntime.iOS-27-3)
    ver_part = runtime.rsplit("iOS-", 1)[-1]
    ver_tuple = tuple(int(x) for x in ver_part.split("-") if x.isdigit())
    for dev in devices:
        if dev.get("isAvailable") and "iPhone" in dev.get("name", ""):
            candidates.append((ver_tuple, dev["name"], dev["udid"]))

if not candidates:
    print("error: no available iPhone simulator found", file=sys.stderr)
    sys.exit(1)

candidates.sort(key=lambda item: (item[0], item[1]), reverse=True)
print(candidates[0][2])
PYEOF
)"
fi

DESTINATION="platform=iOS Simulator,id=${SIM_UDID}"
echo "==> Using iOS Simulator destination: ${DESTINATION}"

echo "==> Building SampleiOSApp + SampleiOSAppTests for iOS Simulator..."
xcodebuild build-for-testing \
  -project "${PROJECT_PATH}" \
  -scheme "${SCHEME}" \
  -destination "${DESTINATION}" \
  -derivedDataPath "${DERIVED_DATA}" \
  -quiet

echo "==> Running real xcodebuild test-without-building scenarios on iOS Simulator..."
"${PYTHON_BIN}" - "${PROJECT_PATH}" "${SCHEME}" "${DESTINATION}" "${DERIVED_DATA}" "${WORK_DIR}" << 'PYEOF'
import os
import re
import subprocess
import sys

project_path, scheme, destination, derived_data, work_dir = sys.argv[1:6]

ENABLED_SWIFT = {
    "SampleiOSAppTests.SimulatorMathTests.testAdd",
    "SampleiOSAppTests.SimulatorMathTests.testSlowMultiply",
    "SampleiOSAppTests.SimulatorMathTests.testThrowsExample",
    "SampleiOSAppTests.SimulatorMathTests.testAsyncThrowsExample",
}

ENABLED_OBJC = {
    "SimulatorObjCTests.testAlpha",
    "SimulatorObjCTests.testBetaSlow",
}

ENABLED_ALL = ENABLED_SWIFT | ENABLED_OBJC

DISABLED_ALL = {
    "SampleiOSAppTests.SimulatorMathTests.testDISABLED_Divide",
    "SampleiOSAppTests.DISABLED_SimulatorQuarantinedTests.testQuarantined",
    "SimulatorObjCTests.testDISABLED_Gamma",
}

ALL_TESTS = ENABLED_ALL | DISABLED_ALL

# Match both classic XCTest output ("Test Case '-[Class method]' passed") and
# newer Xcode parallel/modern output ("Test case 'Class.method()' passed").
CLASSIC_RE = re.compile(r"Test Case '-\[([^\s\]]+)\s+([^\s\]]+)\]' passed")
MODERN_RE = re.compile(r"Test case '([A-Za-z0-9_.]+\.[A-Za-z0-9_]+)\(\)' passed")

def normalize_test_name(cls, method):
    # xcodebuild sometimes omits the Swift module prefix in test output lines;
    # normalize known Swift classes back to SampleiOSAppTests.<Class>.<method>.
    if cls in ("SimulatorMathTests", "DISABLED_SimulatorQuarantinedTests"):
        cls = f"SampleiOSAppTests.{cls}"
    return f"{cls}.{method}"

def run_xcodebuild(env_overrides=None):
    env = {
        k: v for k, v in os.environ.items()
        if not k.startswith("GTEST_") and not k.startswith("TEST_RUNNER_GTEST_")
    }
    if env_overrides:
        env.update(env_overrides)
    cmd = [
        "xcodebuild",
        "test-without-building",
        "-project", project_path,
        "-scheme", scheme,
        "-destination", destination,
        "-derivedDataPath", derived_data,
        "-parallel-testing-enabled", "NO",
    ]
    proc = subprocess.run(cmd, env=env, capture_output=True, text=True)
    combined = proc.stdout + "\n" + proc.stderr
    executed = set()
    for m in CLASSIC_RE.finditer(combined):
        executed.add(normalize_test_name(m.group(1), m.group(2)))
    for m in MODERN_RE.finditer(combined):
        full = m.group(1)
        cls, method = full.rsplit(".", 1)
        executed.add(normalize_test_name(cls, method))
    return proc.returncode, executed, combined

def check(name, cond, detail=""):
    if not cond:
        print(f"FAIL: {name}\n{detail}", file=sys.stderr)
        sys.exit(1)
    print(f"PASS: {name}")

# 1. Default run: 6 enabled tests, 3 DISABLED_ tests skipped
rc, executed, out = run_xcodebuild()
check("iOS Simulator default run exits 0", rc == 0, out)
check("iOS Simulator default run executes exact 6 enabled tests", executed == ENABLED_ALL, f"got={sorted(executed)}\n{out[-2000:]}")

# 2. TEST_RUNNER_GTEST_ALSO_RUN_DISABLED_TESTS=1
rc, executed, out = run_xcodebuild({"TEST_RUNNER_GTEST_ALSO_RUN_DISABLED_TESTS": "1"})
check("iOS Simulator also_run_disabled_tests exits 0", rc == 0, out)
check("iOS Simulator also_run_disabled_tests executes all 9 tests", executed == ALL_TESTS, f"got={sorted(executed)}")

# 3. Swift module filter + negative exclusion
rc, executed, out = run_xcodebuild({"TEST_RUNNER_GTEST_FILTER": "SampleiOSAppTests.*:-*Slow*"})
expected_fast_swift = ENABLED_SWIFT - {"SampleiOSAppTests.SimulatorMathTests.testSlowMultiply"}
check("iOS Simulator swift module + negative filter exits 0", rc == 0, out)
check("iOS Simulator swift module + negative filter matches exact 3 tests", executed == expected_fast_swift, f"got={sorted(executed)}")

# 4. Exact Swift throws & async throws filter
rc, executed, out = run_xcodebuild({
    "TEST_RUNNER_GTEST_FILTER": "SampleiOSAppTests.SimulatorMathTests.testThrowsExample:SampleiOSAppTests.SimulatorMathTests.testAsyncThrowsExample",
})
check("iOS Simulator swift throws & async throws exact filter exits 0", rc == 0, out)
check(
    "iOS Simulator swift throws & async throws filter matches both methods",
    executed == {
        "SampleiOSAppTests.SimulatorMathTests.testThrowsExample",
        "SampleiOSAppTests.SimulatorMathTests.testAsyncThrowsExample",
    },
    f"got={sorted(executed)}",
)

# 5. Objective-C exact filter
rc, executed, out = run_xcodebuild({"TEST_RUNNER_GTEST_FILTER": "SimulatorObjCTests.testAlpha"})
check("iOS Simulator ObjC exact filter exits 0", rc == 0, out)
check("iOS Simulator ObjC exact filter matches only testAlpha", executed == {"SimulatorObjCTests.testAlpha"}, f"got={sorted(executed)}")

# 6. Full 2-way sharding + GTEST_SHARD_STATUS_FILE
shards = []
for idx in range(2):
    status_file = os.path.join(work_dir, f"ios_shard_{idx}.status")
    rc, executed, out = run_xcodebuild({
        "TEST_RUNNER_GTEST_TOTAL_SHARDS": "2",
        "TEST_RUNNER_GTEST_SHARD_INDEX": str(idx),
        "TEST_RUNNER_GTEST_SHARD_STATUS_FILE": status_file,
    })
    check(f"iOS Simulator shard {idx}/2 exits 0", rc == 0, out)
    check(f"iOS Simulator shard {idx}/2 creates GTEST_SHARD_STATUS_FILE", os.path.exists(status_file), out)
    check(f"iOS Simulator shard {idx}/2 executes 3 tests", len(executed) == 3, f"got={sorted(executed)}")
    shards.append(executed)

check("iOS Simulator 2-way shard union equals all 6 enabled tests", (shards[0] | shards[1]) == ENABLED_ALL, f"shards={shards}")
check("iOS Simulator 2-way shards are disjoint", len(shards[0] & shards[1]) == 0, f"shards={shards}")

# 7. Combined filter + 2-way sharding
swift_shards = []
for idx in range(2):
    rc, executed, out = run_xcodebuild({
        "TEST_RUNNER_GTEST_FILTER": "SampleiOSAppTests.*",
        "TEST_RUNNER_GTEST_TOTAL_SHARDS": "2",
        "TEST_RUNNER_GTEST_SHARD_INDEX": str(idx),
    })
    check(f"iOS Simulator filter+shard {idx}/2 exits 0", rc == 0, out)
    check(f"iOS Simulator filter+shard {idx}/2 executes 2 tests", len(executed) == 2, f"got={sorted(executed)}")
    swift_shards.append(executed)

check(
    "iOS Simulator filter+shard union equals all 4 enabled Swift tests with zero overlap",
    (swift_shards[0] | swift_shards[1]) == ENABLED_SWIFT and len(swift_shards[0] & swift_shards[1]) == 0,
    f"shards={swift_shards}",
)

print("All real xcodebuild + iOS Simulator E2E smoke tests passed!")
PYEOF
