#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <googletest-git-ref> (e.g. v1.18.0)" >&2
  exit 1
fi

REF="$1"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_DIR="${ROOT_DIR}/Sources/GTestBridge/third_party/googletest"
TMP_DIR="$(mktemp -d /tmp/gx-gtest-update.XXXXXX)"
trap 'rm -rf "${TMP_DIR}"' EXIT

echo "==> Fetching google/googletest (${REF})..."
git clone --depth 1 --branch "${REF}" https://github.com/google/googletest.git "${TMP_DIR}/repo"
COMMIT_SHA="$(git -C "${TMP_DIR}/repo" rev-parse HEAD)"

echo "==> Updating vendored snapshot in ${TARGET_DIR}..."
rm -rf "${TARGET_DIR}"
mkdir -p "${TARGET_DIR}/googletest"
cp -R "${TMP_DIR}/repo/googletest/include" "${TARGET_DIR}/googletest/include"
cp -R "${TMP_DIR}/repo/googletest/src" "${TARGET_DIR}/googletest/src"
cp "${TMP_DIR}/repo/LICENSE" "${TARGET_DIR}/LICENSE"
printf "tag: %s\ncommit: %s\n" "${REF}" "${COMMIT_SHA}" > "${TARGET_DIR}/VERSION.txt"

echo "Updated vendored GoogleTest to ${REF} (${COMMIT_SHA})."
echo "Next steps: run 'swift test', './Scripts/audit_symbols.sh', and './Scripts/run_e2e_tests.sh'."
