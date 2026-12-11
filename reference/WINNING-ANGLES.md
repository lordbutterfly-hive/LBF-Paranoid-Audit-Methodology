# WINNING ANGLES: the moves that find what a linear read misses

**What this is.** Nine moves, each the abstract mental step behind a real finding. Not a bug catalog and not a checklist: a prime for the council (C03, C08). Pattern-match the MOVE, not the bug. The next target will not have the same function, but it will have the same shape. Read these, then ask of your target: where does this shape live here?

**Proof rule.** A clever angle is still owed its run. The angle never upgrades the proof.

**Grows by shape.** Every new win: reverse-engineer the move and add it here. Merge moves that keep returning the same shape; retire ones that never fire.

---

## The moves (each is transferable; the example is only an illustration)

### 1. Kill x sibling: the guard that killed it is bypassed one path over
- **Example:** a signature check that is sound in isolation is skipped for one trusted internal caller, and forged outside input reaches that caller. Neither leg alone is a bug.
- **The move:** a kill is an assumption, not a fact. Put every dismissed or "sound in isolation" finding back into the composition pool as an ingredient. The serious bug is (dead guard) x (the thing that reaches its uncovered sibling).
- **Transfer:** for every finding you killed, ask what other path writes the same state unguarded, and what supplies the precondition the kill assumed away.

### 2. Fork delta: the bug lives in the line the fork changed
- **Example:** a fork reorders two steps that upstream ran in a fixed order (an early return before a charge), and work that upstream paid for becomes free.
- **The move:** upstream code is the most audited surface; the fork's own changes are unaudited by construction. Diff against the upstream parent and raise every changed hunk. Ask: upstream relied on invariant X here; the fork changed it to Y; what does Y break?
- **Transfer:** on any forked target, `git diff upstream..HEAD` is the highest-yield input.

### 3. Cross-runtime re-auth gap: the receiver trusts what the sender never promised
- **Example:** an event that only mentions a trusted address is read as proof the trusted program emitted it; a number that is safe in one runtime truncates in another.
- **The move:** every boundary where data crosses a VM or language is a trust cliff. Does the receiving side re-authenticate, re-range and re-bind what the sending side does not guarantee?
- **Transfer:** list every runtime boundary. Most auditors cover one runtime; the boundary is where nobody looks.

### 4. Ingredient to dish: trace the local shape across the seam
- **Example:** a settable parameter reads locally as a small skim; traced through every function that consumes it, it drains the whole reserve without permission.
- **The move:** rate a finding by where its output lands, not by its local shape. Trace every medium-or-higher hypothesis across each seam it touches to the worst terminal state (drain, halt, mint, insolvency), then re-rate.
- **Transfer:** "settable / stale / only >= 0 / a role can set X" names an ingredient. Follow it to the dish before you rate it.

### 5. Delayed payoff: corrupt an honest value now, collect later
- **Example:** a legitimate control action resets an accounting baseline, and a later, ordinary transition pays out too much, repeatably. Nothing is stolen in the first transaction.
- **The move:** a poisoned accounting, quorum, oracle, reputation or consensus value that crosses a seam looking fine and converts to funds later is a full robbery. Name the later transaction that collects.
- **Transfer:** for every control (veto, challenge, pause, rotate) ask whether its legitimate use corrupts a downstream baseline, not only whether it can be abused.

### 6. Incomplete fix: the patch guarded the caller, not the value flow
- **Example:** a prior fix added a caller gate; the storage value flow the reported mechanism moves was never touched, so the bug survived.
- **The move:** per resolved prior finding, compare M (value-flow symbols the mechanism moves) with F (symbols the fix changes). If they share nothing, or the fix is only a caller gate over an untouched flow, the bug survived the fix.
- **Transfer:** on a saturated target a "fixed" finding is a lead, not a closed door.

### 7. Refuse the trust assumption: who can trigger it is not a downgrade
- **Example:** an unscoped emergency withdraw of all escrow, first filed as a medium "admin power", is a high: keys get compromised and owners go rogue.
- **The move (INTERNAL mode):** judge only whether it is a fault and whether it does damage. EXTERNAL bounties invert this through the victim gate.
- **Transfer:** reviewers will try to downgrade on trigger or trust grounds; the adjudication gate overrules them in internal mode.

### 8. Port a competitor's fix by function, not code
- **Example:** a double-spend fix for one chain in another protocol points at the same function on a different chain in the target.
- **The move:** for each security commit of a comparable protocol, understand the function it fixed (not the diff) and check whether that function exists in the target, one commit at a time.
- **Transfer:** the architecture differs; the failure function repeats.

### 9. The unowned surface
- **Example:** one cold scan finds what many earlier passes missed, because one component never had a dedicated agent.
- **The move:** wide before deep. One agent per component from the start, so no surface is the one nobody holds.
- **Transfer:** ask every run which in-scope surface has no one assigned.

---

## Move taxonomy
| # | Shape | One-line trigger |
|---|---|---|
| 1 | Kill x sibling | the guard is bypassed one path over |
| 2 | Fork delta | the bug is the line the fork changed |
| 3 | Cross-runtime re-auth | the receiver trusts what the sender never promised |
| 4 | Ingredient to dish | trace the local shape across its seam to the terminal impact |
| 5 | Delayed payoff | corrupt an honest value now, collect later |
| 6 | Incomplete fix | the patch guarded the caller, not the value flow |
| 7 | Refuse the trust | who can trigger it is not a downgrade (internal) |
| 8 | Port by function | different chain, same failure function |
| 9 | Unowned surface | which surface has no agent assigned? |

The serious bugs live in composition and in deltas, never in a single function a linear read covers.
