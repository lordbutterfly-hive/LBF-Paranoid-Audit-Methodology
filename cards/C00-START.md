# C00 START: run header, scope, owner questions

Goal: pin exactly what is audited, at which commit, against which live version, and how.
Card rules for every card: read the whole card at the start; at the end read it again, compare item by item, and write one line in `$RD/phase-log.md`: `C00 MISSED: <what was skipped or shallow> | DONE: <what you then did>` (or `MISSED: none | checked: <items>`). The gate cannot see this; the owner can.
Batching (cost rule for every card; every request re-reads the whole context, and 96% of past requests carried one tool call):
- Group independent reads, searches, runs and checks into one tool call (parallel calls or one combined command). Batch the I/O, never the thinking: every item still gets its own row and its own decision; "same as above" stays forbidden.
- Keep one call's output under about 25 KB (bigger output lands in a file and costs another call). Never put a step in the same call as the step it depends on (write, then gate).
- No sleep or poll loops: long jobs run in the background; wait for the notice.
- Card boundary = two calls: (1) print this card for the end re-read; (2) write the phase-log line, run this card's gate and print the next card.
- `v2gate.sh $RD ctx <n> <file:line>...` (or `-` with sites on stdin) prints many code sites at TARGET_COMMIT in one call.

## 1. Ask the owner (once per audit, before anything else)
- "Run the council and the adversary as agents (YES) or solo (NO)?" -> `COUNCIL_AGENTS`. NO = every seat runs in this one context and the report says DECORRELATION: none. Recommend YES: about 4-10M weighted tokens per council run, and the council is the only decorrelation V2 has.
- If not obvious: internal hardening (`INTERNAL`) or external bounty (`EXTERNAL`)? -> `AUDIT_MODE`.
- Which repos and which bug file (the one findings file of the current audit, or NONE)?
- Is the target a fork? Then which upstream commit it forked from (`UPSTREAM_COMMIT`). Has it been audited often and recently (`SATURATION`)? A SATURATED target needs the owner's go before any model work (escape `SATURATED_GO run`): the yield is in seams and new code, and the owner decides if the run is worth it.
- Competitor commit walk (C07): OFF (`COMMIT_WALK=NO`). Never ask, never offer, never turn it on yourself. It runs only when the owner asks for it in so many words; then `COMMIT_WALK=YES` + owner escape `WALK_ON run`, and ask once: whole history (`ROOT`) or since the last walked head (a since-last-head walk never re-checks older competitor fixes against code that changed since).

## 2. Make the run
- Run dir on durable disk (`<AUDIT-FOLDER>/<RUN_ID>/`), written card by card, never only in a temp folder.
- `TARGET_REPO` = a clone on the Linux disk checked out at `TARGET_COMMIT`. Never another session's tree. Make it with `git clone --shared <source> <dir> && git -C <dir> checkout <sha>`.
- `MAINNET_COMMIT` = the commit the live deployment really runs: read the version or commit endpoint of at least 2 nodes (or the deployed contract code) in one call, and check they are synced near the chain head. If there is no live deployment, write `NONE:<reason>`.
- Copy `templates/RUN.env` and fill every key:

| key | meaning |
|---|---|
| RUN_ID | short id, used as `RUN_ID/<ledger id>` in the bug file |
| TARGET_REPO, TARGET_COMMIT | the Linux clone, full 40-hex sha (HEAD must equal it) |
| PRIOR_AUDIT_COMMIT | the pin of the last audit of this repo (ancestor of TARGET_COMMIT) or NONE |
| UPSTREAM_COMMIT | NONE, or the full sha of the upstream commit this fork branched from, fetched into TARGET_REPO (C01 computes the fork delta) |
| SATURATION | FRESH (never audited) / WORKED (audited, still changing) / SATURATED (audited many times, little new code; needs escape `SATURATED_GO run`) |
| INGEST_MAX_DAYS | optional; the oldest allowed mechanism-catalog pull in days (default 30); older needs escape `INGEST_STALE run` |
| FUZZ_EXECS | optional; the floor of executions a FUZZ run must print (`V2-FUZZ-EXECS=<n>`); default 1000000, lower needs escape `FUZZ_SHALLOW run` |
| MAINNET_COMMIT | see above |
| AUDIT_MODE, COUNCIL_AGENTS | from the owner |
| LANG | `go`, `sol`, `ts` or `rust` (needs `gates/patterns/<LANG>.tsv` and `gates/lang/<LANG>.env`). A repo with two languages = one run per language |
| MODULE_PATH | what a test must import to reach the real code (Go module path; Solidity `src/`; TS `$lib/` or the package; Rust crate name). This is the no-shadow check |
| BUG_FILE | path to the one bug file, or NONE |
| TARGET_CLASS | a class in `reference/catalog-routing.tsv`; its `lang` column must equal LANG. Go chain node, relays, indexers, chain clients: `go-node`; Go / TinyGo (WASM) contracts: `go-contract`; Solidity: `evm-sol`; web apps, SDKs, wallets, bots: `web`; JavaScript chain nodes with JS contracts: `js-node`; SP1 / Rust zk: `zk-rust` |
| STATIC_TOOLS | go: `govulncheck gosec staticcheck nilaway cgodeps race`; sol: `slither npmaudit`; ts: `pnpmaudit` (or `npmaudit`; js-node: `npmaudit semgrep`); rust: `cargoaudit clippy`. A missing tool fails C01 unless the owner escapes it |
| RACE_PKGS | packages for `go test -race` (value and consensus packages) |
| COMMIT_WALK | `NO` unless the owner asked for the competitor walk (`YES` needs escape `WALK_ON run`) |
| COMPETITORS | only when COMMIT_WALK=YES: `name:/abs/path@<40-hex head>` comma list (required names per class in `reference/competitors-required.tsv`) |
| WALK_BASE | only when COMMIT_WALK=YES: `name:ROOT` or `name:<head of the last walk>` per competitor, as the owner chose |
| WALK_GREP | only when COMMIT_WALK=YES: exactly `gates/walk-grep.txt` (other = owner escape) |
| CANARY_ROOT | your local folder (never committed to the method repo): `canaries.tsv` (`class sweep_id canary_repo canary_commit canary_site`, one real past bug per sweep) plus the clones it names, or links to them |
| RAW_BALANCE_FUNCS | functions that return a raw balance (a pooled flow may not use them as its value read) |
| CHAIN_K, CHAIN_CAP | chain search depth (4) and path cap (300) |

- Mechanism catalog (`reference/mechanisms/`, see README): pull new findings (`gates/ingest.sh pull api` and/or `pull git solodit-content https://github.com/solodit/solodit_content "" reports`), then triage every item `ingest.sh pending` lists (its `near=` column names the closest mechanism or catalog row: map the finding there when it is the same mechanism, write a new MECH row only when it is not) until it prints nothing and `gates/ingest.sh check` passes. C00 then pins the whole `reference/` folder for this run (`catalog.sha256`); any later change to it fails every card with CATALOG DRIFT, so finish triage first.
- `scope.txt`: one git pathspec per line (`.` then test excludes for the language, e.g. `:!*_test.go` `:!**/testdata/**`, `:!**/*.test.ts`, `:!node_modules`; nothing else unless the owner agrees: every exclude shrinks every later denominator).
- `escapes.tsv`: header `gate key reason owner_ok`. Only lines the owner approved, `owner_ok` = `OWNER-OK <date> <who>`. Every escape is printed in the final report header.

## 3. Gate
`bash $V2/gates/v2gate.sh $RD C00`. It checks: every key present; full sha and HEAD at it; prior audit is an ancestor; mainnet commit exists; upstream commit present; saturation and fuzz floor set (or escaped); class is routable and matches LANG; language file present; CANARY_ROOT exists; COMMIT_WALK is NO, or YES with the owner's WALK_ON escape, then competitor heads pinned and present, required competitors listed, walk grep unchanged; race needs packages; escape lines owner-shaped; the mechanism catalog passes `ingest.sh check` with nothing pending and a fresh pull (or the owner escapes); then it writes `catalog.sha256`, which every later card re-checks.
Not checked: that the owner really gave the answers, that MAINNET_COMMIT came from live nodes. Owner: look at RUN.env once.
