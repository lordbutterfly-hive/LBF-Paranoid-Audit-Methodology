export const meta = {
  name: 'v2-council-stage2',
  description: 'EXPLOITER COUNCIL — STAGE 2 (DATA-IN), the missing half of the two-stage council. AFTER the blind Stage-1 hit-list exists AND Phase-1/2 produced the invariant-miner counterexamples + fix-fingerprint siblings + Seam Map (+ prior-art for re-audits), re-invoke the SAME 4 seats to RE-ATTACK each blind plan ENRICHED with that data: cross-reference the miner counterexamples, graft fix-fingerprint siblings onto each plan, trace each plan along the Seam Map to terminal impact, and dedup against prior-art. Opus synthesizes the enriched hit-list that feeds fix-fingerprint sibling-grep + Phase-2.5 seam-escalation + the chain-composer. INVARIANT: scope/OOS is NEVER an input here (gate-only, Phase-4). Run this AFTER Stage-1 + miner + fix-fingerprint — under-fed if run before them.',
  phases: [ { title: 'DataInReattack' }, { title: 'EnrichedSynthesis' } ],
}

const A = (typeof args === 'string') ? (()=>{try{return JSON.parse(args)}catch{return {}}})() : (args || {})
const TARGET = A.target || '<TARGET NOT PASSED>'
const HITLIST = A.stage1_hitlist || '(no Stage-1 hit-list passed — Stage 2 has nothing to re-attack; run Stage 1 first)'
const MINER = A.miner_counterexamples || '(no miner counterexamples passed)'
const FINGERPRINT = A.fix_fingerprint || '(no fix-fingerprint siblings passed)'
const SEAMS = A.seam_map || '(no seam map passed)'
const PRIOR = A.prior_art || '(new audit — no prior-audit findings; internal pipeline data only)'
const SRC = A.source_repos || 'the in-scope source repositories'
const FORBID = A.forbidden_paths || 'any prior-audit output NOT explicitly passed as prior_art'
log(`stage2-council-datain: hitlist ${A.stage1_hitlist?'PASSED':'MISSING'} · miner ${A.miner_counterexamples?'in':'—'} · fingerprint ${A.fix_fingerprint?'in':'—'} · seams ${A.seam_map?'in':'—'} · prior-art ${A.prior_art?'in':'—'}`)

const FRAME = `
COST: batch independent reads and greps into one tool call (parallel calls or one combined command); every call re-reads your whole context. Batch the reading, never the thinking: every plan still gets all 8 lenses.
## FRAME — EXPLOITER COUNCIL, STAGE 2 (DATA-IN). Target: ${TARGET}.
The BLIND Stage-1 hit-list already exists (below). Your job now is NOT to generate from scratch — it is to RE-ATTACK each existing blind plan with the pipeline data poured in. Because the blind hit-list already exists, this data can only AMPLIFY, CHAIN, and DEDUP — it can no longer steer or suppress the hunt. Stay in your seat persona.

## THE FOUR DATA STREAMS — apply ALL FOUR to EVERY plan you touch (read each file, then work at real file:line in the SOURCE at ${SRC}):
1. **RUN RESULTS (runs/VERDICTS.tsv and run logs: what HOLDS, what is VIOLATED, what stayed UNDECIDED)** (read: ${MINER}) — for each blind plan, does a mined law / near-miss counterexample PROVE, tighten, or extend it? A plan that a miner counterexample confirms jumps in confidence; a near-miss the seats missed is a NEW plan.
2. **PRIOR-FIX RESIDUALS + SHAPE-SWEEP HITS + CATALOG CANDIDATES + COMMIT-WALK YES rows (priorfix.tsv, sweeps-triage.tsv, backstop.tsv, commitwalk/rows.tsv)** (read: ${FINGERPRINT}) — graft each fingerprinted pattern onto the plans: does the same root pattern (a non-saturating sub, a missing sender-check, a stale-read, an un-gated sibling) recur at another site that a plan can now reach? Extend the plan to the sibling.
3. **SEAM MAP** (read: ${SEAMS}) — trace each plan ALONG the seams to its TERMINAL impact across components (compA.fn:line -> compB.fn:line -> terminal state). A plan that looked local but ESCALATES across a seam is re-rated UP; a locally-killed plan REVIVED if the seam escalates it (the Saboteur/Q8 delayed-payoff lens especially: a corrupted value that crosses a seam and pays out at a LATER tx).
4. **PRIOR-ART** (read: ${PRIOR}) — dedup each plan by MECHANISM against prior findings; mark KNOWN-DUP / PARTIAL / NET-NEW. (Re-audit only; a new audit has none — that's fine.)

## INVARIANT — SCOPE IS NOT HERE. Do not read or apply any scope/OOS/impact-map doc. Payability is the Phase-4 gate's call, not yours. Producing the strongest enriched plan is your job; the gate cuts it.

## THE STAGE-1 BLIND HIT-LIST (re-attack these — every plan, survivors AND any the synthesizer ranked low):
${HITLIST}

## BLIND TO NOTHING NOW except un-passed prior-audit output: FORBIDDEN = ${FORBID}. Read the 4 data-stream files above + the SOURCE. Verify every enriched hop at real file:line. State one line at the top: \`STAGE2-OK: re-attacked with miner+fingerprint+seams${A.prior_art?'+prior-art':''}, no un-passed prior-audit file.\`
`

