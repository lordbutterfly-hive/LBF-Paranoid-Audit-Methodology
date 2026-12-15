# LBF Audit Methodology (Version 2)

**Not just a code review. An audit the agent has to prove.**

A run starts by building a complete model of the system: its assets, trust boundaries, assumptions and attack surfaces. It then runs targeted invariant and property tests against the real code, with fuzzing and stateful campaigns that push it through adversarial states. It hunts the seams between components, the places where systems interact, trust each other's outputs or make assumptions that may not hold. Dedicated adversarial agents turn those deviations into real attacks, each with an exploit path and the attacker's payoff. Every candidate is adjudicated by trying to disprove it. When the fix lands, the same tests run again at the fix commit, so "fixed" is a test result, not a claim.

LBF Audit Methodology turns an AI coding agent (Claude Code) into a security auditor whose work can be checked. You point it at one repository or whole codebase. The agent maps the code, writes a model of how money and authority move through it, plans attacks against it, and then proves or disproves each one by running real tests against the real code. A shell script, the gate, checks every step against the code itself. The agent cannot skip a step, cannot mark something as checked without running it, and cannot call the code clean on its own.

## What it does

For one repo at one pinned commit, a run:

1. **Lists everything that matters.** The gate computes the list, the agent does not choose it: every source file, every place value is written, every entry point, every consumed id (nonce, deposit id), every panic, swallowed error, status change and outside input, and every call of a value function from one component into another.
2. **Models the system.** Money flows and the guards on them, state machines, ids that must be used once across every chain, dependencies and what they can really send, the seams between components and their timing, documented and intended behavior, the assumptions the code makes, what each guard trusts, every path by which a caller reaches it, and where the keys live. The model is checked against real mainnet records and, blind, against the sites of past bugs.
3. **Attacks it.** Four attacker seats (a large holder, an owner of a hostile component, a small insider, a saboteur who collects later) write robbery plans: first blind to every known bug, then again with all the data the run produced.
4. **Proves by running.** Every open question becomes a test, fuzz run, devnet step or mainnet read against the real code. A pass counts only if breaking the guard makes the same test fail. A failure counts only if the legit path passes in the same test. Money accounting is searched with stateful fuzz campaigns (sequences of real calls), never with one fixed test.
5. **Cross-checks against history.** Did each old fix close the whole mechanism or just the reported case. Grep sweeps that are each proven on a real past bug. 272 technique checks, 45 shapes from real 2025-2026 incidents, 126 audit methods (17 of them must actually run) and the mechanisms pulled from public audit reports, each answered with a run or a recorded search. Optionally every security commit of THORChain, Chainflip, go-ethereum, wormhole and tss-lib, one at a time.
6. **Chains and escalates.** Combines candidates, including killed ones, into multi-step attacks, and rates each problem by where the money finally lands, not by how it looks locally.
7. **Adjudicates.** A finding must show the path from an entry point, a value change for a victim who is not the attacker, a passing run once the guard is restored, and survive an independent adversary. When a bug file is given, the method is also calibrated: 3 known real bugs from it go through the same gate blind and must survive.
8. **Reports.** The gate writes the coverage report and seals the run.
9. **Checks the fix.** After the seal, `fixcheck <commit>` re-runs every finding's test and every passing guard test, unchanged, at the fix commit. A finding is FIXED only when the attack test now passes and the legit flow still works; a guard that held and now fails is REGRESSED.

## How it catches bugs

