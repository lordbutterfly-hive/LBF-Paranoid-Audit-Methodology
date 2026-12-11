# C10 SEAM ESCALATION AND CHAIN SEARCH

Goal: (a) rate every violation by where its value finally lands across seams, not by its local look; (b) search chains of candidates, including killed ones, backward from every victim terminal. Most large drains were chains, not single bugs.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: read the escalation sites with `ctx` in one call; write `nodes.tsv` in one write; `derive` and gate in one call after it.

## (a) `escalation.tsv` `run_id seams terminal_flow worst`
- One row per VIOLATED run. Trace the broken value across every seam it touches (`seams` = `;`-list of seam ids) to the flow where it finally pays out or freezes (`terminal_flow`).
- `worst`: DRAIN MINT FREEZE HALT DOS DUST NONE: the worst reachable outcome of this root cause, after trying each tier above the first one found. A "floppable parameter" may be a whole-reserve drain two seams away; a liveness stall is a finding.
- `seam-escalation.tsv` `seam_id trace terminal_flow worst escalated`: one row per non-trivial seam (value, attacker input or runtime crossing; the list is `seam-cands.tsv`, computed by `derive` with every candidate that touches the seam: a site in a seam end function, or an attack on an assumption sourced from it). `trace` = `;`-list of code lines from the seam's receiving line to a sink of `terminal_flow`: where value lands that crossed this seam. `worst` = the worst tier a candidate could reach there (terminal = moves, mints, freezes or halts value). Not NONE: `escalated` names the candidates whose damage grows across the seam, each a SEAM row in `dispatch-C10.tsv` (row_id `<seam>:<candidate>`) with a run.

## (b) Chains (E15.0)
1. `chains/nodes.tsv` `node_id pre_vars eff_vars terminal`: one node for EVERY candidate, killed or alive: every Stage-1 plan, Stage-2 row and deviation row. `pre_vars` = state it needs; `eff_vars` = state it writes or corrupts (real identifiers in the code, `;`-list); `terminal` Y when it moves a victim's value.
2. `v2gate.sh $RD derive` writes `chains/paths.tsv`: every path backward from a terminal node, depth up to `CHAIN_K` (4), linking a node whose effect meets the next node's precondition. `chains/paths-cut.txt` shows how many paths the cap cut.
3. `chains/paths-dispo.tsv` `path_id disposition`: `RUN` (then a PATH row in `dispatch-C10.tsv`, row_id = path_id, and a run that executes the whole chain) or `BROKEN:<from>><to>:<reason>` naming the link that fails, which must be a real step of that path.
4. New primitives seen while chaining become new nodes. The step is generative, not only a sort.

## Gate `v2gate.sh $RD C10`
Checks: every candidate is a node; node variables exist in the code; at least one terminal; `paths.tsv` equals the computed search; every path dispositioned; BROKEN links are real steps; RUN paths dispatched; every VIOLATED run escalated with a damage tier; seam ids exist; every non-trivial seam traced in code to a terminal sink, its escalated candidates real and dispatched.
Not checked: that `worst` is truly the worst tier; that a BROKEN reason is true.
