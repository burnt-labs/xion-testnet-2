#!/bin/bash
# All-in-one release orchestration script
# Consolidates all workflow logic into a single executable script with functions

set -e

# ============================================================================
# CONFIGURATION
# ============================================================================
RELEASE_TAG="${RELEASE_TAG:-}"
XION_API_URL="${XION_API_URL:-}"
MINTSCAN_CHAIN_ID="${MINTSCAN_CHAIN_ID:-}"
NETWORK_NAME="${NETWORK_NAME:-}"
TARGET_BRANCH="${TARGET_BRANCH:-}"
DEPOSIT="${DEPOSIT:-1000000000uxion}"
EXPEDITED="${EXPEDITED:-false}"
UPGRADE_WINDOW_SECONDS="${UPGRADE_WINDOW_SECONDS:-172800}"
PLACEHOLDER_CHECKSUM="${PLACEHOLDER_CHECKSUM:---ADD-HERE-YOUR-VALUE--}"
GITHUB_TOKEN="${GITHUB_TOKEN:-}"
RUN_NUMBER="${RUN_NUMBER:-0}"
COMMIT_SHA="${COMMIT_SHA:-}"

# ============================================================================
# FUNCTIONS
# ============================================================================

setup_release_branch() {
  echo "📋 Setting up release branch..."

  VERSION_NUM=$(echo "$RELEASE_TAG" | sed -E 's/^v([0-9]+)\..*/\1/')
  VERSION="v${VERSION_NUM}"
  # Use upgrade/ prefix instead of release/ to avoid ruleset that requires PRs on release/** branches
  BRANCH_NAME="upgrade/$RELEASE_TAG"

  git config --local user.email "action@github.com"
  git config --local user.name "GitHub Action"
  git fetch origin

  if git ls-remote --heads origin "$BRANCH_NAME" | grep -q "$BRANCH_NAME"; then
    echo "Remote branch $BRANCH_NAME exists, checking out..."
    if git show-ref --verify --quiet refs/heads/"$BRANCH_NAME"; then
      git checkout "$BRANCH_NAME"
    else
      git checkout -b "$BRANCH_NAME" origin/"$BRANCH_NAME"
    fi
    git pull origin "$BRANCH_NAME"
  else
    echo "Creating new branch $BRANCH_NAME"
    git checkout -b "$BRANCH_NAME"
  fi

  echo "✅ Branch: $BRANCH_NAME, Version: $VERSION"
}

calculate_upgrade_height() {
  echo "📋 Calculating upgrade height..."

  API_RESPONSE=$(curl -s -X GET "$XION_API_URL/cosmos/base/tendermint/v1beta1/blocks/latest" -H 'accept: application/json')
  CURRENT_BLOCK=$(echo "$API_RESPONSE" | jq -r '.block.header.height // empty')
  CURRENT_TIME=$(echo "$API_RESPONSE" | jq -r '.block.header.time // empty')

  if [ -z "$CURRENT_BLOCK" ] || [ "$CURRENT_BLOCK" = "null" ]; then
    echo "❌ ERROR: Cannot fetch current block height"
    exit 1
  fi

  OLD_BLOCK=$((CURRENT_BLOCK - 10000))
  OLD_BLOCK_INFO=$(curl -s -X GET "$XION_API_URL/cosmos/base/tendermint/v1beta1/blocks/$OLD_BLOCK" -H 'accept: application/json' | jq -r '.block.header.time // empty')

  CURRENT_TIMESTAMP=$(date -d "$CURRENT_TIME" +%s)
  OLD_TIMESTAMP=$(date -d "$OLD_BLOCK_INFO" +%s)
  TIME_DIFF=$((CURRENT_TIMESTAMP - OLD_TIMESTAMP))
  AVERAGE_BLOCK_TIME=$(echo "scale=2; $TIME_DIFF / 10000" | bc)

  BLOCKS_IN_WINDOW=$(echo "scale=0; $UPGRADE_WINDOW_SECONDS / $AVERAGE_BLOCK_TIME" | bc)
  TARGET_BLOCKS=$((BLOCKS_IN_WINDOW + CURRENT_BLOCK))
  CALCULATED_HEIGHT=$(( (TARGET_BLOCKS + 500) / 1000 * 1000 ))

  echo "✅ Upgrade height: $CALCULATED_HEIGHT"
}

