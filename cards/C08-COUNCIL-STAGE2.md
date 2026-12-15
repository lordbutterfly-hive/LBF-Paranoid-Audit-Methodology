# C08 COUNCIL STAGE 2: data in

Goal: the same four seats re-attack every Stage-1 plan, now with everything the machine produced: run results, prior-fix residuals, sweep hits, catalog candidates, the commit walk, prior art. Because the blind list already exists, the data can only amplify and dedup; it can no longer steer. Stage 2 is never N/A.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: read all inputs in one or a few calls (groups under 25 KB); write each seat file in one write.
Inputs (all of them, whole files, never a picked subset): `council/s1-rows.tsv`, `runs/VERDICTS.tsv`, `priorfix.tsv`, `sweeps-triage.tsv`, `backstop.tsv`, `commitwalk/rows.tsv` (only if the walk ran), `prior-art.tsv`, `model/VIEW.md`. Scope / OOS text is still never an input.

## Steps
1. One file per seat, `council/s2-seat-A.md` .. `D.md`: for each Stage-1 plan, cross it with what the runs showed (VIOLATED: what else does it unlock; HOLDS: which assumption of the guard can still fail), graft prior-fix siblings and walk goals onto it, trace it along the seams to where its value lands, dedup against prior art.
2. `council/s2-rows.tsv` `s2_id addresses action plan site dispatch_ref`. One row addresses one input item:
   - every Stage-1 `hyp_id`; every PARTIAL / RESIDUAL `pa_id`; every CANDIDATE child; every YES / UNSURE walk commit; every DISPATCH sweep hit; every run dispatched up to C07 that is VIOLATED or UNSEARCHED; every CREDIBLE external mechanism routed to this class (`MECH.<n>` in `reference/mechanisms/MECHANISMS.tsv`: a discovery prompt; does its mechanism exist here?).
   - `action`: CARRY (the plan goes on; `dispatch_ref` = the dispatch row that runs it) | NEW (a plan born from the data; dispatched in `dispatch-C08.tsv`, kind S2) | `MERGE:<s2_id>` | `KILL_RAN:<run_id>` (only a HOLDS run may kill; reading may not).
   - `plan` = the robbery in one line (entry, pre-state, steps, victim, payoff).
3. Beat the auditor (when there was a prior audit or prior art): `council/beat-the-auditor.md` takes the highest-rank flow and asks what the last audit missed on it. Name the flow, then `MISSED: <mechanism> (S2-<id>)` lines (each one an s2 row) or `COMPLETE: <why the last audit is complete on this flow>`.
4. New plans get runs in C05 style (record, logs). Then run the C05 gate again if you want the verdicts early; C11 checks every run anyway.
5. Blindspot pass with all the data (C02P section 4): `council/blindspots.md` walks every MAIN invariant clause by clause, re-checks the three proofs that closed most easily and three NONE_FOUND hunts with new variants, asks every attacker, time, concurrency, build, test-vs-production, scale and cross-protocol class, and ends with a `SURPRISE:` line. Every new hole is a row in `council/blindspot-gaps.tsv` (`gap_id inv_id lens site what`, lens `blindspot`) dispatched in `dispatch-C08.tsv` (kind PROP).
6. With COUNCIL_AGENTS=YES: `reference/council/stage2.workflow.js`, output saved as `council/s2-workflow-run.txt`.

## Gate `v2gate.sh $RD C08`
Checks: every input item above is addressed by an s2 row (the input set is computed by the gate from the files, pinned to runs dispatched up to C07); CARRY / NEW rows are dispatched and have a plan; kills cite a HOLDS run; merge targets exist; blindspots walk every MAIN and every blindspot gap is dispatched; beat-the-auditor names a top-rank flow and its MISSED rows exist; the workflow run file exists when agents are on.
Not checked: depth of the re-attack. **Owner checkpoint: show `s2-rows.tsv` counts by action and the PASS line before C09.**
