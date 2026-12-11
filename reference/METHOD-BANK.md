> V2 copy of the full methodology. Removed: the Pendulum upgrade recipe, the "Pendulum ran which" history and the "per-audit baseline" minimum (superseded: in V2 every active method is either run by a card or is a required backstop row, see reference/method-bank.tsv). Backstop rows M.<n> point to method #n here.

# Audit Methodology v2.0

**126 active methods, 18 tiers (IDs #1–#130 + #43b/#51a/#51b; 7 removed kept numbered for reference stability — see count reconciliation below). This is the ONE document. Read it, run it.**

---

## PHASE 0 — Before Any Agent Runs

### ⛔ 0-GATE: Submission Eligibility & Reward Viability — HARD GATE, check BEFORE any code
**A verified finding on a program you cannot submit to, or that does not pay for its class, is wasted work. This is the cheapest gate: run it FIRST, before 0a.**
1. **Can you submit?** Open program, or invite-only / reputation- / minimum-rank-gated? Immunefi rank is *earned by accepted findings*, not grindable on demand — you don't rank up then submit, you rank up BY submitting on accessible programs. If gated above your level → STOP, pick another.
2. **KYC / submission fee?** KYC-required is fine. A **non-refundable per-submission fee** is pay-to-submit — only proceed at high confidence.
3. **Reward viability:** live with real TVL (pays), or pre-mainnet (flat/low)? Record max + the realistic tier for the finding class.
4. **Impact-mapping:** do the bug classes you expect map to a *paid* impact? Verify the verbatim impact list, not the summary.
A target failing ANY of these is not a target, no matter how good the bugs.

### 0a: Scope
Read the bounty/audit scope. Record what's in/out. Every agent prompt includes: "IN SCOPE: [list]. OUT OF SCOPE: [list]."

### 0b: Build + Test + Dependencies
```
cargo check / forge build / go build → record warnings per file
cargo test / forge test / go test → record failures + coverage
cargo audit / npm audit / govulncheck → record vulnerable deps
```
Distribute warnings + failures + vuln deps to agents. Modules with warnings = higher priority. A failing test = free finding.

### 0c: Prior Art
Search GitHub issues (open + closed) for key function names. Search closed PRs for security fixes. Check for published audit reports. A finding matching a known issue is NOT novel.

### 0d: Target History
`git log --oneline -20 -- <each security-critical file>`. For files changed in last 30 days: read the diff. Was the fix complete? Was the pattern applied everywhere? Tell agents: "This file was recently patched for [X]."

### 0e: Platform Knowledge (include in EVERY BRIEF)
```
SOROBAN: #[contracttype] serializes by variant name not enum type. No reentrancy.
         Persistent storage archives (CAP-0057 auto-restores). overflow-checks=true → panics.
         mock_all_auths() is orthogonal to custom verification logic.
EVM:     msg.sender vs tx.origin. delegatecall shares storage. Reentrancy possible.
         Check OWASP SC Top 10 2026: Access Control #1, Business Logic #2, Reentrancy #8.
GO:      string(uint8) = rune. subtle.ConstantTimeCompare for keys. go.mod replace directives.
CLARITY: No reentrancy. (as-contract) changes tx-sender. (unwrap-panic) vs (unwrap!).
```

### 0f: Threat Model
Identify actors (admin, user, attacker, oracle, relayer), assets (tokens, roles, governance power), trust boundaries, and attack surfaces using STRIDE or equivalent. Distribute to agents.

### 0g: Specification Review
Read whitepaper/README/NatSpec. Distribute design-level invariants to agents alongside build warnings. Agents compare implementation against BOTH tests (D-0) AND specification.

---

## HARD RULES — Every Agent, Every Method

### D-0: TEST-FIRST READING
Read the test file BEFORE the implementation. Record: what's tested, what's untested, what assertions exist. Report every untested behavior and every test-implementation divergence.

### D-1: FUNCTION-DISPOSITION REPORTING
Enumerate ALL functions. For each: ANALYZED / SKIPPED-UTILITY / SKIPPED-LIMIT (with justification). No line-count percentages. Adjudicator re-assigns SKIPPED-LIMIT functions.

### D-2: KILL-CONDITION MANDATE
Every negative MUST state: "Disproved by [file:line] which [behavior]." No kill condition = unverified hypothesis = stays as WEAK candidate.

### D-3: CONFIDENCE-TIERED CANDIDATES
STRONG (vulnerable code + attack path), MODERATE (suspicious, can't construct full path), WEAK (pattern matches, preconditions unverified), AMBIENT (expected defense absent). Agents NEVER kill candidates. Adjudicator triages STRONG first.

### D-4: FUNCTION ENUMERATION
List all functions with signatures before pattern analysis. The list IS the scope.

### D-5: MULTI-FILE TRACE
Any cross-file finding: trace caller → callee → caller's caller. Minimum 3 levels with file:line.

### D-6: SYMMETRIC FUNCTION DIFFING
Identify pairs: (mint/burn), (deposit/withdraw), (grant/revoke), (freeze/unfreeze), plus ALL functions writing the SAME state variable. Diff structurally. Every check in fn_A absent from fn_B = candidate.

### D-7: POC-BEFORE-CONFIRM
No finding is CONFIRMED without a passing PoC test. Integration test through real entry points, not unit test asserting true. A "confirmed" finding without a PoC is a hypothesis.

### D-8: STRUCTURED FUEL OUTPUT
Every agent emits a JSON block between `<!-- FUEL-START -->` and `<!-- FUEL-END -->` conforming to `fuel.schema.json`. Primitives (id, contract, fn, operator, auth, reads, writes, attacker_controlled), edges (from, to, via_state), goals, candidates, smells, test_surface.

### D-9: HIGH-RANK MULTI-LENS
Every file scored 4-5 must be reviewed by at least 2 agents with DIFFERENT method lenses.

---

## PROCESS RULES

### M-1: WAVE DISPATCH
Max 10 concurrent agents. Each writes fuel to O drive. Synthesis is a separate step. Never load all fuel into one context.

### M-2: DEDUP BY FILE:LINE
Group candidates by (file, ±10 lines). Same range = duplicate. Keep highest confidence. Cross-agent corroboration upgrades confidence, doesn't create new findings.

### M-3: TWO-TIER ADJUDICATION
Tier 1 (bulk): Kill WEAK/AMBIENT matching known-safe patterns. Tier 2 (deep): Every STRONG/MODERATE gets source re-read + platform check + prior-art check + PoC attempt.

### M-4: EARLY CRITICAL DISCLOSURE
Any CRITICAL confirmed with PoC: communicate to client within 24 hours. For your own code: apply the fix immediately.

### M-5: FIX REVIEW
After client applies fixes: review each fix for correctness and new-issue introduction.

---

## METHOD DEPTH MANDATES

These are ADDITIONAL per-method requirements on top of the hard rules.

**#1 Code Review:** Phase 0 build gate → test-first (D-0) → enumerate functions (D-4) → compare test expectations vs code → symmetric diff (D-6) → report untested surfaces. Compare NatSpec/docs to implementation.

**#8 Bug-Class:** Narrow scope (one module × one pattern cluster). Per pattern: list all candidate functions from D-4 inventory, read full body, state kill condition (D-2) or emit candidate with confidence (D-3).

**#9 Invariant:** For SUM/BALANCE invariants: find every increment + decrement site, verify paired. For BOUND invariants: test at boundary, boundary+1, and ZERO. Check if the check is auto-wired or consumer-must-call.

**#10 Trust Boundary:** Find exact crossing line. Read caller encode + callee decode. Inject adversarial values mentally. Check post-call validation. What if the call panics? Returns garbage?

**#11 State Machine:** Full transition table. For each invalid transition: find the guard, list its assumptions, verify each assumption is enforced. Check archival, upgrade, and concurrent interleaving.

**#14 Static Analysis:** Categorize grep hits by call-site pattern. Trace one representative per category. Report: total hits / unique patterns / traced / attacker-reachable.

**#18 Protection Params:** Find ALL read sites. Test at 0, MAX, negative. Check if used in division (div-by-0) or multiplication (overflow). Is it init-once or mutable?

**#21 Untested Functions:** Use compiler tooling when available (cargo doc, slither call-graph). Categorize: directly tested / indirectly tested / UNTESTED. Read full body of every untested state-changing function.

**#59 Upgrade/Proxy:** Run storage layout diff between versions. Check init-once protection. Verify upgrade authorization (multisig + timelock). Use automated tools (slither --check-upgradeability). Promote from Tier 13 to standard deep pass.

**#106-121 Bug-Class Checklist:** Check files by recent git activity first (not risk ranking). Platform-skip rule: if the class is N/A on this chain (e.g., reentrancy on Soroban), state "N/A: [platform prevents this]" and move on. Report: which files checked, which skipped, why. For ERC-4626 (#108): check first-depositor defense, rounding direction at every conversion, totalAssets correctness, fee-on-transfer handling.

---

## ENGINE INTEGRATION

After all agents complete:
1. Collect FUEL blocks from agent outputs
2. Validate against fuel.schema.json
3. Load invariant catalog(s) for the target's protocol class
4. Bind catalog invariants to fuel primitives (catalog_runner.bindCatalogToFuel)
5. Synthesize chains from fuel edges
6. Match chains to invariants
7. Execute via chain-appropriate executor (foundry / clarinet / cargo test / go test)
8. Two-sided terminal: EXPLOITED requires attacker-gain AND victim-loss
9. Engine findings go to devnet UNFILTERED — no adjudication on engine output

**Catalogs:** access-control (7), governance (8), vault (7), rwa (7), consensus (9), amm (10), money-market (18) = 66 invariants.
**Executors:** EVM (foundry.js), Clarity (clarity_exec.js), Soroban (soroban_exec.js), Go (go_exec.js).
**Fuel schema:** `fuel.schema.json` (part of a run engine that is not in this repo).

---

## METHODS REMOVED (and why)

| # | Was | Why removed |
|---|-----|------------|
| 34 | Assumption listing | Meta-method with no concrete action. "List assumptions" is too vague to produce findings. The useful parts (between-ops state, boring infrastructure) are covered by #11 state-machine, #20 supply-chain, #22 cross-module, and #77 lifecycle windows. |
| 35 | Bug-hunt operational approach | Points to a doc on O drive. Not a method — it's a reference. Read it when stuck, but it's not an auditable step. |
| 45 | Goal-matching methodology | Absorbed into Method #2-6 cross-codebase reference: "check the GOAL of the fix, not the code shape" is already in the how-to-run column. Redundant standalone method. |
| 69 | Specialist agent prompts | "Audit like Trail of Bits would" is prompt engineering, not a method. The actual Trail of Bits techniques (fuzzing, formal verification, attacker mindset) are covered by specific methods. |
| 70 | Responsible disclosure timeline | Post-audit process, not an audit method. Covered by M-4 (early critical disclosure) and M-5 (fix review). |
| 17 | 5-Phase: Report | Report generation is an OUTPUT, not a METHOD. Covered by M-3 adjudication + the fuel/findings pipeline. |
| 85 | Finding dedupe | Process step, not a method. Covered by M-2 (dedup by file:line). |

**Count after removal: see the canonical reconciliation below (126 active).** Renumbering not applied to avoid breaking references. ⚠ **The 7 rows above ALSO still appear as live, fully-instructed rows in their Tier tables (now marked `⚠REMOVED` there) — treat any such row as DEAD; do not dispatch it.**

---

## METHODS ADDED (P0/P1 from scrutinizer research)

| # | Method | What it finds | How to run | Tier |
|---|--------|---------------|------------|------|
| 122 | Key management + signing infrastructure | Compromised keys (43.8% of 2024 losses) | Audit multisig threshold, timelock deployment, key rotation, approval scope limits, signing infra. INTERNAL hardening only — non-payable for external bounties. | 13 |
| 123 | Bridge-specific checklist | Cross-chain message validation, validator set, asset accounting, replay protection | Message decode+bounds+allowlist+reject-before-mutate, validator threshold analysis, asset consistency across chains, nonce tables + chain-id, relayer auth, finality assumptions, graduated TVL caps. Adapted from Zealynx 100-item checklist. CRITICAL for any bridge. | 4 |
| 124 | Formal verification (promoted from Tier 14) | Invariant violations that manual review + fuzzing miss | EVM: run Halmos on critical invariant tests (free, reuses Foundry tests). Soroban: Certora Prover (now supports Soroban). Clarity: Rendezvous (already in Tier 16). Go: property-based testing with rapid/gopter. Promote to Tier 4 standard for high-value contracts. | 4 |
| 125 | OWASP SC Top 10 priority weighting | Misaligned effort (spending time on #8 reentrancy instead of #1 access control) | Before dispatching: map the target's function surface to OWASP SC Top 10 2026 categories. Allocate MORE agents to Top-3 categories (#1 Access Control, #2 Business Logic, #3 Price Oracle Manipulation — NB Upgrade/Proxy is SC10, NOT top-3) plus Input-Validation (SC05) per the audited-vs-exploited gap. Fewer agents for #8 Reentrancy unless EVM with external calls. | 10 |
| 126 | ERC-4626 specific audit | 265 findings on Solodit, 169 HIGH/MED | Check: first-depositor defense (dead shares / virtual offset / seed liquidity), rounding direction at EVERY conversion (deposit/mint/withdraw/redeem), totalAssets() vs real balance, fee-on-transfer + rebasing token handling, maxDeposit/maxWithdraw/maxMint/maxRedeem spec compliance. | 4 |

**Canonical count: 126 active methods.** Reconciliation: IDs run #1–#130 plus sub-lettered #43b/#51a/#51b = 133 distinct IDs; 7 are REMOVED but kept numbered (#17/#34/#35/#45/#69/#70/#85, table above) to avoid breaking references → 133 − 7 = **126 active**. NB #127–#130 (blameless-fault cascade, stateful failure-path, trace-mined invariant inference, metamorphic relations) are prose sections after the tier tables, not rows in them — a raw row-count of the table undercounts by those four.

---

## SEVERITY MAPPING TABLE (P1 — from scrutinizer)

Map internal F×I score to platform-specific severity before submission:

| F×I Score | Internal | Code4rena | Immunefi | CVSS 3.1 |
|-----------|----------|-----------|----------|----------|
| ≥ 0.50 | CRITICAL | High (3) | Critical | 9.0-10.0 |
| ≥ 0.20 | HIGH | High (3) or Med (2) | High | 7.0-8.9 |
| ≥ 0.05 | MEDIUM | Med (2) | Medium | 4.0-6.9 |
| ≥ 0.01 | LOW | Low (QA) | Low | 2.0-3.9 |
| < 0.01 | INFO | Gas/QA | Insight | 0.0-1.9 |

**F (feasibility):** 1.0 anyone / 0.7 validator / 0.4 quorum / 0.1 governance / 0.05 source-edit / 0.01 theoretical.
**I (impact):** 1.0 full drain / 0.7 significant fund loss / 0.4 DoS/freeze / 0.1 degraded / 0.05 best-practice.

**INTERNAL OVERRIDE (fund-loss):** for internal hardening, severity is **I-driven (the damage)**, NOT F×I — the F (reachability) axis TAGS who-can-trigger but must NEVER cap a KEPT fund-loss finding below its damage tier (a governance/admin/quorum-gated full-drain is HIGH/CRITICAL, not MED). Who-can-trigger is not a downgrade reason (`feedback_never_excuse_fund_loss_as_intended`, F1). F×I is the EXTERNAL-bounty payability estimate only.

---

## AUTOMATED TOOL FALSE-POSITIVE RATES (P1 — from research)

When using static analysis tools, expect these FPRs and treat output accordingly:

| Tool | Expected FPR | Confidence tier for findings |
|------|-------------|---------------------------|
| Slither | ~11% | MODERATE (triage by detector name) |
| Semgrep | ~15-20% | MODERATE |
| Mythril | ~20-30% | WEAK |
| SmartCheck | ~74% | AMBIENT (high noise) |
| LLM-based (GPT/Claude raw) | >97% on DeFi | AMBIENT (never trust without verification) |
| Halmos (formal) | ~0% (sound) | STRONG (if it finds a violation, it's real) |

---

## METHOD TABLE (126 active methods, 18 tiers — IDs #1–#130 + #43b/#51a/#51b, minus 7 removed; #127–#130 are prose sections after the tiers)

### Tier 1 — Foundation (always run first)

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 1 | Code review (whole repo) | Foundation — initial 20-50 findings | 1 agent per major module. Read every file, no skipping. List file:line for each finding. |
| 2 | Cross-codebase reference: THORChain | Bugs other DeFi/bridges already found and fixed | Clone competitor repo. Scrape ALL security commits. For each commit, check whether the same FUNCTION exists in the target repo (not same code shape). Check 1 commit at a time, NEVER pattern-batch. |
| 3 | Cross-codebase reference: Wormhole | Cross-chain bridge bug class catalog | Same as #2 but Wormhole commits (~5,000 security diffs). |
| 4 | Cross-codebase reference: go-ethereum | EVM/RLP/p2p bug class | Same. Focus on encoding, p2p, ECDSA paths. |
| 5 | Cross-codebase reference: tss-lib | TSS-specific bugs | Same. Focus on rounds, MtA, Paillier, ZK proofs. |
| 6 | Cross-codebase reference: Chainflip | TSS+bridge multi-chain bug class | Same. Newer than THORChain so different bug surface. |

### Tier 2 — Structural Analysis

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 7 | Structural comparison vs reference protocol | Design gaps (e.g. no bond confiscation, no jail, no churn-out) | Read both protocols' rewards/slashing/election modules. List what the reference has that the target lacks. Output: gap table with "ref has X / target has Y". |
| 8 | Four-lens: bug class | Common bug classes (overflow, reentrancy, accounting) | Run 25 DeFi exploit patterns + 10 surface checklist against every financial function. |
| 9 | Four-lens: invariant | Math invariants (conservation, monotonicity, bounds) | List 15-25 invariants. For each: write the test, run it, prove SOUND or find GAP. |
| 10 | Four-lens: trust boundary | Validate every layer's authority assumptions | Map every trust boundary (L1→L2, P2P→state, WASM→ledger, MongoDB→app, Config→runtime). For each, check fail-closed behavior. |
| 11 | Four-lens: state machine | Invalid state transitions | List every state, every valid transition. For each pair of invalid states, try to force the transition. |
| 12 | Chain attack mapping | Multi-step attacks combining N findings | After top-50 single findings exist, manually combine pairs/triples. Document feasibility × severity matrix. Look for attack chains that require ZERO attacker action (silent corruption). |

### Tier 3 — Dynamic Analysis (5-Phase Audit)

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 13 | 5-Phase: Reconnaissance | Branch state, scope, recent commits | git status / git log / git diff HEAD~5. Record branch + SHA in report header. |
| 14 | 5-Phase: Static analysis | Universal checklist (injection, auth, secrets, crypto, error handling) | Run grep patterns across all entry points. Audit API routes (`/api/*`), Dockerfile, build infra, frontend trust model — the surfaces most often missed. |
| 15 | 5-Phase: Dynamic execution | Runtime behavior different from static prediction | Spin up the binary. Send PoC inputs. Capture state changes. **TEST PROTECTION PARAMS WITH IMPOSSIBLE VALUES** (#test_protection_params memory). Test degenerate inputs. Test every auth gate independently. |
| 16 | 5-Phase: CVE cross-reference | Known CVEs in pinned deps | `govulncheck ./...` is authoritative. Also check archived/unmaintained deps, custom forks 18+ months stale, replace directives swapping to abandoned forks. |
| 17 | ⚠REMOVED — do not dispatch (report is an OUTPUT; see removal table) · 5-Phase: Report | Severity-rated findings with PoC | Standard CVSS-style. CRIT 9-10, HIGH 7-8.9, MED 4-6.9, LOW 2-3.9, INFO 0-1.9. Every finding needs file:line + reproducer. |

### Tier 4 — Deep Pass (per-component agents)

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 18 | Protection params trace | Dead-code safety params (CapBps=0, MinSpSigners=0, intervals=0) | Trace EVERY configurable param from definition to enforcement site. Verify what happens at 0, MaxInt64, -1. Check for startup Validate() — if missing, that's structural. |
| 19 | Error handling audit | Silently swallowed errors in financial/consensus paths | grep `_ =`, `_ :=`, MustParse, and every error return that's discarded. For each: read function context, prove the error is actually silent (not handled elsewhere), trace state corruption blast radius. |
| 20 | Supply chain + build | curl\|bash, unpinned images, hardcoded creds | Audit every Dockerfile, compose.yml, CI config, Makefile, install script. Pin to SHA256 digests. Look for `@latest`. |
| 21 | Untested functions (line-by-line) | Bugs hidden in code paths with no test coverage | List functions with `0` test references. Read every line. Trace inputs and callers. |
| 22 | Cross-module interaction boundaries | Bugs at the seams between modules | Pick top-5 critical data flows (Settlement→Ledger, Election→Settlement, WASM→Fees, Stake→Bond→Reward, Blame→Reduction). Trace end-to-end. Check ordering, atomicity, idempotency. |
| 23 | Blind spot: processing order + interactions | Bugs that only manifest under specific tx ordering | Read state_engine.go ProcessBlock tx-by-tx ordering. List every cross-tx invariant. |

### Tier 5 — Cryptographic Depth

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 24 | Crypto: TSS threshold formal | Soundness of (t,n), rounds, identifiable abort, reshare | Read upstream tss-lib rounds. Verify Pendulum dispatcher enforces threshold at keygen + sign + reshare. Check CanProceed gates, Paillier well-formedness proofs, MtA range proofs. Map blame attribution determinism. |
| 25 | Crypto: Nonce lifecycle | k-value source, Paillier randomness, MtA blinding, RFC 6979 misuse | `grep "math/rand\|crypto/rand"` on every signing path. Verify `crypto/rand.Reader` flows through library defaults. RFC 6979 should NOT be used for TSS (it leaks shares across sessions). Check `SetSessionNonce` is called for GG20 session binding. |
| 26 | Crypto: Entropy + key lifecycle | Key generation, storage, rotation, destruction | For every key type (libp2p ID, BLS witness, TSS share, L1 account keys): where created, where stored (file perms?), encrypted at rest?, rotation mechanism?, zeroed on free? Check key / identity config file perms, AES-GCM nonce reuse, mlock. |
| 27 | Crypto: Side channels + transcripts | Timing attacks, signature malleability, cross-protocol replay | grep `bytes.Equal` / `==` on secret comparisons (must be `crypto/subtle.ConstantTimeCompare`). Check ECDSA low-S normalization. Domain separators on every signed message (chain-id, keyId, contractId, sessionId). BLS proof-of-possession against rogue-key attack. |
| 28 | Crypto: Cross-chain replay | Same TSS sig usable on multiple chains | TSS layer is chain-agnostic; check whether dispatcher adds chain-id prefix before hashing. If a contract passes bare hash, sig works on BTC + ETH if hashes collide. |

### Tier 6 — Economic Modeling

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 29 | Economic: Multi-period game theory | Cartel formation, threshold decay, concentration timing | Pull constants from code (MinStake, CapBps, ElectionInterval, MAX_BLOCKS_SINCE_LAST_ELECTION). Compute: cartel breakeven TVL, Nash equilibrium cartel size, threshold decay attack window, concentration timing. Show formulas. |
| 30 | Economic: Liquidity + cascade Python sim | Bank-run drain time, peg-break, validator concentration, reshare DoS | Write actual Python at /tmp/economic_sim_*.py. Use REAL code constants as parameters. Run with sensitivity analysis on uncertain inputs (TVL, op-cost, HBD price). |
| 31 | Economic: Griefing cost curves | Per-attack cost/damage break-even | For each griefing attack: compute cost-to-attacker (RC, gas, bond opportunity cost) vs damage (stuck funds, CPU burn, halted operations). Write Python sim at /tmp/grief_curves.py. List attacks where cost=$0 (CRIT-grief). |

### Tier 7 — Adversarial Simulation

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 32 | Adversarial: Node operator scenarios | Lazy/cheating operator attacks (90+ scenarios) | Enumerate scenarios per category: reward gaming, penalty evasion, lazy node, blame manipulation. For each: feasibility, blocked/exploitable/partial. |
| 33 | Adversarial: External + collusion | Outside attacker + colluding committee (100+ scenarios) | Same but external attacker (no bond) and K-collusion (K=2 to K=2N/3). Categories: economic, infrastructure, oracle, gateway, TSS, swap, P2P. |
| 34 | ⚠REMOVED — do not dispatch (absorbed into #11/#20/#22/#77) · Assumption listing | Between-ops state, boring infrastructure, run-everything | List assumptions about how the system "should" behave. Find code that violates them. |
| 35 | ⚠REMOVED — do not dispatch (a reference, not a method) · Bug-hunt operational approach | When stuck on debugging | Read `O:\BUG-HUNT-OPERATIONAL-APPROACH-FOR-CLAUDE.md`. Always helps. |

### Tier 8 — Runtime Testing (requires real infra)

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 36 | Runtime: Devnet + chaos | Partition tolerance, validator kill, clock skew, slow validator, Mongo failure, replay | Spin up `tests/devnet/docker-compose.yml`. Run scenarios: iptables partition, docker kill, tc-netem latency, container clock bump. Time-box 5 min per scenario. If devnet build fails, fall back to STATIC analysis explicitly labeled. |
| 37 | Runtime: Mempool + replay timing | Tx ordering, replay windows, Byzantine ordering, eventual consistency | Static analysis OR live tests. For each tx type: nonce-based? expiration-based? per-action counter? Trace `WaitForProcessedHeight` barriers — where skipped? |
| 38 | Runtime: Validator desync under load | Pipeline backpressure, goroutine leaks, time.Now() in ProcessBlock | grep `make(chan` for buffer sizes. grep `go func` for unbounded goroutines. grep `time.Now\|rand.` in state-processing/ (determinism violation = consensus break). |
| 39 | Runtime: Fault injection | What happens on Mongo/Hive/ETH/BTC RPC failure | For each external dep: connection timeout behavior, write failure mid-tx, stale data on failover, retry policy. Check Mongo client config: `SetServerSelectionTimeout`, `SetMaxPoolSize`. |
| 40 | Runtime: SSH pentest of live node | Mainnet config leaks, world-readable secrets, MongoDB unauthed | SSH into node (with permission). Check key / identity config file perms. Query MongoDB. Decode real data. Don't rely on code reading. |

### Tier 9 — Fuzz Testing

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 41 | Fuzz: Parsers (custom_json, tx, multisig, settlement) | Parser crashes, infinite loops, memory blowups | Go fuzz framework (Go 1.18+). `f.Fuzz(func(t, input []byte) { ... })`. 60s per target for smoke; **hours per target for serious campaign with corpus growth**. Save crashes to /tmp/fuzz_crashes/. |
| 42 | Fuzz: Binary decoders (CBOR, RLP, BLS, CID) | Recursive bombs, malformed points, weird multibase prefixes | Same Go fuzz framework. BLS pubkey deserialization is high-risk (curve checks can loop). |
| 43 | Fuzz: WASM contract inputs | Contract-level crashes from malicious payloads | WASM exec context inputs. Needs WasmEdge C headers installed (`apt install libwasmedge-dev` on Debian; WSL2 default has none). Harness `AsContractOutput`, `AsTransaction`, `ProcessActions` end-to-end. |
| 43b | Long-running fuzz campaign | Deep parser bugs that need hours of mutation | Same Go fuzz, but `-fuzztime=8h` overnight on a native Linux host. Maintain corpus across runs. Pair with sanitizers (`-race`, `-msan`). |

### Tier 10 — Quality / Calibration

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 44 | Severity recalibration | Inflated CRITs (compile-time constants, duplicates), understated MEDs | After main pass: re-rate each finding F × I. Flag duplicates (same bug at N locations = 1 finding). Flag compile-time constants (require source edit). Flag understated. |
| 45 | ⚠REMOVED — do not dispatch (absorbed into #2-6 cross-codebase) · Goal-matching methodology | Findings dismissed because implementation differs | Don't dismiss cross-project findings because code shape differs. Check if the GOAL of the fix applies. |
| 46 | Severity calibration vs CVSS | Realistic feasibility × impact | F: 1.0 anyone / 0.7 validator / 0.4 quorum / 0.1 governance / 0.05 source-edit / 0.01 theoretical. I: 1.0 full drain / 0.7 sig fund loss / 0.4 DoS / 0.1 degraded / 0.05 best-practice. F×I ≥0.5 CRIT, ≥0.2 HIGH, ≥0.05 MED, ≥0.01 LOW. |

### Tier 11 — Tooling-Assisted Static Analysis (not yet run on Pendulum)

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 47 | gosec | Common Go security mistakes (hardcoded creds, weak crypto, unsafe sql) | `go install github.com/securego/gosec/v2/cmd/gosec@latest && gosec ./...`. ~30 seconds. |
| 48 | semgrep | Custom security rules + community rulesets | `semgrep --config=p/golang --config=p/security-audit`. Faster than reading every file. |
| 49 | staticcheck / govet | Logic bugs, useless code, atomic alignment | `staticcheck ./...` + `go vet ./...`. Catches goroutine misuse, unreachable code. |
| 50 | nilaway / nilness | Nil-pointer-dereference paths | `go install go.uber.org/nilaway/cmd/nilaway@latest && nilaway ./...`. |
| 51 | codeql | Deeper data-flow analysis (taint tracking) | Setup is heavy (`gh codeql ...`); reserve for pre-mainnet pass. |
| 51a | Slither / Mythril / Aderyn (EVM contracts) | SWC-104/113/114/118/119/120/124/128, unbounded loops, uninitialized state — for free | `slither .` / `myth analyze` / `aderyn .`. Run on every EVM-contract surface before the manual pass. |
| 51b | STACY / clarinet check / Rendezvous (Clarity contracts) | Clarity static warnings + property fuzzing | `clarinet check` + CoinFabrik STACY; Rendezvous oracle already in Lever-3 (Tier-16 #81). |

### Tier 12 — Live System Validation (separate from devnet chaos)

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 52 | Testnet exploit broadcast | Proves a finding is real, not theoretical | For each CRIT/HIGH finding: write a real custom_json / RPC call, broadcast to testnet, observe state change. tx_hash is the proof. Mock tests are NOT proof. |
| 53 | Mainnet read-only verification | Confirms a code-level bug actually exists in deployed state | Use public API nodes + `getDagByCID` for raw DAG errors. Decode real on-chain data. Don't trust simulation. |
| 54 | SSH pentest of validator node | Mainnet config leaks, world-readable secrets, MongoDB unauthed | SSH into node (with permission). Check key / identity config file perms. Query MongoDB. Decode real data. |
| 55 | Deployed-WASM vs source diff | Confirms what's actually running on-chain vs what's in repo | Pull deployed contract CID via GQL. Compare to latest build. "Fixed in source" ≠ fixed on-chain. |

### Tier 13 — Specialized Audits (out-of-band from main pass)

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 56 | Frontend audit (web apps, dashboards) | localStorage trust model, security headers, API route auth, XSS, CSRF | Separate agent per UI route + per API endpoint. Frontends are the surface most often left without an agent. |
| 57 | WASM contract bytecode audit | Compiled contract-level bugs (DEX, gateway, NFT, token) | Decompile WASM. Audit each contract's externally-callable methods. Re-check stake/swap/withdraw logic against source. |
| 58 | Hardware / HSM / key-mgmt audit | How validator operators store keys outside the repo | Out of repo scope — requires operator interviews. |
| 59 | Upgrade-path / migration audit | Backwards-compat breakage, state-migration safety | Read every state schema, check migration scripts, simulate upgrade from N-1 to N. |
| 60 | Documentation / runbook audit | Incident response gaps, ops gotchas | Read every README + ops doc. Verify runbooks exist for: key compromise, partition recovery, chain halt, mass slashing, rollback. |

### Tier 14 — World-Class Practices (Trail of Bits / ConsenSys / Runtime Verification parity)

**Closes the gap to top-tier audit firms. Every finding gets a runnable reproducer, every protocol invariant gets a formal proof, and the whole pass goes through adversarial peer review.**

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 61 | Reproducible PoC per finding (`exploits/<id>/`) | Confirms a finding is real (not theoretical); produces artifact for disclosure | Build `~/exploits/<finding-id>/` per CRIT/HIGH. Each folder: `README.md` (what it does), `repro.sh` (one-line run), `expected.txt` / `observed.txt` (with tx hash or screenshot). Dockerize so anyone can re-run. One agent per finding, time-box 30 min. **A description is not a PoC.** |
| 62 | TLA+ spec + TLC model checker | Deadlocks, livelocks, invariant violations in consensus/settlement state machine | Write `~/specs/<protocol>.tla` describing the state machine (epochs, elections, settlement chain). Define safety invariants (conservation, no-double-spend). Run `tlc -workers N` against bounded state space. Catches what static review misses by exhaustively exploring states. ~weekend of work per protocol surface. |
| 63 | SMT-based invariant proofs (Z3 / CVC5) | Math invariants that hold over realistic input ranges (no overflow, conservation, monotonicity) | Write each invariant as an SMT formula. `z3 invariant.smt2` proves or finds counterexample. Hours, not weeks. Apply to `ComputeNodeDistributions`, `ApplySwapFees`, `StabilizerMultiplierBps`, etc. |
| 64 | Property-based testing (rapid / gopter) | Bugs that 60s Go fuzz misses; richer than dumb byte-fuzz | `go get pgregory.net/rapid`. Write properties as `t.Logf("forall x: f(x) > 0 || g(x) < y")`. Rapid generates structured inputs, shrinks failures. Run for hours overnight. Replaces tier 9 #41-#43b for richer parser/state-machine targets. |
| 65 | Adversarial peer review (multi-round) | Inflated/missed/wrong findings; tightens credibility | After main pass: one agent re-reads each finding with prompt "You're a senior auditor at Trail of Bits. This report claims X. Find what's wrong with it." Run 2-3 rounds. Reject any finding without `file:line` + tx_hash or PoC. |
| 66 | Public-report cross-reference library | Catches finding patterns that other audit firms have already found in similar systems | Clone reports from `github.com/trailofbits/publications`, `github.com/ConsenSys/audits-public`, Code4rena contest archive, Sherlock + Cantina audit archives, Rekt News post-mortems. Build a searchable corpus. For each new finding: search the corpus for "has anyone seen this before?" |
| 67 | Echidna-style differential fuzz | Find divergence between implementation and reference spec | If a reference impl exists (e.g. THORChain's pendulum / Chainflip's reshare), run both implementations on the same inputs, compare outputs byte-for-byte. Divergence = bug in one of them. |
| 68 | Symbolic execution (Manticore / KLEE-equivalent) | Bugs reachable only on specific input paths | Go doesn't have a great symbolic execution tool. **Workaround**: compile critical pure-function modules to LLVM bitcode via `tinygo` or extract them as separate Go binaries, then run KLEE. Costly to set up; reserve for pre-mainnet pass on `calculator.go`, `applier.go`, `pendulum_settlement.go`. |
| 69 | ⚠REMOVED — do not dispatch (prompt-eng, not a method) · Specialist agent prompts | Match the methodology depth of named specialists | Write per-firm agent prompts: "Audit this like Trail of Bits would" with their published Go/Solidity checklists. "Audit this like a ZK auditor at Veridise would." Different prompt frames surface different bugs. |
| 70 | ⚠REMOVED — do not dispatch (post-audit process; see M-4/M-5) · Responsible disclosure timeline + sign-off | Insurability-grade reporting | Per-finding: discovery date, disclosure date, vendor response, fix commit SHA, public-disclosure date (90-day default). Each finding signed off by ≥2 separate Claude sessions before publishing. Versioned audit cert with commit SHA pinned. |

### Tier 15 — Blind-Spot Surfaces

**WHY THIS TIER EXISTS: a method pass that reads CODE in ISOLATION against DEFAULT state comes up dry on heavily audited targets, not because they are flawless but because the real bugs of a mature protocol live in the surfaces this tier names. Run each as its own dedicated wave; do NOT fold into the general code-read. These 7 are also the INPUT SURFACES the Lever-3 pipeline operates on. Every candidate here still passes the VICTIM GATE: victim≠attacker, real value loss, on a USED flow, no privileged-precondition crutch.**

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 71 | Live on-chain STATE enumeration (not just source) | Bugs that exist only in the accumulated DEPLOYED state, never in the source's default state: admin/role misconfig, a privileged or test contract still authorized, dust/rounding residue, the real token set, the largest/oldest positions, deployed-bytecode ≠ repo | Fork mainnet at HEAD. Enumerate the ACTUAL storage: every owner/admin/guardian principal and what it can do; every config var vs its safe range; every contract still on an allow-list; the real collateral/token list + balances; the biggest and the dust positions. Diff LIVE config against the source's assumed defaults. **Pull deployed bytecode/source and diff vs the repo — it differed on ALL THREE targets.** Probe each live anomaly as an attack precondition. The code shows the DEFAULT; the bug lives in the DEPLOYED state. |
| 72 | Cross-contract / cross-protocol composition | Bugs at the SEAMS — the in-scope contract composed with another live protocol or a hostile token, not the isolated contract | Map every external contract the in-scope code calls AND every contract that can call it. For each, model the ADVERSARIAL version: a token with fee-on-transfer / rebasing / transfer-hooks / blacklist / return-false; a malicious callback or trait/principal the caller supplies; a flash-loan provider; a DEX/pool the price routes through; a shared dependency. Build a fork PoC that composes the in-scope contract with a hostile counterpart. **Never audit a contract as an island** — that's where the audited-but-broken bugs hide. |
| 73 | Economic / game-theory / MEV (code-as-designed) | Profitable sequences that use the contract EXACTLY as intended — no code fault — flash-loan-amplified oracle/utilization manipulation, sandwich, moving an oracle WITHIN tolerance, liquidation cascades, first-depositor / donation / share-inflation, fee/interest griefing | For each economic primitive (price, interest, liquidation, shares, fees) write the attacker P&L equation. Find the input/sequence that MAXIMIZES attacker profit at others' expense. Check whether a flash loan removes the capital constraint. The question is **"is there a profitable sequence?"** not "is there a bug?". A protocol can be code-correct and economically exploitable. |
| 74 | Multi-step attack-chain synthesis | Exploits built by COMBINING several sub-threshold weaknesses, each of which ALONE fails the victim gate (multisig-gated / known / external-dep / self-harm) | After all single findings exist, a DEDICATED adversarial Opus wave takes the full weakness inventory and tries to compose chains: weakness A enables the precondition for B which makes C profitable (e.g. gov-timelock-gap × oracle-feed-swap × stale-ride). **The adjudication gate MUST include a "can these be chained?" pass** — never adjudicate findings only in isolation. This is the single technique top crackers use that an isolating gate actively suppresses. (Extends Tier-2 #12 from "combine top-50" to "compose the dismissed sub-threshold set".) |
| 75 | External-dependency REAL adversarial behavior | What a TRUSTED dependency can actually emit/do that the protocol never anticipated — the bug is in the unhandled real behavior, not a forged one | For each external dep (oracle, token, L2 sequencer, bridge, the L1) enumerate its REAL edge/failure modes from its OWN docs + source + incident history: oracle returning 0 / negative / stale / wide-confidence / unpublished feed; token reverting / blacklisting / returning-false / fee-on-transfer; sequencer downtime; Bitcoin/L1 reorg or non-monotonic timestamps; guardian-set rotation. For each, check whether the in-scope contract handles it. **Reachability test = can the dep REALISTICALLY produce it** (not "can the attacker forge it"). Treat "trusted" as the assumption to break, not grant. |
| 76 | Off-chain / infrastructure surface | Bugs in the attacker-reachable components OUTSIDE the contract that FEED it: relayer, keeper, price-pusher, signing/quote API, sequencer, frontend, deploy/CI pipeline | Map the full data path: user intent → off-chain component → on-chain call. For each off-chain hop ask "what does an attacker control here, and what does the contract blindly trust from it?". Audit relayer/keeper authorization, the API's signing/quote construction, the frontend's parameter building, the build infra (curl\|bash from a mutable branch = RCE). (Extends Tier-3 #14 API-routes/build-infra to the whole off-chain path.) |
| 77 | Time / sequencing / between-ops & lifecycle windows | Bugs that exist only in a WINDOW or after a SEQUENCE: between two ops, at init/migration/upgrade/redeploy, across pause→unpause, same-block, or after accumulated state | For every state-changing function, test it NOT in isolation but in SEQUENCES: accrue→borrow→reorg; deposit→pause→withdraw; init/re-init front-run; upgrade with a version/storage-layout mismatch; same-block oracle-update→liquidate; the deployed-vs-source version gap as a live state. Probe the LIFECYCLE transitions (deploy, migrate, pause, upgrade, sunset), not just the steady state — that's where single-op review is blind. |

### Tier 16 — Lever 3: Adversary-Emulation Empirical Runner

**Levers: L1 = the 77 methods above (Tiers 1-15; #1-77). L3 below = Tier-16 #78-86. L2 = diff-by-diff cross-codebase (walk EVERY security commit, goal-not-shape, never keyword/subject-filter). L3 = THIS — emulate the published defensive AI-audit pipeline (Anthropic coordinated-disclosure, Cloudflare "Glasswing", AISLE). The evidence is clear that it's ORCHESTRATION not model-scale (a 3.6B model matched it given the isolated file + arch hints), so a harness CAN emulate the qualitative method. HEADLINE RULE — IT'S A RUNNER NOT A READER: no candidate is killed by ARGUMENT, only by a passing invariant or a failed exploit attempt. This single inversion fixes two classic misses: a source default reported as live, and a real bug argued away. The MECHANICAL core (#80/#81 + #71 live-state) is delivered as a reusable CLI "run-it" engine (NOT MCP — agents shell out to it) usable on ANY target incl. your own code pre-mainnet; the orchestration (#78/#79/#83-#86) runs as agent waves that CALL the engine.**

| # | Method | What it finds | How to run |
|---|--------|---------------|------------|
| 78 | File-rank / attack-surface prioritization | Surfaces no agent was assigned to | Score EVERY file 1-5 (5 = external entry, auth, oracle reads, token accounting, external calls, economic state vars; 1 = constants/pure). Build an architecture + trust-boundary + entry-point map. Inject the rank+map into every agent's startup context. Assign agents to rank-4/5 first; never let a high-rank file go uncovered. |
| 79 | Parallel narrow single-file × single-class agents | Decorrelated coverage; the bug one full-stack agent skims past | ONE agent per (high-rank file × ONE attack class). **Class list = the FULL Tier-18 taxonomy (#106-121) + Tier-17 Clarity/MM (#87-105), NOT the old 9**. At minimum: reentrancy (classic/read-only/hook) / integer-decimal+guard-constant / oracle-manip+freshness / access-control / flash-loan-path / economic-invariant / governance / lifecycle+init / DoS / external-call / proxy-storage / input-validation / reward-accounting / malicious-token / TOD-sandwich + every Tier-17 Clarity-native + MM class on Clarity targets. NOT full-stack agents (those cover ~0.1% of surface). Run within the ≤10-concurrent cap as waves; the narrowness is the lever, not the count. |
| 80 | PoC-FIRST empirical confirmation (THE core inversion) | Converts "might be exploitable" → CONFIRMED or DISCARDED in minutes; kills the reason-only false dismissals | Every hypothesis from ANY lever gets a CHEAP empirical test BEFORE it is logged or dismissed. Invert the default verdict from "argue" to "run". A candidate is killed ONLY by a passing invariant or a failed exploit attempt — NEVER by reasoning. "The code looks like it might…" is NOT a result; a passing/failing test is. EVM: `forge test --fork-url $RPC --match-test test_Issue_X -vvv` with `vm.prank`/`expectRevert`/balance asserts on a pinned block. Clarity: `clarinet test`/console on simnet with pre/post `ft-get-balance` asserts. (This is the fix for "query the live var, don't read the source default".) |
| 81 | Invariant / PoC oracle (the smart-contract crash-oracle) | Invariant breaks an exhaustive read can't see; a far stronger NEGATIVE than any argument | The DeFi analog of Mythos's ASan — a DeFi transplant that adds autonomous discovery and live-forked state. **ASAN ASTERISK: fires ONLY on invariants someone authored — a MISSING invariant is a SILENT false-negative; a clean campaign = "held against what was written", never all-clear, so always pair with the read/PoC tier + #84 chains.** Enumerate protocol invariants (no-bad-debt, debt ≤ collateral·LTV, Σshares = supply, conservation, monotonic index, oracle-freshness) and run STATEFUL fuzzing with actor handlers (depositor/borrower/liquidator/attacker/oracle-pusher). EVM: Foundry `invariant_*` + handlers + ghost vars; Echidna/Medusa. Clarity: Clarinet SDK + `remote_data` (forks mainnet state) + **Rendezvous** invariant/property fuzzing. Delivered as the reusable CLI fork-and-run engine. N runs holding = "10k sequences couldn't break it" (against authored invariants), which beats "I argued it's safe". |
| 82 | Reproducible zero-setup artifact per finding (gate) | No-artifact "findings" that are really observations | = Tier-14 #61, enforced as a GATE: every confirmed issue is a named one-command test (`exploits/<id>/repro.sh`, expected-vs-observed, pinned fork). No runnable artifact ⇒ it does NOT advance past Stage-80; it's an observation, not a finding. |
| 83 | Independent disprove-validator (every pass) | False positives + PoC-vs-claim mismatch | = the adjudication step, enforced EVERY run not just under time pressure: a DECORRELATED agent gets ONLY the #82 artifact (no briefing from the finder), runs it cold, answers (a) reproduces? (b) reaches REAL code not a mock? (c) impact matches the test? — then the VICTIM GATE. Mythos's published pipeline gets 90.8% TP from 23k candidates via exactly this stage. |
| 84 | Chain-synthesis over the FULL inventory incl. the DISMISSED set, validated by RUNNING it | CRITICAL chains made of individually-LOW / dismissed pieces | = #74 operationalized + run-validated. A dedicated graph-search wave ingests EVERY sub-threshold weakness the isolating gate dismissed (multisig-gated / known / external-dep / self-harm); each node = a primitive {precondition, effect}; find paths where one node's effect satisfies the next's precondition to a victim≠attacker terminal; then VALIDATE each candidate chain by running it END-TO-END on the fork (#80/#81). The adjudication gate MUST run this before declaring "dry." |
| 85 | ⚠REMOVED — do not dispatch (absorbed into M-2 dedup-by-root-cause) · Finding dedupe | Severity-inflation / duplicate findings — N narrow agents on ONE root cause = N "findings" = the credibility killer | After #80/#82, cluster confirmed findings by ROOT CAUSE (same contract:line, same broken invariant, same primitive); collapse each cluster to ONE canonical finding carrying the strongest PoC; record the collapsed count. Run BEFORE #84 and BEFORE severity assignment so the master table has one row per real bug, not one per agent. |
| 86 | Reachability / Trace gate | FPs where the "vulnerable" line is NOT reachable by an unprivileged caller (a DIFFERENT FP class than the economic victim gate) | For each candidate, trace on the fork whether an UNPRIVILEGED external caller can actually reach the vulnerable line given the real caller-gates/modifiers/guards/deployed wiring (forge call-trace / Clarity call-path). Unreachable ⇒ KILL. Run BEFORE #84 (prunes the chain graph) and BEFORE the victim gate (control-flow reachability ≠ economic-victim — both must pass). |

### Tier 17 — Clarity-native + Money-Market bug classes (the catalog was EVM/Go/TSS-biased with ~0 Clarity-native checks and the lending taxonomy buried in one line). Apply on any Clarity/Stacks target and any lending/money-market protocol.

Detailed per-method procedure + cited exploits + delta-aware invariant templates: the run engine's Clarity method notes (not in this repo). Methods are general — bind each check to the contract under audit.

**Clarity-native (the language footguns):**
| # | Method | What it finds | General check |
|---|--------|---------------|------------|
| 87 | CL-1 `as-contract` authority trace | Privilege escalation via sender-rebind (e.g. Charisma −183K STX, ALEX $8M) | Trace every `as-contract` value-move; confirm the UPSTREAM gate cannot be reached by an unprivileged caller. |
| 88 | CL-2 tx-sender vs contract-caller authz | Auth satisfiable via an intermediary contract | Privileged paths must check `contract-caller`, not `tx-sender`. |
| 89 | CL-3 raw uint subtraction underflow | `(- a b)` ABORTS the tx (uncatchable) | Flag every non-`safe-sub` `-` on attacker-influenced operands. |
| 90 | CL-4 unwrap-panic / panic-trap reachability | A forced panic bricks a flow (e.g. un-liquidatable position) | `unwrap-panic`/`slice? none`/`as-max-len?` → whole-tx abort; check list-overflow bounds at the add site. |
| 91 | CL-5 `.relative-contract-reference` deployment trap | Multi-deployment confusion (same name, N deployers) | `.foo` = SAME deployer; stamp DeploymentID; never compare across deployers. DISCIPLINE. |
| 92 | CL-6 trait-arg validation gate | Fake-token substitution via a caller-supplied `<trait>` arg | Confirm `(contract-of x)` is registry-checked BEFORE its transfer/get-balance is trusted. |
| 93 | CL-7 stacks-block-time manipulation | Producer-influenceable clock drives interest/caps/staleness | Prefer `burn-block-height` over `get-stacks-block-info? time` + a hardcoded fudge. |
| 94 | CL-8 fold-over-caller-list semantics | Dup-list / fail-soft fold (e.g. Zest $1M) | Confirm fold fail-HARD on a bad element + no caller-controlled duplicate list. |
| 95 | CL-9 check-then-act / missing post-conditions | Stale read across read-only; absent post-conditions | DISCIPLINE: Clarity has no reentrancy, but check-then-act + missing post-conditions still bite. |
| 96 | CL-10 `default-to u0` fail-OPEN | An unconfigured map key opens a gate | `(is-eq u0 (default-to u0 (map-get? …))) → SUCCESS` must be fail-CLOSED. |

**Money-market / lending (the canonical lending taxonomy as first-class methods):**
| # | Method | What it finds | General check |
|---|--------|---------------|------------|
| 97 | MM-1 self-liquidation P&L + seize rounding-direction | Profit from liquidating own position / seize rounds toward the liquidator | Re-derive seize math; confirm rounding favors the protocol and self-liquidation is unprofitable. |
| 98 | MM-2 interest-index integrity + accrual-toggle erasure | Toggling accrual resets the accrual clock → skipped interval; per-call-site round direction | Check the index/accrual clock + convert-to-shares/assets direction at EVERY call site. |
| 99 | MM-3 oracle confidence/staleness/sign/expo matrix | zero / negative / abusive-expo / wide-confidence / STALE-in-window price | The staleness-SELECTION liquidation (attacker picks a favorable in-window signed price) is the subtle one; check for a dead/missing min-staleness floor + a max-deviation guard. |
| 100 | MM-4 rate-limiter / debt-cap bypass | Bucket refill/decay inflow-inflation, time-window gaming | Confirm a HARD solvency floor backstops the throttle (a bypassed throttle alone = LOW if the floor holds). |
| 101 | MM-5 first-depositor / ERC-4626 inflation variant | Donation / share-price manipulation | Is the share-accounting total an internal var or the token balance? (an internal var defeats donation). |
| 102 | MM-6 bad-debt socialization gaming | asserts!-as-conditional / double-slash / underflow | Check the slash gating + raw subtractions; establish the exact reachability precondition. |
| 103 | MM-7 SIP-010 / non-standard collateral quirks | fee-on-transfer / rebasing / return-false / blacklist / owner-mint | Test EVERY token-handling path against each non-standard behavior → accounting drift or liquidation DoS. |
| 104 | MM-8 IR / utilization denominator div-by-zero | Guard on the sum but divide by one term | Check reachability via conservation (does `total-assets ≥ open-interest` always hold?); guard the divisor regardless. |
| 105 | MM-9 capital-constraint reality gate | Imported EVM severity wrong for the chain | Does the chain/protocol actually have flash loans / reentrancy? Recalibrate severity to the real capital constraints. |

### Tier 18 — Universal bug-class checklist (the #79 dispatcher expansion). Map each to SWC / OWASP-SC-2026 / SCSVS. One narrow agent per (high-rank file × class).

| # | Class | SWC/SC | Why (cited loss) |
|---|-------|--------|------------------|
| 106 | Read-only reentrancy (view returns stale mid-tx state to an external consumer) | SC08 | dForce $3.7M (Curve `get_virtual_price`). |
| 107 | Hook/callback reentrancy (onReceived, ERC677/777, fee-on-transfer hooks) | SC08 | Penpie $27M. |
| 108 | ERC-4626 / vault inflation & exchange-rate manip (cascading liq of third parties) | SWC-132 | sDOLA/Llamalend $240K (Mar 2025). |
| 109 | Precision/rounding-direction + GUARD-CONSTANT correctness (re-derive every guard's literal) | SC07/SWC-101 | Cetus $223M (overflow check vs wrong constant). Expands #18. |
| 110 | Contract-level DoS (unbounded loop, block-gas-limit, push-payment-revert, gas-griefing) | SWC-113/128 | Blocks liquidations → insolvency. |
| 111 | Arbitrary external call / unchecked-call-return + delegatecall-to-untrusted | SWC-104/112, SC06 | LI.FI $9M. |
| 112 | Uninitialized / re-init / initializer front-run | SWC-118 | Ronin $12M. |
| 113 | Proxy storage-collision & selector-clash (distinct from #59 migration) | SWC-124, SC10 | BadgerDAO. |
| 114 | Oracle freshness/staleness/sequencer-uptime (systematic checklist) | SC03 | Expands #75; the zero-price / stale-price oracle class — make it systematic. |
| 115 | Input/parameter validation as a DEDICATED agent | SC05 | #1 root cause 2024 (DeltaPrime $4.85M). |
| 116 | Reward/emission/accounting manipulation (distinct from oracle) | — | Gamma $6.3M. |
| 117 | Malicious/non-standard-token composition (systematic per token-path) | SWC-104 | fee-on-transfer/rebasing/return-false/blacklist/missing-return. |
| 118 | TOD / sandwich / slippage / commit-reveal absence | SWC-114 | MEV value extraction. |
| 119 | Weak randomness / predictable RNG | SWC-120 | on-chain RNG. |
| 120 | Intent / solver / liquidity-exhaustion (emerging 2025-26) | — | arxiv 2602.17805. |
| 121 | Cross-chain message replay / nonce-table / chain-id reuse (message variant; cf #28 TSS-replay) | — | Pectra 2025 scare. |

GAP-17 phishing / signature-approval / signing-infra = the #1 real-world loss category ($ in 2024-25) but mostly off-chain ⇒ **NON-PAYABLE for external bounties, MANDATORY for internal hardening.**

### What "world-class" means honestly

| Capability | What top firms have | What a solo auditor with AI can achieve | Closes gap? |
|------------|--------------------|--------------------------------------------|-------------|
| Runnable exploit PoCs | Yes — every finding ships with one | YES — Tier 14 #61, ~30 min per finding | ✓ |
| Formal verification | Partial — TLA+, SMT, sometimes Coq | YES for TLA+/SMT/property tests; NO for Coq/Lean library proofs | ~70% |
| Symbolic execution | Manticore (Solidity), KLEE (C/C++) | Limited for Go — can apply KLEE to extracted modules | ~30% |
| Liability/insurance | E&O insurance, named firm reputation | NO — can mimic format but not the underwriting | 0% (need actual firm) |
| Specialist depth | People who broke 5+ similar systems | Partial — agent prompting + reference library + adversarial review | ~50% |
| Adversarial peer review | Internal multi-reviewer process | YES — Tier 14 #65 multi-round | ✓ |
| Public-report cross-ref | Knows every published finding pattern | YES — Tier 14 #66 with searchable corpus | ✓ |
| Differential fuzz vs reference impl | Sometimes | YES when reference exists — Tier 14 #67 | ✓ |

**Gap that stays open**: insurance, liability and firm-name reputation. Large deployments usually also want a named firm's report.

### Critical run-rules across all methods

1. **Proof not pattern.** Every finding needs `file:line` (or `tx hash`, `command`, `query`). No proof = not a finding.
2. **Read the project's code before explaining behavior.** Static prediction without code-reading is speculation.
3. **Don't decide scope on your own.** Check everything asked, report everything found, let user prioritize.
4. **Don't take shortcuts when told a specific approach.** "Check each commit individually" means each commit, not pattern-batched.
5. **Don't get stuck.** Time-box each agent. If build/run fails, report the exact error and move on.
6. **Severity inflation is the credibility killer.** Don't quadruple-count the same bug at N sites. Compile-time constants are LOW unless triggerable via governance.
7. **Trace UP to the constructor.** Before proposing a fix, read what builds the object and what context it has.
8. **Fan out agents in parallel.** Static work: 10-15 wide. Runtime: 3-5 wide. One agent per bounded scope with explicit "don't get stuck" rule.

## #127 — BLAMELESS-FAULT CASCADE (failure-state-seeded) — from a live incident

**Incident that named it:** a chain upgrade halted elections; while halted, a witness was SLASHED by the pendulum system for "signing an invalid block" — but the missing valid signature was caused by the elections halt, NOT the witness. The slash code ran correctly and was authorized. What failed: nobody checked the **correctness precondition** — "is this signal actually attributable to the actor *right now*?" Authorization asks *who may call this*; this asks *is the world in a state where this action is JUST*.

**Bug class:** subsystem A enters an abnormal-but-NON-MALICIOUS state (halt, missed epoch, paused, empty set, stale oracle, upgrade window); subsystem B's PUNITIVE/IRREVERSIBLE logic (slash / burn / liquidate / ban / finalize / mint / fee) fires on a signal that — in A's degraded state — no longer MEANS what B assumes ("no valid signature" = "witness misbehaved"). Prior findings of this exact shape: reshare-DoS bridge freeze, PrepareForSigning panic on non-empty BannedNodes, HBD-peg-break undetectable.

**Why the normal pipeline MISSES it:** entry-point/privilege analysis starts from "what can a caller DO." This bug **has no caller** — it is seeded by an internal fault. It needs a SECOND, ORTHOGONAL SEEDING MODE: start from FAILURE STATES, propagate forward to IRREVERSIBLE SINKS. (Distinct guard class from auth: an ATTRIBUTABILITY / correctness-precondition guard, not an access-control guard.)

**Procedure (run as its own wave):**
1. **Assumption inventory.** Per subsystem, list what it assumes to be CORRECT (not merely what keeps it from reverting). Two kinds: (a) LIVENESS ("elections resolve each epoch," "blocks every N s," "oracle fresh within T"); (b) CORRECTNESS-PRECONDITIONS on any consequential action ("when the chain slashes, the no-valid-signature condition reflects the witness, not the chain"). Anchor each to file:line.
2. **Negate each → failure state.** Tag reachability: normal internal event (upgrade / halt / missed-epoch / paused-subsystem / empty-set) OR unprivileged-attacker-inducible (state the cost). Discard any you cannot show reachable in real code.
3. **Forward-trace to irreversible sinks.** For each failure state, find EVERY slash/burn/liquidate/ban/finalize/mint/transfer whose triggering signal's MEANING depends on the now-false assumption. QUOTE the guard that detects the degraded state and refuses/defers — or PROVE no such guard exists at the relevant line.
4. **Output only (failure-state → sink → missing-guard) triples**, every node anchored to cited code. Rank by inducement-cost × irreversibility (cheap/free/unprivileged trigger + fund/stake loss = CRITICAL).

**ENGINE INTEGRATION (new chain-synthesis seeding mode for #84/Tier-16):** today #84 seeds nodes from attacker-callable entry points. ADD a **failure-state seeding mode**: node = {failure-state (negated assumption) as precondition}; edge = {the now-false signal}; terminal = {irreversible sink}. Search runs BACKWARD from every irreversible sink (slash/burn/…) AND FORWARD from every failure state, meeting in the middle; a path with NO intervening degraded-state guard = a blameless-fault-cascade candidate. Fuel-schema additions per primitive: `assumptions[]` (liveness + correctness-precondition, each cited), `failure_states[]` (negation + reachability + cost), `irreversible_sinks[]` (action + the precondition signal it trusts). Run-validation: on devnet, INDUCE the failure state (halt elections / pause subsystem / empty the set), fire the sink, observe the unjust irreversible action; the missing guard is confirmed by the action completing.

**Paste-able prompt scaffold:**
```
You are hunting BLAMELESS-FAULT CASCADES in [target]. Do NOT start from
"what can an attacker call." Start from "what breaks if an assumption fails."

PHASE 1 — Assumptions. List every operating assumption this code needs to be
CORRECT (not merely to not revert). Separate (a) liveness assumptions and
(b) correctness-preconditions on any consequential action (slash, burn,
liquidate, ban, finalize, mint, fee). Anchor each to a cited file:line.

PHASE 2 — Failure states. Negate each assumption. For each, state how the
system reaches it: normal internal event, or unprivileged-attacker-induced
(give the cost). Discard any you cannot show is reachable in real code.

PHASE 3 — Forward trace. For each failure state, find every irreversible/
punitive action elsewhere whose triggering signal's MEANING depends on the
now-false assumption. For each pair, QUOTE the guard that detects the degraded
state and refuses/defers — or prove no such guard exists at the relevant line.

PHASE 4 — Output only (failure-state -> sink -> missing-guard) triples where
every node is anchored to real cited code. Reject any link you cannot ground.
Rank by inducement-cost x irreversibility.
```

---

## #128 — STATEFUL FAILURE-PATH EXECUTION (partial / interleaved / reverted runtime states)

**Bank parent for PRUNED Agent 5** (resolves the dangling `(#130)` cite — there was never a #128/#129/#130; this is the real method that agent runs). Distinct from #127 (blameless-fault cascade seeds from a *degraded subsystem state* and forward-traces to a punitive sink) and from #77 (lifecycle windows, read statically): **#128 is a RUNNER** — drive the system into broken EXECUTION states on a pinned fork / local devnet and OBSERVE, never read.

**Bug class:** the bug is on no valid path; it appears only when execution is partial, interleaved, delayed, or reverted mid-sequence. Revert-injected partial state that persists; a cross-chain message delivered on one side only; an invariant temporarily false mid-update that a consequential read lands inside; a partial fill/settlement that leaves a punishable position.

**Procedure (run statefully, not by reading — this is a RUNNER):**
1. **Revert / out-of-gas / panic injection.** For each multi-step sequence, force a failure at EACH intermediate step — full revert, `out-of-gas` (partial work then OOG, a DIFFERENT state than a clean revert), and an uncatchable `panic`/`unwrap-panic`. Does the first leg's effect persist? Is the partial state exploitable or punishable? (Engine primitives: `partial-state`, `out-of-gas`, `revert`, `panic`.)
2. **Cross-chain / async divergence + reorg + retry.** Simulate a message delivered on one side only, out of order, or replayed; an L1 reorg or non-monotonic L1 timestamp; a failed-then-RETRIED message that double-applies. Observe mint-without-backing, double-spend, stale-attribution, unjust slash in the divergence window. (Engine: `reverse-order`, `double-call`, `bridge-receive`/`bridge-send`, `timestamp-jump`.)
3. **Temporal inconsistency / read-only-reentrancy window.** Find every window where an invariant is TEMPORARILY false (mid-update, between phases, pre-snapshot, `after-pause`). Does any consequential read — INCLUDING an external consumer reading a view mid-tx (read-only reentrancy, #106) — land inside it?
4. **Partial fill / settlement.** Drive fills/liquidations/swaps/settlements to partial completion; inspect accounting drift and any now-punishable position.
5. **WIDTH — SWEEP-OR-FAIL.** Enumerate EVERY multi-step sequence × EVERY injection primitive above; the matrix is the method. One reverted-deposit demo is `INCOMPLETE-SWEEP`, not a finding.
6. **Demonstrability gate (CRITICAL).** Tag each candidate DETERMINISTIC/STRUCTURAL (provable on demand) vs RACE/TIMING (likely not firable on demand). NEVER promote a timing-race to STRONG without a deterministic trigger.

**Engine integration (a RUN, not a prompt):** the injection runs on a run engine (not in this repo), not by hand. `exploit_loop.js` is the A1/ETHPLOIT propose→RUN→refine loop (proposes the next tx sequence, runs it on the fork, refines on three-signal feedback `{revert_reasons, state_delta, two-sided terminal}`). `invariant_oracle` (Foundry) / `clarity_oracle` (Rendezvous) run the STATEFUL campaign with actor handlers under the STANDARD coverage FLOOR (`min_runs 1000 / min_total_calls 2000`, the engine default; supply `expected_selectors` = the target's external-fn count for a precise selector floor) so a CLEAN verdict means the handlers were actually exercised, not skipped. `chain.js` adds a failure-state SEEDING mode (node = {failure-state precondition}, edge = the now-false signal, terminal = irreversible sink, `require_two_sided` = attacker-gain AND victim-loss). Feeds Agent 9 (#9 + #81) the failure windows to break invariants inside. **Loose-first:** an engine BROKEN/EXPLOITED is a CANDIDATE → devnet, never a final verdict. Output per candidate: reach-mode (DETERMINISTIC / RACE) + the exact broken-state construction, each node a real file:line.

---

## #129 — TRACE-MINED INVARIANT INFERENCE (the ASan-blind-spot closer) — built and tested

**Why:** the invariant oracle (#81) fires ONLY on invariants a human authored — its own ASan asterisk says *a MISSING invariant is a SILENT false-negative*. This method removes the human from the loop: **mine the invariants the target's OWN behavior obeys, then try to break them.** Grounded in SmartInv (IEEE S&P 2024) / InvCon (Daikon-adapted) / Trace2Inv.

**THE ANTI-REGRESSION RULE (non-negotiable):** the mining basis is **concrete execution traces, never a catalog and never an LLM's prior.** An LLM that "proposes invariants" just launders back what is already known (pattern-first ceiling) — so **no LLM is permitted to propose an invariant anywhere in this path.** Mining is pure mechanical `state_after − state_before` delta math (BigInt). The LLM may only *name/explain* a law the trace data already proved held.

**Procedure (RUN, not read):**
1. **Capture** a `{fn, state_before, state_after}` history from the target's own execution (`src/trace_capture.js` — read tracked getters before/after each call; live fork capture is DEVNET-GATED; a reverted call is kept, not dropped).
2. **Mine** three guard classes from the observed deltas (`src/trace2inv.js`, already built + tested): bounded-delta (`|Δvar| ≤ observed_max·margin` per fn), conservation (var pairs that always move equal/opposite), monotonicity/sign. Each carries `support`/`confidence`/`weak`.
3. **Novelty-filter vs the catalog** (`src/invariant_novelty.js`): tag each mined law NOVEL / KNOWN / ADJACENT. KNOWN requires a *discriminating* (non-generic) shared concept — a generic-only overlap (both touch "total") is NOT a match, so a real discovery is never buried. `novel_structural` excludes trivial empirical bounds; `pointless:true` ⇒ mining surfaced no new LAW (investigate the trace source). **The novelty tag is a PRIORITY HINT, not a verdict.**
4. **Break-loop** (`toOracleFeed`): hand the NOVEL/ADJACENT mined laws to the oracle (#81) to break under adversarial fuzz — a law that held on the observed traces but BREAKS under fuzz is the discovery. **Loose-first:** KNOWN laws are de-prioritized, never deleted; the assertion-codegen + fuzz-run are DEVNET-GATED (validated against a mutation control, per the gen-invariant doctrine — never emitted blind).

**Engine verbs:** `engine mine --history <h.json> [--oracle-feed]`, plus `captureHistory`/`mineAndTag`/`toOracleFeed`. Tests: `npm run test:novelty` + `test:capture`. The miner is mechanical; the only judgment is the (mechanical) novelty heuristic, treated as a hint. **Full how-to-run (incl. the capture step): `DISCOVERY-TOOLS-RUNBOOK.md`.**

## #130 — METAMORPHIC RELATION TESTING (the oracle-problem closer) — built and tested

**Why:** metamorphic testing finds logic bugs WITHOUT an authored "right answer" — the RELATION between runs is the oracle. Orthogonal to #129 (mining finds STATE invariants; this finds OPERATION-RELATION invariants) and to the authored catalog. Established technique (multiple 2023–25 papers; solves the smart-contract oracle problem).

**Relations (all MECHANICAL, target-driven — a relation is emitted ONLY when its ops exist in the iface, so it is never a generic checklist):**
- **round-trip** (inverse pairs deposit/withdraw, mint/burn, stake/unstake, …): `fwd(x) then bwd(all)` returns ≤ x (no free money) and ≥ x·(1−tol) (no excess loss). Catches favorable-rounding round-trip profit + locked-funds.
- **additivity**: `f(a)+f(b) ≈ f(a+b)` within tol (split-deposit / share-inflation gaming). **Excludes swap** (AMM price impact = guaranteed benign FP).
- **monotonicity**: `f(a+d) ≥ f(a)` (more in ⇒ never less out). Includes swap.
- **idempotence**: `claim()` twice == once + 0 (double-claim / double-accrual). **Excludes pause/update** (flip state by design).

**Discipline:** target-driven (no half-relations, no relations for views/getters — they're excluded by access + name heuristic); every relation carries a tolerance band + a benign-violation note (legit fees/rounding are EXPECTED); a violation beyond tol is a DISCOVERY candidate → devnet, never a verdict. The EVM scaffolds are probe SKETCHES using real forge-std cheatcodes (`vm.snapshotState`/`revertToState`), devnet-validated — not trusted blind.

**Engine verb:** `engine metamorphic --interface <iface.json>` (`src/metamorphic_gen.js`). Test: `npm run test:metamorphic`. **Full how-to-run: `DISCOVERY-TOOLS-RUNBOOK.md`.**