fetch_release_checksums() {
  echo "📋 Fetching release checksums..."

  CHECKSUMS_URL="https://github.com/burnt-labs/xion/releases/download/$RELEASE_TAG/xiond-${RELEASE_TAG#v}-checksums.txt"
  HTTP_CODE=$(curl -sL -w "%{http_code}" "$CHECKSUMS_URL" -o checksums_temp.txt)

  if [ "${HTTP_CODE: -3}" = "200" ]; then
    DARWIN_AMD64_CHECKSUM=$(grep -E "_darwin_amd64\.tar\.gz$" checksums_temp.txt | awk '{print $1}')
    DARWIN_ARM64_CHECKSUM=$(grep -E "_darwin_arm64\.tar\.gz$" checksums_temp.txt | awk '{print $1}')
    LINUX_AMD64_CHECKSUM=$(grep -E "_linux_amd64\.tar\.gz$" checksums_temp.txt | awk '{print $1}')
    LINUX_ARM64_CHECKSUM=$(grep -E "_linux_arm64\.tar\.gz$" checksums_temp.txt | awk '{print $1}')
    echo "✅ Real checksums fetched"
  else
    echo "⚠️  Checksums not available for $RELEASE_TAG (HTTP ${HTTP_CODE: -3})"
    echo "    This is expected for future releases not yet published"
    echo "    URL: $CHECKSUMS_URL"
    DARWIN_AMD64_CHECKSUM="$PLACEHOLDER_CHECKSUM"
    DARWIN_ARM64_CHECKSUM="$PLACEHOLDER_CHECKSUM"
    LINUX_AMD64_CHECKSUM="$PLACEHOLDER_CHECKSUM"
    LINUX_ARM64_CHECKSUM="$PLACEHOLDER_CHECKSUM"
    echo "    Using placeholder checksums"
  fi

  # create-release-pr.sh reads these from the environment
  export DARWIN_AMD64_CHECKSUM DARWIN_ARM64_CHECKSUM LINUX_AMD64_CHECKSUM LINUX_ARM64_CHECKSUM

  rm -f checksums_temp.txt
}

fetch_github_comparison() {
  echo "📋 Fetching GitHub comparison data..."

  CURRENT_MAJOR=$(echo "$RELEASE_TAG" | sed -E 's/^v([0-9]+)\..*/\1/')
  PREVIOUS_MAJOR=$((CURRENT_MAJOR - 1))
  PREVIOUS_VERSION="v${PREVIOUS_MAJOR}.0.0"

  CURRENT_TAG_EXISTS=$(curl -s -H "Authorization: token $GITHUB_TOKEN" \
    "https://api.github.com/repos/burnt-labs/xion/git/refs/tags/$RELEASE_TAG" | \
    jq -r '.ref // "not_found"')

  if [[ "$CURRENT_TAG_EXISTS" == "not_found" ]]; then
    COMPARISON_DATA='{"total_commits": "TBD", "files": [], "commits": []}'
    COMMIT_COUNT="TBD"
    FILES_CHANGED="TBD"
    echo "⚠️  Future release - using placeholder comparison data"
  else
    COMPARISON_URL="https://api.github.com/repos/burnt-labs/xion/compare/$PREVIOUS_VERSION...$RELEASE_TAG"
    COMPARISON_DATA=$(curl -s -H "Authorization: token $GITHUB_TOKEN" "$COMPARISON_URL")
    ERROR_MESSAGE=$(echo "$COMPARISON_DATA" | jq -r '.message // empty')

    if [[ "$ERROR_MESSAGE" == "Not Found" ]]; then
      COMPARISON_DATA='{"total_commits": 0, "files": [], "commits": []}'
      COMMIT_COUNT=0
      FILES_CHANGED=0
    else
      COMMIT_COUNT=$(echo "$COMPARISON_DATA" | jq -r '.total_commits // 0')
      FILES_CHANGED=$(echo "$COMPARISON_DATA" | jq -r '.files | length // 0')
    fi
  fi

  echo "$COMPARISON_DATA" > comparison_data.json
  echo "✅ Comparison: $COMMIT_COUNT commits, $FILES_CHANGED files changed"
}