| Technique | What it does | Tools |
|---|---|---|
| Computed attack surface | At the pinned commit the gate greps 7 kinds of sites (value writes, entry points, consumed ids, panics, swallowed errors, status writes, external inputs). Each must be modeled or excluded with a reason. | per-language patterns in `gates/patterns/` |
| Static analysis | Every tool for the target class runs at the pinned commit; every hit in a value file is triaged. | go-node: govulncheck, gosec, staticcheck, nilaway, the Go race detector, a cgo dependency check, semgrep, CodeQL. go-contract: govulncheck, gosec, staticcheck, semgrep. evm-sol: Slither, Aderyn, Mythril, semgrep. web: pnpm audit, semgrep. js-node: npm audit, semgrep. zk-rust: cargo audit, clippy, semgrep |
| Invariant mining | From the code and its documents: every documented promise, comment, README claim, test-as-spec and "unreachable" panic becomes a predicate, and every money flow gets an intent written before its guards are read. From real data: the model is checked against live mainnet records (a state the model lacks, a duplicate id = a replay that already happened, a negative balance, sums that must match, stuck states). Trace-mined invariants, metamorphic relations and stateful failure paths are required methods every run. | `live` read-only pulls, `model/MINED.tsv` |
| Critical-invariant proofs | Every critical invariant is split into mechanisms and seen four ways: the invariant tree, every way it can break (negated guards and rules, bug classes, a hostile-committer patch), rules quoted word for word, and the code units. Small audit batches with readbacks; a written proof per invariant where each checked value must be tied to an authoritative source; every open step and every instance found becomes a dispatched run. | C02P, `props/` |
| Property tests on the real code | Every open cell of the attack grid gets a run against the real code, or stays UNDECIDED with the run that would decide it. A test must import the real package, start from an exploitable state and measure what the victim holds. | the language's test runner: go test, forge, vitest, cargo test |
| Fuzzing | Bounds include 0, 1, dust and max; at least 1,000,000 executions per campaign. | the language's own fuzzer: Go fuzzing, Foundry fuzz and invariant tests, proptest or cargo-fuzz, fast-check |
| Stateful campaigns for money | Money accounting holds only after a stateful campaign: random sequences of real calls over one shared state, conservation checked on what each sequence leaves. One fixed test is refused. | the same fuzzers |
| Mutation testing | A passing test counts only if a mutant that breaks that row's own guard makes it fail. A guard run also needs the legit caller to pass through the same harness. | one mutant diff per run |
| Devnet and live reads | Byzantine members, reorgs, collusion and liveness under load run on a devnet; deployed state is read from mainnet; deployed hashes are rebuilt from source. | DEVNET and LIVE_READ lanes, `prov` |
| Shape sweeps | Regex sweeps for bug shapes, each proven on a real past bug before it counts. | `reference/sweeps-required.tsv` |
| Catalog backstop | 272 technique checks, 45 incident shapes, 126 audit methods and mechanisms from public audit reports, each answered by a search or a run. | `reference/`, Solodit |
| Prior-fix check | Did each old fix cover the whole mechanism, or only the reported case? | value-flow symbols vs fix symbols |
| Adversarial council | Four attacker seats write robbery plans: blind first, then with all the run's data. | C03, C08 |
| Seams, combos and chains | Pairs and triples of candidates (dismissed ones included), multi-step chains, each escalated to its worst terminal outcome. | C09, C10 |
| Adjudication | Every candidate is attacked: path from an entry point, a victim who is not the attacker, a passing run once the guard is restored, an independent adversary. | C12 |
| Fix check | The audit's own tests re-run at each fix commit. | `fixcheck` |
| Competitor commit walk (optional) | Every security commit of comparable projects, checked by function against the target. | THORChain, Chainflip, go-ethereum, wormhole, tss-lib |

## What you get

- `coverage.md`, written by the gate. Line 1 is `NOT CLEAN: VIOLATED=n UNDECIDED=m` or `CLEAN CANDIDATE`. Then: what was checked and the verdict of each check, findings by damage, every open item with the exact run that would decide it, exclusions by reason, source files nothing touched, relationship coverage per seam, how many known bugs each stage found, and every exception the owner approved.
- Findings with a runnable repro, a damage tier (drain, mint, freeze, halt, DoS, dust), a severity, a likelihood tag and the adversary's verdict.
- The whole run folder (model tables, tests, run logs, ledger), hashed so any later edit shows.
- In internal mode, a row in your bug file for every finding and every open item.
- Per fix commit, `fixcheck/<sha12>/FIX-REPORT.md`: FIXED / OPEN / REGRESSED / UNCHECKED per run, bound to that commit and hashed.

