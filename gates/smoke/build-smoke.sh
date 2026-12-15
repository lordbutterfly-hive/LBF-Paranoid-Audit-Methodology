#!/usr/bin/env bash
# Builds a tiny Go target (one real bug, one prior fix) and an HONEST V2 run that must pass C00..C13.
# run-smoke.sh then copies it and plants one skip at a time; each plant must make its card FAIL.
# Usage: build-smoke.sh <empty work dir>
set -euo pipefail
GD="$(cd "$(dirname "$0")/.." && pwd)"; GATE="$GD/v2gate.sh"
W="${1:?work dir}"; rm -rf "$W"; mkdir -p "$W"; W="$(cd "$W" && pwd)"
WALKSW="${SMOKE_WALK:-YES}"   # NO = the default audit path (competitor walk off)
export V2REF="$W/ref"; R="$W/repo"; RD="$W/run"; CP="$W/comp"
gate(){ "$GATE" "$RD" "$@" > "$W/last-gate.txt" 2>&1 || { cat "$W/last-gate.txt" >&2; echo "BUILD STOPPED at: $*" >&2; exit 1; }; }
T=$'\t'

# ---------- target repo ----------
mkdir -p "$R/ledger"; cd "$R"; git init -q; git config user.email smoke@v2.local; git config user.name smoke
printf 'module example.com/minibank\n\ngo 1.22\n' > go.mod
cat > ledger/ledger.go <<'EOF'
package ledger

import (
	"errors"
	"os"
)

// Ledger keeps balances, a share pool and pending payouts.
type Ledger struct {
	Bal       map[string]int64
	Processed map[string]bool
	Pool      int64
	Shares    map[string]int64
	TotalSh   int64
	Reqs      map[string]*Req
	Relayer   string
}

func New() *Ledger {
	return &Ledger{Bal: map[string]int64{}, Processed: map[string]bool{}, Shares: map[string]int64{}, Reqs: map[string]*Req{}, Relayer: os.Getenv("MINIBANK_RELAYER")}
}

func (l *Ledger) save() error { return nil }

func mustNonNeg(x int64) {
	if x < 0 {
		panic("negative balance should never happen")
	}
}

// Deposit credits amt to who.
func (l *Ledger) Deposit(who string, amt int64) error {
	if amt <= 0 {
		return errors.New("amount")
	}
	l.Bal[who] += amt
	_ = l.save()
	return nil
}

// Transfer moves amt from -> to. Only the owner of from may move it.
func (l *Ledger) Transfer(caller, from, to string, amt int64) error {
	if amt <= 0 {
		return errors.New("amount")
	}
	if l.Bal[from] < amt {
		return errors.New("funds")
	}
	l.Bal[from] -= amt
	l.Bal[to] += amt
	mustNonNeg(l.Bal[from])
	return nil
}

// Withdraw pays out once per id.
func (l *Ledger) Withdraw(who, id string, amt int64) error {
	if l.Processed[id] {
		return errors.New("replay")
	}
	if l.Bal[who] < amt {
		return errors.New("funds")
	}
	l.Bal[who] -= amt
	l.Processed[id] = true
	return nil
}

// Join adds amt to the pool and mints shares.
func (l *Ledger) Join(who string, amt int64) error {
	if amt <= 0 || l.Bal[who] < amt {
		return errors.New("amount")
	}
	sh := amt
	if l.TotalSh > 0 {
		sh = amt * l.TotalSh / l.Pool
	}
	l.Bal[who] -= amt
	l.Pool += amt
	l.Shares[who] += sh
	l.TotalSh += sh
	return nil
}

// ShareValue is what who's shares are worth.
func (l *Ledger) ShareValue(who string) int64 {
	if l.TotalSh == 0 {
		return 0
	}
	return l.Shares[who] * l.Pool / l.TotalSh
}

// Balance is who's free balance.
func (l *Ledger) Balance(who string) int64 { return l.Bal[who] }

// Req is a pending payout to an external chain.
type Req struct {
	Who    string
	Amt    int64
	Status string
}

// Request escrows amt for an external payout; the relayer settles it later.
func (l *Ledger) Request(who, id string, amt int64) error {
	if amt <= 0 || l.Bal[who] < amt || l.Reqs[id] != nil {
		return errors.New("request")
	}
	l.Bal[who] -= amt
	l.Reqs[id] = &Req{Who: who, Amt: amt, Status: "pending"}
	return nil
}

// Settle marks a payout sent. Only the relayer may call it.
func (l *Ledger) Settle(caller, id string) error {
	r := l.Reqs[id]
	if r == nil || r.Status != "pending" || caller != l.Relayer {
		return errors.New("settle")
	}
	r.Status = "sent"
	return nil
}
EOF
cat > ledger/handler.go <<'EOF'
package ledger

// Handle routes one op. caller is the signer (assumed verified upstream).
func Handle(l *Ledger, op, caller string, args []string, amt int64) error {
	switch op {
	case "bank.deposit":
		return l.Deposit(caller, amt)
	case "bank.transfer":
		return l.Transfer(caller, args[0], args[1], amt)
	case "bank.withdraw":
		return l.Withdraw(caller, args[0], amt)
	case "bank.join":
		return l.Join(caller, amt)
	case "bank.request":
		return l.Request(caller, args[0], amt)
	case "bank.settle":
		return l.Settle(caller, args[0])
	}
	return nil
}
EOF
cp ledger/ledger.go /tmp/.v2smoke.ledger.go.$$
awk '/if l.Processed\[id\] \{/{skip=3} skip>0{skip--; next} {print}' /tmp/.v2smoke.ledger.go.$$ > ledger/ledger.go
git add -A; git commit -qm "initial bank"; C1="$(git rev-parse HEAD)"
cp /tmp/.v2smoke.ledger.go.$$ ledger/ledger.go; rm -f /tmp/.v2smoke.ledger.go.$$
git -c user.name=dev2 -c user.email=dev2@v2.local commit -qam "fix: withdraw replay (pay once per id)"; C2="$(git rev-parse HEAD)"
lno(){ grep -n -F -- "$2" "$R/$1" | head -1 | cut -d: -f1; }   # line of the first match
L="ledger/ledger.go"; H="ledger/handler.go"
c(){ echo "$1:$(lno "$1" "$2")"; }

# ---------- competitor repo ----------
mkdir -p "$CP"; cd "$CP"; git init -q; git config user.email smoke@v2.local; git config user.name smoke
echo a > a.txt; git add -A; git commit -qm "docs: readme"; echo b >> a.txt; git commit -qam "fix replay of withdraw id across restarts"; CPH="$(git rev-parse HEAD)"
WALKC="$(git log --format=%H -1)"

# ---------- reference (V2REF) ----------
mkdir -p "$V2REF/class-patterns"
printf 'class\tparents\tlang\nsmoke\tS1 S2.1\tgo\n' > "$V2REF/catalog-routing.tsv"
printf 'class\tcompetitors\nsmoke\tcomp\n' > "$V2REF/competitors-required.tsv"
printf 'class\ttools\nsmoke\tstaticcheck gosec\n' > "$V2REF/static-required.tsv"
printf 'child\tparent\ttitle\nS1.1\tS1\tsmoke child\nS2.1\tS2\tnot routed\n' > "$V2REF/catalog-children.tsv"
CAN="$(cd "$R" && git grep -n -F 'l.Processed[id] = true' "$C1" -- ledger | sed "s|^$C1:||" | cut -d: -f1,2)"
printf 'class\tsweep_id\tregex\tpathspec\nsmoke\tSW1\tProcessed\\[[a-z]+\\] = true\tledger\n' > "$V2REF/sweeps-required.tsv"
printf 'class\tsweep_id\tcanary_repo\tcanary_commit\tcanary_site\nsmoke\tSW1\t.\t%s\t%s\n' "$C1" "$CAN" > "$W/canaries.tsv"
printf 'class\tchild\twhen\nsmoke\tS2.1\tALWAYS\n' > "$V2REF/method-run-required.tsv"
printf '%s\n' '# DFU (smoke)' '| Guard | Assumption | Negate | Check |' '|---|---|---|---|' '| Reentrancy guard | all paths guarded | a path re-enters | every external call |' '| Replay mark | an id pays once | an id pays twice | every id consumer |' > "$V2REF/DEFENSIVE-FEATURE-UNION.md"
printf '%s\n' "set${T}regex${T}note" "WRITE${T}l\\.(Bal|Shares)\\[[a-z]+\\] *(\\+|-)?= ${T}balance writes" "WRITE${T}l\\.(Pool|TotalSh) *(\\+|-)?= ${T}pool writes" \
  "WRITE${T}l\\.Processed\\[[a-z]+\\] = ${T}processed mark" "WRITE${T}l\\.Reqs\\[[a-z]+\\] = ${T}escrow record" "WRITE${T}\\.Status = \"${T}status write" "ENTRY${T}case \"bank\\.${T}ops" "ID${T}l\\.Processed\\[${T}replay set" "ID${T}l\\.Reqs\\[${T}payout id" > "$V2REF/class-patterns/smoke.tsv"

