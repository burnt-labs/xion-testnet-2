---
title: Upgrade plans reference mutable major-version release manifests
type: convention
scope: "{proposals,releases}/**/*.json"
confidence: 0.96
sources: [57]
updated: 2026-11-30
---
An upgrade plan's major-version name and manifest path are distinct from the binary's patch version.
`proposals/067-upgrade-v33.json` names the plan `v33` and points to canonical `main/releases/v33.json`; that manifest holds versioned asset URLs and SHA256 suffixes.
PR #57 updates those assets to an optional v33.0.2 binary while retaining the `v33` plan, without a new governance proposal.
`AGENTS.md` requires submitted proposal JSON to remain an immutable historical record, including its original summary.
For compatible patch-binary updates, review the manifest's real asset names and checksums rather than requiring edits to the historical proposal or a new plan name.
