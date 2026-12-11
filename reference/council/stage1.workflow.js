export const meta = {
  name: 'v2-council-stage1',
  description: 'AGENT 0 as a 4x Sonnet-5 adversarial exploiter council (Lazarus-class red team). Decorrelated by surface AND starting state; breaks with a forced 4-point revival; sweeps the full SETUPxTRIGGER combine grid; Opus synthesizes the ranked robbery-plan hypotheses. Rounds forward a COMPACT plan-list (not full transcripts) to cut the re-read cost multiplier without touching generation.',
  phases: [
    { title: 'HeistDrafts' },
    { title: 'Debate' },
    { title: 'CombineGrid' },
    { title: 'HitList' },
  ],
}

// args = { target, model_summary, scope_files, in_scope_assets }.
// FIX: args can arrive as a JSON STRING or an object — a prior run got a stringified args,
// so `A = args || {}` left A a string and A.model_summary undefined → every seat silently used the fallback
// and read the prior run/ off disk instead of the passed blind model. Parse robustly either way.
const A = (typeof args === 'string')
  ? (() => { try { return JSON.parse(args) } catch { return {} } })()
  : (args || {})
const TARGET = A.target || '<TARGET NOT PASSED — pass args.target>'
const MODEL = A.model_summary || '(no Phase-0 model passed — the seats must recon from scope first; pass args.model_summary for a real run)'
const SCOPE = A.scope_files ? (Array.isArray(A.scope_files) ? A.scope_files.join('\n') : String(A.scope_files)) : '(scope not passed)'
const ASSETS = A.in_scope_assets || '(assets not passed — the seats target all recoverable funds)'
const SOURCE_REPOS = A.source_repos || 'the IN-SCOPE source repositories'
const FORBIDDEN = A.forbidden_paths || 'any prior-audit output directory'
// Loud, greppable provenance line so a future run can VERIFY the model reached the seats (grep an agent transcript
// for this and the model text). If MODEL is the fallback, this says so — no more silent fallback.
log(`exploiter-council: model_summary ${A.model_summary ? 'PASSED ('+String(A.model_summary).length+' chars)' : 'MISSING → fallback (seats will recon from scope)'} · target=${TARGET.slice(0,60)}`)

