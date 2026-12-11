# ENVIRONMENT-PRIMITIVE CATALOG — the fuel for the new-primitive re-crossing pass

**Not a bug catalog (that only recalls). A DATED catalog of environment/composability PRIMITIVES and the ASSUMPTION each one VOIDS.** The generative move: a security argument that was TRUE when a target was designed/audited goes FALSE once a primitive it never anticipated ships or becomes composable. Cross the target's load-bearing assumptions against every primitive NEWER than the target's design/audit era → each crossing is an above-ceiling candidate the original auditors *structurally could not* have checked.

**How to read a row:** `primitive · ~era · the ASSUMPTION-CLASS it voids · the concrete crossing to try`. "era" = when it became real/composable on the relevant chain(s). Keep this DATED and update it — a stale catalog is a stale weapon.

## Capital / atomicity primitives (void "costly-therefore-safe / owned / held-at-risk-over-time")
- **Flash loans** (Aave/dYdX, ~2020) · voids *"you can't wield large capital without owning it and bearing risk over time"* · cross vs: any check that assumes an actor's balance/voting-weight/LP-share is capital-at-risk (governance quorum, oracle spot-read, first-depositor, collateral ratio taken mid-tx).
- **Flash mints** (ERC-3156, ~2021) · voids *"total supply can't spike within one tx"* · cross vs: supply-proportional math, fee/reward distribution keyed to supply, `totalSupply`-scaled limits.
- **Same-block bundles / Flashbots / PBS** (~2021, PBS 2023+) · voids *"an attacker can't control the ORDER of independent parties' actions within a block"* and *"the proposer can't extract"* · cross vs: anything assuming txs interleave "fairly," oracle-update-then-liquidate races, sandwichability of a state read.
- **EIP-1153 transient storage** (Cancun, 2024) · voids *"cross-call shared state is expensive / reentrancy guards fully isolate"* · cross vs: reentrancy guards, callback isolation, "state is fresh each call" assumptions — new cheap cross-call channels enable new reentrancy/callback shapes.

## Identity / caller primitives (void "who/what msg.sender is")
- **ERC-4337 account abstraction / bundlers** (2023) · voids *"msg.sender is an EOA / the caller pays gas / validation == execution context"* · cross vs: `tx.origin==msg.sender` checks, gas-griefing on validation, first-caller assumptions, EOA-only gates.
- **ERC-7702 EOA delegation** (Pectra, 2025) · voids *"an EOA has no code / can't act as a contract mid-tx / can't reenter"* · cross vs: every `code.length==0`/EOA-safe assumption, "this address can't reenter because it's an EOA," airdrop/permit flows.
- **Permit2 / ERC-2612 permit** (2022-23) · voids *"an approval needs a separate tx / a signature binds to one spender+amount"* · cross vs: approval-race assumptions, signature-scope (does it bind chainid/nonce/deadline/spender?), front-runnable permits.

## Composition / integration primitives (void "this component is isolated / inert / fixed")
- **Uniswap v4 hooks** (2024-25) · voids *"pool logic is fixed / a swap can't trigger arbitrary callbacks"* · cross vs: anything integrating a pool as a trusted primitive, reentrancy via hook callbacks, mid-swap state reads.
- **Restaking / EigenLayer & AVSs** (2023-24) · voids *"a validator's stake secures exactly one system / slashing is isolated / security is not shared"* · cross vs: economic-security assumptions, correlated-slashing, cross-system cascade, "honest majority here is independent."
- **Intents / solvers (UniswapX, CoW, 1inch Fusion)** (2023-24) · voids *"the user specifies the exact path / the filler/solver is honest about price / execution == the user's quote"* · cross vs: slippage/price assumptions, solver adverse-selection, off-chain-signed-order binding.
- **Token hooks (ERC-777 / ERC-1155 / ERC-721 onReceived)** (2019+) · voids *"a token transfer is inert"* · cross vs: every `transfer`/`mint` on a value path that assumes no callback (the read-only-reentrancy / inert-becomes-live family).
- **Rebasing / LST / fee-on-transfer tokens** (ongoing) · voids *"balances only grow / 1 token == 1 unit / balanceOf is stable across a call"* · cross vs: cached-balance math, share accounting, `amount==received` assumptions.

## Cross-chain / L2 primitives (void "finality / censorship / same-meaning-everywhere")
- **L2 forced inclusion + sequencer** (2022-24) · voids *"the sequencer can't censor / forced txs can't reorder / L2 state is final immediately"* · cross vs: censorship-dependent liveness, withdrawal/challenge windows, sequencer-trust assumptions.
- **EIP-4844 blobs** (2024) · voids *"calldata cost == DA cost / posting data is expensive"* · cross vs: any cost-based rate-limit or DoS assumption keyed to calldata gas.
- **Cross-chain messaging latency / reorgs** (ongoing) · voids *"a message means the same on both chains / finality is instant / confirmations are enough"* · cross vs: bridge accounting, replay across chains, decimal/unit mapping, reorg-after-mint.

## How the pass uses this (see PRUNED §5 "New-Primitive Re-Crossing"):
1. Read the target's **design/audit era** (from `saturation-gate.md` / `prior-art-manifest.md` dates).
2. Take the target's **load-bearing assumptions** (the Phase-0 assumption ledger — especially the *silent* costly/owned/atomic/inert/monotonic/finality ones).
3. Filter this catalog to primitives **newer than, or not-composable-during, that era**.
4. For each (assumption × newer-primitive): ask *"does this primitive void this assumption HERE, and is the void reachable + profitable?"* → emit a candidate hypothesis (belief-true-when-written, false-now) → Phase-1 decide / devnet.
5. **Positive-binding gate:** every candidate names the file:line assumption it breaks AND the primitive that breaks it, or it is dropped (kills the flood).