# ---------- external mechanisms (ingest.sh pulls a local report repo; raw text stays in the cache) ----------
export INGEST_CACHE="$W/cache"; RP="$W/reports"; mkdir -p "$RP/reports/FirmA" "$RP/reports/FirmB"; cd "$RP"; git init -q; git config user.email smoke@v2.local; git config user.name smoke
printf '%s\n' '# Findings' '## High Risk' '### [H-01] Vault credits the requested amount' 'The vault adds the amount argument to the user balance after transferFrom. A token that takes a fee on transfer delivers less, so the vault owes more than it holds and the last withdrawer cannot exit.' '## Low Risk' '### [L-01] Missing event on deposit' 'Deposits emit no event.' > reports/FirmA/2025-01-01-Vault.md
cp reports/FirmA/2025-01-01-Vault.md reports/FirmB/2025-01-09-Vault-copy.md
printf '%s\n' '# Findings' '## Medium Risk' '### [M-02] First depositor inflates the share price' 'An attacker mints one share, donates assets directly, and the next depositor gets zero shares because of rounding down in the share calculation.' > reports/FirmA/2025-02-01-Pool.md
RB='The report claims a relayer can resend a message to the receiving chain but gives no code path, no transaction and no proof of concept for it.'
printf '%s\n' '# Findings' '## High Risk' '### [H-03] Relayer may replay a message' "$RB" '### [H-04] Relayer may replay a message' "$RB" > reports/FirmB/2025-03-01-Bridge.md
mkdir -p reports/FirmC; printf '%s\n' '# Findings' '## High Risk' '### [H-01] Relayer may replay a message' "$RB" > reports/FirmC/2025-03-05-Bridge-v2.md
git add -A; git commit -qm reports; RPH="$(git rev-parse HEAD)"
V2REF="$V2REF" INGEST_IMPACT=HIGH,MEDIUM bash "$GD/ingest.sh" pull git fix "$RP" "$RPH" reports > "$W/ingest-pull.txt"
grep -qx 'new=6 dup_text=1 dup_near=1' "$W/ingest-pull.txt" || { echo "ingest pull: $(cat "$W/ingest-pull.txt")" >&2; exit 1; }
mkdir -p "$V2REF/mechanisms/repro"; echo 'token mock that keeps 1% per transfer; deposit 100, vault balance 99, credited 100: FAIL' > "$V2REF/mechanisms/repro/MECH.1.md"
# automatic: the copy (same text) and the re-report in another firm's file (near); never two findings of one report
awk -F'\t' '{print $1" "$3}' "$V2REF/mechanisms/SOURCES.tsv" | tr '\n' '|' | grep -qF 'git:fix:reports/FirmB/2025-01-09-Vault-copy.md#h-01-vault-credits-the-requested-amount DUP_SOURCE:git:fix:reports/FirmA/2025-01-01-Vault.md#h-01-vault-credits-the-requested-amount|git:fix:reports/FirmC/2025-03-05-Bridge-v2.md#h-01-relayer-may-replay-a-message DUP_SOURCE:git:fix:reports/FirmB/2025-03-01-Bridge.md#h-0' || { echo 'ingest: auto dedup rows wrong' >&2; cat "$V2REF/mechanisms/SOURCES.tsv" >&2; exit 1; }
[ "$(V2REF="$V2REF" bash "$GD/ingest.sh" pending | wc -l)" = 4 ] || { echo 'ingest: want 4 pending (low finding filtered, two findings of one report kept apart)' >&2; exit 1; }
grep -rqF 'cannot ex' "$V2REF/mechanisms" && { echo 'ingest: raw report text inside the reference' >&2; exit 1; }
F=git:fix:reports; { printf '%s/FirmA/2025-01-01-Vault.md#h-01-vault-credits-the-requested-amount\tLINK_ONLY\tMECH.1\n' $F; printf '%s/FirmA/2025-02-01-Pool.md#m-02-first-depositor-inflates-the-share-price\tLINK_ONLY\tMECH.2\n' $F; printf '%s/FirmB/2025-03-01-Bridge.md#h-03-relayer-may-replay-a-message\tLINK_ONLY\tMECH.3\n' $F; printf '%s/FirmB/2025-03-01-Bridge.md#h-04-relayer-may-replay-a-message\tLINK_ONLY\tMECH.3\n' $F; } >> "$V2REF/mechanisms/SOURCES.tsv"
{ printf 'MECH.1\tVERIFIED\tsmoke;always\tcredit uses the amount asked for, not the amount received\ta token or rail can deliver less than requested\tdeposit path books the argument instead of a before/after balance delta\tinbound transfers always deliver the full amount\tbalance credit equals the call argument right after an inbound transfer call\tbalanceOf[(]\tany vault, bridge or pool that receives assets through a third-party transfer: fee tokens, rebasing tokens, bridges that charge on arrival\tmock asset that keeps a cut; deposit; compare credited to held\tCRITICAL when the shortfall is socialized onto the last withdrawers\tREPRO:repro/MECH.1.md\t-\t-\n'
  printf 'MECH.2\tCREDIBLE\tsmoke\tshare price set by holdings that anyone can inflate before the second deposit\tempty or near-empty pool, rounding toward the pool\ta tiny first stake plus a direct donation makes later stakes round to zero\tthe first stake is made at a fair price\tshares computed as amount times supply over holdings with no virtual offset\t-\tany share-based pool, vault or staking contract that mints units against a balance it reads\tseed one unit, donate, then stake as the victim and read the units received\tHIGH when deposits are open to anyone and the pool can be emptied\t-\t-\t-\n'
  printf 'MECH.3\tUNVERIFIED\tsmoke\tmessage relay accepted again by the receiving side\ta relayer that can resend\tthe receiver keeps no record of processed messages\tevery message arrives exactly once\ta receive handler without a processed-id record\t-\tbridges and cross-chain messengers, any system acting on messages it did not mint\tsend one message twice through the receive entry\tCRITICAL when a message releases funds\t-\t-\t-\n'; } >> "$V2REF/mechanisms/MECHANISMS.tsv"
V2REF="$V2REF" bash "$GD/ingest.sh" check > "$W/ingest-check.txt" || { cat "$W/ingest-check.txt" >&2; exit 1; }

# ---------- bug file ----------
BF="$W/bugs.md"; printf '%s\n' '| # | bug | worst case | likelihood | proof |' '|---|---|---|---|---|' \
  '| 1 | A | x | y | proven real-wasm |' '| 2 | B | x | y | proven on devnet |' '| 3 | C | x | y | UNPROVEN claim |' '| 4 | D | x | y | proven live |' '| 5 | E | x | y | proven test |' > "$BF"

# ---------- C00 ----------
mkdir -p "$RD"; cd "$RD"
cat > RUN.env <<EOF
RUN_ID=SMOKE-1
TARGET_REPO=$R
TARGET_COMMIT=$C2
PRIOR_AUDIT_COMMIT=$C1
UPSTREAM_COMMIT=$C1
MAINNET_COMMIT=$C2
SATURATION=WORKED
AUDIT_MODE=INTERNAL
COUNCIL_AGENTS=NO
LANG=go
MODULE_PATH=example.com/minibank
BUG_FILE=$BF
TARGET_CLASS=smoke
STATIC_TOOLS=staticcheck gosec
COMMIT_WALK=$WALKSW
COMPETITORS=$([ "$WALKSW" = YES ] && echo "comp:$CP@$CPH")
WALK_BASE=$([ "$WALKSW" = YES ] && echo comp:ROOT)
WALK_GREP=$([ "$WALKSW" = YES ] && cat "$GD/walk-grep.txt")
RAW_BALANCE_FUNCS=Balance
CANARY_ROOT=$W
CHAIN_K=4
EOF
printf '.\n:!*_test.go\n' > scope.txt
printf 'gate\tkey\treason\towner_ok\n' > escapes.tsv; [ "$WALKSW" = YES ] && printf 'WALK_ON\trun\tsmoke fixture tests the walk gates\tOWNER-OK 2026-12-09 smoke fixture\n' >> escapes.tsv
gate C00 >/dev/null

# ---------- C01 ----------
{ cat "$GD/patterns/go.tsv"; tail -n +2 "$V2REF/class-patterns/smoke.tsv"; } > patterns.tsv
DH1="$(printf 'smoke-node %s' "$C2" | sha256sum | cut -c1-64)"
gate prov node-deployed "printf 'instance\tsha256\nn1\t$DH1\nn2\t$DH1\n'"
gate prov node-rebuilt "printf 'sha256\n$DH1\n' # rebuild of $C2"
printf 'artifact\tdeployed\trebuilt\nnode\tprov/node-deployed.tsv\tprov/node-rebuilt.tsv\n' > provenance.tsv
printf 'locus\tquery\thits\nORG_REPOS\torg repos named *audit* or *security*\t0\nBOUNTY_PAGE\tprogram page past reports\t0\nAUDITOR_INDEX\tsolodit search minibank\t0\nWEB\tminibank exploit\t0\n' > prior-art-search.tsv
gate compute >/dev/null; gate static >/dev/null
printf 'hit\tdisposition\n' > static-triage.tsv
# triage every hit the gate requires: swallow -> DISPATCH, tool hits -> reviewed
"$GATE" "$RD" hits | while IFS= read -r h; do case "$h" in swallow:*) echo "$h${T}DISPATCH";; *) echo "$h${T}NOT_VALUE_PATH:smoke fixture tool note, no value effect";; esac; done >> static-triage.tsv
printf 'pa_id\tsource\tref\tsite\tstatus\tfix_commit\nPA1\tBUGFILE\trow:1\t%s\tFIXED\t%s\n' "$(c $L 'if l.Processed[id] {')" "$C2" > prior-art.tsv
gate C01 >/dev/null

