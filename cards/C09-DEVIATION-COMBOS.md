# C09 DEVIATION HUNT, PAIRS AND TRIPLES

Goal: (a) negate every assumption and every live Stage-2 plan and find the exact guard that is supposed to stop it; (b) run the component combinations no single-component review builds.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: print all guard sites in one call (`cut -f4 deviation.tsv | v2gate.sh $RD ctx 6 -`); chain the combo runs in one call.

## (a) `deviation.tsv` `dev_id target negation guard_site dispatch_ref`
- One row per assumption (`a_id`), per promise (`promise_id`) and per CARRY / NEW Stage-2 row (`s2_id`).
- One row per defensive feature in `reference/DEFENSIVE-FEATURE-UNION.md` (target `DFU.<n>`, n = its table row): where this code has it, `guard_site` = that line and the negation is the assumption the guard rests on; where it lacks it, `NO_GUARD` and what that absence allows.
- `negation` = the assumption or plan stated false, as a checkable predicate.
- `guard_site` = the CODE line that is meant to stop it (never a comment), or `NO_GUARD`. A NO_GUARD row must be dispatched (`dispatch_ref` = its dispatch row, in `dispatch-C09.tsv` kind DEV if new).
- Then attack the guard: wrong granularity, second write path, reorg or replay, the guard's own assumption. A guard that holds only for the obvious input is not a guard.

## (b) Pairs and triples
- `v2gate.sh $RD derive` writes `combos.tsv` from `model/seams.tsv`. A seam scores one point each for value crossing, attacker input, no check on receive (BOTH_ASSUME counts) and a runtime crossing. Pairs are seams scoring 2 or more, and every seam an assumption is sourced from. Triples are paths A-B-C over two seams (no A-C edge needed); the top 5 are kept and the rest go to `combos-cut.tsv`, which the report shows.
- Every combo gets its own COMBO row in `dispatch-C09.tsv` (row_id = combo_id) and a run whose `calls=` include the sending function of every seam in it: the run must drive the seam, not just sit near it.
- Atomic units: `units.tsv` `unit part_types run_id`, one row per unit (one transaction with several ops, a batch, a nested call chain); `part_types` = the ENTRY keys that can share it. Each unit is its own COMBO row (row_id = unit) and its run executes every ordered pair of part types with the failure in each position (first fails, last fails, a different-type part fails after one that produced an outside side effect: signing request, message, escrow, log read off-chain) and prints `V2-EXCURSION unit_cells=<n>`, n at least 2 x k x k. For each side effect ask what removes it when the unit fails, and point at the line. No units at all = the single row `NONE <why>` (why no op ever shares a transaction, batch or call chain).
- Mixed binaries and order: where two handlers share state (goroutine tick vs state engine, ops inside a block), swap their order in one test.

## Gate `v2gate.sh $RD C09`
Checks: every assumption, promise, defensive feature and CARRY / NEW plan negated; guard sites resolve and are code, not comments; NO_GUARD rows dispatched; `combos.tsv` equals the computed set; every combo dispatched as its own row; each combo run calls the sending function of each of its seams; every atomic unit dispatched with all its cells run.
Not checked: that the guard attack was tried four ways; that the units list is complete.
