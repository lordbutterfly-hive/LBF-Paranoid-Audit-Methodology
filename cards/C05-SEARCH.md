# C05 SEARCH: run it, never read it

Goal: every dispatched row is decided by an executed run the gate can re-check. Reading code is not searching. A verdict exists only in `runs/VERDICTS.tsv`, written by the gate.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: write several tests in one call; chain their runs in one call (`for r in ...; do v2gate.sh $RD run $r main; v2gate.sh $RD run $r mutant; done`), then `verdicts` once. Devnet runs go to the background.

## A run record `runs/<run_id>.run` (key=value lines, template in `templates/run.run`)
- TEST / FUZZ: `lane test_file test_dest test_name workdir cmd calls mutant_diff` and, for a planned failure, `control_test control_cmd`; for a finding, `twin_diff` (C12). FUZZ adds `fuzz_reason` if the fuzz never reaches 0 or 1.
- DEVNET / LIVE_READ: `lane workdir cmd`; the log must print `V2-ASSERT <name> HOLDS|VIOLATED` and `V2-EXCURSION <counter>=<n>`.
- MANUAL_TRACE: `lane trace_file why next_run` (the run that would decide it). Always UNDECIDED.
- `workdir` = a clean clone at TARGET_COMMIT (never another session's tree). Tests live in `$RD/tests/` and are copied to `test_dest` by the gate.

## What a test must do (the gate checks each)
1. Import `MODULE_PATH` and call the real functions listed in `calls=`; never redeclare them (a test of a copy proves nothing).
2. Start from an exploitable state (fund the attacker, open the position) and measure the victim through the flow's `value_read`, net of what the actor paid, snapshot after funding. For ACCOUNTING, ATOMICITY, PRIVILEGE, PRICE and ID_REPLAY rows the gate checks the test calls the value_read function. PRIVILEGE, ID_REPLAY and PRIORFIX runs also compare everything the tx can touch with a control run (the signer's and every named account's sequence or nonce, the stored record, balances, one bystander): blocking the reported symptom can still leave another account's state moved (not gate-checked).
3. Print `V2-EXCURSION <counter>=<n>` with n > 0: proof the run reached the danger zone (boundary hit, branch taken). A run whose calls mostly reverted is shallow, not clean.
4. Fuzz bounds include 0, 1, dust and max, or `fuzz_reason` says why not; the log prints `V2-FUZZ-MIN=<n>` and `V2-FUZZ-EXECS=<n>` with n at least FUZZ_EXECS (default 1000000). A short fuzz is a smoke test, not a search.
   ACCOUNTING rows run a stateful campaign: random sequences of the flow's real entry points over one shared state, with the conservation check on the state each sequence leaves. The log prints `V2-FUZZ-SEQ=<calls per sequence>`, at least 2. Use the language's own fuzzer (Go fuzzing, Foundry invariant tests, proptest or cargo-fuzz, fast-check) or a seeded loop; the method adds no tool.
5. HOLDS needs the mutant: `mutant_diff` removes or breaks this row's own code (a cell: its flow's entry, sinks, value_read or guards; a plan: its site or guard_evaded; a GUARD or IDSRC row: that exact line); the same test must FAIL on it. A surviving mutant means the test checked nothing; a mutant elsewhere proves nothing about this row.
6. VIOLATED needs a control: the legit flow through the same test (`control_test`) PASSES at TARGET_COMMIT on clean source. No control = UNSEARCHED. A run that decides a GUARD, IDSRC or CALLER row needs that control for HOLDS too (a guard that also stops the legit caller proves nothing), and its mutant may break only one of those guard lines (each guard needs its own killed mutant).
7. Run with `v2gate.sh $RD run <run_id> main|mutant|control|twin`. Only these logs count (they carry commit, test sha and dirty state).

## Verdicts (computed, never typed)
HOLDS = pass + excursion + mutant killed (+ fuzz depth for FUZZ, + lane FUZZ with V2-FUZZ-SEQ >= 2 for ACCOUNTING rows, + passing control for guard rows). VIOLATED = fail + control passes. UNDECIDED = manual trace with why and next_run. UNSEARCHED = anything else (wrong commit, stale log, shadow function, no excursion, mutant survived, no control). UNSEARCHED fails the gate: fix the run or move the row to MANUAL_TRACE with a why.

## Gate `v2gate.sh $RD C05`
Checks: every dispatch row has a run record and a verdict that is not UNSEARCHED or MISSING; prints verdict counts; re-runs 3 random HOLDS / VIOLATED tests and compares the result with the stored log.
Not checked: that the predicate in the test is the right one for the cell. The gate binds the mutant to the row's own code and the test to the victim's value read, so a HOLDS cannot come from breaking unrelated code; a weak predicate on the right code can still pass. For a stateful campaign the gate sees the sequence length, not that the sequence mixed different calls or checked after each step: read the campaign before trusting its HOLDS.