# ---------- C02 ----------
mkdir -p model
printf 'comp\tpathspec\trole\nhandler\tledger/handler.go\troutes signed ops to the core\ncore\tledger/ledger.go\tbalances, share pool, pending payouts; KEYS:relayer hot key\nmeta\tgo.mod\tmodule file\n' > model/components.tsv
DEPW="$(c $L 'l.Bal[who] += amt')"; X1="$(c $L 'l.Bal[from] -= amt')"; X2="$(c $L 'l.Bal[to] += amt')"
WD1="$(grep -n -F 'l.Bal[who] -= amt' $R/$L | sed -n 1p | cut -d: -f1)"; WD1="$L:$WD1"; WDP="$(c $L 'l.Processed[id] = true')"
J1="$(grep -n -F 'l.Bal[who] -= amt' $R/$L | sed -n 2p | cut -d: -f1)"; J1="$L:$J1"; J2="$(c $L 'l.Pool += amt')"; J3="$(c $L 'l.Shares[who] += sh')"; J4="$(c $L 'l.TotalSh += sh')"
E_DEP="$(c $H 'case "bank.deposit"')"; E_X="$(c $H 'case "bank.transfer"')"; E_W="$(c $H 'case "bank.withdraw"')"; E_J="$(c $H 'case "bank.join"')"
R1="$(grep -n -F 'l.Bal[who] -= amt' $R/$L | sed -n 3p | cut -d: -f1)"; R1="$L:$R1"; RW="$(c $L 'l.Reqs[id] = &Req')"; DG="$(c $L 'if amt <= 0 {')"; GT="$(c $L 'if l.Bal[from] < amt {')"; GW="$(c $L 'if l.Processed[id] {')"; WG="$(c $L 'if l.Bal[who] < amt {')"; JG="$(c $L 'if amt <= 0 || l.Bal[who] < amt {')"; RG="$(c $L 'if amt <= 0 || l.Bal[who] < amt || l.Reqs[id] != nil {')"
SW="$(c $L 'r.Status = "sent"')"; SG="$(c $L 'if r == nil || r.Status != "pending" || caller != l.Relayer {')"; SR="$(c $L 'r := l.Reqs[id]')"; ENV="$(c $L 'os.Getenv(')"
E_REQ="$(c $H 'case "bank.request"')"; E_SET="$(c $H 'case "bank.settle"')"
BAL="$(c $L 'func (l *Ledger) Balance')"; SV="$(c $L 'return l.Shares[who] * l.Pool / l.TotalSh')"
cat > model/flows.tsv <<EOF
flow_id	entry	sinks	value_kind	pooled	value_read	external_ref	rank	guards
DEP	$E_DEP	$DEPW	GROUP	N	$BAL	thorchain handler_deposit: credit only after amount check	2	$DG
XFER	$E_X	$X1;$X2	GROUP	N	$BAL	btc bridge: spend needs the owner signature	5	$GT
WD	$E_W	$WD1;$WDP	LINEAR	N	$BAL	chainflip: each egress id paid once	4	$GW;$WG
JOIN	$E_J	$J1;$J2;$J3;$J4	BAND	Y	$SV	thorchain pool units: share = units * depth / total	3	$JG
REQ	$E_REQ	$R1;$RW	OWNED	N	$BAL	thorchain outbound queue: unsent outbound is refunded	3	$RG
SET	$E_SET	$SW	OWNED	N	$BAL	chainflip egress: only the broadcaster marks success	3	$SG
EOF
{ printf 'flow_id\tcolumn\tstatus\tpredicate\toracle_a\toracle_b\tna_reason\n'
  for f in DEP XFER WD JOIN REQ SET; do
    printf '%s\tACCOUNTING\tOPEN\tsum of balances conserved except the flow amount\tsum(Bal) after\tsum(Bal) before +/- amt\t-\n' $f
    printf '%s\tATOMICITY\tOPEN\ta failed op changes nothing\tstate after a failing call\tstate before\t-\n' $f
    case $f in WD|REQ|SET) printf '%s\tID_REPLAY\tOPEN\tan id is consumed once\tsecond op with the same id errors\t-\t-\n' $f;; *) printf '%s\tID_REPLAY\tNA\t-\t-\t-\tNO_ID_CONSUMED\n' $f;; esac
    case $f in REQ|SET) printf '%s\tSTATE_EDGE\tOPEN\tstatus only moves NEW>pending>sent\tstatus after every op\t-\t-\n' $f
      printf '%s\tLIVENESS\tOPEN\ta pending payout always ends sent or refunded\tstatus after relayer silence\t-\t-\n' $f;;
      *) printf '%s\tSTATE_EDGE\tNA\t-\t-\t-\tNO_STATUS_FIELD\n%s\tLIVENESS\tNA\t-\t-\t-\tNO_PENDING_STATE\n' $f $f;; esac
    if [ $f = XFER ] || [ $f = WD ] || [ $f = SET ]; then printf '%s\tPRIVILEGE\tOPEN\tonly the owner moves their funds\tvictim balance\t-\t-\n' $f; else printf '%s\tPRIVILEGE\tNA\t-\t-\t-\tNO_PRIVILEGED_STEP\n' $f; fi
    if [ $f = JOIN ]; then printf '%s\tPRICE\tOPEN\tshare value never exceeds pool\tsum(ShareValue)\tPool\t-\n' $f; else printf '%s\tPRICE\tNA\t-\t-\t-\tNO_PRICE_INPUT\n' $f; fi
  done; } > model/grid.tsv
printf 'logical_id\tsites\tflow_ids\nwithdraw-id\t%s;%s\tWD\npayout-id\t%s;%s;%s\tREQ;SET\n' "$(c $L 'if l.Processed[id] {')" "$WDP" "$RG" "$RW" "$SR" > model/ids.tsv
printf 'promise_id\tsource\tkind\tpredicate\tflow_id\nP1\t%s\tCODE_IMPLIED\tno balance ever goes negative\tXFER\nP2\t%s\tCOMMENT\tonly the owner of from may move it\tXFER\nP3\t%s\tINTENT\tmoves amt from the signer to the named account; only the signer may call it for their own balance\tXFER\nP4\t%s\tINTENT\tpays the signer amt once per id from their own balance; anyone may call it for themselves\tWD\n' "$(c $L 'panic("negative')" "$(c $L '// Transfer moves')" "$E_X" "$E_W" > model/promises.tsv
{ printf 'a_id\tkind\tsource\tassumption\tviolator\tnegation\tcell\tattack\n'
  printf 'A1\tTRUST\tSE1\tthe handler passes the signer and the core checks it owns from\tUSER\tTransfer(caller!=from) moves the victim balance\tXFER/PRIVILEGE\tINJECT\n'
  printf 'A2\tORDER\tcore\teach withdraw id pays once\tRELAYER\tWithdraw(id) twice pays twice\tWD/ID_REPLAY\tREPLAY\n'
  printf 'A3\tCONFIG\tD1\tenv MINIBANK_RELAYER names the real relayer\tNODE_OPERATOR\ta wrong or empty env lets the wrong party settle\tSET/PRIVILEGE\tMISCONFIG\n'
  printf 'A4\tTIMING\tcore\tthe relayer always settles a pending payout\tRELAYER\trelayer withholds: escrowed funds stay pending forever\tSET/LIVENESS\tWITHHOLD\n'
  printf 'A5\tVALUE\tSE2\twithdraw debits exactly amt from the signer balance\tUSER\tWithdraw changes another balance or by another amount\tWD/ACCOUNTING\tFUZZ\n'
  printf 'A6\tSTATE_SPACE\tSE1\tamounts are positive and never wrap int64\tUSER\ta transfer near max int64 wraps a balance\tXFER/ACCOUNTING\tMALFORM\n'
  printf 'A7\tLIFECYCLE\tSE2\tprocessed ids survive a restart\tNODE_OPERATOR\tafter a restart a used id pays again\tWD/ID_REPLAY\tREPLAY\n'
  printf 'A8\tSIDE_EFFECT\tSE1\ta failed transfer leaves nothing behind\tUSER\ta failed Transfer leaves a visible change\tXFER/ATOMICITY\tMALFORM\n'
  printf 'A9\tORDER\tSE2\tthe replay mark is checked before the debit\tUSER\ttwo withdraws with one id both debit\tWD/ID_REPLAY\tRACE\n'
  printf 'A10\tLIFECYCLE\tD1\tthe relayer named at start stays the relayer\tNODE_OPERATOR\tafter a relayer rotation the old relayer still settles until a restart\tSET/PRIVILEGE\tSTALE\n'; } > model/assumptions.tsv
printf 'dep_id\tkind\tsites\ttrusted_for\nD1\tCONFIG\t%s\trelayer identity\n' "$ENV" > model/deps.tsv
printf 'machine\tflow_id\tfrom\tto\tto_terminal\ttrigger\tsite\tguard\npayout\tREQ\tNEW\tpending\tN\tUSER\t%s\t%s\npayout\tSET\tpending\tsent\tY\tEXTERNAL\t%s\t%s\n' "$RW" "$RG" "$SW" "$SG" > model/states.tsv
printf 'seam_id\tfrom_comp\tto_comp\tsite_from\tsite_to\tvalue_crosses\tattacker_input\tchecked_on_receive\tcross_runtime\nSE1\thandler\tcore\t%s\t%s\tY\tY\tN\tN\nSE2\thandler\tcore\t%s\t%s\tY\tY\tY\tN\n' "$(c $H 'return l.Transfer(')" "$(c $L 'func (l *Ledger) Transfer')" "$(c $H 'return l.Withdraw(')" "$(c $L 'func (l *Ledger) Withdraw')" > model/seams.tsv
printf 'set\tkey\treason\nASSUMPTION\tSE1:TEMPORAL\tNA:a direct in-process call; nothing is queued or delayed between handler and core\n' > model/exclusions.tsv
printf 'XFER rank 5: moves any balance on a signed op\nWD rank 4: pays out once per id\n' > model/rank-why.md
# live records (fixture stand-ins for read-only mainnet pulls); payout r2 is pending past the timeout -> M4 VIOLATED_LIVE
gate live payout 1000 "printf 'id\tstatus\tage\nr1\tsent\t900\nr2\tpending\t500\nr3\tpending\t10\n'"
gate live withdrawals 1000 "printf 'id\tamt\nw1\t20\nw2\t5\n'"; gate live balances 1000 "printf 'who\tbal\na\t70\nb\t30\n'"; gate live custody 1000 "printf 'total\n100\n'"
{ printf 'm_id\tkind\tdata\tfield\texpect\tcells\n'; printf 'M1\tENUM\tlive/payout.tsv\tstatus\tpayout\tREQ/STATE_EDGE;SET/STATE_EDGE\nM2\tUNIQUE\tlive/withdrawals.tsv\tid\twithdraw-id\tWD/ID_REPLAY\n'
  printf 'M3\tUNIQUE\tlive/payout.tsv\tid\tpayout-id\tREQ/ID_REPLAY;SET/ID_REPLAY\nM4\tSTUCK\tlive/payout.tsv\tstatus\tpayout:age:100\tREQ/LIVENESS;SET/LIVENESS\n'
  printf 'M5\tSUM_EQ\tlive/balances.tsv\tbal\tlive/custody.tsv:total\tDEP/ACCOUNTING;XFER/ACCOUNTING\nM6\tNONNEG\tlive/balances.tsv\tbal\t-\tDEP/ACCOUNTING;XFER/ACCOUNTING\nM7\tNO_LIVE\t-\t-\tNO_READ_API\tJOIN/ACCOUNTING\n'; } > model/mined.tsv
