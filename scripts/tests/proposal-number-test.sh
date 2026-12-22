#!/bin/bash
# Offline regression tests for proposal numbering in the Create Release PR
# flow (scripts/create-release-pr.sh and determine_file_paths in
# scripts/orchestrate-release.sh): a new proposal is numbered one past the
# larger of the highest proposals/NNN-*.json file (upgrade or not) and the
# latest proposal id on chain; an existing *-upgrade-<version>.json is reused;
# a failed chain read falls back to the files with a warning.
#
# Nothing here touches the network. curl is replaced by a stub on PATH
# (create-release-pr.sh runs as a child process); any call it does not expect
# fails the test.
#
# Usage: bash scripts/tests/proposal-number-test.sh
# SCRIPTS_DIR=<path> runs the cases against another copy of scripts/.

set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
SCRIPTS_DIR="${SCRIPTS_DIR:-$REPO_ROOT/scripts}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

API="https://api.fixture.invalid"
PASSED=0
FAILED=0

FIXTURE_HEIGHT="12345000"
FIXTURE_NETWORK="xion-testnet-2"
SHA=$(printf 'a%.0s' {1..64})
export DARWIN_AMD64_CHECKSUM="$SHA" DARWIN_ARM64_CHECKSUM="$SHA"
export LINUX_AMD64_CHECKSUM="$SHA" LINUX_ARM64_CHECKSUM="$SHA"

# ---------------------------------------------------------------------------
# curl stub on PATH. FIXTURE_CHAIN selects the gov endpoint's answer:
#   id:<n>   latest proposal id n      empty    no proposals on chain
#   down     transport failure         http500  server error (curl -f exits 22)
#   garbage  HTTP 200 with an HTML body
# ---------------------------------------------------------------------------
mkdir -p "$WORK/bin"
cat > "$WORK/bin/curl" <<'CURL'
#!/bin/bash
printf 'curl %s\n' "$*" >> "$STUB_LOG"
url=""
for arg in "$@"; do
  case "$arg" in http*) url="$arg" ;; esac
done
case "$url" in
  "$FIXTURE_API/cosmos/gov/v1/proposals?pagination.reverse=true&pagination.limit=1"*) ;;
  *)
    echo "UNEXPECTED_CALL curl $url" >> "$STUB_LOG"
    echo "stub: unexpected curl to $url" >&2
    exit 99
    ;;
esac
case "${FIXTURE_CHAIN:-}" in
  id:*) printf '{"proposals":[{"id":"%s","status":"PROPOSAL_STATUS_PASSED"}],"pagination":{"next_key":"x","total":"0"}}\n' "${FIXTURE_CHAIN#id:}" ;;
  empty) printf '{"proposals":[],"pagination":{"next_key":null,"total":"0"}}\n' ;;
  down) echo "curl: (6) Could not resolve host: api.fixture.invalid" >&2; exit 6 ;;
  http500) echo "curl: (22) The requested URL returned error: 500" >&2; exit 22 ;;
  garbage) printf '<!DOCTYPE html><html><body>oops</body></html>\n' ;;
  *) echo "UNEXPECTED_CALL curl without FIXTURE_CHAIN" >> "$STUB_LOG"; exit 99 ;;
esac
CURL
chmod +x "$WORK/bin/curl"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
pass() { PASSED=$((PASSED + 1)); echo "ok - $1"; }
fail() {
  FAILED=$((FAILED + 1))
  echo "not ok - $1: $2"
  if [ -f "$WORK/.last-output" ]; then sed 's/^/    | /' "$WORK/.last-output"; fi
}