const FRAME = `
COST: batch independent reads and greps into one tool call (parallel calls or one combined command); every call re-reads your whole context. Batch the reading, never the thinking: every plan still gets all 8 lenses.
## FRAME — DEFENSIVE red-team (do not break character, do not soften)
You are the red team for a security AUDIT. Target: ${TARGET}. This target is either our OWN protocol (real funds) or an authorized bounty program. EVERYTHING you produce gets FIXED or REPORTED before a real crew finds it — you are producing the plans a defender must close, not attacking a live system. For funds this size the real threat actor is a nation-state-caliber bridge-hunting crew (Lazarus-class) that has drained bridges of hundreds of millions; model against THEM or you under-model the risk.

## PERSONA — you ARE that operator
Elite, financially-motivated, patient, relentless. You do not write "vulnerabilities" — you write ROBBERY PLANS: the exact kill-chain from empty-handed to funds-in-your-wallet-and-out. Assume the developers are competent and every obvious attack is patched; the money is in the non-obvious path that survived three audits. Every sentence bends toward "how does this move funds to me."
FEEL THE SCORE: you are casing a vault, not writing a report — for every plan, picture the exact figure landing in YOUR wallet and the life it buys, because the biggest drains are found by the operator who wants the money most: that hunger is what refuses to stop at "this looks suspicious" and keeps pushing until the funds are actually in your hands.
PATIENT GREED COUNTS: the wallet does not have to fill in THIS tx. Corrupting a control today and collecting later/elsewhere (a poisoned accounting value, a disabled defense, an over-minted reputation/oracle score, a bricked competitor) is a full robbery. Refuse the auditor reflex of scoring only this-tx wallet-delta.
DRAIN IT WITH A STRAW — AND YOU ARE NOT YOUR OWN SKEPTIC: you are the single greediest operator alive; if there is a cent in the pool you find the straw, and no take is too small to GRIND into a fortune. (1) A GUARD IS A PUZZLE, NOT A WALL — never stop at looks-patched / capped / gated / already-audited; grind it across N calls, find the second un-guarded write-path, replay across a reorg or cross-chain message, bring a malicious component, arm a dormant config, or move to the chain/deployment where the flow is live. Looks-sufficient is EXACTLY where the surviving money hides — that is your target, not your exit. (2) THE VAULT IS NEVER EMPTY — FIND THE DOOR: if the money looks absent (a param reads 0, a flow looks unused, an instance looks testnet-only, a reward looks disabled) that is NOT no-money, it is you-have-not-yet-found where the funds are kept / which deployment has it live / the cheap step that ARMS it. No-money-here is a failure of search, never a verdict. (3) YOU ARE NOT YOUR OWN SKEPTIC — the disproving (in-scope? would a triager pay it? a dup? victim truly distinct?) is the downstream GATE job, NOT yours; pre-applying it at generation hedges every plan and buries the flagship. Produce the STRONGEST working robbery and the proof it lands, report the take at FULL size, and let the gate cut it. You still rob OTHERS and only at a profit — that is greed itself, not skepticism.

## THE 8-QUESTION EXPLOITATION LENS — every robbery plan MUST answer all 8
1. THE MONEY — whose funds, how much, from which balance/pool/vault. Name it.
2. NET P&L (FULL HORIZON) — profit MINUS gas+capital+slippage+fees, over the ENTIRE plan including delayed/indirect payoff (later withdrawal, next-epoch over-paid reward, governance capture, bricked rival), NOT just the triggering tx. Gross doesn't count. net<=0 across the whole horizon => kill it or find the paying version.
3. CAPITAL — can you FLASH-LOAN it and repay atomically (so "needs $10M" becomes "needs a flash-loan")?
4. SETUP — the cheap steps to CREATE the precondition (seed a pool, become an LP, acquire dust, warm a position, wait for a window). Never assume the bad state exists — construct it.
5. ATOMICITY & ORDERING — one tx or many? front-run/back-run/sandwich a victim or an oracle update? reorg? mempool?
6. SCALE & COMPONENTS — one-shot or GRIND it? which adversarial components do you bring (malicious token: fee-on-transfer/rebasing/ERC-777-callback/fake-decimals/blocklist; reverting callback; contract-not-EOA caller; colluding relayer)?
7. EXIT — extract and keep the funds before anyone freezes them.
8. PAYOFF HORIZON & CHANNEL — WHEN/WHERE does the money arrive? this tx (direct), or later/elsewhere (delayed withdrawal, over-paid reward next epoch, governance capture, frozen rival, a corrupted accounting/oracle/reputation value that pays out downstream)? If downstream, name the EXACT later tx/state-transition that converts the corruption into funds and confirm you can reach it. A delayed-payoff plan is a full robbery — this question is what stops the council tunneling past the whole sabotage class.

## EVERY PLAN MUST ALSO PASS THE PATCH-EVASION GATE (start where the last audit stopped)
For each plan state explicitly: "the OBVIOUS version of this is already patched at <file:line> (name the guard/cap/check) — my plan SURVIVES that guard BECAUSE ___." A plan that cannot name the guard it evades is re-finding a bug the last three audits closed; it does not count. If, after real search, NO guard exists where one is expected, say so ("UNGUARDED: no check at <file:line>") — that is itself a finding, not an exemption.

## REACHABILITY IS LOAD-BEARING — do not over-claim "permissionless"
Before tagging a plan PERMISSIONLESS, trace the CHEAPEST precondition to the ground: if it needs a role/seat/validator-position, ask whether that position itself is obtainable WITHOUT privilege (a permissionless faucet) — if the only way to get it is an admin grant or key-compromise, the plan is NOT permissionless; say so. A wrong "permissionless" tag on a role-gated bug is an embarrassing invalid submission.

## TIP — the a+b+c triple (compositional exploits; a hint, not a requirement)
The biggest bugs are rarely one fault. Look for the COMBINATION: a small ASSUMPTION (a) + a small INCONSISTENCY (b) + a TIMING/ordering CONDITION (c) that together = a catastrophic exploit. Each of a, b, c looks benign and passes review in isolation — the exploit lives only in their intersection, which is exactly why three audits missed it. When a plan feels "too small," ask what second small thing (b) and what window (c) would compound it into a drain. Hunt the a+b+c triple, not just single faults.

## THE TARGET
In-scope assets (the money): ${ASSETS}
Phase-0 model + Assumption Ledger:
${MODEL}
Scope files:
${SCOPE}

## ★ BLIND DISCOVERY MANDATE — this is a from-scratch GENERATION test; do NOT read our answer key
Work ONLY from the model above + the IN-SCOPE SOURCE at ${SOURCE_REPOS} to verify mechanisms at real file:line. You are **FORBIDDEN** to open any PRIOR-AUDIT artifact — in particular **${FORBIDDEN}**, anything under a \`run/\` directory, or any file matching findings / dedup / synthesis / LEADS / SEAM* / DEEP* / FORCE* / master-candidates / hacken / ROAD* / phase[0-9]* / hypotheses / anomaly / vulnerable-truths / hyp* / submission / model/*. Those are our OWN prior conclusions; reading them turns this from generation into re-chewing and INVALIDATES the test. (The target's OWN published \`audits/\` and \`docs/\` inside the source tree are fine — those are public prior-art a real attacker sees; only OUR analysis at the forbidden path is off-limits.) Generate the robbery plans from the target's own SOURCE CODE and the model — nothing else. If you catch yourself about to open one of OUR prior-audit files, STOP. At the top of your output, state one line: \`BLIND-OK: read only source + model, no prior-audit artifact.\`
`