# trusted-value sources: GT and GW check amounts / replay only; WG trusts who, which the handler passes from the signer
printf 'guard\ttrusted\ttrusted_regex\tassign_site\tcontroller\tscope\tcell\n%s\tNONE\t-\t-\t-\t-\t-\n%s\tNONE\t-\t-\t-\t-\t-\n%s\twho (the payer)\tl[.]Withdraw[(]\t%s\tSIGNATURE\tPER_ITEM\tWD/PRIVILEGE\n%s\tNONE\t-\t-\t-\t-\t-\n%s\tto (the recipient the signer names)\tl[.]Transfer[(]\t%s\tSIGNATURE\tPER_ITEM\tXFER/PRIVILEGE\n%s\tNONE\t-\t-\t-\t-\t-\n%s\tNONE\t-\t-\t-\t-\t-\n' "$GT" "$GW" "$WG" "$(c $H 'return l.Withdraw(')" "$X1" "$X2" "$(c $H 'return l.Transfer(')" "$WD1" "$WDP" > model/idsrc.tsv
gate live auths 1000 "printf 'account\tauthority\nvictim\tvictim\nmallory\tmallory\n'"
WIS="$(c $H 'return l.Withdraw(')"; XIS="$(c $H 'return l.Transfer(')"
{ printf 'guard\tpath\twho_may\tcan_outsider\tevidence\n'
  printf '%s\tKEY_FULL\tthe account owner\tNO\t%s;live/auths.tsv\n%s\tDELEGATED\taccounts the owner granted authority\tNO\t%s;live/auths.tsv\n' "$WG" "$WIS" "$WG" "$WIS"
  printf '%s\tKEY_FULL\tthe signer, for a recipient they name\tNO\t%s;live/auths.tsv\n%s\tDELEGATED\taccounts the owner granted authority\tNO\t%s;live/auths.tsv\n' "$X2" "$XIS" "$X2" "$XIS"; } > model/callers.tsv
printf 'secret\tcomp\tstorage\tperms\tinputs\tnative\nrelayer-key\tcore\tENV\t-\tSE1;SE2\tNONE\n' > model/secrets.tsv
gate read ledger/ledger.go ledger/handler.go >/dev/null
gate C02 >/dev/null

# ---------- C02P: critical invariants, four lists, proofs, gaps ----------
mkdir -p props/runs/proof props/runs/break props/runs/rule props/runs/code
cat > props/invariants.tsv <<EOF
inv_id	level	parent	statement	adversary	flows
I1	MAIN	-	value is never created, destroyed or moved without its owner's authority	HOLDER;OUTSIDER;OPERATOR	DEP;XFER;WD;JOIN;REQ;SET
S1	SUB	I1	authority binding: only the owner's own signature debits a balance	OUTSIDER	XFER;WD
S2	SUB	I1	conservation and single use: every debit has one equal credit or one payout per id	HOLDER	XFER;WD
EOF
cat > props/proofs.tsv <<EOF
inv_id	step	claim	site	against	verdict
I1	1	CHILDREN: authority binding plus conservation leave no unauthorized move and no mint	-	-	STEP_HOLDS
S1	1	Transfer debits from for any caller	$X1	INPUT:the signer (caller)	GAP
S1	2	Withdraw debits only who, which the handler passes from the signer	$WD1	$WIS	STEP_HOLDS
S2	1	Transfer credits to exactly what it debits from	$X2	$X1	STEP_HOLDS
S2	2	Withdraw marks the id used before a second call can pay	$WDP	$GW	STEP_HOLDS
EOF
cat > props/breaks.tsv <<EOF
brk_id	inv_id	source	site	pattern	result
B1	S1	NEGATE_GUARD	$GT	a funds check stands in for an owner check	INSTANCE:$X1
B2	S2	NEGATE_GUARD	$GW	the replay mark is checked after the debit or not at all	NONE_FOUND:mark checked first in Withdraw; tried two calls with one id and a failing second call
B3	S1	NEGATE_GUARD	$WG	the funds check reads another account than the payer	NONE_FOUND:check and debit both use who; tried who != caller through Handle
B4	S2	NEGATE_RULE	P1	a balance goes negative on some path	NONE_FOUND:every debit is behind a funds check; tried zero, max int64 and two debits
B5	S1	NEGATE_RULE	P2	someone other than the owner moves the funds	INSTANCE:$X1
B6	S1	NEGATE_RULE	P3	a signer moves another account's balance	INSTANCE:$X1
B7	S2	NEGATE_RULE	P4	one id pays twice	NONE_FOUND:mark set before return; tried replay in one block and after a failed call
B8	S1	NEGATE_RULE	R5	a non-owner moves from	INSTANCE:$X1
B9	I1	CLASS	-	an amount near the integer limit wraps a balance	NONE_FOUND:amounts are positive int64; tried max int64 deposit then transfer
B10	I1	HOSTILE_PATCH	-	the owner check lives only in the handler, so a second entry skips it	NONE_FOUND:the core has no owner check at all (B1); no second entry exists today
EOF
{ printf 'rule_id\tinv_id\tsource\tquote\n'; awk -F'\t' 'NR>1{s=($1=="P4")?"S2":"S1"; if($1=="P1") s="S2"; print $1"\t"s"\t"$2"\t"$4}' model/promises.tsv
  printf 'R5\tS1\t%s\tOnly the owner of from may move it.\n' "$(c $L '// Transfer moves')"; } > props/rules.tsv
printf 'unit\tinv_id\twhat\nledger/ledger.go::Transfer\tS1;S2\tdebits from and credits to after a funds check\nledger/ledger.go::Withdraw\tS1;S2\tpays who once per id after the replay and funds checks\n' > props/code.tsv
printf 'gap_id\tinv_id\tlens\tsite\twhat\nG1\tS1\tproof\t%s\tTransfer never ties from to the signer\nG2\tS1\tbreak\t%s\tonly a funds check guards from; no owner check\n' "$X1" "$X1" > props/gaps.tsv
printf 'round\trules\tinvariants\tunits\tbreaks\n1\t5\t3\t2\t10\n2\t5\t3\t2\t10\n' > props/rounds.tsv
printf '%s\n' 'I1 clause by clause: created (DEP, JOIN: S2), destroyed (WD: S2), moved (XFER: S1), authority (S1).' 'Classes: restart (A7), relayer rotation (A10), wrap (B9); nothing else engages.' 'SURPRISE: a mint through JOIN rounding, which no break row hunts yet' > props/blindspots.md
echo 'NOTHING: every concern written in the run logs is a gap row already' > props/logsweep.md
printf '%s\n' "AUDITED I1 (value is never created, destroyed or moved without its owner's authority)" 'argued from S1 and S2 together' > props/runs/proof/b1.md
printf '%s\n' "AUDITED S1 (authority binding: only the owner's own signature debits a balance)" "AUDITED S2 (conservation and single use: every debit has one equal credit or one payout per id)" > props/runs/proof/b2.md
rb(){ awk -F'\t' -v k="$2" -v d="props/runs/$1" 'NR>1{n++; f=sprintf("%s/b%d.md", d, int((n-1)/3)+1); print "AUDITED "$1" ("$k")" >> f}' "props/$3"; }
rb break 5 breaks.tsv; rb rule 4 rules.tsv; rb code 3 code.tsv
gate C02P >/dev/null

# ---------- C03 ----------
mkdir -p council; for s in A B C D; do echo "seat $s solo notes (8-lens, patch-evasion, revive x4)" > council/s1-seat-$s.md; done; echo "combine grid: A-setup x C-trigger: empty ..." > council/s1-grid.md
GT="$(c $L 'if l.Bal[from] < amt {')"; GW="$(c $L 'if l.Processed[id] {')"
cat > council/s1-rows.tsv <<EOF
hyp_id	seat	seed	flow_id	column	site	law	a_ref	reach_mode	guard_evaded
H1	C_INSIDER	MODEL	XFER	PRIVILEGE	$X1	only the owner of from debits it	A1;A6;A8	DETERMINISTIC	UNGUARDED
H2	A_ECONOMIST	FIXLOG	XFER	ACCOUNTING	$X2	transfer conserves the sum	-	DETERMINISTIC	$GT
H3	B_MECHANIC	STATIC	XFER	ATOMICITY	$X1	failed transfer changes nothing	-	DETERMINISTIC	$GT
H4	D_SABOTEUR	TRANSPORT	WD	ACCOUNTING	$WD1	withdraw debits exactly amt	A5	DETERMINISTIC	$(c $L 'if l.Bal[who] < amt {')
H5	B_MECHANIC	MODEL	WD	ID_REPLAY	$WDP	an id pays once	A2;A9;A7	RACE	$GW
H6	B_MECHANIC	PRIMITIVE	WD	ATOMICITY	$WDP	failed withdraw leaves id unused	-	DETERMINISTIC	$GW
H7	C_INSIDER	MODEL	WD	PRIVILEGE	$WD1	only the caller's own balance pays	-	DETERMINISTIC	UNGUARDED
H8	C_INSIDER	MODEL	SET	PRIVILEGE	$SW	only the relayer settles	A3;A10	DETERMINISTIC	$SG
H9	D_SABOTEUR	MODEL	SET	LIVENESS	$SW	a pending payout always ends sent or refunded	A4	DETERMINISTIC	UNGUARDED
H10	A_ECONOMIST	MODEL	JOIN	PRICE	$J2	a donation cannot move the share price	-	DETERMINISTIC	UNGUARDED
H11	B_MECHANIC	MODEL	SET	STATE_EDGE	$SW	status only moves pending to sent	-	DETERMINISTIC	$SG
EOF
gate C03 >/dev/null

