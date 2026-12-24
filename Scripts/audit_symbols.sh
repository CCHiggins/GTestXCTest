#!/usr/bin/env bash
set -euo pipefail

BIN_PATH="${1:-}"
if [[ -z "${BIN_PATH}" ]]; then
  BUILD_DIR="$(swift build --show-bin-path 2>/dev/null || true)"
  if [[ -n "${BUILD_DIR}" ]]; then
    if [[ -f "${BUILD_DIR}/libGTestXCTest.dylib" ]]; then
      BIN_PATH="${BUILD_DIR}/libGTestXCTest.dylib"
    elif [[ -f "${BUILD_DIR}/PackageFrameworks/GTestXCTest.framework/GTestXCTest" ]]; then
      BIN_PATH="${BUILD_DIR}/PackageFrameworks/GTestXCTest.framework/GTestXCTest"
    fi
  fi
fi

if [[ -z "${BIN_PATH}" ]]; then
  BIN_PATH="$(find .build -maxdepth 5 \( -name 'libGTestXCTest.dylib' -o -path '*/GTestXCTest.framework/GTestXCTest' \) -type f 2>/dev/null | head -n 1 || true)"
fi

if [[ -z "${BIN_PATH}" || ! -f "${BIN_PATH}" ]]; then
  echo "error: GTestXCTest dynamic binary not found (pass path as first argument or run swift build first)" >&2
  exit 1
fi

LEAKED=$(nm -gU "${BIN_PATH}" | grep -E '(_Z[NKTVIZGTh]+.*7testing)' || true)

if [[ -n "${LEAKED}" ]]; then
  echo "error: leaked internal GoogleTest symbols found in ${BIN_PATH}:" >&2
  echo "${LEAKED}" >&2
  exit 1
fi

echo "Symbol audit passed: zero leaked GoogleTest (testing::*) symbols in ${BIN_PATH}"
