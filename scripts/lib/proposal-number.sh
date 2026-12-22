#!/bin/bash
# Proposal numbering shared by create-release-pr.sh and orchestrate-release.sh.
#
# A new proposal file takes the number after the larger of:
#   - the highest NNN prefix of any proposals/NNN-*.json file (upgrade or not), and
#   - the latest proposal id on chain (GET <api>/cosmos/gov/v1/proposals,
#     newest first).
# Counting only *-upgrade-vN.json files skipped non-upgrade proposals and reused
# ids the chain had already assigned (v35 was numbered 068 on mainnet, where
# proposal 68 is a store-code proposal).
#
# If the chain cannot be read, the file maximum is used and a warning is
# printed; the run does not fail. Diagnostics go to stderr, so callers can
# capture the number with $(next_proposal_number ...).
#
# Source this file; it defines functions only.

proposal_number_warn() {
  echo "⚠️  WARNING: $*" >&2
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    echo "::warning title=Proposal number::$*" >&2
  fi
}

# highest_proposal_file_number <proposals_dir>: prints the highest numeric
# prefix among <dir>/NNN-*.json (older files use NNN_*.json), or 0 when there
# is none.
highest_proposal_file_number() {
  local dir="$1" max=0 f name n
  for f in "$dir"/[0-9]*.json; do
    [ -f "$f" ] || continue
    name=$(basename "$f")
    [[ "$name" =~ ^([0-9]+)[-_] ]] || continue
    n=$((10#${BASH_REMATCH[1]}))
    if [ "$n" -gt "$max" ]; then max="$n"; fi
  done
  echo "$max"
}

# latest_chain_proposal_id <api_url>: prints the newest proposal id on chain
# (0 when the chain has none). Returns non-zero when the chain cannot be read.
latest_chain_proposal_id() {
  local api="${1%/}" body id
  [ -n "$api" ] || return 1
  # The cache-buster keeps a stale Cloudflare copy from reporting an old id.
  body=$(curl -sS -f --connect-timeout 10 --max-time 30 \
    -H 'accept: application/json' -H 'cache-control: no-cache' \
    "$api/cosmos/gov/v1/proposals?pagination.reverse=true&pagination.limit=1&cb=$(date +%s)") || return 1
  id=$(printf '%s' "$body" | jq -r 'if (.proposals | type) == "array" then (.proposals[0].id // "0") else empty end' 2>/dev/null) || return 1
  [[ "$id" =~ ^[0-9]+$ ]] || return 1
  echo "$((10#$id))"
}

# next_proposal_number <proposals_dir> [api_url]: prints the next proposal
# number, zero-padded to three digits.
next_proposal_number() {
  local dir="$1" api="${2:-}" file_max chain_max="" highest
  file_max=$(highest_proposal_file_number "$dir")
  if [ -z "$api" ]; then
    proposal_number_warn "XION_API_URL is not set; numbering from proposal files only (highest file: $file_max)"
  elif chain_max=$(latest_chain_proposal_id "$api"); then
    echo "Latest proposal on chain: $chain_max; highest proposal file: $file_max" >&2
  else
    chain_max=""
    proposal_number_warn "could not read the latest proposal id from $api; numbering from proposal files only (highest file: $file_max)"
  fi
  highest="$file_max"
  if [ -n "$chain_max" ] && [ "$chain_max" -gt "$highest" ]; then highest="$chain_max"; fi
  printf '%03d\n' $((highest + 1))
}