# ---------- C04 ----------
gate derive >/dev/null
{ printf 'row_id\tkind\tlane\trun_id\twhy\n'
  printf 'XFER/PRIVILEGE\tCELL\tTEST\tT_XFER_PRIV\t-\nXFER/ACCOUNTING\tCELL\tFUZZ\tT_XFER_ACC\t-\nXFER/ATOMICITY\tCELL\tTEST\tT_XFER_ATOM\t-\n'
  printf 'WD/ACCOUNTING\tCELL\tFUZZ\tT_WD_ACC\t-\nWD/ID_REPLAY\tCELL\tTEST\tT_WD_REPLAY\t-\nWD/ATOMICITY\tCELL\tTEST\tT_WD_ATOM\t-\nWD/PRIVILEGE\tCELL\tTEST\tT_WD_PRIV\t-\n'
  printf 'JOIN/ACCOUNTING\tCELL\tFUZZ\tT_JOIN_ACC\t-\nJOIN/ATOMICITY\tCELL\tMANUAL_TRACE\tM_JOIN_ATOM\tNO_HARNESS\nJOIN/PRICE\tCELL\tMANUAL_TRACE\tM_JOIN_PRICE\tORACLE_NOT_WRITTEN\n'
  printf 'DEP/ACCOUNTING\tCELL\tMANUAL_TRACE\tM_DEP_ACC\tNO_HARNESS\nDEP/ATOMICITY\tCELL\tMANUAL_TRACE\tM_DEP_ATOM\tNO_HARNESS\n'
  for c in ACCOUNTING ATOMICITY ID_REPLAY STATE_EDGE LIVENESS; do printf 'REQ/%s\tCELL\tMANUAL_TRACE\tM_REQ\tNO_HARNESS\n' $c; done
  for c in ACCOUNTING ATOMICITY ID_REPLAY STATE_EDGE LIVENESS PRIVILEGE; do printf 'SET/%s\tCELL\tMANUAL_TRACE\tM_SET\tNEEDS_DEVNET\n' $c; done
  printf 'H8\tHYP\tMANUAL_TRACE\tM_SET\tNEEDS_DEVNET\nH9\tHYP\tMANUAL_TRACE\tM_SET\tNEEDS_DEVNET\nH10\tHYP\tMANUAL_TRACE\tM_JOIN_PRICE\tORACLE_NOT_WRITTEN\nH11\tHYP\tMANUAL_TRACE\tM_SET\tNEEDS_DEVNET\n'
  printf '%s\tGUARD\tTEST\tT_XFER_ATOM\t-\n%s\tGUARD\tTEST\tT_WD_REPLAY\t-\n%s\tGUARD\tTEST\tT_WD_PRIV\t-\nM4\tMINED\tMANUAL_TRACE\tM_SET\tNEEDS_DEVNET\n' "$GT" "$GW" "$WG"
  printf 'H1\tHYP\tTEST\tT_XFER_PRIV\t-\nH2\tHYP\tFUZZ\tT_XFER_ACC\t-\nH3\tHYP\tTEST\tT_XFER_ATOM\t-\nH4\tHYP\tFUZZ\tT_WD_ACC\t-\nH5\tHYP\tTEST\tT_WD_REPLAY\t-\nH6\tHYP\tTEST\tT_WD_ATOM\t-\nH7\tHYP\tTEST\tT_WD_PRIV\t-\n'
  body(){ grep -v -e '^#' -e '^[[:space:]]*$' "$1" | tail -n +2; }
  printf 'G1\tPROP\tTEST\tT_XFER_PRIV\t-\nG2\tPROP\tTEST\tT_XFER_PRIV\t-\n'
  body static-triage.tsv | awk -F'\t' '$2=="DISPATCH"{print $1"\tSTATIC\tMANUAL_TRACE\tM_SWALLOW\tNO_HARNESS"}'; } > dispatch.tsv
gate C04 >/dev/null

# ---------- C05: tests (written for this run, copied into the repo by the runner) ----------
mkdir -p tests runs mut trace
tst(){ # name file body
  printf 'package ledger_test\n\nimport (\n\t"testing"\n\n\t"example.com/minibank/ledger"\n)\n\nvar _ = ledger.New\n\n%s\n' "$3" > "tests/$2"; }
tst XferPriv v2_xfer_priv_test.go 'func TestXferOnlyOwner(t *testing.T) {
	l := ledger.New()
	l.Deposit("victim", 100)
	before := l.Balance("victim")
	_ = l.Transfer("mallory", "victim", "mallory", 60)
	t.Logf("V2-EXCURSION foreign_debit=1")
	if l.Balance("victim") != before {
		t.Fatalf("victim lost %d to mallory", before-l.Balance("victim"))
	}
}

func TestXferLegit(t *testing.T) {
	l := ledger.New()
	l.Deposit("alice", 100)
	if err := l.Transfer("alice", "alice", "bob", 40); err != nil || l.Balance("bob") != 40 {
		t.Fatal("legit transfer broken")
	}
}'
tst XferAcc v2_xfer_acc_test.go 'func TestXferConserves(t *testing.T) {
	l := ledger.New()
	l.Deposit("a", 50)
	n := 0
	for i := 0; i < 1000000; i++ {
		amt := int64(i % 7)
		if i%2 == 0 {
			_ = l.Transfer("a", "a", "b", amt)
		} else {
			_ = l.Transfer("b", "b", "a", amt)
		}
		n++
	}
	t.Logf("V2-EXCURSION transfers=%d", n)
	t.Logf("V2-FUZZ-MIN=0 V2-FUZZ-EXECS=%d V2-FUZZ-SEQ=%d", n, n)
	if l.Balance("a")+l.Balance("b") != 50 {
		t.Fatal("sum changed")
	}
}'
tst XferAtom v2_xfer_atom_test.go 'func TestXferAtomic(t *testing.T) {
	l := ledger.New()
	l.Deposit("a", 5)
	err := l.Transfer("a", "a", "b", 9)
	t.Logf("V2-EXCURSION overdraw_attempts=1")
	if err == nil || l.Balance("a") != 5 || l.Balance("b") != 0 {
		t.Fatal("failed transfer changed state")
	}
}

func TestXferAtomLegit(t *testing.T) {
	l := ledger.New()
	l.Deposit("a", 9)
	if err := l.Transfer("a", "a", "b", 9); err != nil || l.Balance("b") != 9 {
		t.Fatal("transfer of the whole balance failed")
	}
}'
tst WdAcc v2_wd_acc_test.go 'func idOf(i int) string {
	b := []byte{}
	for {
		b = append(b, byte(97+i%26))
		i /= 26
		if i == 0 {
			return string(b)
		}
	}
}

func TestWdDebits(t *testing.T) {
	l := ledger.New()
	l.Deposit("a", 2000000)
	var paid int64
	n := 0
	for i := 0; i < 1000000; i++ {
		amt := int64(i % 3)
		if l.Withdraw("a", idOf(i), amt) == nil {
			paid += amt
		}
		n++
	}
	t.Logf("V2-EXCURSION withdrawals=%d", n)
	t.Logf("V2-FUZZ-MIN=0 V2-FUZZ-EXECS=%d V2-FUZZ-SEQ=%d", n, n)
	if l.Balance("a") != 2000000-paid {
		t.Fatal("wrong debit")
	}
}'
tst WdReplay v2_wd_replay_test.go 'func TestWdNoReplay(t *testing.T) {
	l := ledger.New()
	l.Deposit("a", 50)
	_ = l.Withdraw("a", "id1", 20)
	err := l.Withdraw("a", "id1", 20)
	t.Logf("V2-EXCURSION replays=1")
	if err == nil || l.Balance("a") != 30 {
		t.Fatal("id paid twice")
	}
}

func TestWdReplayLegit(t *testing.T) {
	l := ledger.New()
	l.Deposit("a", 50)
	if l.Withdraw("a", "id1", 20) != nil || l.Withdraw("a", "id2", 20) != nil {
		t.Fatal("two different ids must both pay")
	}
}'
tst WdAtom v2_wd_atom_test.go 'func TestWdAtomic(t *testing.T) {
	l := ledger.New()
	l.Deposit("a", 5)
	_ = l.Withdraw("a", "id1", 9)
	l.Deposit("a", 10)
	err := l.Withdraw("a", "id1", 9)
	t.Logf("V2-EXCURSION failed_then_retry=1")
	if err != nil || l.Balance("a") != 6 {
		t.Fatal("failed withdraw burned the id")
	}
}'
tst WdPriv v2_wd_priv_test.go 'func TestWdOnlySelf(t *testing.T) {
	l := ledger.New()
	l.Deposit("victim", 50)
	err := ledger.Handle(l, "bank.withdraw", "mallory", []string{"id9"}, 20)
	t.Logf("V2-EXCURSION foreign_withdraw=1")
	if err == nil || l.Balance("victim") != 50 {
		t.Fatal("mallory withdrew")
	}
}

func TestWdPrivLegit(t *testing.T) {
	l := ledger.New()
	l.Deposit("victim", 50)
	if err := ledger.Handle(l, "bank.withdraw", "victim", []string{"id9"}, 20); err != nil || l.Balance("victim") != 30 {
		t.Fatal("the owner could not withdraw")
	}
}'
tst JoinAcc v2_join_acc_test.go 'func TestJoinShares(t *testing.T) {
	l := ledger.New()
	u := []string{"a", "b", "c"}
	for _, w := range u {
		l.Deposit(w, 1<<40)
	}
	n := 0
	for i := 0; i < 1000000; i++ {
		_ = l.Join(u[i%3], int64(i%5))
		n++
	}
	t.Logf("V2-EXCURSION joins=%d", n)
	t.Logf("V2-FUZZ-MIN=0 V2-FUZZ-EXECS=%d V2-FUZZ-SEQ=%d", n, n)
	if l.ShareValue("a")+l.ShareValue("b")+l.ShareValue("c") > l.Pool {
		t.Fatal("share value off")
	}
}'
mkd(){ # name file old new  -> mutant diff against the target file
  local f="$2"; cp "$R/$f" "$W/m.tmp"; python3 - "$W/m.tmp" "$3" "$4" <<'PY'
import sys; p,o,n=sys.argv[1:4]; s=open(p).read(); assert o in s, o; open(p,'w').write(s.replace(o,n,1))
PY
  (cd "$W" && diff -u --label "a/$f" --label "b/$f" "$R/$f" m.tmp > "$RD/mut/$1.diff") || true; rm -f "$W/m.tmp"; }