## Who it is for

Teams that audit code holding real money (bridges, L1 / L2 nodes, smart contracts, wallets and front ends, ZK provers) with AI agents and need to know what the audit really covered.

Two modes:
- **INTERNAL**, your own code: severity = damage. A bug is never rated lower because only an admin, a multisig or an insider can trigger it.
- **EXTERNAL**, bug bounties: a victim gate applies (the victim is not the attacker, a third party really loses value, the flow is used on chain, no privileged precondition).

Supported today: Go nodes and services, Go / TinyGo contracts, Solidity, TypeScript apps, JavaScript chain nodes with JS contracts and Rust ZK code (see Target classes).

## What it is not

- Not a scanner. It runs static tools, but the work is the model, the attacks and the runs.
- Not hands-off. A person (the **owner**) answers the start questions, approves every exception and reads three checkpoints. The agent does everything else.
- Not a guarantee. The gate forces coverage and proof. It cannot force good ideas. The report says exactly what was and was not covered, so nobody has to take "clean" on trust.

## How a run is built

One audit run = one repo, one language, codebase. The run goes through 15 phase cards (`cards/C00` to `cards/C13`, with `C02P` right after `C02`). Each card says what to produce, in which file and with which exact columns. After each card, `gates/v2gate.sh` checks the output against the code and either passes or names exactly what is missing.

## Why the gate exists

An LLM auditor drifts. It skips phases, stops early, reads code instead of testing it, and writes "checked, clean" for things it never ran. Our first method (PRUNED, not in this repo) had gates too, but they parsed the agent's own text.

The V2 gate trusts nothing it can compute itself:

- **The gate builds the work list.** At the pinned commit it greps the code for 7 kinds of sites: value writes, entry points, consumed ids (nonces, deposit ids), panics, swallowed errors, status writes and external inputs. Each site must end up in the model or in an exclusion with a reason from a fixed list. Coverage is a set difference against that list, never a number the agent typed.
- **Run it, never read it.** Only the gate writes verdicts, from run logs, into `runs/VERDICTS.tsv`. HOLDS = the test passes, prints proof it reached the risky state, and fails when a mutant breaks that row's own guard line. VIOLATED = the test fails while a legit control run passes at the same commit. Anything else is UNSEARCHED and fails the gate. A test has to import the real code. If it redeclares the function it tests, it fails.
- **Sweeps prove they work.** Each required grep sweep is proven on a canary: a real past bug at its pre-fix commit. The gate re-runs the regex there. A sweep that no longer flags its own bug fails. Canaries point into your own past bugs, so they live in your local `CANARY_ROOT/canaries.tsv`, never in this repo.
- **Blind first, data second.** Attack plans are written (C03) before the agent sees prior findings, the bug catalog or any scope text, so known bugs cannot steer where it looks. Data comes in at C08. By then the blind plan list exists, so data can add plans and dedup, but cannot steer.
- **One place for verdicts.** Scope, severity and dedup enter only at C12. A finding needs a call chain from an entry point, a twin run that passes with the guard put back, a before / after value change, an attacker who is not the victim, and an adversary review. Calibration: the gate picks 3 proven bugs from the bug file and puts them through C12 blind. If C12 kills any of them, the run stops.
- **Locks.** Each passed card is hashed. Re-running a later card re-checks the earlier locks, so edits after the fact show.

## The 15 cards

