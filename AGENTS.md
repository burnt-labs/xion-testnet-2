# AGENTS.md

This repo contains governance proposals, release notes, and Cosmovisor release metadata for `xion-testnet-2`.

Configuration, release notes, and upgrade tooling for the Xion testnet (`xion-testnet-2`).

## Critical Proposal Rules

- Submitted governance proposals are immutable. If a proposal has already been submitted on-chain, do not edit its JSON to "fix" it. Add a new proposal using the next proposal number.
- Keep submitted proposal files as historical records of what was submitted, including mistakes.
- Replacement proposals should say which proposal they replace in `summary`.
- Proposal filenames must use the next numeric prefix, for example `061-upgrade-v30.json`, `062-upgrade-v30.json`.

## Upgrade Proposal `info` URLs

- Upgrade proposal `plan.info` must point to the canonical `main` branch release file:

```json
"info": "https://raw.githubusercontent.com/burnt-labs/xion-testnet-2/main/releases/v30.json"
```

- Do not use feature branches such as `chore/rebranding` in submitted proposal `info` URLs.
- Do not invent special release filenames such as `v30-verona-rebrand.json` unless the repo has explicitly adopted that naming. Existing convention is `releases/v<MAJOR>.json`.
- Before creating an upgrade proposal, confirm the referenced release file exists and parses:

```bash
jq . releases/v30.json >/dev/null
```

## Release Files

- Release files live in `releases/v<MAJOR>.json`.
- Binary URLs must point to real assets in `burnt-labs/xion` releases.
- Include checksum suffixes in the same format as prior releases:

```text
?checksum=sha256:<hash>
```

- Verify asset filenames match the release version. For v30, use `xiond_30.0.0_*`, not stale filenames from earlier versions.

When a new xion rc is released:
1. Add `releases/v<MAJOR>.json` with binary URLs + sha256 checksums
2. Add `release_notes/v<MAJOR>.md` with upgrade details

Binary JSON format:
```json
{
  "binaries": {
    "darwin/amd64": "https://github.com/burnt-labs/xion/releases/download/vX.Y.Z-rcN/xiond_X.Y.Z-rcN_darwin_amd64.tar.gz?checksum=sha256:<hash>",
    "darwin/arm64": "...",
    "linux/amd64": "...",
    "linux/arm64": "..."
  }
}
```

## Validation

Run these before handing off proposal or release metadata changes:

```bash
jq . proposals/<NNN-upgrade-vX>.json >/dev/null
jq . releases/vX.json >/dev/null
git diff --check
```

If changing release URLs or checksums, compare against GitHub release assets:

```bash
gh release view vX.Y.Z --repo burnt-labs/xion --json assets
```

## Verona Rebrand Context

The v30 Verona rebrand change is alias-only on denom metadata. It preserved:

- Base denomination `uxion`
- Display denomination `XION`
- Token name `xion`
- Token symbol `XION`
- Chain ID
- Bech32 prefixes
- Module names
- Protobuf packages
- REST paths
- Balances, staking denom, mint denom, and gas denom

Alias additions in v30:

- `uxion`: `uverona`, `microverona`
- `mxion`: `mverona`, `milliverona`
- `XION`: `verona`, `VERONA`

v37 then renames the token in the same metadata record: name `Verona`, symbol and
display `VERONA`, and a `VERONA` unit (exponent 6) with the aliases `XION`, `xion`
and `verona`. Everything else in the first list stays as it is. In scripts, find the
record by its base denom `uxion`, never by its name or symbol.

## Repository Structure

```
config/           # Node configuration files (app.toml, config.toml, genesis.json)
proposals/        # On-chain governance proposal JSON files
release_notes/    # Per-version release notes (v*.md)
releases/         # Cosmovisor upgrade binary JSON files (v*.json)
scripts/          # Release orchestration scripts
src/              # Additional source files
```

## GitHub Workflows

### `create-release.yml`

**Triggered by:**
- `workflow_call` from **`burnt-labs/xion`** `release-downstream.yaml` — fires on every **rc** (release candidate) xion release
- `workflow_dispatch` — manual trigger with inputs: `release_tag`, `deposit`, `expedited`

**What it does:**
- Runs `./scripts/orchestrate-release.sh` to create a governance upgrade proposal PR

## Upstream Triggers

| Source | Workflow | Condition |
|--------|----------|-----------|
| `burnt-labs/xion` | `release-downstream.yaml` | RC release published (tag contains `-rc`) |

## Downstream Triggers

None — this repo does not trigger other repos.

## Secrets Required

| Secret | Purpose |
|--------|---------|
| `BURNT_CLAUDE_API_KEY` | Claude Code orchestration |
| `GITHUB_TOKEN` | PR creation |

## Learned rules

<!-- tribunal:learned-rules:start -->

- When backfilling a historical on-chain submission, use its on-chain proposal number rather than the next unused number; if an existing file with that number differs from the submitted payload, add a separate `-submitted.json` archive (for example, `010-aa-code-ids-submitted.json`).
- For a binary-only update to an already activated upgrade, update the existing major-version release metadata and notes rather than scheduling a new governance upgrade; document binary compatibility and reuse the existing `upgrades/v<MAJOR>/bin/xiond` Cosmovisor path.
- For new proposal numbering in release scripts, use `next_proposal_number` from `scripts/lib/proposal-number.sh` to take one past the larger of all proposal filename prefixes (including non-upgrade and legacy underscore filenames) and the latest chain proposal ID; preserve the warning and file-only fallback when `XION_API_URL` is unset or the chain query fails.
- Before handing off release-script changes, run the `bash -n` checks listed in `.github/workflows/release-scripts-tests.yml` and `bash scripts/tests/proposal-number-test.sh`.

- Tribunal's data for this repository (review guidance, memory notes and feedback records) is kept at https://github.com/burnt-labs/xion-testnet-2/tree/tribunal/data; what is kept and who can read it: https://github.com/burnt-labs/tribunal/blob/main/docs/data-policy.md. It is private: ask a Tribunal maintainer for read access.

<!-- tribunal:learned-rules:end -->