# Release notes are optional. Any failure to obtain them (transport error,
# non-2xx status, non-JSON body, API error, missing or blank content) warns and
# returns success so create-release-pr.sh falls back to the release notes
# template. Only nonblank content from a successful response is written.
skip_generated_notes() {
  echo "⚠️  Release notes not generated ($1); falling back to the release notes template"
  rm -f generated_release_notes.md copilot_request.json copilot_response.json
}

generate_claude_notes() {
  echo "📋 Generating release notes via GitHub Copilot (Models API)..."

  # Never let notes from an earlier attempt stand in for this one.
  rm -f generated_release_notes.md copilot_request.json copilot_response.json

  if [ ! -r .github/workflows/prompts/claude-api-prompt.md ]; then
    skip_generated_notes "prompt file missing"
    return 0
  fi
  PROMPT=$(cat .github/workflows/prompts/claude-api-prompt.md)
  PROMPT="${PROMPT//\{\{RELEASE_TAG\}\}/$RELEASE_TAG}"
  PROMPT="${PROMPT//\{\{CALCULATED_HEIGHT\}\}/$CALCULATED_HEIGHT}"
  PROMPT="${PROMPT//\{\{PREVIOUS_VERSION\}\}/$PREVIOUS_VERSION}"

  if ! COMPARISON_JSON=$(jq -c . comparison_data.json 2>/dev/null); then
    skip_generated_notes "comparison data unreadable"
    return 0
  fi
  FULL_CONTENT="${PROMPT}\n\nGitHub Comparison Data:\n${COMPARISON_JSON}"

  cat > copilot_request.json <<EOF
{
  "model": "openai/gpt-4o",
  "max_tokens": 4000,
  "messages": [
    {
      "role": "user",
      "content": $(echo "$FULL_CONTENT" | jq -Rs .)
    }
  ]
}
EOF

  local http_code curl_status=0
  http_code=$(curl -sS --connect-timeout 10 --max-time 60 \
    -o copilot_response.json -w '%{http_code}' \
    -X POST "https://models.github.ai/inference/chat/completions" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer ${GITHUB_TOKEN}" \
    --data @copilot_request.json) || curl_status=$?
  rm -f copilot_request.json

  if [ "$curl_status" -ne 0 ]; then
    skip_generated_notes "request failed, curl exit $curl_status"
    return 0
  fi
  if [[ ! "$http_code" =~ ^2[0-9][0-9]$ ]]; then
    skip_generated_notes "HTTP $http_code"
    return 0
  fi
  if [ ! -s copilot_response.json ] || ! jq empty copilot_response.json >/dev/null 2>&1; then
    skip_generated_notes "response is not JSON: $(head -c 120 copilot_response.json 2>/dev/null | tr -d '\r\n')"
    return 0
  fi

  API_ERROR=$(jq -r '(.error? // empty) | if type == "object" then (.message // "unknown error") else tostring end' copilot_response.json 2>/dev/null) ||
    API_ERROR="unreadable error field"
  if [ -n "$API_ERROR" ]; then
    skip_generated_notes "GitHub Models API error: $API_ERROR"
    return 0
  fi

  if ! RELEASE_NOTES_CONTENT=$(jq -r '(try .choices[0].message.content catch null) | if type == "string" then . else empty end' copilot_response.json 2>/dev/null); then
    skip_generated_notes "response could not be parsed"
    return 0
  fi
  if [ -z "${RELEASE_NOTES_CONTENT//[[:space:]]/}" ]; then
    skip_generated_notes "response has no release notes content"
    return 0
  fi

  printf '%s\n' "$RELEASE_NOTES_CONTENT" > generated_release_notes.md
  rm -f copilot_response.json
  echo "✅ Release notes generated"
}

create_release_files() {
  echo "📋 Creating release files..."

  git restore .github/workflows/templates/release_notes_template.md 2>/dev/null || true

  # Tee the child's output to the log so its errors are visible; pipefail keeps
  # its exit status (a plain $(...) capture hid the error message).
  OUTPUT_FILE=$(mktemp)
  set -o pipefail
  ./scripts/create-release-pr.sh "$CALCULATED_HEIGHT" "$DEPOSIT" "$EXPEDITED" "$RELEASE_TAG" | tee "$OUTPUT_FILE"
  set +o pipefail
  CALCULATED_PROPOSAL_NUMBER=$(grep "^Proposal number:" "$OUTPUT_FILE" | sed 's/Proposal number: //')
  rm -f "$OUTPUT_FILE"

  echo "✅ Proposal number: $CALCULATED_PROPOSAL_NUMBER"
}

determine_file_paths() {
  echo "📋 Determining file paths..."

  ACTUAL_PROPOSAL_FILE=$(find proposals/ -name "*-upgrade-${VERSION}.json" 2>/dev/null | head -1)

  if [ -z "$ACTUAL_PROPOSAL_FILE" ]; then
    LATEST_PROPOSAL=$(ls proposals/ 2>/dev/null | grep -E '^[0-9]{3}-upgrade-v[0-9]+\.json$' | sort -V | tail -1)
    if [ -z "$LATEST_PROPOSAL" ]; then
      NEXT_NUM="001"
    else
      CURRENT_NUM=$(echo $LATEST_PROPOSAL | cut -d'-' -f1)
      NEXT_NUM=$(printf "%03d" $((10#$CURRENT_NUM + 1)))
    fi
    ACTUAL_PROPOSAL_FILE="proposals/${NEXT_NUM}-upgrade-${VERSION}.json"
  fi

  PROPOSAL_FILE="$ACTUAL_PROPOSAL_FILE"
  RELEASE_FILE="releases/$VERSION.json"
  RELEASE_NOTES_FILE="release_notes/$VERSION.md"

  echo "✅ Files: $PROPOSAL_FILE, $RELEASE_FILE, $RELEASE_NOTES_FILE"
}

substitute_release_notes() {
  echo "📋 Substituting template variables..."

  if [ -f "$RELEASE_NOTES_FILE" ]; then
    sed -i "s|{{NETWORK_NAME}}|$NETWORK_NAME|g" "$RELEASE_NOTES_FILE"
    sed -i "s|{{MINTSCAN_CHAIN_ID}}|$MINTSCAN_CHAIN_ID|g" "$RELEASE_NOTES_FILE"
    sed -i "s|{{CALCULATED_HEIGHT}}|$CALCULATED_HEIGHT|g" "$RELEASE_NOTES_FILE"
    sed -i "s|{{CALCULATED_PROPOSAL_NUMBER}}|$CALCULATED_PROPOSAL_NUMBER|g" "$RELEASE_NOTES_FILE"
    sed -i "s|{{PREVIOUS_VERSION}}|$PREVIOUS_VERSION|g" "$RELEASE_NOTES_FILE"
    sed -i "s|{{RELEASE_TAG}}|$RELEASE_TAG|g" "$RELEASE_NOTES_FILE"
    sed -i "s|{{VERSION}}|$VERSION|g" "$RELEASE_NOTES_FILE"
    echo "✅ Template variables substituted"
  fi
}

generate_pr_body() {
  echo "📋 Generating PR body..."

  ./scripts/generate-pr-body.sh \
    "$VERSION" \
    "$CALCULATED_HEIGHT" \
    "$DEPOSIT" \
    "$EXPEDITED" \
    "$PROPOSAL_FILE" \
    "$RELEASE_FILE" \
    "$RELEASE_NOTES_FILE" \
    "$RELEASE_TAG" \
    "$COMMIT_COUNT" \
    "$FILES_CHANGED" \
    "$PREVIOUS_VERSION" \
    "$DARWIN_AMD64_CHECKSUM" \
    "$DARWIN_ARM64_CHECKSUM" \
    "$LINUX_AMD64_CHECKSUM" \
    "$LINUX_ARM64_CHECKSUM" \
    "$RUN_NUMBER" \
    "$COMMIT_SHA"

  echo "✅ PR body generated"
}

commit_and_push_pr() {
  echo "📋 Committing and creating PR..."

  CHANGES_DETECTED=false
  COMMIT_MESSAGE_PARTS=()

  for file in "$PROPOSAL_FILE" "$RELEASE_FILE" "$RELEASE_NOTES_FILE"; do
    if [ -f "$file" ]; then
      if git ls-files --error-unmatch "$file" >/dev/null 2>&1; then
        if ! git diff --quiet "$file" 2>/dev/null; then
          git add "$file"
          CHANGES_DETECTED=true
          COMMIT_MESSAGE_PARTS+=("- Updated: $file")
        fi
      else
        git add "$file"
        CHANGES_DETECTED=true
        COMMIT_MESSAGE_PARTS+=("- Created: $file")
      fi
    fi
  done

  if [ "$CHANGES_DETECTED" = true ]; then
    {
      echo "Added release $RELEASE_TAG and historical release notes"
      echo ""
      printf '%s\n' "${COMMIT_MESSAGE_PARTS[@]}"
    } > commit_message.txt
  else
    echo "Update PR: Refresh upgrade parameters for $VERSION" > commit_message.txt
  fi

  if git diff --cached --quiet && git diff --quiet; then
    git commit --allow-empty -m "$(cat commit_message.txt)"
  else
    git commit -m "$(cat commit_message.txt)"
  fi

  git push origin "$BRANCH_NAME"

  EXISTING_PR=$(gh pr list --head "$BRANCH_NAME" --base "$TARGET_BRANCH" --json number --jq '.[0].number' 2>/dev/null || echo "")

  if [ -n "$EXISTING_PR" ] && [ "$EXISTING_PR" != "null" ]; then
    echo "Updating existing PR #$EXISTING_PR"
    gh pr edit "$EXISTING_PR" --body-file pr_body.md
    echo "✅ Updated PR #$EXISTING_PR"
  else
    echo "Creating new PR"
    gh pr create \
      --base "$TARGET_BRANCH" \
      --head "$BRANCH_NAME" \
      --title "🚀 Upgrade to Xion $RELEASE_TAG" \
      --body-file pr_body.md
    echo "✅ PR created successfully"
  fi

  rm -f commit_message.txt
}

# ============================================================================
# MAIN EXECUTION
# ============================================================================

main() {
  echo "🚀 Starting release workflow for $RELEASE_TAG"
  echo "================================================"

  # Validate required inputs
  if [ -z "$RELEASE_TAG" ] || [ -z "$XION_API_URL" ] || [ -z "$TARGET_BRANCH" ] || [ -z "$GITHUB_TOKEN" ]; then
    echo "❌ Error: Missing required environment variables"
    echo "Required: RELEASE_TAG, XION_API_URL, TARGET_BRANCH, GITHUB_TOKEN"
    exit 1
  fi

  # Execute workflow steps
  setup_release_branch
  calculate_upgrade_height
  fetch_release_checksums
  fetch_github_comparison
  generate_claude_notes
  create_release_files
  determine_file_paths
  substitute_release_notes
  generate_pr_body
  commit_and_push_pr

  echo ""
  echo "================================================"
  echo "✅ Release workflow completed successfully!"
  echo "================================================"
  echo "Release: $RELEASE_TAG"
  echo "Proposal: $PROPOSAL_FILE"
  echo "Height: $CALCULATED_HEIGHT"
  echo "Branch: $BRANCH_NAME → $TARGET_BRANCH"
}

# Run main function
main
