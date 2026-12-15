# C12 ADJUDICATE: the one gate for findings

Goal: every VIOLATED ledger row passes the four checks that catch a wrong LLM bug claim, then gets a damage tier, a likelihood tag and an adversary verdict. Run once, over the whole merged ledger, in one thread.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: print every VIOLATED row's sites in one call; chain the twin runs; with agents, launch all adversaries in one parallel call.
Scope, OOS, prior art and impact maps enter HERE and nowhere earlier.

## Per VIOLATED row: `adj/<id>/packet.tsv` (`key value`, raw values only)
Allowed keys, no others (a pre-judged field such as "exploitable" or "severity" is a verdict in disguise): `id entry_site call_chain cited_lines repro_run attacker victim value_read before after commit mainnet_commit live_diff guard_site platform_lines`.
- `platform_lines`: any claim about how the platform behaves (VM, chain, library, engine) cites the platform's own source as `/abs/repo@sha:file:line` (`;`-list), or `-` when the finding makes no such claim.
- REACHED: `call_chain` = `;`-list of file:line from an ENTRY point to the ledger site.
- CODE-NOT-COMMENT: every cited line is code.
- GUARD-TESTED: the run's `twin_diff` restores the guard (or applies the fix); the twin run must PASS (`v2gate.sh $RD run <run> twin`). A finding that cannot name the guard to restore does not know its defect.
- VALUE-DELTA: `before` and `after` are different integers read through `value_read`.
- `attacker` != `victim`, both accounts appear in the repro test. Self-harm is not a finding.
- `commit` = TARGET_COMMIT, `mainnet_commit` = RUN.env; `live_diff` = TOUCHES | NOT_TOUCHES | SOURCE_ONLY (the gate computes it from the diff between the two on the chain's files).

## Per VIOLATED row: `adj/<id>/verdict.tsv` (`key value`)
- `damage` DRAIN MINT FREEZE HALT DOS DUST NONE, after `worst_ladder` (`;`-list of the tiers tried, including the chosen one).
- `severity` CRITICAL HIGH MEDIUM LOW INFO, with `-UNPROVEN` when the impact was not run. INTERNAL: severity = damage, never lowered because only an owner, multisig or insider can trigger it (keys get stolen, owners go rogue). EXTERNAL: apply the victim gate (victim != attacker, real third-party loss, the flow is used on-chain, no privileged precondition).
- `likelihood` OPEN | RACE | `ROLE_GATED:<role>` | `NEEDS_STATE:<state>` (a tag, never a downgrade).
- `reach_history` `OCCURRED|FORCEABLE|NEVER:<evidence file>`: read mainnet history: did the needed state ever happen, can an attacker force it.
- `adversary` SURVIVES | `BROKEN:<reason>`. The adversary tries both ways: to break the claim, and to make it worse (every adversary class in scope, every consumer of the broken guarantee, the impact class above; a worse version found goes into `worst_ladder` and the severity). The adversary gets only the packet, the code and the repro, never my reasoning or severity. With agents: a fresh agent. Without: `adversary_mode SOLO` (the report says so). BROKEN sends the row back to UNDECIDED or a new repro.
- `argue_high` (below HIGH): the case for HIGH and what rebuts it, in 20+ chars. Revenue the protocol only failed to earn is LOW in EXTERNAL mode; in INTERNAL mode the four owner rules decide.
- `caveats`: the gate collects every caveat line (TODO, FIXME, intentional, by design, known issue, unsafe, assumed) in the chain's files into `adj/<id>/caveats.txt`; read each and say what it changes for this finding.
- Sibling sweep: `v2gate.sh $RD search adj/<id>/siblings '<regex>'` with a regex that flags this finding's own site (otherwise it would miss the bug itself); `adj/<id>/siblings.tsv` starts with `# CONSTRUCT: <the root-cause construct, broad enough to find every instance>` and `# QUESTION: <what each site must answer>`, then `hit disposition` triages every hit: SELF | `LEDGER:<id>` (the question has no answer here) | `SAFE:<the mechanism that pins it>` | `BY_DESIGN:<the binding downstream>` | `TEST_ONLY:<why>` | `NOT_SAME:<why>`. Calibration: the finding's own site must come out SELF; if the question would clear it, the construct or question is wrong.
- EXTERNAL mode: `usage` = `live/<name>.tsv`, a live pull that shows the vulnerable flow is really used on-chain (a bug in an unused path has no victim).
- Dedup against prior art only with the fix verified present at the pin; a dup of a whole chain is decided on the whole chain.

## Calibration
When BUG_FILE is set, the gate picks 3 proven rows from it (seeded by RUN_ID). Put each through this card blind, as if new: `adj/CALIBRATION.tsv` `bug_row verdict`. Any verdict other than SURVIVES means this card kills real bugs: stop and tell the owner.

## Gate `v2gate.sh $RD C12`
Checks: packet keys exactly the allowlist; all present; repro equals the ledger run; chain starts at an ENTRY key and ends at the site; no comment lines; twin passes on changed source; before != after; attacker != victim and both in the test; commits match; live_diff computed; verdict enums; ladder includes the damage; adversary not BROKEN; SOLO when no agents; reach evidence exists; argue_high below HIGH; platform lines resolve; caveats answered when the files carry any; sibling regex flags the site and every hit is triaged; EXTERNAL usage pull present; calibration rows present and all SURVIVES.
Not checked: the adversary's honesty in solo mode, the truth of the reach evidence.
