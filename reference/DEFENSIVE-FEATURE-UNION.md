# DEFENSIVE-FEATURE UNION — the guard corpus (fuel for the Assumption-Breaker)

**The dual of the mechanism corpus (Seat C): every security fix is simultaneously *a mechanism that fired* (→ MECHANISM-CORPUS.md) and *a guard that was added* (→ this file).** This is the corpus-wide UNION of DEFENSIVE features/guards observed across audited protocols. The generative move (Engine-4 ASSUMPTION): **diff this union against the target as NEGATIVE SPACE** — a guard the whole field adopted but THIS target lacks is a candidate; and each guard encodes an ASSUMPTION, so *negating the guard's premise* generates the bug the guard exists to prevent. **Consumed by:** PRUNED §4.7 Assumption pass. **Seed source:** reverse-distill a cross-codebase scrape (THORChain / Chainflip / go-ethereum security commits) — every "add X guard" commit → a row here.

**Row format:** `guard · the ASSUMPTION it encodes (negate this to generate the bug) · the CLEAN-negation lens · what to check on the target`.

| Guard | Assumption it encodes | Negate it → the bug | Check on target |
|---|---|---|---|
| Reentrancy guard / CEI | "all state paths are guarded; a call can't re-enter mid-update" | **read-only** reentrancy (a *view* reads mid-update, consumed as an oracle) — the guard covers writes, not reads | every view read by an integrator; every external call before a state write |
| Per-request / per-pubkey reservation | "funds are earmarked per owner" | a shared pot paid winner-take-all → cross-owner drain (F1) | any singleton pot with `> address(this).balance` gate |
| Oracle staleness / TWAP / multi-block | "the rate is fresh and not atomically movable" | single-observation spot read → flash-manipulation | every rate/price read once-per-tx |
| Access control on the accounting sink | "only the intended flow mutates accounting" | an alt path (a new primitive, an admin fn, a permissionless helper) mutates the same state un-accounted | every writer of each invariant variable (Engine-1 overlap) |
| Deadline / nonce / chainid / spender binding on signatures | "a credential authorizes exactly this action, here, once" | replay / domain-confusion / cross-chain replay | every signature-gated fn: what does the digest NOT bind? |
| Slippage / min-out / haircut | "the caller is protected from adverse pricing / socialized loss is pro-rata" | FIFO all-or-nothing (F1) or no min-out → sandwich/griefing | every swap/redeem/finalize: is loss socialized or winner-take-all? |
| Pause / circuit-breaker with correct scope | "a dangerous state is halted" | pause that ignores a state var (unpause-before-activate, F2/H8) → the halted danger fires | every guard condition: what state does it NOT check? |
| Monotonicity / no-negative-rebase guard | "balances only grow / no negative rebase" | slashing / penalty / fee-on-transfer / rebasing token → underflow or unjust cascade | every `balance - x` and every "grows only" assumption |
| Bound / cap on attacker-supplied length or amount | "input size / amount is bounded independent of the attacker" | unbounded loop/array/amount → gas-DoS or overflow | every fn taking an array/amount with no `len/amount > max` check |
| Deployed==source / upgrade authority conservation | "the live thing is the audited thing; upgrade preserves invariants" | deployed drifts from source, or upgrade breaks Σ-balances/authority | VERSION() vs branch; pre/post-upgrade Σ-balances |

**The meta-lens (definitionally beyond recall):** for every catalog method that returned CLEAN on the target, negate its own premise and re-check — the reentrancy-guard's "all paths guarded" → read-only reentrancy; the oracle-check's "this feed is trusted" → who else writes it. Produces `catalog-clean-negation.md`.

**Anti-flood:** enumerate backward from every damaging SINK (bounds the flood), require violable-by-a-named-party + mechanically-searchable, and DECORRELATE the enumerator (opposed-prior agents) — the fatal assumptions are the ones the enumerating agent also holds unconsciously (you cannot measure your own blind spot from inside; only decorrelation mitigates).
