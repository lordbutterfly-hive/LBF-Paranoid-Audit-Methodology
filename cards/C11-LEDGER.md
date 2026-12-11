# C11 LEDGER: one row per dispatched item, one status each

Goal: every dispatched row from C04 to C10 lands in one ledger with a final status the gate can verify against the runs. Nothing is dropped, nothing is "dismissed", nothing stays "pending".
Start and end: read this whole card; end line in `phase-log.md`.
Batch: write the ledger in one or a few writes, then gate.

## `ledger.tsv` `id src title site fix_site flow_id run_ref status why next_run kill_guard kill_run prior_ref provenance merged_into`
- One row per dispatch `row_id` (`src`). `site` = where the problem is; `fix_site` = the line a fix would change. Rows that share a fix site are one bug: keep one live row and mark the others `MERGED` (`merged_into` = that row). Different fix sites stay separate rows.
- `status`, closed:
  - HOLDS / VIOLATED: must equal the run's computed verdict.
  - UNDECIDED: `why` NO_HARNESS NEEDS_DEVNET NEEDS_LIVE_STATE NEEDS_L1_BROADCAST ORACLE_NOT_WRITTEN COULD_NOT_EXPRESS COULD_NOT_RUN, plus `next_run` = the concrete run that would decide it (test name, devnet step). UNDECIDED rows are the hunt list, not leftovers.
  - KILLED: `kill_guard` = the code line that stops it, `kill_run` = a HOLDS run that attacked that guard. Reading never kills.
  - NO_DAMAGE: a VIOLATED run whose escalation says worst=NONE (goes to the bug file's hardening section, not the bug list).
  - MERGED: same fix site as its target.
- `prior_ref`: required when the row sits in the same function as a prior finding (dup or incomplete fix: say which).
- `provenance`: the commit that introduced the code, or `-`. It must exist.
- A row whose run is UNSEARCHED can only be UNDECIDED (or MERGED).
- No orphan PoCs: every file in `tests/` belongs to a run record and every run record to a dispatch row. A test nobody dispatched is a result nobody reads; dispatch it or move it out of the run.

## Gate `v2gate.sh $RD C11` (also re-checks every dispatch file and run)
Checks: every dispatch row has a ledger row; no VIOLATED run is missing; statuses agree with the computed verdicts; UNDECIDED carry why and next run; kills carry a code guard and a HOLDS run; NO_DAMAGE is backed by escalation; merges share the fix site; no two live rows share a fix site; provenance commits exist; prior_ref present where a prior finding shares the function; sites resolve; no orphan tests or runs. It locks `runs/` too.
Not checked: titles, and whether `next_run` would really decide the row.
