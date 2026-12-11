# C07 COMMIT WALK: every competitor security commit, one at a time

Runs ONLY when the owner asked for it (`COMMIT_WALK=YES` + escape `WALK_ON run`). With `COMMIT_WALK=NO` the gate prints `commit walk OFF` and C08 has no walk input. Never turn it on yourself.

Goal: the cross-codebase method. Every security-looking commit of every competitor, checked on its own against this repo by FUNCTION, not by code shape.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: print 10 to 20 commit diffs per call; each commit still gets its own row and its own decision.

## Steps
1. `v2gate.sh $RD derive` writes `commitwalk/denominator.tsv`: every commit of each competitor between `WALK_BASE` and its pinned head whose message matches `WALK_GREP`. You do not choose this list.
2. For each commit, one row in `commitwalk/rows.tsv` `repo commit goal applies local_site why_not hyp_id`. No grouping, no "same class as above", no skipping a commit because the chain is different (a Solana double-spend fix once found a BTC double-spend in a bridge).
   - `goal` = what the fix protects, in function terms ("a deposit is credited once even across a reorg").
   - `applies`: YES | NO | UNSURE. NO needs `why_not` (what in this repo makes the goal moot). YES / UNSURE need `local_site` (file:line where the same function lives here) and a COMMITWALK row in `dispatch-C07.tsv` (row_id = the commit sha).
3. Size: at current heads the grep selects about 3,100 THORChain and 2,900 Chainflip commits from ROOT. That full walk is the single biggest cost in V2 (a Go node class from ROOT with all five competitors: about 13,700 commits). The owner picks ROOT or the last walked head when they turn it on (a since-last-head walk does not re-check older commits against code that changed since). Write the walked heads into the audit notes when the walk closes, so a later run can start from them.
4. With COUNCIL_AGENTS=YES the walk may be split across agents by commit range; every row is still one commit.

## Gate `v2gate.sh $RD C07`
Checks: the denominator is recomputed and every commit in it has a row; enums; NO rows have a reason; YES / UNSURE sites resolve and are dispatched. `COMPETITORS=NONE` needs an owner escape.
Not checked: whether `goal` is the real goal of the commit, whether a NO is right. The owner may sample rows.