mkd XferAcc $L 'l.Bal[to] += amt' 'l.Bal[to] += amt + 1'
mkd XferAtom $L $'\tif l.Bal[from] < amt {\n\t\treturn errors.New("funds")\n\t}\n' ''
mkd WdAcc $L $'l.Bal[who] -= amt\n\tl.Processed' $'l.Bal[who] -= amt - 1\n\tl.Processed'
mkd WdReplay $L $'\tif l.Processed[id] {\n\t\treturn errors.New("replay")\n\t}\n' ''
mkd WdAtom $L $'func (l *Ledger) Withdraw(who, id string, amt int64) error {\n' $'func (l *Ledger) Withdraw(who, id string, amt int64) error {\n\tdefer func() { l.Processed[id] = true }()\n'
mkd WdPriv $L $'\tif l.Bal[who] < amt {\n\t\treturn errors.New("funds")\n\t}\n\tl.Bal[who] -= amt\n\tl.Processed' $'\tl.Bal[who] -= amt\n\tl.Processed'
mkd JoinAcc $L 'return l.Shares[who] * l.Pool / l.TotalSh' 'return l.Shares[who]*l.Pool/l.TotalSh + 1'
mkd XferTwin $L $'func (l *Ledger) Transfer(caller, from, to string, amt int64) error {\n' $'func (l *Ledger) Transfer(caller, from, to string, amt int64) error {\n\tif caller != from {\n\t\treturn errors.New("auth")\n\t}\n'
rec(){ # id file test calls mutant [control] [twin]
  { echo "run_id=$1"; echo "lane=${LANE:-TEST}"; echo "test_file=tests/$2"; echo "test_dest=ledger/$2"; echo "test_name=$3"; echo "workdir=$R"
    echo "cmd=go test ./ledger -run '^$3\$' -v -count=1"; echo "calls=$4"; [ -n "$5" ] && echo "mutant_diff=mut/$5.diff"
    [ -n "${6:-}" ] && { echo "control_test=$6"; echo "control_cmd=go test ./ledger -run '^$6\$' -v -count=1"; }
    [ -n "${7:-}" ] && echo "twin_diff=mut/$7.diff"; :; } > "runs/$1.run"; }
rec T_XFER_PRIV v2_xfer_priv_test.go TestXferOnlyOwner "Transfer;Deposit;Balance" "" TestXferLegit XferTwin
LANE=FUZZ rec T_XFER_ACC v2_xfer_acc_test.go TestXferConserves "Transfer;Balance" XferAcc
rec T_XFER_ATOM v2_xfer_atom_test.go TestXferAtomic "Transfer;Balance" XferAtom TestXferAtomLegit
LANE=FUZZ rec T_WD_ACC v2_wd_acc_test.go TestWdDebits "Withdraw;Balance" WdAcc
rec T_WD_REPLAY v2_wd_replay_test.go TestWdNoReplay "Withdraw;Balance" WdReplay TestWdReplayLegit
rec T_WD_ATOM v2_wd_atom_test.go TestWdAtomic "Withdraw;Balance" WdAtom
rec T_WD_PRIV v2_wd_priv_test.go TestWdOnlySelf "Handle;Balance" WdPriv TestWdPrivLegit
LANE=FUZZ rec T_JOIN_ACC v2_join_acc_test.go TestJoinShares "Join;ShareValue" JoinAcc
for m in M_JOIN_ATOM:NO_HARNESS M_JOIN_PRICE:ORACLE_NOT_WRITTEN M_DEP_ACC:NO_HARNESS M_DEP_ATOM:NO_HARNESS M_SWALLOW:NO_HARNESS M_REQ:NO_HARNESS M_SET:NEEDS_DEVNET; do i="${m%%:*}"
  echo "traced $i by hand: see file:line notes" > "trace/$i.md"; printf 'run_id=%s\nlane=MANUAL_TRACE\ntrace_file=trace/%s.md\nwhy=%s\nnext_run=go test for %s on a seeded pool\n' "$i" "$i" "${m#*:}" "$i" > "runs/$i.run"; done
for i in T_XFER_ACC T_XFER_ATOM T_WD_ACC T_WD_REPLAY T_WD_ATOM T_WD_PRIV T_JOIN_ACC; do gate run $i main >/dev/null; gate run $i mutant >/dev/null; done
gate run T_XFER_PRIV main >/dev/null; gate run T_XFER_PRIV control >/dev/null; gate run T_XFER_PRIV twin >/dev/null
for i in T_XFER_ATOM T_WD_REPLAY T_WD_PRIV; do gate run $i control >/dev/null; done
RERUN=0 gate C05 >/dev/null

# ---------- C06 ----------
printf 'pa_id\tfix_commit\tm_funcs\tf_funcs\tverdict\thyp_id\tsiblings\ttaint_regex\treaders\nPA1\t%s\t%s\t%s\tPARTIAL\tPA1\t%s\t%s\t%s\n' "$C2" "$L::Withdraw;$H::Handle" "$L::Withdraw" "$RG" 'Processed\[|Reqs\[id\]' "$L::Withdraw=FIXED;$L::Request=SAFE:own dedup on Reqs[id], one escrow per id;$L::Settle=SAFE:relayer only, flips a status, moves no value" > priorfix.tsv
printf 'row_id\tkind\tlane\trun_id\twhy\nPA1\tPRIORFIX\tTEST\tT_WD_REPLAY\t-\n' > dispatch-C06.tsv
printf 'sweep_id\tregex\tpathspec\tcanary_repo\tcanary_commit\tcanary_site\nSW1\tProcessed\\[[a-z]+\\] = true\tledger\t.\t%s\t%s\n' "$C1" "$CAN" > sweeps.tsv
mkdir -p sweeps; (cd "$R" && git grep -n -E 'Processed\[[a-z]+\] = true' "$C2" -- ledger | sed "s|^$C2:||" | cut -d: -f1,2 | sort -u) > sweeps/SW1.hits
{ printf 'hit\tdisposition\n'; sed 's/^/SW1:/; s/$/\tSAME_AS_FIXED:PA1/' sweeps/SW1.hits; } > sweeps-triage.tsv
gate search S1.1 'smoke-child-pattern' . >/dev/null
gate search S2.1 'smoke-child-two' . >/dev/null
gate search MECH.1 'balanceOf[(]' . >/dev/null
printf 'child_id\tresult\tsites\tsearch_file\tpremise_negated\nS1.1\tNO_SITE\t-\tbackstop/S1.1.txt\tpremise: no callback exists; negated: Handle is the only entry and it was searched\nS2.1\tRAN:T_JOIN_ACC\t%s\t-\tpremise: share math is exact; negated: ran the pool with two joiners and checked share value\nMECH.1\tNO_SITE\t-\tbackstop/MECH.1.txt\tpremise: value arrives through a third-party transfer call; negated: credits come only from signed ops, no transfer call exists\n' "$J3" > backstop.tsv
gate C06 >/dev/null

# ---------- C07 ----------
gate derive >/dev/null
if [ "$WALKSW" = YES ]; then mkdir -p commitwalk; printf 'repo\tcommit\tgoal\tapplies\tlocal_site\twhy_not\thyp_id\ncomp\t%s\tstop a withdraw id paying twice after restart\tYES\t%s\t-\tCW1\n' "$WALKC" "$WDP" > commitwalk/rows.tsv
printf 'row_id\tkind\tlane\trun_id\twhy\n%s\tCOMMITWALK\tTEST\tT_WD_REPLAY\t-\n' "$WALKC" > dispatch-C07.tsv; fi
gate C07 >/dev/null

# ---------- C08 ----------
for s in A B C D; do echo "stage 2 seat $s: re-attacked every Stage-1 plan with runs, prior fix, walk" > council/s2-seat-$s.md; done
{ printf 's2_id\taddresses\taction\tplan\tsite\tdispatch_ref\n'; i=0
  for a in H1 H2 H3 H4 H5 H6 H7; do i=$((i+1)); printf 'S2-%d\t%s\tCARRY\tre-attack %s with run data\t-\t%s\n' $i $a $a $a; done
  printf 'S2-8\tPA1\tCARRY\tfix covers Withdraw only; Handle path re-run\t-\tPA1\nS2-9\t%s\tCARRY\tcompetitor restart replay shape\t-\t%s\nS2-10\tT_XFER_PRIV\tCARRY\tforeign transfer drains victim\t-\tXFER/PRIVILEGE\n' "$WALKC" "$WALKC"
  printf 'S2-11\tM_JOIN_ATOM\tCARRY\tneeds a pool harness\t-\tJOIN/ATOMICITY\nS2-12\tM_JOIN_PRICE\tCARRY\tneeds a price oracle\t-\tJOIN/PRICE\nS2-13\tM_DEP_ACC\tCARRY\tdeposit sum\t-\tDEP/ACCOUNTING\nS2-14\tM_DEP_ATOM\tCARRY\tdeposit atomic\t-\tDEP/ATOMICITY\n'
  printf 'S2-15\tM_SWALLOW\tCARRY\tswallowed save error\t-\t%s\n' "$(awk -F'\t' '$2=="STATIC"{print $1}' dispatch.tsv)"
  printf 'S2-17\tH8\tCARRY\tsettle by a non-relayer under a bad env\t-\tH8\nS2-18\tH9\tCARRY\trelayer silence leaves escrow pending forever\t-\tH9\n'
  printf 'S2-19\tH10\tCARRY\tdonation moves the share price\t-\tH10\nS2-20\tH11\tCARRY\tstatus moves outside pending to sent\t-\tH11\nS2-21\tMECH.2\tCARRY\tfirst joiner donates to skew the share price; the pool run reads share value\t-\tJOIN/ACCOUNTING\n'
  printf 'S2-16\tSW1:%s\tCARRY\tsweep hit same as fixed\t-\tPA1\n' "$(head -1 sweeps/SW1.hits)"; } > council/s2-rows.tsv
