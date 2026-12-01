---
title: Direct-distribution upgrades may have empty release metadata
type: convention
scope: "{proposals,releases}/**"
confidence: 0.99
sources: [58]
updated: 2026-12-01
---
An upgrade's canonical release JSON can intentionally be `{}` when Burnt Labs distributes the binary directly to validators.
`proposals/068-upgrade-v34.json` points `plan.info` to `main/releases/v34.json`; its summary explicitly states direct binary delivery, and that release file is an empty object.
For such upgrades, review the proposal summary together with the release file before treating a missing `binaries` map as an accidental omission.
This is a distribution-specific exception, not a reason to omit real asset URLs and checksum suffixes from auto-download release metadata.
