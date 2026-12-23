---
title: Native token metadata identity is the uxion base denomination
type: gotcha
scope: "{src/**,config/**,AGENTS.md}"
confidence: 0.99
sources: [82]
updated: 2026-12-23
---
The native bank metadata record is identified by `.base == "uxion"`, not its name, symbol, or display unit.
`src/export-chain.sh::merge_params_into_genesis` queries bank `denoms-metadata` and replaces genesis `app_state.bank.denom_metadata` with the records selected by that base.
AGENTS.md distinguishes v30's alias-only rebrand from v37's name `Verona`, symbol/display `VERONA`, and exponent-6 `VERONA` unit retaining `XION`, `xion`, and `verona` aliases.
A name-based `xion` filter therefore selects nothing after v37 and silently writes an empty metadata array; preserve base-denom selection when modifying export tooling.
The rebrand leaves the base denomination, chain identity, prefixes, and staking/mint/gas denominations unchanged; do not infer those values from the token's presentation metadata.