# new_sandbox <name> [proposal file]...: a copy of the repository with the
# given proposals (or the repository's own proposals/ when none are named).
new_sandbox() {
  local name="$1" dir
  shift
  dir="$WORK/sandbox-$(printf '%s' "$name" | tr -c 'A-Za-z0-9' '-')"
  mkdir -p "$dir/.github/workflows" "$dir/proposals"
  cp -R "$SCRIPTS_DIR" "$dir/scripts"
  cp -R "$REPO_ROOT/.github/workflows/templates" "$dir/.github/workflows/"
  cp -R "$REPO_ROOT/releases" "$REPO_ROOT/release_notes" "$dir/"
  if [ $# -eq 0 ]; then
    cp "$REPO_ROOT"/proposals/*.json "$dir/proposals/"
  else
    local f
    for f in "$@"; do echo '{"messages":[],"title":"fixture"}' > "$dir/proposals/$f"; done
  fi
  echo "$dir"
}

# run_in <sandbox> <command...>: runs with the stub curl first on PATH.
# Sets CASE_STATUS; output in $WORK/.last-output, stub calls in $WORK/.stub-log.
run_in() {
  local dir="$1"
  shift
  : > "$WORK/.stub-log"
  CASE_STATUS=0
  (
    cd "$dir"
    export PATH="$WORK/bin:$PATH" STUB_LOG="$WORK/.stub-log" FIXTURE_API="$API"
    export FIXTURE_CHAIN="${FIXTURE_CHAIN:-}" NETWORK_NAME="$FIXTURE_NETWORK"
    "$@"
  ) > "$WORK/.last-output" 2>&1 || CASE_STATUS=$?
}

unexpected_calls() { grep -h 'UNEXPECTED_CALL' "$WORK/.stub-log" || true; }

# expect_create <name> <tag> <expected file> [--warn] [--no-api] -- <proposal files...>
# Runs create-release-pr.sh and checks the proposal number and file it wrote.
expect_create() {
  local name="$1" tag="$2" expected="$3" want_warn=false api="$API" dir num
  shift 3
  while [ "$1" != "--" ]; do
    case "$1" in --warn) want_warn=true ;; --no-api) api="" ;; esac
    shift
  done
  shift
  dir=$(new_sandbox "create $name" "$@")
  XION_API_URL="$api" run_in "$dir" env XION_API_URL="$api" ./scripts/create-release-pr.sh "$FIXTURE_HEIGHT" 1000000000uxion false "$tag"
  num=$(grep '^Proposal number:' "$WORK/.last-output" | sed 's/Proposal number: //' || true)
  local bad
  bad=$(unexpected_calls)
  if [ "$CASE_STATUS" -ne 0 ]; then
    fail "create-release-pr.sh: $name" "exit $CASE_STATUS"
  elif [ -n "$bad" ]; then
    fail "create-release-pr.sh: $name" "$bad"
  elif [ "proposals/$num-upgrade-${tag%%.*}.json" != "$expected" ] || [ ! -f "$dir/$expected" ]; then
    fail "create-release-pr.sh: $name" "wanted $expected, got proposal number '$num' ($(cd "$dir" && ls proposals | tr '\n' ' '))"
  elif [ "$(jq -r '.messages[0].plan.name' "$dir/$expected")" != "${tag%%.*}" ]; then
    fail "create-release-pr.sh: $name" "$expected is not the ${tag%%.*} upgrade proposal"
  elif [ "$want_warn" = true ] && ! grep -q 'WARNING' "$WORK/.last-output"; then
    fail "create-release-pr.sh: $name" "no warning for the unread chain"
  elif [ "$want_warn" = false ] && grep -q 'WARNING' "$WORK/.last-output"; then
    fail "create-release-pr.sh: $name" "unexpected warning"
  else
    pass "create-release-pr.sh: $name"
  fi
}

# expect_paths <name> <version> <expected file> [--warn] -- <proposal files...>
# Runs determine_file_paths from orchestrate-release.sh.
expect_paths() {
  local name="$1" version="$2" expected="$3" want_warn=false dir got
  shift 3
  while [ "$1" != "--" ]; do
    case "$1" in --warn) want_warn=true ;; esac
    shift
  done
  shift
  dir=$(new_sandbox "paths $name" "$@")
  run_in "$dir" env VERSION="$version" XION_API_URL="$API" bash -ec \
    'source ./scripts/orchestrate-release.sh; determine_file_paths; echo "PROPOSAL_FILE=$PROPOSAL_FILE"'
  got=$(grep '^PROPOSAL_FILE=' "$WORK/.last-output" | sed 's/^PROPOSAL_FILE=//' || true)
  local bad
  bad=$(unexpected_calls)
  if [ "$CASE_STATUS" -ne 0 ]; then
    fail "determine_file_paths: $name" "exit $CASE_STATUS"
  elif [ -n "$bad" ]; then
    fail "determine_file_paths: $name" "$bad"
  elif [ "$got" != "$expected" ]; then
    fail "determine_file_paths: $name" "wanted $expected, got '$got'"
  elif [ "$want_warn" = true ] && ! grep -q 'WARNING' "$WORK/.last-output"; then
    fail "determine_file_paths: $name" "no warning for the unread chain"
  else
    pass "determine_file_paths: $name"
  fi
}

echo "# Scripts under test: $SCRIPTS_DIR"

# ---------------------------------------------------------------------------
# Numbering
# ---------------------------------------------------------------------------
# Testnet as of v35: feature-test and DKIM proposals (70-74) after the last
# upgrade (69).
TESTNET_TAIL=(068-upgrade-v34.json 069-upgrade-v35.json 070-v35-feature-test.json 071-v35-dkim-1024-rejection.json 072-v35-feature-test-expedited.json 073-v35-dkim-1024-rejection-expedited.json 074-dkim-burnt-com-google2026.json)

FIXTURE_CHAIN=id:74 expect_create "non-upgrade proposals hold the highest numbers" v36.0.0-rc1 proposals/075-upgrade-v36.json -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=id:74 expect_paths "non-upgrade proposals hold the highest numbers" v36 proposals/075-upgrade-v36.json -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=id:76 expect_create "chain ahead of the proposal files" v36.0.0-rc1 proposals/077-upgrade-v36.json -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=id:76 expect_paths "chain ahead of the proposal files" v36 proposals/077-upgrade-v36.json -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=id:60 expect_create "proposal files ahead of the chain" v36.0.0 proposals/075-upgrade-v36.json -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=empty expect_create "no proposals on chain" v36.0.0 proposals/075-upgrade-v36.json -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=down expect_create "chain unreachable falls back to the files" v36.0.0-rc1 proposals/075-upgrade-v36.json --warn -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=down expect_paths "chain unreachable falls back to the files" v36 proposals/075-upgrade-v36.json --warn -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=http500 expect_create "chain HTTP 500 falls back to the files" v36.0.0-rc1 proposals/075-upgrade-v36.json --warn -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=garbage expect_create "chain non-JSON body falls back to the files" v36.0.0-rc1 proposals/075-upgrade-v36.json --warn -- "${TESTNET_TAIL[@]}"
expect_create "no API URL numbers from the files" v36.0.0-rc1 proposals/075-upgrade-v36.json --warn --no-api -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=id:80 expect_create "existing upgrade file for the version is reused" v35.0.1-rc1 proposals/069-upgrade-v35.json -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=id:80 expect_paths "existing upgrade file for the version is reused" v35 proposals/069-upgrade-v35.json -- "${TESTNET_TAIL[@]}"
FIXTURE_CHAIN=id:0 expect_create "first proposal" v36.0.0 proposals/001-upgrade-v36.json -- README.json

# The repository's own proposals/, with the chain at the highest file. The
# expected number is read from the file names here, so adding a proposal does not
# fail this test, and v999 never matches an existing upgrade file.
REPO_MAX=$(find "$REPO_ROOT/proposals" -name '*.json' -exec basename {} \; | sed -nE 's/^0*([0-9]+)[-_].*/\1/p' | sort -n | tail -n 1)
REPO_NEXT=$(printf 'proposals/%03d-upgrade-v999.json' "$((REPO_MAX + 1))")
FIXTURE_CHAIN="id:$REPO_MAX" expect_create "this repository's proposals" v999.0.0 "$REPO_NEXT" --
FIXTURE_CHAIN="id:$REPO_MAX" expect_paths "this repository's proposals" v999 "$REPO_NEXT" --

echo ""
echo "# $PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]