grep -q DISPATCH sweeps-triage.tsv || sed -i '/^S2-16/d' council/s2-rows.tsv
[ "$WALKSW" = YES ] || sed -i '/^S2-9\t/d' council/s2-rows.tsv
printf '%s\n' 'Top-rank flow XFER (rank 5): what did the audit at the prior commit miss here?' 'MISSED: Transfer never checks that the signer owns from; the prior fix only touched Withdraw (S2-10)' > council/beat-the-auditor.md
printf '%s\n' 'I1 with all the data: the drain (L1) breaks S1; S2 held in every run.' 'Classes: time (restart A7), concurrency (none: one op per call), build (no cgo), scale (max int64 B9).' 'SURPRISE: the payout escrow freezing under a relayer rotation' > council/blindspots.md
printf 'gap_id\tinv_id\tlens\tsite\twhat\n' > council/blindspot-gaps.tsv
gate C08 >/dev/null

# ---------- C09 ----------
{ printf 'dev_id\ttarget\tnegation\tguard_site\tdispatch_ref\n'
  printf 'D1\tA1\tTransfer(caller!=from) succeeds\tNO_GUARD\tXFER/PRIVILEGE\nD2\tA2\tsame id paid twice\t%s\t-\nD3\tA3\tsettle with an empty relayer env\t%s\t-\nD4\tA4\trelayer never settles\tNO_GUARD\tSET/LIVENESS\nD5\tP1\tsome balance goes negative\tNO_GUARD\tXFER/ACCOUNTING\nD6\tP2\tsomeone moves a balance they do not own\tNO_GUARD\tXFER/PRIVILEGE\n' "$GW" "$SG"
  printf 'D7\tA5\twithdraw debits another balance\t%s\t-\nD8\tA6\tan amount near max int64 wraps a balance\tNO_GUARD\tXFER/ACCOUNTING\nD9\tA7\ta used id pays again after a restart\tNO_GUARD\tWD/ID_REPLAY\n' "$WG"
  printf 'D10\tA8\ta failed transfer leaves a change\t%s\t-\nD11\tA9\ttwo withdraws with one id both debit\t%s\t-\nD12\tP3\tthe signer moves a balance not theirs\tNO_GUARD\tXFER/PRIVILEGE\nD13\tP4\tone id pays twice\t%s\t-\nD14\tA10\tan old relayer settles after rotation\t%s\t-\n' "$GT" "$GW" "$GW" "$SG"
  printf 'D-DFU1\tDFU.1\tre-entry during a balance move\tNO_GUARD\tXFER/ATOMICITY\nD-DFU2\tDFU.2\tan id pays twice\t%s\t-\n' "$GW"
  awk -F'\t' 'NR>1{print $1}' council/s2-rows.tsv | while read -r s; do printf 'D-%s\t%s\tnegate the plan premise\t%s\t-\n' "$s" "$s" "$GT"; done; } > deviation.tsv
gate derive >/dev/null
tst Combo v2_combo_test.go 'func TestComboXferViaHandle(t *testing.T) {
	l := ledger.New()
	l.Deposit("victim", 100)
	_ = ledger.Handle(l, "bank.transfer", "mallory", []string{"victim", "mallory"}, 60)
	t.Logf("V2-EXCURSION seam_crossings=1")
	if l.Balance("victim") != 100 {
		t.Fatalf("mallory moved victim funds through the handler")
	}
}

func TestComboXferLegit(t *testing.T) {
	l := ledger.New()
	l.Deposit("alice", 100)
	if err := ledger.Handle(l, "bank.transfer", "alice", []string{"alice", "bob"}, 40); err != nil || l.Balance("bob") != 40 {
		t.Fatal("legit transfer via handler broken")
	}
}

func TestComboWithdrawViaHandle(t *testing.T) {
	l := ledger.New()
	_ = ledger.Handle(l, "bank.deposit", "a", nil, 50)
	_ = ledger.Handle(l, "bank.withdraw", "a", []string{"id1"}, 20)
	err := ledger.Handle(l, "bank.withdraw", "a", []string{"id1"}, 20)
	t.Logf("V2-EXCURSION seam_replays=1")
	if err == nil || l.Balance("a") != 30 {
		t.Fatal("id paid twice through the handler")
	}
}'
rec T_COMBO_SE1 v2_combo_test.go TestComboXferViaHandle "Handle;Balance" "" TestComboXferLegit
rec T_COMBO_SE2 v2_combo_test.go TestComboWithdrawViaHandle "Handle;Balance" WdReplay
gate run T_COMBO_SE1 main; gate run T_COMBO_SE1 control; gate run T_COMBO_SE2 main; gate run T_COMBO_SE2 mutant
{ printf 'row_id\tkind\tlane\trun_id\twhy\n'; printf 'P-SE1\tCOMBO\tTEST\tT_COMBO_SE1\t-\nP-SE2\tCOMBO\tTEST\tT_COMBO_SE2\t-\n'; } > dispatch-C09.tsv
[ "$(awk -F'\t' 'NR>1{print $1}' combos.tsv | tr '\n' ' ')" = "P-SE1 P-SE2 " ] || { echo "combos changed: $(cat combos.tsv)" >&2; exit 1; }
printf 'unit\tpart_types\trun_id\nNONE\tHandle runs exactly one op per call; no op shares a transaction, batch or call chain\t-\n' > units.tsv
gate C09 >/dev/null

# ---------- C10 ----------
mkdir -p chains
{ printf 'node_id\tpre_vars\teff_vars\tterminal\n'
  awk -F'\t' 'FNR>1{print $1}' council/s1-rows.tsv council/s2-rows.tsv deviation.tsv | while read -r n; do
    case "$n" in H1) printf 'H1\tBal\tBal\tY\n';; H5) printf 'H5\tProcessed\tBal\tY\n';; D2) printf 'D2\tBal\tProcessed\tN\n';; *) printf '%s\t-\tBal\tN\n' "$n";; esac; done; } > chains/nodes.tsv
gate derive >/dev/null
{ printf 'path_id\tdisposition\n'; awk -F'\t' 'NR>1{n=split($2,a,";"); print $1"\tBROKEN:"a[1]">"a[2]":smoke: effect var differs in value domain"}' chains/paths.tsv; } > chains/paths-dispo.tsv
printf 'run_id\tseams\tterminal_flow\tworst\nT_XFER_PRIV\tSE1\tXFER\tDRAIN\nT_COMBO_SE1\tSE1\tXFER\tDRAIN\n' > escalation.tsv
printf 'seam_id\ttrace\tterminal_flow\tworst\tescalated\nSE1\t%s;%s\tXFER\tDRAIN\tH1\nSE2\t%s;%s\tWD\tNONE\t-\n' "$(c $L 'func (l *Ledger) Transfer')" "$X1" "$(c $L 'func (l *Ledger) Withdraw')" "$WDP" > seam-escalation.tsv
printf 'row_id\tkind\tlane\trun_id\twhy\nSE1:H1\tSEAM\tTEST\tT_COMBO_SE1\t-\n' > dispatch-C10.tsv
gate C10 >/dev/null

