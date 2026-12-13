# C02P INVARIANT PROOF: name what must never break, prove it, every hole becomes a run

Goal: for every critical invariant of the target, a written proof that it holds, built from four directions, where every step the proof cannot close becomes a dispatched run. Mandatory on every run, right after C02.
Why: a model finds a bug when the code and the invariant it breaks are in its context at the same time. The C02 grid does this per flow and column. This card does it per invariant, across flows and components, so bugs that only show when several checks are read together get a place to surface. Four lists look at the same code from four sides; what one misses, another catches.
Start and end: read this whole card; end line in `phase-log.md`.
Blind: as C02 (no catalog, prior-art, bug file or scope text). Sources: the code (whole-file reads), its docs, specs, comments and tests, and `model/VIEW.md`.
Output: `props/` (headers in `templates/props/`). Gate: `v2gate.sh $RD C02P`.

## 1. The four lists
1. `props/invariants.tsv` `inv_id level parent statement adversary flows`
   - `MAIN`: what must never happen, system level, with its scope inside the statement. Shapes: value kind K is never created or destroyed except by its issue / burn rule; only the holder's authority moves the holder's value; every consumed id is consumed once wherever it can be presented; every pending state ends without the owner's help; every honest node computes the same state from the same input; a price stays inside its bound. `flows` = the flows it protects. Every rank-4/5 flow and every value kind used in `flows.tsv` sits under a MAIN.
   - `SUB`: a mechanism that, with its siblings, gives the parent. At least two per MAIN. Floor: a mechanism an auditor can check, never a file:line or one bug guess. Walk conservation, uniqueness, monotonicity, authority binding, domain separation, atomicity and rollback, soundness, completeness, liveness, non-malleability for each node; split only into sub-mechanisms that are checked separately.
   - `adversary` (`;`-list): HOLDER COMPONENT_OWNER INSIDER OUTSIDER OPERATOR UPSTREAM.
2. `props/breaks.tsv` `brk_id inv_id source site pattern result`: every way an invariant can fail, as a pattern (never one file:line).
   - `NEGATE_GUARD`: every guard of a rank-4/5 flow, negated (missing, wrong, bypassable); `site` = the guard line.
   - `NEGATE_RULE`: every rule of list 3, negated; `site` = the rule_id.
   - `CLASS`: a bug class that fits (overflow, rounding direction, unit or precision mix, non-canonical input, call order or callback, partial failure without undo, replay, stale read, clock, reorg, name or type confusion, unbounded loop). At least one per MAIN.
   - `HOSTILE_PATCH`: the smallest change a rogue maintainer could land unnoticed that breaks the invariant, written as a pattern. At least one per MAIN.
   - `OPEN`: anything else.
   - `result` after the hunt: `INSTANCE:<file:line>`, or `NONE_FOUND:<variants, inputs and code tried>`. A code path that passes the pattern as worded is not cleared: try the neighbouring variant the wording misses ("verified" over which message, under which key).
3. `props/rules.tsv` `rule_id inv_id source quote`: normative statements from docs, specs, README, comments and tests, quoted word for word (`source` = file:line or URL; the gate checks a file quote against the cited lines). Every C02 promise is a rule with `rule_id` = its promise_id.
4. `props/code.tsv` `unit inv_id what`: every function or block that bears on an invariant (`unit` = `file::func`, `file::_TOP` for top-level code; `inv_id` a `;`-list), with one line on what it does for it. Every function holding a sink or guard of a rank-4/5 flow is a unit, and its file is read whole (`v2gate.sh $RD read`).

## 2. Build in rounds
- Order inside a round: rules, invariants, code, breaks (each list reads the ones before it). Each list adds from its own source and from the others: every break with no SUB it breaks gets one; every unit or rule whose mechanism has no invariant gets one; every invariant with no unit that enforces it gets one.
- After each round write `props/rounds.tsv` `round rules invariants units breaks` (row counts after that round). Stop when a round adds fewer than 3 rows in total, at most 3 rounds.
- After round 2, the blindspot pass `props/blindspots.md`: walk every MAIN clause by clause and name the SUBs that cover each clause; for each attacker class, time class (late, twice, out of order, after a restart or upgrade), concurrency, build and supply chain, test vs production, scale edges and cross-protocol use, say which invariant or break row engages it; end with `SURPRISE: <the finding that would surprise most if it came in tomorrow>`. What it finds goes into the lists before the stop check.