const CM = '=== COMPACT ENRICHED PLAN LIST ==='
const COMPACT = `\n\nEND with \`${CM}\` then a COMPLETE block per plan you enriched or added: [ID] claim+fn(file:line) / ENRICHED-BY(which of the 4 streams changed it + how) / MECHANISM / SEAM-TERMINAL-IMPACT(compA.fn:line->compB->terminal, or 'local — dead-ends at <guard> file:line') / DEDUP(NET-NEW|PARTIAL|KNOWN-DUP:<prior>) / 8-LENS / REACH(permissionless|role-gated:<how>|natural-fault) / PATCH-EVASION.`
function compact(t){ if(!t) return ''; const i=t.lastIndexOf(CM); return i>=0? t.slice(i+CM.length).trim() : t }

// The SAME 4 seats as Stage-1 (decorrelated by surface + starting state) — now re-attacking WITH data.
const SEATS = [
  { id:'A', name:'THE ECONOMIST', surface:'price/oracles/shares/fees/rewards/utilization/liquidation/AMM/flash-loans/MEV — money by MATH', start:'a large LP / dominant share holder' },
  { id:'B', name:'THE MECHANIC', surface:'state-machine/sequencing/reentrancy/callbacks/composability/partial-execution/malicious-components/TOCTOU — money by ORDER & COMPOSITION', start:'controlling a malicious token / callback / contract in the flow' },
  { id:'C', name:'THE INSIDER', surface:'access-control/roles/governance/upgrades/key & signature lifecycle/cross-chain trust/config drift — money by AUTHORITY', start:'a small bonded operator / minor role holder / single signer (never assume admin)' },
  { id:'D', name:'THE SABOTEUR', surface:'disable-a-defense/poison-an-accounting-value/over-mint-a-score/corrupt-a-state-update/brick-a-rival — money by SABOTAGE & PATIENT/INDIRECT PAYOFF (corrupt now, collect later)', start:'a position that pays out LATER — pending withdrawal / accruing reward / staked weight — inflated by corrupting a control now' },
]

phase('DataInReattack')
const reattack = await parallel(SEATS.map(s => () =>
  agent(`${FRAME}\n\n## YOU ARE SEAT ${s.id} — ${s.name}\nSurface: ${s.surface}. Starting state: ${s.start}.\nRe-attack EVERY Stage-1 plan on/adjacent to your surface WITH the 4 data streams. For each: apply the miner counterexample, graft fix-fingerprint siblings, trace the seam to terminal impact, dedup vs prior-art. REVIVE any locally-killed plan the seam escalates. Add NEW plans the data reveals (a miner near-miss, a fingerprinted sibling). Verify every hop at SOURCE.${COMPACT}`,
    { label:`s2:${s.id}-${s.name}`, phase:'DataInReattack', model:'sonnet', effort:'high' })
    .then(t=>({seat:`${s.id} — ${s.name}`, text:t})).catch(()=>({seat:s.id, text:`${s.id} | ERROR`}))
))
const valid = reattack.filter(Boolean)
const block = valid.map(d=>`\n===== SEAT ${d.seat} — ENRICHED =====\n${compact(d.text)}`).join('\n')

phase('EnrichedSynthesis')
const out = await agent(
  `You are the STAGE-2 SYNTHESIZER (Opus) for the exploiter council data-in pass — audit of ${TARGET}. The 4 seats re-attacked the blind hit-list with the miner counterexamples + fix-fingerprint siblings + seam map${A.prior_art?' + prior-art':''}. Below are their enriched plan lists.\n${block}\n\nProduce the ENRICHED HIT LIST that feeds Phase-2.5 seam-escalation + fix-fingerprint sibling-grep + the chain-composer. For EACH plan: the claim+fn:line; which data stream(s) amplified it; the SEAM-TERMINAL-IMPACT trace (or 'local — dead-ends at <guard>'); the DEDUP verdict (NET-NEW/PARTIAL/KNOWN-DUP); 8-lens; reachability (permissionless / role-gated:<how> / natural-fault); patch-evasion; which lane can decide it (TEST / FUZZ / DEVNET / LIVE_READ). PRESERVE EVERY plan (rank = test order, not existence). AFTER the write-ups, output a TSV block for council/s2-rows.tsv with EXACTLY this header: s2_id<TAB>addresses<TAB>action<TAB>plan<TAB>site<TAB>dispatch_ref ; one row per input item (every Stage-1 hyp_id, every PARTIAL/RESIDUAL pa_id, every CANDIDATE child, every YES/UNSURE walk commit, every DISPATCH sweep hit, every VIOLATED/UNSEARCHED run); action = CARRY|NEW|MERGE:<s2_id>|KILL_RAN:<run_id> (a kill needs a HOLDS run id); plan = one line; dispatch_ref = '-' (the operator fills it after dispatching). Re-rate severity by terminal-impact-across-seams, not local shape. Flag any plan a miner counterexample now PROVES (highest confidence) and any NET-NEW plan the data surfaced that Stage-1 missed. Rank by (net-P&L-full-horizon × TRUE reachability × novelty). Do NOT apply scope — that is the Phase-4 gate.\n\nBEGIN your output with EXACTLY this provenance line (it is the provenance line saved with council/s2-workflow-run.txt — a run without it reads as blind-only): \`STAGE2-DATAIN-OK: re-attacked the Stage-1 hit-list with miner+fix-fingerprint+seams${A.prior_art?'+prior-art':''} — <count> plans enriched, <count> net-new from the data.\` If a data stream was NOT actually passed to you (its arg said MISSING/none), you MUST instead write \`STAGE2-DATAIN-INCOMPLETE: missing <streams> — this is an under-fed run, re-run after the pipeline produces them\` so the gate fails it honestly. Then output the numbered ranked enriched list.`,
  { label:'synthesize:stage2-enriched-hitlist', phase:'EnrichedSynthesis', effort:'high' }
)
return { enriched_hit_list: out, seat_count: valid.length }