| card | what it does |
|---|---|
| C00 START | owner questions (agents or solo, internal or bounty, which repos and bug file), pinned commit, mainnet and upstream commits, scope; checks the mechanism catalog and pins the whole reference for the run |
| C01 RECON | computed sets, static tools, triage of every static hit, all prior findings on the repo, deployed build vs source |
| C02 MODEL | the model as 14 tables: flows, value kinds, guards, consumed ids, state machines, dependencies, promises, seams, assumptions, what each guard trusts, caller paths per guard, secrets. Every computed component edge must be a seam. Checked against real mainnet records (live mining) and against past bug sites, blind |
| C02P INVARIANT PROOF | the critical invariants (what must never happen, split into the mechanisms that give it) seen through four lists: the invariant tree, every way each can break, the rules quoted from docs and comments, and the code units. Each item is audited in small batches with a readback; every invariant gets a written proof whose steps say what each checked value is tied to; every step that does not close becomes a dispatched run |
| C03 COUNCIL STAGE 1 | blind attack plans from 4 seats (economist, mechanic, insider, saboteur) for every risky cell and assumption |
| C04 DISPATCH | every open cell, plan, static hit, guard and mainnet violation gets exactly one run |
| C05 SEARCH | the runs: real-code tests, fuzz, devnet or live reads. Verdicts computed by the gate |
| C06 PRIOR FIX, SWEEPS, CATALOG | did each old fix close its whole mechanism, canary-proven shape sweeps, and a searched answer for every catalog, incident, method and verified mechanism row routed to this class |
| C07 COMMIT WALK | every security commit of competitor codebases (THORChain, Chainflip, go-ethereum, wormhole, tss-lib), one at a time. OFF unless the owner turns it on |
| C08 COUNCIL STAGE 2 | the same seats re-attack every plan with all the data from C05 to C07 |
| C09 DEVIATION, COMBOS | negate every assumption, plan and defensive feature, find the guard that should stop it; run component pairs, triples and atomic units |
| C10 ESCALATION, CHAINS | rate each violation by where its value finally lands; trace each seam to where its value ends; search chains of candidates backward from each victim |
| C11 LEDGER | one row per dispatched item, one checked status each, no orphan tests |
| C12 ADJUDICATE | the one gate for findings (see above), severity, adversary, sibling sweep, calibration |
| C13 CLOSE | the gate writes `coverage.md`, seals the run, every open row goes to the bug file, every finding feeds a sweep |

The agent reads each card in full at its start and again at its end, and writes one MISSED / DONE line in `phase-log.md`.

## What the gate cannot check

The owner's checkpoints (after C02 and C02P, after C08, before anyone says "clean") cover these:

- that the agent runs the gate at all
- idea quality: the council plans and the hypotheses (the report prints how many known bugs each stage found, as the measure)
- whether a NOT_VALUE_PATH or NO reason is true
- whether a trusted-value regex is wide enough, or a controller / scope label is true
- whether a search regex was a serious one
- who wrote an escape line (OWNER-OK lines are text)
- lock forgery
- blindness in solo runs (a solo run says DECORRELATION: none)
- that an agents=YES double pass really ran
- that a stateful fuzz campaign mixed different calls (the gate sees the sequence length and the killed mutant, not the mix)
- that a fix closes siblings its test does not reach (`fixcheck` proves the tested case at one commit; the next audit's C06 prior-fix check looks for the rest)

## Layout

| path | what |
|---|---|
| `cards/C00..C13` | one card per phase: goal, steps, exact file headers, what the gate checks, what it cannot |
| `gates/v2gate.sh` | the gate: `v2gate.sh <rundir> <card or command>` (commands in its header) |
| `gates/patterns/<LANG>.tsv` | the regexes behind the 7 computed sets, per language |
| `gates/lang/<LANG>.env` | language layer: source globs, test-file and test-output rules, import / redeclare checks |
| `gates/walk-grep.txt` | the fixed commit message grep for the commit walk |
| `gates/smoke/` | the gate's own tests |
| `templates/` | `RUN.env`, the run record, every TSV header |
| `reference/` | catalog, method bank, incident shapes, sweeps, council, attack primes, routing tables |

## Requirements

- bash 4+, git, GNU coreutils, awk, sha256sum
- the target's toolchain: Go for `go`, Foundry for `sol`, Node / npm for `ts`, cargo for `rust`
- the static tools for the target class (`reference/static-required.tsv`, e.g. govulncheck, gosec, staticcheck, nilaway, semgrep for Go)
- for council agents: Claude Code with the Workflow tool (`reference/council/stage1.workflow.js`, `stage2.workflow.js`). Without agents, the seats run solo in one context.

## Running an audit

```bash
M=/path/to/LBF-Paranoid-Audit-Methodology
RD=/path/to/audits/<RUN_ID>; mkdir -p "$RD"
cp "$M/templates/RUN.env" "$RD/"      # fill every key, see cards/C00-START.md
# write $RD/scope.txt and $RD/escapes.tsv as C00 says
bash "$M/gates/v2gate.sh" "$RD" C00
```

Then card by card:

1. **C00**: ask the owner: agents or solo; INTERNAL or EXTERNAL; repos and bug file. The commit walk stays OFF unless the owner asks for it (the agent never asks or offers). Fill `RUN.env` and `scope.txt`, gate C00.
2. **C01**: `compute`, `static`, prior art. **C02**: the model (`slice <comp>` gives the work list per component; `view` writes `VIEW.md`). **C02P**: the critical invariants, their four lists, proofs and gaps. **Owner checkpoint: the C02 and C02P gate output, `VIEW.md` and `props/invariants.tsv`.**
3. **C03** council Stage 1 (blind), **C04** dispatch, **C05** runs (`run <id> main|mutant|control|twin`, then `verdicts`).
4. **C06** prior fix, required sweeps, backstop (`search <child> '<regex>'` for NO_SITE), **C07** commit walk only if the owner turned it on (`derive` writes the commit list), **C08** council Stage 2. **Owner checkpoint: the C08 gate output.**
5. **C09** deviation, pairs, triples, **C10** escalation and chains, **C11** ledger, **C12** adjudication, **C13** close (`report` writes `coverage.md`). **Owner checkpoint before anyone says clean: `coverage.md` line 1 and `status`.**
6. **Fixes**: fetch each fix commit into `TARGET_REPO`, then `fixcheck <commit>` (C13 "After the seal"). Exit 0 only when nothing is OPEN, REGRESSED or UNCHECKED at that commit.

A card must pass again when re-run after later cards. Exceptions go in `escapes.tsv` as `OWNER-OK <date> <who>` lines, and every one is printed at the top of the final report.

## Target classes

| TARGET_CLASS | LANG | covers | required sweeps | competitors when the walk is on |
|---|---|---|---|---|
| go-node | go | Go nodes and services: consensus, state engine, P2P, gateways, indexers, relays | 10 | thorchain chainflip go-ethereum wormhole tss-lib |
| go-contract | go | Go / TinyGo (WASM) contracts: DEX, bridges, tokens, NFTs, mappings | 8 | thorchain chainflip go-ethereum wormhole |
| evm-sol | sol | Solidity contracts | 3 | thorchain chainflip wormhole |
| web | ts | web apps, SDKs, wallets, bots | 10 | none |
| js-node | ts | JavaScript chain nodes and sidechains with their in-repo JS contracts | 6 | none |
| zk-rust | rust | Rust ZK provers and light clients | 3 | sp1-helios (upstream) |

A repo with two languages = one run per language. Every class routes every catalog parent, all 45 incident shapes and the 77 method-bank rows no card runs (`reference/catalog-routing.tsv`). The only not-applicable rows are in `reference/catalog-na.tsv`, each with its reason.

A new target class needs rows in `catalog-routing.tsv`, `class-patterns/<class>.tsv`, `sweeps-required.tsv`, `static-required.tsv` and `competitors-required.tsv`.

## Reference files

| file | read by |
|---|---|
| `CATALOG-V2.md` (technique children E1 to E18b) | C06 backstop |
| `METHOD-BANK.md` + `method-bank.tsv` (126 methods: 47 run by a named card, 77 backstop rows `M.<n>`, 2 not applicable) | C06 backstop. The mapping answers "did we run every method" |
| `INCIDENT-SHAPES.md` (45 rows `INC.<id>`, results removed so Stage 1 stays blind) | C03 seed, C06 backstop |
| `method-run-required.tsv` (17 methods that must run, not only be searched) | C06 |
| `mechanisms/` (mechanisms from public audit reports, see below) | C00, C06, C08 |
| `V1-PARITY.tsv` (each place the first method was stronger, and the V2 check that now covers it) | the owner |
| `sweeps-required.tsv` (42 sweeps: regex and pathspec) | C06 (the gate re-runs each sweep on its canary from `CANARY_ROOT/canaries.tsv`, in the repo that row names) |
| `council/COUNCIL.md`, `stage1.workflow.js`, `stage2.workflow.js` | C03, C08 |
| `WINNING-ANGLES.md`, `MECHANISM-CORPUS.md`, `PRIMITIVE-CATALOG.md` | C03 primes (attack moves, no findings in them) |
| `DEFENSIVE-FEATURE-UNION.md` | C09 |
| `catalog-routing.tsv`, `catalog-children.tsv`, `catalog-na.tsv`, `competitors-required.tsv`, `static-required.tsv`, `class-patterns/` | the gate |

Changing any reference file changes the method, so it needs the owner's approval. C00 hashes the whole `reference/` folder into the run; every later card fails with CATALOG DRIFT if it changed mid-run.

## Source coverage and relationship coverage

Covering every site is not the same as covering how the sites interact. The gate measures both.

- **Source coverage:** every computed site is in the model or excluded with a reason.
- **Relationship coverage:** the gate finds every call of a value function from one component into another (`model/EDGES.tsv`). Each edge must be a modeled seam or an exclusion with a reason. A seam that carries value or crosses a runtime, and every dependency, needs a timing assumption (order, timing, shared state, lifecycle) or a reason why timing cannot matter. The report shows per seam: discovered, how its assumptions are classified, timing, the attack runs with their verdicts, and any past bug at its ends. The method itself is checked against hidden relationships by the plant test.

## External mechanisms (Solodit)

`gates/ingest.sh` pulls findings from public audit reports and turns them into reusable mechanisms, never copied entries.

- **Pull.** `ingest.sh pull api [pages]` uses the Solodit findings API, newest first, until it reaches findings it already has. If it stops at the page cap first, that is a BACKLOG and C00 refuses to start. `ingest.sh pull git <name> <url> <sha> [path]` pulls a git repo of reports at a pinned commit and splits each report into findings. Later pulls take only new or changed reports. Only HIGH findings by default (`INGEST_IMPACT`). Raw text stays in a cache outside the repo (`~/.cache/lbf-audit/ingest`).
- **Automatic dedup.** At pull time, a finding with the same text as an earlier one, or one that shares at least 70% of its 5-word sequences with a finding in another report (the same finding re-reported), is recorded as a duplicate of the earlier one without anyone triaging it. Two findings of one report are never merged automatically.
- **Key.** Create an API key in your Solodit profile, save it to `~/.config/lbf-audit/solodit.key` with mode 600. The script sends it only as a request header and never prints it.
- **Triage.** Every pulled item gets a row in `SOURCES.tsv`: a mechanism id, an existing catalog child it enriches, `DUP_SOURCE` (same text already pulled, filled in automatically) or `NO_MECHANISM` with a reason. Each mechanism in `MECHANISMS.tsv` is written in our own words: root cause, preconditions, mechanism, violated assumption, symptom, generalization, test strategy, severity conditions.
- **Tiers.** VERIFIED (reproduced, with a repro file and a symptom regex): routed to C06 as a required backstop row, searched with its own regex. CREDIBLE: a Stage-2 council input in C08. UNVERIFIED: counted in the report only.
- **No bloat.** The repo keeps one short line per pulled finding (id, link, firm, title, hash) and mechanisms in our own words, each field at most 600 characters; two findings with the same mechanism map to one row.
- **Enforced, no drift.** C00 fails if any pulled item is untriaged, if the last pull is older than `INGEST_MAX_DAYS` (default 30), if two mechanisms are near duplicates without a stated difference, or if a mechanism copies 12 or more words from a source whose license only allows a link. The catalog is then pinned for the run.
- **Licensing.** Sources keep attribution (firm, link). Report text is not redistributed.
- **Shipped state.** The catalog ships with the HIGH findings of the 2026 reports in `solodit_content` triaged: 13 findings became 6 mechanisms (8 findings) and 5 enrichments of existing catalog rows. Next pull: `ingest.sh pull git solodit-content https://github.com/solodit/solodit_content "" reports` (only reports added since), and `ingest.sh pull api` once you have a key.


## Testing the method

Never with a full audit. The tests are cheap:

- `gates/smoke/run-smoke.sh <dir>` builds a tiny Go project with known bugs, runs an honest pass from C00 to C13, then plants one skip at a time and checks that the gate catches each one, for the reason it should. It also tests the ingestion adapters: an incremental git pull and an API pull against a local mock.
- `gates/smoke/lang-smoke.sh <dir>` checks test-result parsing and the import / redeclare checks for go, sol, ts and rust.
- Real-code check: `compute` and `derive` on a real repo at a pinned commit, and every required sweep's canary re-run in its own repo.

Re-run the smoke tests after every gate edit, never while a devnet runs.

## Cost

| item | size | note |
|---|---|---|
| C02 computed keys, a large Go L2 node | 812 (WRITE 108, ENTRY 229, ID 153, PANIC 96, SWALLOW 40, STATUS 68, EXTERNAL 118) | each needs a flow or a reasoned exclusion |
| C06 required sweep hits | that node 706, a web app 724, a contract repo 148 | one triage row per hit |
| C06 backstop rows, any class | 394 (272 catalog + 45 incident + 77 method), plus verified mechanisms | a search or a run each |
| C07 commit walk (OFF unless the owner asks) | from the first commit, go-node: 13,673 commits | by far the largest cost; from the last walked head only the new commits |
| C03 + C08 council | 4 seats x 2 stages | about 4 to 10M weighted tokens per council run with agents |

Every request re-reads the whole context, so each card has a `Batch:` line: group independent reads, searches and runs into one call, keep each output under about 25 KB, never poll. Batch the I/O, never the thinking: one row and one decision per item stays.

## The 8 drift modes

The tell for each is in brackets.

1. Config and constant checks mistaken for the hunt [all findings are LOW config items].
2. Checking the surface no attacker controls [no plan starts from an attacker input].
3. Reading instead of searching [MANUAL_TRACE everywhere].
4. An early "expect clean" story [verdict words before C13].
5. Killing on trust [kills without a HOLDS run].
6. A critic launched and never consulted [adversary BROKEN ignored].
7. The model skipped [C02 thin, later coverage is mood].
8. Verdict before the gate [anything but UNADJUDICATED before C13 passes].

The overall tell: if every finding is privileged, DoS or dust, the economic, composition and live-state surfaces were skipped.

## Status and known gaps

- Proven by the plant test, the language test and the real-code checks above.
- The Solodit API adapter is tested against a local mock only; the git adapter also on the whole public report repo (842 HIGH findings, 31 removed as duplicates automatically).
- Canaries are local: `CANARY_ROOT/canaries.tsv` (`class sweep_id canary_repo canary_commit canary_site`) gives, per sweep, a clone under `CANARY_ROOT` (`.` = the target), the pre-fix commit and the `file:line` the sweep must flag. A sweep without one needs a `CANARY_NONE` escape, and the report says it was never proven on a real bug.
- `semgrep` uses the `p/default` registry rules unless `SEMGREP_CONFIG` is set. The CodeQL, Mythril and Aderyn invocations are written to their documented command lines but have not yet run in our tests.
- V2 replaces our V1 method (PRUNED-METHODOLOGY.md). Some reference files still name V1 files they were trimmed from (EXPLOITER-COUNCIL.md, TECHNIQUE-CATALOG.md, AUDIT-METHODOLOGY.md) and old tool scripts that are not in this repo. They are pointers to history, not inputs to a run.