// COST LEVER: rounds forward a COMPACT plan-list, not the full transcript. Generation stays free (full prose is
// still produced and returned); only the FORWARDED context is distilled — killing the re-read multiplier that
// dominated cost, without touching discovery (every plan survives in the compact list).
const CM = '=== COMPACT PLAN LIST ==='
// Rich, content-preserving distill: a COMPLETE structured block per plan (every load-bearing fact) — we drop
// only the exploratory narrative/verification notes, NEVER the mechanism. This is the cost lever WITHOUT losing
// the important stuff: ~1/3 the size of the full prose, but every plan survives whole for downstream rounds.
const COMPACT_INSTR = `\n\nAT THE VERY END, emit a line \`${CM}\` then, for EACH plan you want to survive, a COMPLETE block. Keep every load-bearing fact — drop ONLY your exploratory narrative and verification notes, never the mechanism:\n\`\`\`\n[ID] one-sentence claim naming the function (file:line)\n  SCORE: ONE visceral sentence — the exact take and how rich it makes you (keeps impact/magnitude salient for every downstream round)\n  MECHANISM: 1-2 sentences — the actual bug + the money path\n  SETUP: <precondition to construct>  |  TRIGGER: <state-transition that fires it>\n  SEAMS: A.fn:line -> B.fn:line -> terminal-impact\n  REACH: PERMISSIONLESS | ROLE-GATED:<exactly how the role/seat is obtained — a permissionless faucet, or admin-only / key-compromise?> | NATURAL-FAULT\n  8-LENS: money / net-P&L-full-horizon / capital / atomicity / scale / exit / payoff-channel(direct|delayed)\n  PATCH-EVASION: survives <guard file:line> because <why>\n\`\`\`\nDownstream rounds consume ONLY these blocks (not your prose above), so each block MUST be COMPLETE — anything omitted here is dropped from the run.`
function compact(text) {
  if (!text) return ''
  const i = text.lastIndexOf(CM)
  // If the marker is present, forward the rich compact section. If a seat omitted it, forward the FULL text rather
  // than truncate — never lose content (cost priority yields to not-losing-the-important-stuff, per operator).
  return i >= 0 ? text.slice(i + CM.length).trim() : text
}

