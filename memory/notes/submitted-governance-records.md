---
title: Submitted governance JSON preserves historical payloads
type: convention
scope: "{proposals/*.json,releases/*.json,release_notes/*.md}"
confidence: 0.99
sources: [71, 72, 73, 75, 77]
updated: 2026-12-18
---
Submitted proposal JSON is an immutable historical record, including mistakes; AGENTS.md explicitly requires corrections through a newly numbered replacement proposal whose summary identifies its predecessor.
The archive can retain both an older local file and a `-submitted.json` counterpart under the same numeric prefix: proposal 010's submitted metadata points to `008-aa-code-ids.json`, unlike the older local file.
Proposal 057's submitted counterpart preserves an expedited flag and 5,000 XION deposit where the older local file has a regular vote and 1,000 XION deposit.
Proposal 017's submitted summary mentions different channels and pool from its message payload; this discrepancy is present in the historical record, not a reason to rewrite it.
The canonical `plan.info` target `releases/v<MAJOR>.json` can advance to replacement binaries without changing the submitted proposal: 069 still records RC4 at height 21783000 while `releases/v35.json` now offers RC6.
`release_notes/v35.md` distinguishes that already-applied upgrade from subsequent binary replacements; a new RC artifact alone does not imply a new governance proposal or halt height.
Review archive additions against the submitted transaction/proposal rather than normalizing them to adjacent files or current defaults; distinguish archives from new proposals intended for submission.