## 3. Audit: one lens per pass, small batches
- A batch is 1 to 3 items of one list that need the same code in context (one rule, one primitive, one protocol step; never a whole file of unrelated functions). A parent and its own child never share a batch: the parent pass judges how the children compose, each child pass goes deep. Work the batches in order of severity x likelihood across all four lenses, never one list to the end first. Every pass is fresh: it never leans on an earlier finding ("covered by X").
- Each batch writes `props/runs/<lens>/<batch>.md` (`lens` = proof | break | rule | code). One readback line per item: `AUDITED <id> (<item text>)`. Items started but not argued through: `DEFERRED <id> <reason>`; they stay open and get a smaller batch next. Deferring costs one more pass; a thin "it holds" hides a bug. Split an item that turns out to hold several mechanisms (new SUB, break or unit rows) and audit the parts.
- proof lens: `props/proofs.tsv` `inv_id step claim site against verdict`. Each step names the code that does it (`site`) and what the checked value is tied to (`against`: a file:line, a rule_id, or `STATE: CONFIG: INPUT: CONST: SIGNED:<name>`). Values shown equal to each other but never tied to the authoritative one: GAP. Every invariant with children also gets a step `CHILDREN: <why the children together give the parent>` (site and against `-`). `verdict` STEP_HOLDS | GAP.
- break lens: hunt each row across the whole scope; the result names what was tried.
- rule lens: is the rule enough to give the invariant (under-specified, unsound composition, two rules that disagree)? A rule that says MUST and has no unit enforcing it is a gap.
- code lens: read each unit whole with no bug in mind. Compare siblings: callers of one helper, or two paths doing one job, that discharge a duty differently. A comment calling a check redundant, impossible or enforced elsewhere names an assumption: verify it. Security-relevant code no invariant covers gets a new invariant.
- `props/gaps.tsv` `gap_id inv_id lens site what`: every GAP step, every INSTANCE, every hole a pass found, and fragility worth knowing (safe today only because of an unrelated check). A gap is a candidate, never a finding: C04 dispatches every one (kind PROP) and only a run decides it.
- Log sweep, last: re-read every run log and turn each concern written down but not filed into a gap. `props/logsweep.md`: `FILED <gap_id>` lines, or `NOTHING: <why>`.
- Reading decides: grep points to places and fans out after a whole-file read; it never finds or closes an item.

## 4. Later cards
- C03 reads `props/invariants.tsv` and `props/gaps.tsv`; a plan's `law` names the invariant it breaks where one fits.
- C04: one dispatch row per gap (`kind PROP`, `row_id` = gap_id).
- C08: the blindspot pass again with all the data, `council/blindspots.md` (same shape as `props/blindspots.md`, plus: proofs that closed too easily, three NONE_FOUND hunts re-run with new variants). New holes go to `council/blindspot-gaps.tsv` (gaps header, lens `blindspot`) and are dispatched in `dispatch-C08.tsv` (kind PROP).
- C12: the adversary also tries to make each finding worse: every adversary class, every consumer of the broken guarantee, the impact class above. The sibling sweep names the construct and the question every site must answer (see C12); the finding's own site must come out SELF, or the construct is wrong.

## Gate `v2gate.sh $RD C02P`
Checks: headers, enums, unique ids; the tree (every SUB leads to a MAIN, two SUBs per MAIN); no file:line in a statement or pattern; every rank-4/5 flow and every used value kind under a MAIN; every rank-4/5 guard and every rule negated; a CLASS and a HOSTILE_PATCH row per MAIN; every result INSTANCE with a resolving site or NONE_FOUND with what was tried; rule sources resolve, file quotes are word for word, every promise is a rule; units exist, were read whole, and cover every function with a rank-4/5 sink or guard; every invariant has proof steps, every parent a CHILDREN step, every leaf a code step, a code unit and a break row, every step a resolving site and an `against`; every GAP step and INSTANCE is a gap; every item of every list has an AUDITED readback that echoes its text; batches of 1 to 3; no parent with its own child; the last round matches the lists and the stop rule holds; the blindspot file walks every MAIN and has a SURPRISE line; the log sweep is written.
Not checked: that a proof step is true, that the hunt was serious, that the invariants are the right ones (the owner reads `props/invariants.tsv` at the C02 checkpoint).
