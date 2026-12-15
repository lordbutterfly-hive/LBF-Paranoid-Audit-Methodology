# C03 COUNCIL STAGE 1: blind robbery plans

Goal: attacker plans for every risky cell of the model, from four different footholds, before any prior finding or catalog can steer them. This replaces PRUNED's lone 18-hypothesis writer: there is one path only.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: read VIEW.md, the primes and the seed commands in one call; write each seat's round in one write. Agents: one Workflow call per stage.
Read: `model/VIEW.md`, `props/invariants.tsv` and `props/gaps.tsv` (a plan's `law` names the invariant it breaks where one fits), the code, `reference/council/COUNCIL.md` (persona, 8-lens, patch-evasion, seats, rounds), `reference/INCIDENT-SHAPES.md` (for the INCIDENT seed), and three short method primes (no findings in them, so blindness holds): `reference/WINNING-ANGLES.md` (9 moves), `reference/MECHANISM-CORPUS.md` (cross-domain mechanisms to transport), `reference/PRIMITIVE-CATALOG.md` (attack primitives; for each, does this code expose it?).
Blind: the seats never see prior-art, the bug file, the catalog, any scope / OOS / known-issues text. Solo runs cannot be blind (the agent already knows the bug file); the report says so.

## Steps
1. Seeds, so the plans do not all come from one reading:
   - MODEL: the VIEW (cells, assumptions, states, seams).
   - FIXLOG: this repo's own security fix commits (`git log -i -E --grep="$(cat gates/walk-grep.txt)" PRIOR_AUDIT_COMMIT..TARGET_COMMIT`): what was fixed, what sibling might still be open.
   - STATIC: `DISPATCH` lines in `static-triage.tsv`, panics, swallowed errors.
   - INCIDENT: incident shapes that could apply here. FUZZ: failing or flaky existing tests.
   - TRANSPORT: a mechanism from `reference/MECHANISM-CORPUS.md` (another domain) carried into this code: at least one plan.
   - PRIMITIVE (when there was a prior audit): an attack primitive from `reference/PRIMITIVE-CATALOG.md` that the last audit had no reason to try here.
   - Per author: commits since the prior audit by one author that repeat a shape (the same check added in several places, the same helper copied) are one seed: the shape may be missing where that author did not touch.
2. Round 1, one file per seat (`council/s1-seat-A.md` .. `D.md`): each seat writes plans from its own starting position, each answering the 8 lens questions and the patch-evasion clause (the guard file:line the obvious version hits and why this plan survives it, or UNGUARDED).
   - A ECONOMIST (already a large LP / holder): every sink's payout formula; which input is cheap to move; griefing counts (damage to others vs attacker cost, profit sign ignored).
   - B MECHANIC (owns a hostile component in the flow): order, partial failure, callbacks, mixed-op units, message lands on one side only.
   - C INSIDER (one small operator, one relayer, one signer): least privilege that still touches trust; K-of-N rogue members at 1, 1/3 and 2/3 of weight; config and key lifecycle.
   - D SABOTEUR (holds a position paid later, or a rival): corrupt now, collect later; name the collect step.
3. Round 2, in each seat file: break every other seat's plans, then try to revive each killed plan four ways: wrong granularity (N calls), second write path, reorg or re-run, the guard's own assumption. A plan stays dead only if all four fail.
4. Round 2.5 `council/s1-grid.md`: every seat's setup x every seat's trigger; write a line for every cell, including `empty: no shared state`.
5. Round 3, the hit list: `council/s1-rows.tsv` `hyp_id seat seed flow_id column site law a_ref reach_mode guard_evaded`. One row per plan. `law` = the should-hold law the plan breaks; `a_ref` = the assumptions it attacks (`;`-list); `reach_mode` DETERMINISTIC | RACE; `guard_evaded` = file:line or UNGUARDED. There is no verdict column: only a run decides (C05).
6. Keep every plan. Rank decides test order, never existence. Role-gated plans stay (internal audits never downgrade by who triggers).
7. With COUNCIL_AGENTS=YES: run `reference/council/stage1.workflow.js` with the VIEW path and repo path. Save its output as `council/s1-workflow-run.txt`. Write the rows from its hit list.

## How many hypotheses
No count. The gate wants a row for every rank-4/5 OPEN cell, every grid column with an OPEN cell, every assumption, every value file changed since the prior audit or by the fork, a plan in every value function a commit since the prior audit changed (whatever its title says: LABEL-EFFECT) and in every value function changed on another author's code (AUTHOR OVERLAP), every seat, and seeds MODEL, FIXLOG, STATIC, TRANSPORT (and PRIMITIVE after a prior audit). On a real node that is far more than 18. Also aim for at least one plan each for access control, oracle or price, business logic, and delayed payoff (not gated).

## Gate `v2gate.sh $RD C03`
Checks: header (no verdict column); closed seats, seeds, columns, reach modes; flows exist; every assumption attacked and every a_ref known; every rank-4/5 OPEN cell and every column with an OPEN cell has a plan; all four seats produced rows; required seeds used; every changed and fork-changed value file has a plan site; label-effect and author-overlap functions have plans; sites and guards resolve; the workflow run file exists when agents are on.
Not checked: plan quality, that the four revive attacks were really tried, that the grid is real.
