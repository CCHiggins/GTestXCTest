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
DERIVED_DATA="${WORK_DIR}/DerivedData"
SIM_UDID="${IOS_SIMULATOR_UDID:-}"
SHUTDOWN_SIM_ON_EXIT=0

cleanup() {
  if [[ "${SHUTDOWN_SIM_ON_EXIT}" -eq 1 && -n "${SIM_UDID}" ]]; then
    echo "==> Shutting down pre-booted iOS Simulator (${SIM_UDID})..."
    xcrun simctl shutdown "${SIM_UDID}" >/dev/null 2>&1 || true
  fi
  rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

# Select an available iPhone simulator (preferring one that is already booted,
# otherwise picking the newest iOS runtime). Also reports whether it is already booted.
SIM_INFO="$("${PYTHON_BIN}" - "${SIM_UDID}" << 'PYEOF'
import json, subprocess, sys

requested_udid = sys.argv[1]
raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)

candidates = []
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    ver_part = runtime.rsplit("iOS-", 1)[-1]
    ver_tuple = tuple(int(x) for x in ver_part.split("-") if x.isdigit())
    for dev in devices:
        if not dev.get("isAvailable"):
            continue
        is_booted = 1 if dev.get("state") == "Booted" else 0
        if requested_udid:
            if dev.get("udid") == requested_udid:
                print(f"{dev['udid']}|{is_booted}|{dev.get('name', 'iPhone')}")
                sys.exit(0)
        elif "iPhone" in dev.get("name", ""):
            candidates.append((is_booted, ver_tuple, dev["name"], dev["udid"]))

if requested_udid:
    print(f"error: requested simulator UDID {requested_udid} not found", file=sys.stderr)
    sys.exit(1)

if not candidates:
    print("error: no available iPhone simulator found", file=sys.stderr)
    sys.exit(1)

candidates.sort(key=lambda item: (item[0], item[1], item[2]), reverse=True)
top = candidates[0]
print(f"{top[3]}|{top[0]}|{top[2]}")
PYEOF
)"

IFS='|' read -r SIM_UDID SIM_ALREADY_BOOTED SIM_NAME <<< "${SIM_INFO}"
DESTINATION="platform=iOS Simulator,id=${SIM_UDID}"
echo "==> Using iOS Simulator destination: ${SIM_NAME} (${DESTINATION})"

# Start booting the simulator BEFORE build-for-testing so cold simulator boot
# overlaps with Xcode compilation rather than stalling the first test run.
if [[ "${SIM_ALREADY_BOOTED}" -eq 0 ]]; then
  echo "==> Pre-booting iOS Simulator in background during build..."
  xcrun simctl boot "${SIM_UDID}" >/dev/null 2>&1 || true
  SHUTDOWN_SIM_ON_EXIT=1
else
  echo "==> iOS Simulator is already booted; reusing warm instance."
fi

echo "==> Building SampleiOSApp + SampleiOSAppTests for iOS Simulator..."
xcodebuild build-for-testing \
  -project "${PROJECT_PATH}" \
  -scheme "${SCHEME}" \
  -destination "${DESTINATION}" \
  -derivedDataPath "${DERIVED_DATA}" \
  -quiet

XCTESTRUN_PATH="$(find "${DERIVED_DATA}/Build/Products" -maxdepth 2 -name '*.xctestrun' -type f | head -n 1 || true)"
if [[ -z "${XCTESTRUN_PATH}" || ! -f "${XCTESTRUN_PATH}" ]]; then
  echo "error: could not locate generated .xctestrun file under ${DERIVED_DATA}/Build/Products" >&2
  exit 1
fi

echo "==> Waiting for iOS Simulator boot to complete..."
xcrun simctl bootstatus "${SIM_UDID}" -b

echo "==> Running real xcodebuild test-without-building scenarios using $(basename "${XCTESTRUN_PATH}")..."
"${PYTHON_BIN}" - "${XCTESTRUN_PATH}" "${DESTINATION}" "${WORK_DIR}" << 'PYEOF'
import json
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

xctestrun_path, destination, work_dir = sys.argv[1:4]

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

def run_xcodebuild(label, env_overrides=None):
    env = {
        k: v for k, v in os.environ.items()
        if not k.startswith("GTEST_")
        and not k.startswith("TEST_RUNNER_GTEST_")
        and k not in ("XML_OUTPUT_FILE", "TEST_RUNNER_XML_OUTPUT_FILE")
    }
    if env_overrides:
        env.update(env_overrides)
    # Using -xctestrun avoids re-opening the .xcodeproj and re-resolving the
    # Swift Package Graph on every scenario run.
    cmd = [
        "xcodebuild",
        "test-without-building",
        "-xctestrun", xctestrun_path,
        "-destination", destination,
        "-parallel-testing-enabled", "NO",
    ]
    start = time.monotonic()
    proc = subprocess.run(cmd, env=env, capture_output=True, text=True)
    elapsed = time.monotonic() - start
    print(f"--> Scenario '{label}' finished in {elapsed:.1f}s (rc={proc.returncode})", flush=True)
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
        print(f"FAIL: {name}\n{detail}", file=sys.stderr, flush=True)
        sys.exit(1)
    print(f"PASS: {name}", flush=True)

total_start = time.monotonic()