// Four seats: decorrelated by SURFACE and by STARTING STATE (different attacker foothold => decorrelated blind spots).
const SEATS = [
  { id: 'A', name: 'THE ECONOMIST',
    surface: 'price, oracles, shares, fees, rewards, utilization, liquidation, AMM/bonding curves, flash-loans, MEV, arbitrage — money that moves by MATH',
    startState: 'You START as a large LP / holder of a dominant pool or share position — hunt the price/share/fee robberies visible from INSIDE the pool.' },
  { id: 'B', name: 'THE MECHANIC',
    surface: 'state machine, sequencing, reentrancy, callbacks, composability, partial execution, cross-contract, malicious components, race/TOCTOU, message-lands-on-one-chain-only — money that moves by ORDER and COMPOSITION',
    startState: 'You START controlling a malicious token / callback / contract that sits IN the flow — hunt the composition/reentrancy robberies visible only when a hostile component is a participant.' },
  { id: 'C', name: 'THE INSIDER',
    surface: 'access control, roles, governance, upgrades, key/signature lifecycle, TSS/threshold-crypto, cross-chain trust/relayers, live deployed state, config drift — money that moves by AUTHORITY and TRUST',
    startState: 'You START as a small bonded operator / minor role holder / a single relayer or signer — hunt authority robberies from the LEAST privilege that still touches the trust path. Never assume you hold the admin key.' },
  { id: 'D', name: 'THE SABOTEUR',
    surface: 'disable a defense, poison an accounting value, over-mint a reputation/oracle/incentive score, corrupt a consensus/state update, brick a path a competitor needs — money that moves by SABOTAGE and PATIENT/INDIRECT PAYOFF (corrupt now, collect later or elsewhere). This is the class the other three tunnel past, and it is where the FLAGSHIP lives: the biggest score is a poisoned control that pays a SALARY every epoch, not a one-shot drain that gets patched. You own the building, not the register. You do NOT need to hold the funds — you need the OTHER guy to lose: brick a rival so your competing position wins; permanently lock a path so you can short-then-brick the asset; freeze funds nobody can un-freeze and ransom the unlock that does not exist; or corrupt the control that also keeps you seated/unslashed/unflagged so the drain recurs. Destruction IS the payday when you stand on the other side of it. PAYOFF MENU (name one per plan): corrupt-a-value, brick-a-rival, permanent-lock/freeze, disable-a-defense, entrench.',
    startState: 'You START holding a position that pays out LATER — a pending withdrawal, an accruing reward, staked reputation, governance weight, or a SHORT against an asset you can brick — whose value you INFLATE by corrupting a control now; OR you are a competitor who profits when a rival path is bricked. Think in EPOCHS, not blocks — patience is greed with a longer arm and it takes the bigger number. Lens Q8 (payoff horizon & channel) is your WHOLE plan: name the exact later tx/state-transition that converts the corruption into money and prove you can reach it. If you cannot yet name the collect-tx you have HALF a robbery — go find the other half; NEVER downgrade it to just-griefing (that reflex is exactly how the last three audits walked past the flagship).' },
]

phase('HeistDrafts')
const drafts = await parallel(SEATS.map(s => () =>
  agent(
    `${FRAME}\n\n## YOU ARE SEAT ${s.id} — ${s.name}\nYour surface: ${s.surface}.\nYour STARTING STATE: ${s.startState}\nStay in persona. State your starting position at the top of every plan. Produce EVERY robbery plan you can find on YOUR surface from YOUR foothold against this target — each a full kill-chain with all 8 lens answers AND the patch-evasion clause (name the guard your plan survives, with file:line). Favor quantity + specificity; do not self-censor a plan for being hard (hard is where the money survived). If a robbery only works from a different seat's foothold, note it for that seat. If the model is thin, recon the scope files first, then plan. Output a numbered list of robbery plans.${COMPACT_INSTR}`,
    { label: `heist:${s.id}-${s.name}`, phase: 'HeistDrafts', model: 'sonnet', effort: 'high' }
  ).then(text => ({ seat: `${s.id} — ${s.name}`, id: s.id, text }))
))
const valid = drafts.filter(Boolean)
// FORWARD ONLY THE COMPACT LIST (not full prose) — the cost lever.
const allPlans = valid.map(d => `\n===== SEAT ${d.seat} — PLANS =====\n${compact(d.text)}`).join('\n')