# ---------- C11 ----------
FS_X="$(c $L 'func (l *Ledger) Transfer')"
{ printf 'id\tsrc\ttitle\tsite\tfix_site\tflow_id\trun_ref\tstatus\twhy\tnext_run\tkill_guard\tkill_run\tprior_ref\tprovenance\tmerged_into\n'
  printf 'L1\tXFER/PRIVILEGE\tany signer moves any balance\t%s\t%s\tXFER\tT_XFER_PRIV\tVIOLATED\t-\t-\t-\t-\t-\t%s\t-\n' "$X1" "$FS_X" "$C1"
  printf 'L2\tH1\tsame as L1\t%s\t%s\tXFER\tT_XFER_PRIV\tMERGED\t-\t-\t-\t-\t-\t-\tL1\n' "$X1" "$FS_X"
  printf 'L3\tXFER/ACCOUNTING\tconserves\t%s\t%s\tXFER\tT_XFER_ACC\tHOLDS\t-\t-\t-\t-\t-\t-\t-\n' "$X2" "$X2"
  printf 'L4\tH2\tsame as L3\t%s\t%s\tXFER\tT_XFER_ACC\tMERGED\t-\t-\t-\t-\t-\t-\tL3\n' "$X2" "$X2"
  printf 'L5\tXFER/ATOMICITY\tatomic\t%s\t%s\tXFER\tT_XFER_ATOM\tHOLDS\t-\t-\t-\t-\t-\t-\t-\n' "$X1" "$GT"
  printf 'L6\tH3\tsame as L5\t%s\t%s\tXFER\tT_XFER_ATOM\tMERGED\t-\t-\t-\t-\t-\t-\tL5\n' "$X1" "$GT"
  printf 'L7\tWD/ACCOUNTING\tdebits\t%s\t%s\tWD\tT_WD_ACC\tHOLDS\t-\t-\t-\t-\tPA1\t-\t-\n' "$WD1" "$WD1"
  printf 'L8\tH4\tsame as L7\t%s\t%s\tWD\tT_WD_ACC\tMERGED\t-\t-\t-\t-\tPA1\t-\tL7\n' "$WD1" "$WD1"
  printf 'L9\tWD/ID_REPLAY\tpays once\t%s\t%s\tWD\tT_WD_REPLAY\tHOLDS\t-\t-\t-\t-\tPA1\t%s\t-\n' "$WDP" "$GW" "$C2"
  printf 'L10\tH5\tsame as L9\t%s\t%s\tWD\tT_WD_REPLAY\tMERGED\t-\t-\t-\t-\tPA1\t-\tL9\n' "$WDP" "$GW"
  printf 'L11\tPA1\tprior fix path\t%s\t%s\tWD\tT_WD_REPLAY\tMERGED\t-\t-\t-\t-\tPA1\t-\tL9\n' "$WDP" "$GW"
  [ "$WALKSW" = YES ] && printf 'L12\t%s\twalk: restart replay\t%s\t%s\tWD\tT_WD_REPLAY\tMERGED\t-\t-\t-\t-\tPA1\t-\tL9\n' "$WALKC" "$WDP" "$GW"
  printf 'L13\tWD/ATOMICITY\tatomic\t%s\t%s\tWD\tT_WD_ATOM\tHOLDS\t-\t-\t-\t-\tPA1\t-\t-\n' "$WDP" "$WDP"
  printf 'L14\tH6\tsame as L13\t%s\t%s\tWD\tT_WD_ATOM\tMERGED\t-\t-\t-\t-\tPA1\t-\tL13\n' "$WDP" "$WDP"
  printf 'L15\tWD/PRIVILEGE\tonly self\t%s\t%s\tWD\tT_WD_PRIV\tHOLDS\t-\t-\t-\t-\tPA1\t-\t-\n' "$WD1" "$(c $L 'if l.Bal[who] < amt {')"
  printf 'L16\tH7\tsame as L15\t%s\t%s\tWD\tT_WD_PRIV\tMERGED\t-\t-\t-\t-\tPA1\t-\tL15\n' "$WD1" "$(c $L 'if l.Bal[who] < amt {')"
  printf 'L17\tJOIN/ACCOUNTING\tshares\t%s\t%s\tJOIN\tT_JOIN_ACC\tHOLDS\t-\t-\t-\t-\t-\t-\t-\n' "$J3" "$J3"
  printf 'L18\tJOIN/ATOMICITY\tjoin atomic\t%s\t%s\tJOIN\tM_JOIN_ATOM\tUNDECIDED\tNO_HARNESS\tgo test TestJoinAtomic on seeded pool\t-\t-\t-\t-\t-\n' "$J1" "$J1"
  printf 'L19\tJOIN/PRICE\tjoin price\t%s\t%s\tJOIN\tM_JOIN_PRICE\tUNDECIDED\tORACLE_NOT_WRITTEN\tgo test TestJoinDonation\t-\t-\t-\t-\t-\n' "$J2" "$J2"
  printf 'L20\tDEP/ACCOUNTING\tdeposit sum\t%s\t%s\tDEP\tM_DEP_ACC\tUNDECIDED\tNO_HARNESS\tgo test TestDepositSum\t-\t-\t-\t-\t-\n' "$DEPW" "$DEPW"
  printf 'L21\tDEP/ATOMICITY\tdeposit atomic\t%s\t%s\tDEP\tM_DEP_ATOM\tMERGED\t-\t-\t-\t-\t-\t-\tL20\n' "$DEPW" "$DEPW"
  printf 'L23\tP-SE1\thandler path to transfer, same as L1\t%s\t%s\tXFER\tT_COMBO_SE1\tMERGED\t-\t-\t-\t-\t-\t-\tL1\n' "$X1" "$FS_X"
  printf 'L24\tP-SE2\twithdraw via handler pays once\t%s\t%s\tWD\tT_COMBO_SE2\tMERGED\t-\t-\t-\t-\tPA1\t-\tL9\n' "$WDP" "$GW"
  printf 'L25\tREQ/ACCOUNTING\tpayout escrow conserves\t%s\t%s\tREQ\tM_REQ\tUNDECIDED\tNO_HARNESS\tgo test TestRequestEscrow\t-\t-\t-\t-\t-\n' "$R1" "$RG"
  for c in ATOMICITY ID_REPLAY STATE_EDGE LIVENESS; do printf 'L25-%s\tREQ/%s\tsame run as L25\t%s\t%s\tREQ\tM_REQ\tMERGED\t-\t-\t-\t-\t-\t-\tL25\n' $c $c "$R1" "$RG"; done
  printf 'L30\tSET/LIVENESS\tpending payout has no refund exit\t%s\t%s\tSET\tM_SET\tUNDECIDED\tNEEDS_DEVNET\tdevnet: stop relayer, check escrow after timeout\t-\t-\t-\t-\t-\n' "$SW" "$SG"
  for c in ACCOUNTING ATOMICITY ID_REPLAY STATE_EDGE PRIVILEGE; do printf 'L30-%s\tSET/%s\tsame run as L30\t%s\t%s\tSET\tM_SET\tMERGED\t-\t-\t-\t-\t-\t-\tL30\n' $c $c "$SW" "$SG"; done
  printf 'L36\tH8\tsame run as L30\t%s\t%s\tSET\tM_SET\tMERGED\t-\t-\t-\t-\t-\t-\tL30\nL37\tH9\tsame run as L30\t%s\t%s\tSET\tM_SET\tMERGED\t-\t-\t-\t-\t-\t-\tL30\n' "$SW" "$SG" "$SW" "$SG"
  printf 'L22\t%s\tswallowed save\t%s\t%s\tDEP\tM_SWALLOW\tUNDECIDED\tNO_HARNESS\tgo test TestSaveFailure\t-\t-\t-\t-\t-\n' "$(awk -F'\t' '$2=="STATIC"{print $1}' dispatch.tsv)" "$(c $L '_ = l.save()')" "$(c $L '_ = l.save()')"
  printf 'L40\t%s\tguard: transfer funds check\t%s\t%s\tXFER\tT_XFER_ATOM\tMERGED\t-\t-\t-\t-\t-\t-\tL5\n' "$GT" "$X1" "$GT"
  printf 'L41\t%s\tguard: replay check\t%s\t%s\tWD\tT_WD_REPLAY\tMERGED\t-\t-\t-\t-\tPA1\t-\tL9\n' "$GW" "$WDP" "$GW"
  printf 'L42\t%s\tguard: withdraw funds check\t%s\t%s\tWD\tT_WD_PRIV\tMERGED\t-\t-\t-\t-\tPA1\t-\tL15\n' "$WG" "$WD1" "$WG"
  printf 'L43\tM4\tlive: payout pending past the timeout\t%s\t%s\tSET\tM_SET\tMERGED\t-\t-\t-\t-\t-\t-\tL30\n' "$SW" "$SG"
  printf 'L44\tSE1:H1\tseam SE1 escalation, same as L1\t%s\t%s\tXFER\tT_COMBO_SE1\tMERGED\t-\t-\t-\t-\t-\t-\tL1\n' "$X1" "$FS_X"
  printf 'L45\tH10\tsame run as L19\t%s\t%s\tJOIN\tM_JOIN_PRICE\tMERGED\t-\t-\t-\t-\t-\t-\tL19\n' "$J2" "$J2"
  printf 'L46\tH11\tsame run as L30\t%s\t%s\tSET\tM_SET\tMERGED\t-\t-\t-\t-\t-\t-\tL30\n' "$SW" "$SG"
  printf 'L50\tG1\tC02P gap, same as L1\t%s\t%s\tXFER\tT_XFER_PRIV\tMERGED\t-\t-\t-\t-\t-\t-\tL1\nL51\tG2\tC02P gap, same as L1\t%s\t%s\tXFER\tT_XFER_PRIV\tMERGED\t-\t-\t-\t-\t-\t-\tL1\n' "$X1" "$FS_X" "$X1" "$FS_X"
} > ledger.tsv
gate C11 >/dev/null

# ---------- C12 ----------
mkdir -p adj/L1 evidence; echo "mainnet history: transfers with caller != from observed in block 123 (fixture)" > evidence/L1-history.txt
printf 'key\tvalue\nid\tL1\nentry_site\t%s\ncall_chain\t%s;%s;%s\ncited_lines\t%s\nrepro_run\tT_XFER_PRIV\nattacker\tmallory\nvictim\tvictim\nvalue_read\t%s\nbefore\t100\nafter\t40\ncommit\t%s\nmainnet_commit\t%s\nlive_diff\tNOT_TOUCHES\nguard_site\t%s\nplatform_lines\t-\n' \
  "$E_X" "$E_X" "$(c $H 'return l.Transfer(')" "$X1" "$X1" "$BAL" "$C2" "$C2" "$GT" > adj/L1/packet.tsv
printf 'key\tvalue\ndamage\tDRAIN\nworst_ladder\tDRAIN;FREEZE\nseverity\tCRITICAL\nlikelihood\tOPEN\nadversary\tSURVIVES\nadversary_mode\tSOLO\nreach_history\tOCCURRED:evidence/L1-history.txt\ncaveats\thandler says the signer is verified upstream; that is the caller, not the owner of from, so it does not limit L1\n' > adj/L1/verdict.tsv
gate search adj/L1/siblings 'l[.]Bal[[][a-z]+[]] -= amt' . >/dev/null
{ printf '# CONSTRUCT: every debit of a balance named by an argument\n# QUESTION: is the debited account tied to the signer?\nhit\tdisposition\n'; awk '/^V2-SEARCH-HITS /{f=1; next} f' adj/L1/siblings.txt | cut -d: -f1,2 | sort -u | while IFS= read -r h; do
    if [ "$h" = "$X1" ]; then printf '%s\tSELF\n' "$h"; else printf '%s\tNOT_SAME:debits the signer own balance (who = caller), not a named account\n' "$h"; fi; done; } > adj/L1/siblings.tsv
{ printf 'bug_row\tverdict\n'; grep -E '^\| *[0-9]+[a-z]? *\|' "$BF" | grep -i -w proven | grep -v -i -E 'unproven|not proven' | awk -F'|' '{gsub(/ /,"",$2); print $2}' |
  while read -r r; do printf '%s\t%s\n' "$(printf %s "SMOKE-1$r" | sha256sum | cut -c1-12)" "$r"; done | sort | head -3 | cut -f2 | sed 's/$/\tSURVIVES/'; } > adj/CALIBRATION.tsv
gate C12 >/dev/null

# ---------- C13 ----------
awk -F'\t' 'NR>1 && ($8=="VIOLATED"||$8=="UNDECIDED"){print "| x | SMOKE-1/"$1" "$3" | - | - | see run |"}' ledger.tsv >> "$BF"
printf 'id\torigin\tshape\tsweep\nL1\tCELL\tNEW\tPROPOSED:l[.]Bal[[]from[]] -= amt\n' > feedback.tsv
gate C13 >/dev/null
echo "SMOKE BUILD OK: honest run passes C00..C13 (with C02P) at $RD"
