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
import json
import os
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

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
        if not k.startswith("GTEST_") and k != "XML_OUTPUT_FILE"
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

# 12. xUnit XML report (GTEST_OUTPUT=xml:<file>) with upstream DISABLED_ parity
with tempfile.TemporaryDirectory() as tmpdir:
    xml_path = os.path.join(tmpdir, "default_report.xml")
    rc, executed, _, out = run_xctest({"GTEST_OUTPUT": f"xml:{xml_path}"})
    check("XML report run exits 0", rc == 0, out)
    check("XML report file created", os.path.exists(xml_path), out)

    tree = ET.parse(xml_path)
    root = tree.getroot()
    check("XML root is <testsuites>", root.tag == "testsuites", ET.tostring(root, encoding="unicode"))
    check("XML total tests == 12 (8 run + 4 suppressed DISABLED_)", root.attrib.get("tests") == "12", str(root.attrib))
    check("XML failures == 0", root.attrib.get("failures") == "0", str(root.attrib))
    check("XML disabled == 4", root.attrib.get("disabled") == "4", str(root.attrib))
    check("XML skipped == 0", root.attrib.get("skipped") == "0", str(root.attrib))

    xml_run = set()
    xml_suppressed = set()
    for suite in root.findall("testsuite"):
        for tc in suite.findall("testcase"):
            fq = f"{tc.attrib['classname']}.{tc.attrib['name']}"
            if tc.attrib.get("status") == "run" and tc.attrib.get("result") == "completed":
                xml_run.add(fq)
            elif tc.attrib.get("status") == "notrun" and tc.attrib.get("result") == "suppressed":
                xml_suppressed.add(fq)
    check("XML run tests match exact 8 enabled tests", xml_run == ENABLED_ALL, f"got={sorted(xml_run)}")
    check("XML suppressed tests match exact 4 DISABLED_ tests", xml_suppressed == DISABLED_ALL, f"got={sorted(xml_suppressed)}")

    # 13. GoogleTest JSON report (GTEST_OUTPUT=json:<file>)
    json_path = os.path.join(tmpdir, "default_report.json")
    rc, _, _, out = run_xctest({"GTEST_OUTPUT": f"json:{json_path}"})
    check("JSON report run exits 0", rc == 0, out)
    check("JSON report file created", os.path.exists(json_path), out)
    with open(json_path, "r", encoding="utf-8") as f:
        jdata = json.load(f)
    check("JSON total tests == 12", jdata.get("tests") == 12, str(jdata))
    check("JSON disabled == 4", jdata.get("disabled") == 4, str(jdata))
    check("JSON failures == 0", jdata.get("failures") == 0, str(jdata))
    check("JSON time ends with 's'", str(jdata.get("time", "")).endswith("s"), str(jdata))
    json_run = set()
    json_suppressed = set()
    for suite in jdata.get("testsuites", []):
        for tc in suite.get("testsuite", []):
            fq = f"{tc['classname']}.{tc['name']}"
            if tc.get("status") == "RUN" and tc.get("result") == "COMPLETED":
                json_run.add(fq)
            elif tc.get("status") == "NOTRUN" and tc.get("result") == "SUPPRESSED":
                json_suppressed.add(fq)
    check("JSON run tests match exact 8 enabled tests", json_run == ENABLED_ALL, f"got={sorted(json_run)}")
    check("JSON suppressed tests match exact 4 DISABLED_ tests", json_suppressed == DISABLED_ALL, f"got={sorted(json_suppressed)}")

    # 14. Bazel XML_OUTPUT_FILE + GTEST_ALSO_RUN_DISABLED_TESTS=1
    bazel_xml = os.path.join(tmpdir, "bazel.xml")
    rc, _, _, out = run_xctest({
        "XML_OUTPUT_FILE": bazel_xml,
        "GTEST_ALSO_RUN_DISABLED_TESTS": "1",
    })
    check("Bazel XML_OUTPUT_FILE + also_run_disabled exits 0", rc == 0, out)
    broot = ET.parse(bazel_xml).getroot()
    check("Bazel XML tests == 12 and disabled == 4", broot.attrib.get("tests") == "12" and broot.attrib.get("disabled") == "4", str(broot.attrib))
    brun = {
        f"{tc.attrib['classname']}.{tc.attrib['name']}"
        for s in broot.findall("testsuite")
        for tc in s.findall("testcase")
        if tc.attrib.get("status") == "run"
    }
    check("Bazel XML also_run_disabled runs all 12 tests", brun == ALL_TESTS, f"got={sorted(brun)}")

    # 15. Real XCTIssue (assertionFailure + thrownError) in XML & JSON
    fail_xml = os.path.join(tmpdir, "failures.xml")
    rc, _, _, out = run_xctest({
        "GTEST_FILTER": "SampleSwiftTests.SampleMathTests.*",
        "GTEST_OUTPUT": f"xml:{fail_xml}",
        "GX_TRIGGER_E2E_FAILURE": "1",
        "GX_TRIGGER_E2E_THROW": "1",
    })
    check("controlled failure run exits non-zero", rc != 0, out)
    check("failure XML created despite test failures", os.path.exists(fail_xml), out)
    froot = ET.parse(fail_xml).getroot()
    check("failure XML reports 2 failures", froot.attrib.get("failures") == "2", str(froot.attrib))
    fail_types = {}
    for s in froot.findall("testsuite"):
        for tc in s.findall("testcase"):
            f_elems = tc.findall("failure")
            if f_elems:
                fail_types[tc.attrib["name"]] = (
                    f_elems[0].attrib.get("type"),
                    f_elems[0].attrib.get("message", ""),
                    f_elems[0].text or "",
                )
    check(
        "testAdd recorded assertionFailure with file/line/message",
        "testAdd" in fail_types
        and fail_types["testAdd"][0] == "assertionFailure"
        and "SampleSwiftTests.swift:" in fail_types["testAdd"][1]
        and "Controlled E2E assertion failure" in fail_types["testAdd"][2],
        str(fail_types),
    )
    check(
        "testThrowsExample recorded thrownError with message",
        "testThrowsExample" in fail_types
        and fail_types["testThrowsExample"][0] == "thrownError"
        and "Controlled Swift thrown error" in fail_types["testThrowsExample"][2],
        str(fail_types),
    )

    fail_json = os.path.join(tmpdir, "failures.json")
    rc, _, _, out = run_xctest({
        "GTEST_FILTER": "SampleSwiftTests.SampleMathTests.*",
        "GTEST_OUTPUT": f"json:{fail_json}",
        "GX_TRIGGER_E2E_FAILURE": "1",
        "GX_TRIGGER_E2E_THROW": "1",
    })
    check("controlled failure JSON run exits non-zero", rc != 0, out)
    check("failure JSON created despite test failures", os.path.exists(fail_json), out)
    with open(fail_json, "r", encoding="utf-8") as f:
        fj = json.load(f)
    check("failure JSON reports 2 failures", fj.get("failures") == 2, str(fj))
    json_fail_types = {}
    for s in fj.get("testsuites", []):
        for tc in s.get("testsuite", []):
            if tc.get("failures"):
                json_fail_types[tc["name"]] = (
                    tc["failures"][0].get("type"),
                    tc["failures"][0].get("failure", ""),
                )
    check(
        "failure JSON recorded assertionFailure and thrownError",
        "testAdd" in json_fail_types
        and json_fail_types["testAdd"][0] == "assertionFailure"
        and "Controlled E2E assertion failure" in json_fail_types["testAdd"][1]
        and "testThrowsExample" in json_fail_types
        and json_fail_types["testThrowsExample"][0] == "thrownError"
        and "Controlled Swift thrown error" in json_fail_types["testThrowsExample"][1],
        str(json_fail_types),
    )

    # 15b. Real XCTExpectFailure is NOT recorded as a failure in XML
    exp_xml = os.path.join(tmpdir, "expected_failure.xml")
    rc, _, _, out = run_xctest({
        "GTEST_FILTER": "SampleSwiftTests.SampleMathTests.testAdd",
        "GTEST_OUTPUT": f"xml:{exp_xml}",
        "GX_TRIGGER_E2E_EXPECTED_FAILURE": "1",
    })
    check("XCTExpectFailure run exits 0", rc == 0, out)
    exproot = ET.parse(exp_xml).getroot()
    check(
        "XCTExpectFailure XML reports 1 test and 0 failures",
        exproot.attrib.get("tests") == "1" and exproot.attrib.get("failures") == "0",
        str(exproot.attrib),
    )

    # 15c. All-disabled filter run (0 runnable tests, 4 suppressed DISABLED_ tests)
    all_disabled_xml = os.path.join(tmpdir, "all_disabled.xml")
    rc, executed, _, out = run_xctest({
        "GTEST_FILTER": "*DISABLED*",
        "GTEST_OUTPUT": f"xml:{all_disabled_xml}",
    })
    check("all-disabled filter run exits 0", rc == 0, out)
    check("all-disabled filter executes 0 tests", len(executed) == 0, f"got={sorted(executed)}")
    adroot = ET.parse(all_disabled_xml).getroot()
    check(
        "all-disabled XML reports tests == 4, disabled == 4, failures == 0",
        adroot.attrib.get("tests") == "4"
        and adroot.attrib.get("disabled") == "4"
        and adroot.attrib.get("failures") == "0",
        str(adroot.attrib),
    )

    # 16. Real XCTSkip in XML & JSON
    skip_xml = os.path.join(tmpdir, "skip.xml")
    rc, _, _, out = run_xctest({
        "GTEST_FILTER": "SampleSwiftTests.SampleMathTests.testThrowsExample",
        "GTEST_OUTPUT": f"xml:{skip_xml}",
        "GX_TRIGGER_E2E_SKIP": "1",
    })
    check("XCTSkip run exits 0", rc == 0, out)
    sroot = ET.parse(skip_xml).getroot()
    check("XCTSkip XML reports skipped == 1 and failures == 0", sroot.attrib.get("skipped") == "1" and sroot.attrib.get("failures") == "0", str(sroot.attrib))
    skipped_tcs = [
        tc for s in sroot.findall("testsuite") for tc in s.findall("testcase")
        if tc.attrib.get("result") == "skipped" and tc.find("skipped") is not None
    ]
    check("XCTSkip XML emits <skipped> child on testThrowsExample", len(skipped_tcs) == 1 and skipped_tcs[0].attrib["name"] == "testThrowsExample", ET.tostring(sroot, encoding="unicode"))

    skip_json = os.path.join(tmpdir, "skip.json")
    rc, _, _, out = run_xctest({
        "GTEST_FILTER": "SampleSwiftTests.SampleMathTests.testThrowsExample",
        "GTEST_OUTPUT": f"json:{skip_json}",
        "GX_TRIGGER_E2E_SKIP": "1",
    })
    check("XCTSkip JSON run exits 0", rc == 0, out)
    with open(skip_json, "r", encoding="utf-8") as f:
        sj = json.load(f)
    stc = sj["testsuites"][0]["testsuite"][0]
    check("XCTSkip JSON emits SKIPPED + skipped array", stc.get("result") == "SKIPPED" and len(stc.get("skipped", [])) == 1, str(stc))

    # 17. Empty shard still emits valid tests=0 XML & JSON
    empty_xml = os.path.join(tmpdir, "empty.xml")
    rc, _, _, out = run_xctest({
        "GTEST_TOTAL_SHARDS": "100",
        "GTEST_SHARD_INDEX": "99",
        "GTEST_OUTPUT": f"xml:{empty_xml}",
    })
    check("empty shard XML run exits 0", rc == 0, out)
    check("empty shard XML created", os.path.exists(empty_xml), out)
    eroot = ET.parse(empty_xml).getroot()
    check("empty shard XML has tests == 0", eroot.attrib.get("tests") == "0", str(eroot.attrib))

    # 18. Parallel 3-shard processes writing into a shared directory (race-free directory mode)
    parallel_dir = os.path.join(tmpdir, "parallel_shards")
    os.makedirs(parallel_dir, exist_ok=True)
    base_env = {
        k: v for k, v in os.environ.items()
        if not k.startswith("GTEST_") and k != "XML_OUTPUT_FILE"
    }
    procs = []
    for idx in range(3):
        env_i = dict(base_env)
        env_i["GTEST_TOTAL_SHARDS"] = "3"
        env_i["GTEST_SHARD_INDEX"] = str(idx)
        env_i["GTEST_OUTPUT"] = f"xml:{parallel_dir}/"
        procs.append(subprocess.Popen([xctest_bin, bundle_path], env=env_i, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True))
    for idx, p in enumerate(procs):
        p_out, p_err = p.communicate()
        check(f"parallel shard {idx}/3 exits 0", p.returncode == 0, p_out + "\n" + p_err)

    all_entries = sorted(os.listdir(parallel_dir))
    xml_files = sorted(f for f in all_entries if f.endswith(".xml"))
    check("parallel 3-shard directory mode produces 3 distinct XML files and zero temp files", len(xml_files) == 3 and len(all_entries) == 3, f"files={all_entries}")
    par_run = []
    par_suppressed = []
    for fname in xml_files:
        proot = ET.parse(os.path.join(parallel_dir, fname)).getroot()
        for s in proot.findall("testsuite"):
            for tc in s.findall("testcase"):
                fq = f"{tc.attrib['classname']}.{tc.attrib['name']}"
                if tc.attrib.get("status") == "run":
                    par_run.append(fq)
                elif tc.attrib.get("status") == "notrun" and tc.attrib.get("result") == "suppressed":
                    par_suppressed.append(fq)
    check(
        "parallel 3-shard XML run union == exact 8 enabled tests (no duplicates)",
        len(par_run) == len(ENABLED_ALL) and set(par_run) == ENABLED_ALL,
        f"run={par_run}",
    )
    check(
        "parallel 3-shard XML suppressed union == exact 4 DISABLED_ tests (no duplicates)",
        len(par_suppressed) == len(DISABLED_ALL) and set(par_suppressed) == DISABLED_ALL,
        f"suppressed={par_suppressed}",
    )