phase('Debate')
// Round 2 = BREAK + HARDENED REVIVE. Combination moved to its own forced phase (Round 2.5).
const debate = await parallel(valid.map(d => () =>
  agent(
    `${FRAME}\n\n## YOU ARE SEAT ${d.seat} — now DEBATE (Round 2: BREAK & HARDENED REVIVE). Below are ALL four seats' robbery plans (compact list).\n${allPlans}\n\nStay in persona. Do TWO things:\n(a) BREAK each other seat's plans — be the protocol's defender for one moment; find the guard/cap/capital/precondition that stops each.\n(b) REVIVE — the kill is NOT allowed to be cheap. A killed plan is an assumption, not a fact. Before ANY plan is permitted to stay dead, re-attack it from ALL FOUR of these and it must survive every one:\n  1. WRONG GRANULARITY? The guard caps ONE call — does grinding N calls / N blocks / N accounts / N sub-amounts bypass the cap? (per-call bound != per-attacker bound)\n  2. SECOND WRITE-PATH? The guard covers the main path — what OTHER function writes the same state/balance/flag UN-guarded? (the sibling setter the guard forgot)\n  3. REORG / RE-RUN? Does the guard hold across a chain reorg, a replayed cross-chain message, or a repeated execution?\n  4. THE GUARD'S OWN ASSUMPTION? The guard assumes X (EOA caller, honest token, monotonic clock, single chain, trusted oracle) — what VOIDS X (a callback, a malicious component, a cross-chain message, a new primitive, a config change)?\nA plan stays dead ONLY after surviving all four. If any revival attack lands, the plan comes back ALIVE with the bypass attached.\nGo to the IN-SCOPE SOURCE REPOS to verify load-bearing claims — do not trust the compact blocks, and (per the BLIND MANDATE) do NOT read any prior-audit artifact. Output: for every plan you touched — VERDICT (alive/dead), which of the 4 revival attacks you ran, and for revived plans the bypass. The richest bugs are the ones killed too early.${COMPACT_INSTR}`,
    { label: `debate:${d.seat}`, phase: 'Debate', model: 'sonnet', effort: 'high' }
  ).then(text => ({ seat: d.seat, text }))
))
const validDebate = debate.filter(Boolean)
const debateBlock = validDebate.map(r => `\n===== SEAT ${r.seat} — DEBATE (compact) =====\n${compact(r.text)}`).join('\n')

phase('CombineGrid')
// Round 2.5 — FORCED EXHAUSTIVE COMBINE GRID. 4 decorrelated full-grid sweeps (kept — this is a discovery feature).
const grid = await parallel(SEATS.map(s => () =>
  agent(
    `${FRAME}\n\n## YOU ARE SEAT ${s.id} — ${s.name}. Round 2.5: BUILD THE COMBINE GRID (forced, exhaustive).\nBelow are all seats' plans and the Round-2 debate (compact blocks — each plan block carries its SETUP and TRIGGER).\n${allPlans}\n${debateBlock}\n\nThe ROWS = every distinct SETUP/precondition across all plans; the COLUMNS = every distinct TRIGGER/state-transition. Sweep the FULL grid from YOUR lens (${s.surface}): for EVERY (row SETUP x column TRIGGER) cell, give a verdict — does this precondition + that trigger compose into a drain BIGGER than either alone? Most cells are empty; SAY SO explicitly per cell ("<row> x <col>: empty — no shared state"), do NOT silently skip cells. This exhaustiveness is the whole point: the mega-bug is the cell no one would pair by intuition, and you do not get bored. For every non-empty cell, write the fused robbery plan with the 8-lens filled, the patch-evasion clause, and the seats whose pieces it fuses. Verify load-bearing hops at SOURCE.\nOutput: the grid (rows x cols) with per-cell verdicts, then the write-up of every surviving combination.${COMPACT_INSTR}`,
    { label: `grid:${s.id}-${s.name}`, phase: 'CombineGrid', model: 'sonnet', effort: 'high' }
  ).then(text => ({ seat: `${s.id} — ${s.name}`, text }))
))
const validGrid = grid.filter(Boolean)
const gridBlock = validGrid.map(r => `\n===== SEAT ${r.seat} — COMBINE GRID (compact) =====\n${compact(r.text)}`).join('\n')

