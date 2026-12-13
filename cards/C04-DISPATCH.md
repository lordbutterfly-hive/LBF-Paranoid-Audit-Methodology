# C04 DISPATCH: every open item gets a run

Goal: turn every OPEN grid cell, every Stage-1 plan and every static DISPATCH hit into exactly one dispatch row that names the run which will decide it.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: write `dispatch.tsv` in one write, then gate.

## Steps
1. `v2gate.sh $RD derive` writes `routing.tsv` (the catalog children this class must cover; used in C06).
2. `dispatch.tsv` `row_id kind lane run_id why`:
   - `row_id` = the cell (`FLOW/COLUMN`), the plan (`H<n>`) or the static hit, exactly as written in its source file.
   - `kind`: CELL | HYP | STATIC | GUARD (one row per guard of a rank-4/5 flow, `row_id` = the guard line; its run's mutant must break that line) | IDSRC (one row per risky `model/idsrc.tsv` row: controller not SIGNATURE / ENGINE_FIXED, or scope CARRIED; `row_id` = the source line; its run's mutant must change that line) | MINED (one row per VIOLATED_LIVE property in `model/mined-results.tsv`) | PROP (one row per `props/gaps.tsv` gap; `row_id` = gap_id) | CALLER (one row per caller path an outsider can or may use, YES / UNKNOWN in `model/callers.tsv`; `row_id` = `<guard>@<path>`; its mutant must change the guard line). A secret file readable by group or others gets a row with `row_id` = `secret:<name>`. (Later cards use their own dispatch files: `dispatch-C06.tsv` PRIORFIX CATALOG SWEEP, `dispatch-C07.tsv` COMMITWALK, `dispatch-C08.tsv` S2, `dispatch-C09.tsv` DEV COMBO, `dispatch-C10.tsv` PATH SEAM.)
   - `lane`: TEST (a Go test that imports the real package) | FUZZ | DEVNET | LIVE_READ (mainnet read at MAINNET_COMMIT) | MANUAL_TRACE.
   - ACCOUNTING cells never get lane TEST: money accounting breaks over sequences of calls (deposit, partial withdraw, transfer, rounding), which one test with fixed calls does not reach. Use FUZZ (a stateful campaign, C05), DEVNET or MANUAL_TRACE. The gate fails a CELL `*/ACCOUNTING` row on lane TEST.
   - `run_id`: the run that decides it. Several rows may share one run when one test really checks all of them.
   - `why`: only for MANUAL_TRACE, and then it must be NO_HARNESS NEEDS_DEVNET NEEDS_LIVE_STATE NEEDS_L1_BROADCAST ORACLE_NOT_WRITTEN. Rank-4/5 cells, GUARD, IDSRC and CALLER rows may not go to MANUAL_TRACE without an owner escape `MANUAL_RANK <cell>`.
3. Pick the lane by what can decide the row, never by what is easy. Devnet-only classes (Byzantine members, reorgs, collusion, liveness under load) go to DEVNET with a named step, not to a capped severity.
4. Order of work = rank, then cells shared by several plans. The order never removes a row.

## Gate `v2gate.sh $RD C04`
Checks: header and enums; MANUAL_TRACE exactly when a why is given; routing equals the computed routing; every plan, every OPEN cell, every static DISPATCH hit, every rank-4/5 guard, every risky trusted-value source, every outsider caller path, every readable secret file, every VIOLATED_LIVE property and every C02P gap has a row; no rank-4/5 cell parked in MANUAL_TRACE without an escape.
Not checked: that the chosen lane can really decide the row (C05 checks the run itself).
