# C13 CLOSE: report, seal, bug file

Goal: the coverage report is written by the script, every open row reaches the bug file, and all artifacts are sealed so later edits show.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: bug-file rows in one write; gate and `status` in one call.

## Steps
1. INTERNAL with a BUG_FILE: every VIOLATED and UNDECIDED ledger row goes into the one bug file as `RUN_ID/<id>` with its status, site, run and next run. One bug file; fixed and no-damage rows go to its hardening section, not the bug list.
2. `v2gate.sh $RD C13` writes `coverage.md` and `COMPLETION.sha256`. Never hand-edit either.
3. `coverage.md` line 1 is the status: `NOT CLEAN: VIOLATED=n UNDECIDED=m` or `CLEAN CANDIDATE`. It lists: escapes used; cells by verdict per column; run verdicts; VIOLATED by worst damage; the UNDECIDED hunt list with the run that would decide each; exclusions by reason; NOT_VALUE_PATH counts; tests written for this run vs pre-existing; source files no flow, run or exclusion touched; known-bug recall per stage (model, Stage 1, Stage 1+2, decided by a run; OPEN/ACK rows are the blind measure); live-mined results; findings by origin (which part of the method produced them) and the dup rate; relationship coverage, separate from source coverage (per seam: discovered, classified, temporal, attacked, confirmed by a past bug); seam escalation; atomic units; required methods; prior art by source and the loci searched; external mechanisms routed by tier; the gate log.
4. No verdict words (clean, done, negative, nothing found) anywhere before this card passes. Until then the run is UNADJUDICATED.
5. **Owner checkpoint before anyone says clean:** show `coverage.md` and the gate status. The tell: if every finding is privileged, DoS or dust, the economic, composition and live-state surfaces were probably skipped.
6. Feedback: `feedback.tsv` `id origin shape sweep`, one row per VIOLATED row. `origin` = the dispatch kind that produced it (the gate computes it: which part of the method found the bug). `shape` KNOWN (`sweep` = a sweep id whose hits flag the site) or NEW (`sweep` = `PROPOSED:<regex>` that flags the site: the bug is its own canary). NEW rows go to `reference/sweeps-required.tsv` and, as a mechanism, to `reference/mechanisms/` (owner approves reference changes; never during a run).

## Gate `v2gate.sh $RD C13`
Checks: every ledger row has a final status; every VIOLATED row has a feedback row with the computed origin and a sweep that flags its site; every VIOLATED / UNDECIDED row is in the bug file under `RUN_ID/<id>` (internal mode); writes the report and the completion hashes. `v2gate.sh $RD status` shows the last result per card; re-running any card re-verifies its lock.

## After the seal: fix check
When fixes land, check each fix commit with the audit's own tests, never by reading the diff:
1. Fetch the fix commit into `TARGET_REPO` (it must have TARGET_COMMIT as an ancestor). If the tests need a build step in a fresh checkout (submodules, packages), set `FIXCHECK_SETUP` (in `RUN.env` before the seal, or in the environment of the fixcheck call; the report prints it).
2. `v2gate.sh $RD fixcheck <commit>` refuses an unsealed run (every card lock and `COMPLETION.sha256` must verify), checks out the commit apart from the run, re-runs every VIOLATED and HOLDS TEST / FUZZ run unchanged, and writes `fixcheck/<sha12>/` (FIXES.tsv, FIX-REPORT.md, the logs, FIXCHECK.sha256).
3. Per run: FIXED = the attack test now passes with its excursion (and fuzz depth) and the legit control passes; OPEN = the attack still works; REGRESSED = a test that held at the audit commit fails now; KEPT = still holds; UNCHECKED = no result, a changed test, a dirty checkout, the legit flow broken by the fix, or a DEVNET / LIVE_READ run (re-run that step by hand).
4. Exit 0 only when OPEN, REGRESSED and UNCHECKED are all 0. The report binds the result to that one commit: later commits are unverified until checked again. UNDECIDED rows are listed as not covered.
5. Close a bug-file row as fixed only with a FIXED line for its run at the commit that ships.

Not checked: siblings the test does not reach. A fix can close the tested case and leave the same mechanism open elsewhere; the next audit's prior-fix check (C06) is where that is caught.
