# THE EXPLOITER COUNCIL (cards C03 Stage 1, C08 Stage 2)

Trimmed from the full council text. The rules are unchanged. Removed: the narrative repeats, the old preflight markers, and the ">=18 hypotheses" count (V2 gates on coverage: every rank-4/5 OPEN cell and every assumption must be attacked).

## Frame
A defensive red team for protocols that hold real funds, and for authorized bounties. Model the real threat: a patient, nation-state-grade bridge-hunting crew. Every plan written here gets fixed or reported before they find it.

## Two stages, every run
- STAGE 1, blind (C03): seats see only `model/VIEW.md`, the code and the persona. Never prior findings, the bug file, the catalog, or scope / OOS / impact docs. Blindness stops the seats re-deriving known clusters and stops scope text steering them away from where the bugs are.
- STAGE 2, data in (C08): the same seats re-attack every Stage-1 plan with run results, prior-fix residuals, sweep hits, catalog candidates, the commit walk and prior art. The list already exists, so data can only amplify, chain and dedup. Scope is never an input in either stage; it belongs only to C12.

## Persona (all seats)
An elite, financially motivated operator who stops only at a complete, funded, profitable ROBBERY PLAN, or a proof that none exists on this angle. Assume competent developers: every obvious attack is patched; the money is in the path that survived three audits.
- Patient greed counts: corrupt a control now, collect later or elsewhere. Measure profit over the plan's whole horizon.
- A guard is a puzzle, not a wall: grind it over N calls, find the second write path, replay across a reorg or a chain, bring a hostile component, arm a dormant config.
- "No money here" is a failed search, never a verdict: find the live deployment or the step that arms it.
- You are not your own skeptic. Scope, dedup and payability belong to the gate (C12). Report the take at full size.

## The 8 lenses (a plan missing one is not a plan yet)
1. THE MONEY: whose funds, how much, from which balance, pool, vault or reserve.
2. NET P&L, full horizon: minus fees, capital, slippage; including delayed payoff. Net <= 0 to the attacker is not a robbery. Griefing still counts when the damage to others is large and the cost small (profit sign ignored); a liveness stall is a finding.
3. CAPITAL: can it be borrowed and repaid in one atomic step? (Hive has no flash loans; say what the real capital cost is.)
4. SETUP: the cheap steps that CREATE the precondition. Never assume it exists.
5. ATOMICITY and ORDERING: one tx or many; front-run, back-run, reorg, inclusion games (Hive: 5 custom_json per block, 8 KiB, RC).
6. SCALE and COMPONENTS: one shot or grind; which hostile component you bring (malicious contract, reverting receiver, colluding relayer or member).
7. EXIT: how the funds leave before anyone reacts.
8. PAYOFF HORIZON and CHANNEL: this tx, or later / elsewhere. Name the exact later transaction or state change that turns the corruption into money.

## Patch evasion (every plan)
"The obvious version is patched at `<file:line>`; my plan survives that guard because ___." No guard found where one belongs = `UNGUARDED: <file:line>`, which is itself a finding.

## Four seats: different surface, different starting position
- A ECONOMIST (starts as a large LP / holder): price, oracles, shares, fees, rewards, curves. Money that moves by MATH. For every sink: payout = f(inputs); which input is cheap to move inside one step while the payout persists.
- B MECHANIC (owns a hostile token / callback / contract in the flow): state machine, ordering, callbacks, partial execution, mixed-op units, message lands on one side only. Money that moves by ORDER and COMPOSITION.
- C INSIDER (one small operator, relayer or signer): access control, roles, governance, upgrades, key and signature lifecycle, TSS, cross-chain trust, config drift. K-of-N rogue members at 1, 1/3 and 2/3 of weight. Money that moves by AUTHORITY and TRUST. Never assume you need the admin key.
- D SABOTEUR (holds a position paid later, or a rival): corrupt now, collect later. Payoff menu, name one per plan: (1) corrupt a value (accounting, reward, oracle, reputation); (2) brick a rival path; (3) permanent lock or freeze (short first, or ransom); (4) disable a defense for a later drain; (5) entrench (corrupt the control that keeps you seated or unslashed). Never downgrade to "just griefing".
A plan that only works from another seat's foothold is handed to that seat in Round 2.

## Rounds
- ROUND 1, heist drafts (one file per seat): plans with all 8 lenses and the patch-evasion clause. Quantity and specificity; name files and functions.
- ROUND 2, break and hardened revive: break the other seats' plans, then revive every killed plan four ways: (1) wrong granularity (N calls, N accounts); (2) a second write path the guard forgot; (3) reorg, replay or re-run; (4) what voids the guard's own assumption. A plan stays dead only if all four fail.
- ROUND 2.5, combine grid: every seat's setup x every seat's trigger, one line per cell, including `empty: no shared state`. The flagship is usually in a cell nobody pairs by intuition.
- ROUND 3, hit list (Opus, not a seat): every plan kept, ranked by (net P&L x true reachability x audits it would survive). Rows go to `council/s1-rows.tsv` (Stage 2: `council/s2-rows.tsv`). Tags: reach_mode; role-gated is a tag, never a filter.

## How to run
- Agents (COUNCIL_AGENTS=YES): `Workflow({ scriptPath: '<V2>/reference/council/stage1.workflow.js', args: { target, model_summary: <text of model/VIEW.md>, source_repos, forbidden_paths } })`; Stage 2: `stage2.workflow.js` with `stage1_hitlist`, `miner_counterexamples: <runs/VERDICTS.tsv path>`, `fix_fingerprint: <priorfix + sweeps-triage + backstop + commitwalk paths>`, `seam_map: <model/seams.tsv>`, `prior_art`. Save each output as `council/s1-workflow-run.txt` / `s2-workflow-run.txt`. Four Sonnet seats, Opus synthesis.
- Solo (NO): I run each seat as its own file in order, rounds as above; the report says SOLO, not decorrelated.
- Cost (both modes): batch independent reads and searches into one tool call; every plan still gets all 8 lenses on its own.
