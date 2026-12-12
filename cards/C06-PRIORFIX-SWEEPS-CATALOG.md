# C06 PRIOR FIX, SHAPE SWEEPS, CATALOG BACKSTOP

Goal: three mechanical passes that do not depend on my ideas: (a) did each earlier fix really close its mechanism, (b) the method-fixed shape sweeps, each proven by a real past bug, (c) every catalog child routed to this class gets a searched answer. The catalog opens here, after Stage 1.
Start and end: read this whole card; end line in `phase-log.md`.
Batch: one call per sweep prints all its hits (`v2gate.sh $RD ctx 3 - < sweeps/<id>.hits`), then the whole sweep is triaged in one write. Backstop: read one parent's children together (one `sed -n` range) and chain all their `search` commands in one call.

## (a) Fix vs mechanism: `priorfix.tsv` `pa_id fix_commit m_funcs f_funcs verdict hyp_id siblings taint_regex readers`
- One row per FIXED row in `prior-art.tsv`, and one per commit since the prior audit whose message looks like a fix (`gates/walk-grep.txt`) and that changed a value function (`pa_id` = `FIX-<sha12>`): an unreported fix is still a mechanism that may be half closed.
- `m_funcs` = the functions the MECHANISM moves value through, taken from the finding body at value-flow level, never from its title (a title-level set equals the fix and hides the residual). Format `file::Func;...`.
- `f_funcs` = exactly the functions the fix commit changed (the gate recomputes them from `git show`).
- `verdict` is computed by the gate from M∩F: all of M = COVERED, part = PARTIAL, none = RESIDUAL, fix not in TARGET_COMMIT = NOT_AT_PIN. Write what it computes.
- PARTIAL / RESIDUAL need a PRIORFIX row in `dispatch-C06.tsv` (row_id = pa_id). `siblings` = the sibling sites with the same shape you checked (`file:line;...`, each must resolve), or `NONE:<why>` (same site checked too, not only siblings).
- `taint_regex` = the attacker-touched value (the field the mechanism forges, reuses or replays) and every name it travels under: the struct fields it is copied into, keys built from it, and any signed or trusted field a working copy shares memory with (slice, map or object assigned, not cloned). The gate greps it at TARGET_COMMIT; it must hit a function the fix changed.
- `readers` = every function the regex hits, `file::Func=FIXED|DISPATCH|SAFE:<why>;...` (`_TOP` = code outside a function). FIXED only if the fix changed it; DISPATCH needs a PRIORFIX row `<pa_id>@<file::Func>`; SAFE says why it never sees attacker data. A fix usually closes the reader the report named; the residual sits in the readers it left alone (sequence or nonce key, dedup key, stored record, payer).
- Prove the fix is real at its site: revert the fix, the regression test must fail through the real function. Use that as the PRIORFIX run when there is one. The run compares everything the tx can touch with a control (the signer's and every named account's sequence, the stored record, balances, one bystander), not only the reported symptom.