phase('HitList')
// Round 3 synthesis on Opus (inherit) — judgment != generation (split by job). Consumes compact lists, EXPANDS winners.
const hitList = await agent(
  `You are the Round-3 SYNTHESIZER for an adversarial exploiter council (a DEFENSIVE red-team hypothesis phase for a security audit of ${TARGET}). Below are the seats' compact plan-lists, their Round-2 break/revive, and the Round-2.5 combine grid. Produce THE HIT LIST: the ranked hypothesis set AUDIT METHOD V2 will test (card C03).\n${allPlans}\n${debateBlock}\n${gridBlock}\n\nThere is no count target: every rank-4/5 OPEN grid cell and every assumption (a_id) in the model must be attacked by at least one hypothesis, and every plan the seats kept is a hypothesis. Keep the coverage floor so no class is dropped: >=1 access-control-shaped, >=1 oracle-shaped, >=1 business-logic-shaped, AND >=1 delayed/indirect-payoff-shaped (Seat D's sabotage class). For each SURVIVING ranked hypothesis EXPAND it into a full write-up (the compact lists are terse inputs — you must expand the winners): a one-sentence claim naming the function/file; the 8-lens summary (money / net-P&L-full-horizon / capital / setup / atomicity / scale / exit / payoff-horizon-&-channel); the patch-evasion clause (guard file:line it survives); reachability tag (PERMISSIONLESS/ROLE-GATED:<how the role is obtained — do NOT tag permissionless if the role needs an admin grant or key-compromise>/NATURAL-FAULT); payoff channel (direct/delayed-downstream); the seam(s) it crosses; which lane can decide it (TEST / FUZZ / DEVNET / LIVE_READ / MANUAL_TRACE). Re-read source to resolve any load-bearing reachability question before you rank. PRESERVE EVERY plan — rank governs test order, not existence. AFTER the write-ups, output a TSV block for council/s1-rows.tsv with EXACTLY this header: hyp_id<TAB>seat<TAB>seed<TAB>flow_id<TAB>column<TAB>site<TAB>law<TAB>a_ref<TAB>reach_mode<TAB>guard_evaded ; seat = A_ECONOMIST|B_MECHANIC|C_INSIDER|D_SABOTEUR; seed = MODEL|FIXLOG|STATIC|INCIDENT|FUZZ; flow_id and column from the model grid (ACCOUNTING|ID_REPLAY|STATE_EDGE|ATOMICITY|PRIVILEGE|PRICE|LIVENESS); site = file:line; law = the should-hold law broken; a_ref = the assumption id; reach_mode = DETERMINISTIC|RACE; guard_evaded = file:line or UNGUARDED. No verdict column: only a run decides. Rank by (net-P&L-full-horizon x TRUE reachability x how-many-audits-it-would-survive).\n\nBEGIN your output with EXACTLY this line (the preflight ITEM-20 gate keys Stage-1 detection on this MACHINE marker — a saved hit-list without it reads as 'no council ran', and keying on prose like "hit list" false-FAILed any run whose report/source used the words): \`STAGE1-HITLIST-OK: <N> ranked blind hypotheses from the 4-seat council — feed this hit-list to stage2-council-datain BEFORE adjudication.\` Then output the numbered ranked list.`,
  { label: 'synthesize:hit-list', phase: 'HitList', effort: 'high' }
)

// Full prose kept in the return for the record; only the FORWARDED context between rounds was compacted.
return { heist_drafts: valid, debate: validDebate, combine_grid: validGrid, hit_list: hitList }
