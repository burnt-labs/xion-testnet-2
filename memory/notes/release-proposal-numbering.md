---
title: Release proposal numbering shares the file and chain maximum
type: module
scope: "scripts/**"
confidence: 0.99
sources: [78, 81]
updated: 2026-12-23
---
For a new upgrade version, both `create-release-pr.sh` and `orchestrate-release.sh::determine_file_paths` use `scripts/lib/proposal-number.sh::next_proposal_number`.
It returns one past the larger of every proposal file's numeric prefix and the latest on-chain governance ID, padded to at least three digits; non-upgrade files and legacy underscore separators count.
The chain query uses reverse pagination with limit 1; missing API configuration or a failed read deliberately warns on stderr and falls back to the file maximum rather than failing the run.
Both callers reuse an existing `*-upgrade-<major-version>.json` before allocating a number, even when the chain is ahead; this tooling behavior does not override the submitted-record immutability rule in [[submitted-governance-records]].
Review changes to either caller against this shared allocation contract, not an upgrade-only file count.
`scripts/tests/proposal-number-test.sh` exercises both callers offline via a PATH curl stub; CI runs it on PRs and main pushes, with repository-derived expectations so ordinary proposal additions do not invalidate the test.