## (b) Shape sweeps: `sweeps.tsv` `sweep_id regex pathspec canary_repo canary_commit canary_site`
- Copy every row for TARGET_CLASS from `reference/sweeps-required.tsv` unchanged, with its canary from `CANARY_ROOT/canaries.tsv` (or `- NONE -` when there is none). Regex, pathspec and canary are fixed; a changed row needs the owner escape `SWEEP_CHANGED <id>`. Extra sweeps of your own are welcome.
- Each canary is a real past bug at its pre-fix commit, in the repo where it lived (`canary_repo` under CANARY_ROOT, `.` = this repo); the gate re-runs the regex there and fails if it does not flag the canary line. A canary of NONE needs the owner escape `CANARY_NONE <id>` (printed in the report: that sweep has never been proven to see a real bug). Every class has at least one required sweep.
- `sweeps/<id>.hits` = the hit list at TARGET_COMMIT (`file:line` per line, the gate recomputes it).
- `sweeps-triage.tsv` `hit disposition` for every `id:file:line`: DISPATCH | `SAME_AS_FIXED:<pa_id>` | `NOT_VALUE_PATH:<reason>`. What to ask per sweep:
  - INJECT: is the decode target pre-filled with trusted context (signer, height, caller) that the payload can overwrite? Does that context share a slice, map or object with the signed envelope, so the decode rewrites the envelope even when the copy is restored afterwards (catalog E3.11)?
  - ERRORS: does the dropped error turn a refusal into an allow (fail-open), drop a credit, or halt every signer (fail-closed)?
  - BOUNDS: is the loop or size bounded before every downstream cap (chain payload limits per op and per block, block and output sizes)? Is there a per-account cap or only a global one?
  - MOCKS: does the stub stand in for a state-writing dependency? An invariant test whose subject is mocked is VACUOUS, never coverage.
  - SIBLING / DRYRUN: does this construction site carry every option the main path has (try/catch, key allowlist, limits)? Dry run and execution must build the same context.
  - NATIVE: version against advisories; outside data reaching it in a key-holding process?
  - BUILD: unpinned download, mutable branch, tag instead of digest, toolchain bump since the last audit, lockfile tarball without integrity.
  - SIBLING-AUTH / SIBLING-ORIGIN: does every owner or origin gate check the same things (active authority, origin AND fetch-site) as its siblings?
  - BOUNDS-NARROW: is a decoded length or count narrowed to a smaller int without an upper cap first?
  - FRONTEND: does stored or URL data reach an HTML sink, a redirect or `window.location` without an origin check?
  - ALIAS: does the field on the left now share a slice or map with the one on the right? If the right side is signed or trusted data and anything decodes, appends or writes into the left side, the signed data changes too. List every reader of the right side.
  - SEQ-WRITE: can this write move a sequence or nonce backwards (an overwrite, not an increment or max)? Is its key built from a field the payload can reach? A sequence is often the only cross-block replay guard: name that guard and check every write to it.
- DISPATCH hits go to `dispatch-C06.tsv` (kind SWEEP, row_id = the hit).

## (c) Catalog backstop: `backstop.tsv` `child_id result sites search_file premise_negated`
- One row per child in `routing.tsv` (E children: text in `reference/CATALOG-V2.md`; `INC.<n>`: row n of `reference/INCIDENT-SHAPES.md`; `M.<n>`: method #n of `reference/METHOD-BANK.md`, the methods no card runs: answer each with a dispatched run or a search, like any child). Read the child's kernel, not its API names: where it names an EVM call, search the same function in this language (a delegatecall child on Go = "is any call made with another contract's authority?").
- `result`: CANDIDATE (also a CATALOG row in `dispatch-C06.tsv`) | NO_SITE (`search_file` written by `v2gate.sh $RD search <child_id> '<regex>' .`, which records the commit, regex and hits over the whole scope; run it as often as needed, every call appends) | `RAN:<run_id>;...` (HOLDS runs) | SKIPPED (only with the owner escape `METHOD_SKIP <child_id>`; for heavy methods such as TLA+, devnet chaos or live pentest the owner decides, and the report lists every skip).
- Methods that must run (`reference/method-run-required.tsv`, per class and condition: always, live deployment, pooled flow, key-holding process, open PRICE cell): NO_SITE is not an answer. Give `RAN:<runs>` with `sites` = the code lines covered (each run must call their functions) or CANDIDATE.
- Mechanism children (`MECH.<n>`, from `reference/mechanisms/`): VERIFIED external mechanisms routed to this class. Read the mechanism's fields, not the incident; a NO_SITE search must use its `symptom_regex`.
- Every non-CANDIDATE row writes `premise_negated`: the premise the child relies on, negated, and where that was searched. A child that comes back clean is exactly where to ask "what if its premise is false here?".

## Gate `v2gate.sh $RD C06`
Checks: a fix-vs-mechanism row for every FIXED finding; fix commits exist; f_funcs equal the diff; m_funcs exist and are not just the fix set; verdict equals the computed one; non-COVERED rows dispatched; taint_regex hits a function the fix changed and every function it hits is a reader marked FIXED (changed by the fix), dispatched or SAFE with a reason; required sweeps present and unchanged; each canary flagged at its commit; hit files equal the recomputed hits; every hit triaged; DISPATCH hits dispatched; every routed child has a backstop row; CANDIDATE rows dispatched; NO_SITE has a search file written by the gate at TARGET_COMMIT over the whole scope; RAN rows are HOLDS; required methods ran (sites covered by the runs' calls) or are candidates; fix-titled commits on value functions have rows; siblings resolve; SKIPPED rows owner-escaped; premise negation present.
Not checked: whether a NOT_VALUE_PATH triage reason or a SAFE reader reason is true; whether taint_regex covers every name the value travels under. Counts are printed in the report.