# 1. Default run: 6 enabled tests, 3 DISABLED_ tests skipped
rc, executed, out = run_xcodebuild("default")
check("iOS Simulator default run exits 0", rc == 0, out)
check("iOS Simulator default run executes exact 6 enabled tests", executed == ENABLED_ALL, f"got={sorted(executed)}\n{out[-2000:]}")

# 2. TEST_RUNNER_GTEST_ALSO_RUN_DISABLED_TESTS=1
rc, executed, out = run_xcodebuild("also_run_disabled_tests", {"TEST_RUNNER_GTEST_ALSO_RUN_DISABLED_TESTS": "1"})
check("iOS Simulator also_run_disabled_tests exits 0", rc == 0, out)
check("iOS Simulator also_run_disabled_tests executes all 9 tests", executed == ALL_TESTS, f"got={sorted(executed)}")

# 3. Swift module filter + negative exclusion
rc, executed, out = run_xcodebuild("swift_module_negative_filter", {"TEST_RUNNER_GTEST_FILTER": "SampleiOSAppTests.*:-*Slow*"})
expected_fast_swift = ENABLED_SWIFT - {"SampleiOSAppTests.SimulatorMathTests.testSlowMultiply"}
check("iOS Simulator swift module + negative filter exits 0", rc == 0, out)
check("iOS Simulator swift module + negative filter matches exact 3 tests", executed == expected_fast_swift, f"got={sorted(executed)}")

# 4. Exact Swift throws & async throws filter
rc, executed, out = run_xcodebuild("swift_throws_async_filter", {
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
rc, executed, out = run_xcodebuild("objc_exact_filter", {"TEST_RUNNER_GTEST_FILTER": "SimulatorObjCTests.testAlpha"})
check("iOS Simulator ObjC exact filter exits 0", rc == 0, out)
check("iOS Simulator ObjC exact filter matches only testAlpha", executed == {"SimulatorObjCTests.testAlpha"}, f"got={sorted(executed)}")

# 6. Full 2-way sharding + GTEST_SHARD_STATUS_FILE
shards = []
for idx in range(2):
    status_file = os.path.join(work_dir, f"ios_shard_{idx}.status")
    rc, executed, out = run_xcodebuild(f"shard_{idx}_of_2", {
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
    rc, executed, out = run_xcodebuild(f"filter_shard_{idx}_of_2", {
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

# 8. iOS Simulator Bazel XML_OUTPUT_FILE report
ios_xml_path = os.path.join(work_dir, "ios_bazel_report.xml")
rc, executed, out = run_xcodebuild("xml_output_file", {
    "TEST_RUNNER_XML_OUTPUT_FILE": ios_xml_path,
})
check("iOS Simulator XML_OUTPUT_FILE run exits 0", rc == 0, out)
check("iOS Simulator XML_OUTPUT_FILE report created", os.path.exists(ios_xml_path), out)
ios_xml_root = ET.parse(ios_xml_path).getroot()
check(
    "iOS Simulator XML report counts match (9 tests: 6 run + 3 suppressed DISABLED_, 0 failures)",
    ios_xml_root.attrib.get("tests") == "9"
    and ios_xml_root.attrib.get("disabled") == "3"
    and ios_xml_root.attrib.get("failures") == "0",
    str(ios_xml_root.attrib),
)
ios_xml_run = set()
ios_xml_suppressed = set()
for s in ios_xml_root.findall("testsuite"):
    for tc in s.findall("testcase"):
        fq = f"{tc.attrib['classname']}.{tc.attrib['name']}"
        if tc.attrib.get("status") == "run":
            ios_xml_run.add(fq)
        elif tc.attrib.get("status") == "notrun" and tc.attrib.get("result") == "suppressed":
            ios_xml_suppressed.add(fq)
check("iOS Simulator XML run tests match exact 6 enabled tests", ios_xml_run == ENABLED_ALL, f"got={sorted(ios_xml_run)}")
check("iOS Simulator XML suppressed tests match exact 3 DISABLED_ tests", ios_xml_suppressed == DISABLED_ALL, f"got={sorted(ios_xml_suppressed)}")

# 9. iOS Simulator JSON directory-mode report
ios_json_dir = os.path.join(work_dir, "ios_json_reports")
os.makedirs(ios_json_dir, exist_ok=True)
rc, executed, out = run_xcodebuild("json_directory_mode", {
    "TEST_RUNNER_GTEST_OUTPUT": f"json:{ios_json_dir}/",
})
check("iOS Simulator JSON directory-mode run exits 0", rc == 0, out)
ios_dir_entries = os.listdir(ios_json_dir)
json_files = [f for f in ios_dir_entries if f.endswith(".json")]
check("iOS Simulator JSON directory-mode created 1 .json file and zero temp files", len(json_files) == 1 and len(ios_dir_entries) == 1, f"files={ios_dir_entries}")
with open(os.path.join(ios_json_dir, json_files[0]), "r", encoding="utf-8") as f:
    ios_json = json.load(f)
check(
    "iOS Simulator JSON report counts match (9 tests, 3 disabled, 0 failures)",
    ios_json.get("tests") == 9 and ios_json.get("disabled") == 3 and ios_json.get("failures") == 0,
    str(ios_json),
)

total_elapsed = time.monotonic() - total_start
print(f"All real xcodebuild + iOS Simulator E2E smoke tests passed in {total_elapsed:.1f}s!", flush=True)
PYEOF