print("All E2E XCTest discovery/filtering/sharding/reporting scenarios passed!")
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
    [root runTest];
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

CLI_XML_OUT="${WORK_DIR}/cli_override_report.xml"
env -u GTEST_TOTAL_SHARDS -u GTEST_SHARD_INDEX -u GTEST_SHARD_STATUS_FILE \
  GTEST_FILTER="EnvFilterThatMustBeOverridden.*" \
  GTEST_OUTPUT="json:${WORK_DIR}/must_not_be_created.json" \
  XML_OUTPUT_FILE="${WORK_DIR}/must_not_be_created.xml" \
  "${WORK_DIR}/cli_flags_test" \
  --gtest_filter=CLIHarnessTests.testMatchedByLongCommandLineFilter \
  --gtest_output="xml:${CLI_XML_OUT}"
if [[ ! -f "${CLI_XML_OUT}" ]]; then
  echo "FAIL: CLI --gtest_output did not create ${CLI_XML_OUT}" >&2
  exit 1
fi
if [[ -f "${WORK_DIR}/must_not_be_created.json" || -f "${WORK_DIR}/must_not_be_created.xml" ]]; then
  echo "FAIL: CLI --gtest_output did not override GTEST_OUTPUT / XML_OUTPUT_FILE" >&2
  exit 1
fi
echo "PASS: CLI --gtest_filter and --gtest_output override env vars after +load and C++ static init!"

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
