#!/usr/bin/env bash
# Break-test for v2gate.sh. Builds the honest smoke run, then plants ONE skip per copy and runs the named card.
# A plant passes only if the card exits 1 AND prints the expected reason (failing for another reason proves nothing).
# Usage: run-smoke.sh <work dir>     (serial; never run while a devnet or another test loop is running)
set -uo pipefail
GD="$(cd "$(dirname "$0")/.." && pwd)"; GATE="$GD/v2gate.sh"
W="${1:?work dir}"; bash "$GD/smoke/build-smoke.sh" "$W" || { echo "HONEST BUILD FAILED"; exit 1; }
W="$(cd "$W" && pwd)"; export V2REF="$W/ref" INGEST_CACHE="$W/cache"; BASE="$W/run"; T=$'\t'
OKN=0; BADN=0; RES="$W/plants.tsv"; printf 'plant\tcard\tresult\twant\n' > "$RES"
plant(){ # name card "want substring" 'mutation run inside the plant dir'
  local n="$1" c="$2" want="$3" mut="$4" P="$W/p/$1" out; rm -rf "$P"; mkdir -p "$W/p"; cp -a "$BASE" "$P"
  ( cd "$P" && eval "$mut" ) >/dev/null 2>&1 || { echo "MUTATION ERROR $n"; BADN=$((BADN+1)); printf '%s\t%s\tMUTATION-ERROR\t%s\n' "$n" "$c" "$want" >> "$RES"; return; }
  out="$(RERUN="${RERUN_PLANT:-0}" "$GATE" "$P" "$c" 2>&1)"; local rc=$?
  if [ $rc -eq 1 ] && grep -qF -- "$want" <<< "$out"; then OKN=$((OKN+1)); printf '%s\t%s\tCAUGHT\t%s\n' "$n" "$c" "$want" >> "$RES"
  else BADN=$((BADN+1)); printf '%s\t%s\tMISSED(rc=%s)\t%s\n' "$n" "$c" "$rc" "$want" >> "$RES"; echo "---- MISSED $n ($c rc=$rc) want [$want]"; grep -E '^(FAIL|PASS)' <<< "$out" | head -6; fi; }
sub(){ python3 - "$@" <<'PY'
import sys; p,o,n=sys.argv[1:4]; s=open(p).read(); assert o in s, (p,o); open(p,'w').write(s.replace(o,n,1))
PY
}
delrow(){ local f="$1" re="$2"; grep -v -E "$re" "$f" > "$f.t"; cmp -s "$f" "$f.t" && { rm -f "$f.t"; return 1; }; mv "$f.t" "$f"; }
setcol(){ # file key-col1 colname value
  awk -F'\t' -v OFS='\t' -v k="$2" -v c="$3" -v v="$4" 'NR==1{for(i=1;i<=NF;i++) if($i==c) x=i; print; next} $1==k{$x=v; hit=1} {print} END{if(!hit||!x) exit 3}' "$1" > "$1.t" && mv "$1.t" "$1"; }
line(){ grep -n -F -- "$2" "$W/repo/$1" | head -1 | cut -d: -f1; }
L=ledger/ledger.go; H=ledger/handler.go
# live re-pulls used by mining plants (run inside the plant copy)
lvp(){ "$GATE" "$PWD" live "$@" >/dev/null; }
lv_lost(){ lvp payout 1001 "printf 'id\tstatus\tage\nr1\tsent\t900\nr4\tlost\t5\n'"; }
lv_dup(){ lvp withdrawals 1001 "printf 'id\tamt\nw1\t20\nw1\t5\n'"; }
lv_neg(){ lvp balances 1001 "printf 'who\tbal\na\t-10\nb\t110\n'"; }
lv_sum(){ lvp custody 1001 "printf 'total\n99\n'"; }
lv_fail(){ lvp withdrawals 1001 false; }
relock(){ "$GATE" "$PWD" C02 >/dev/null && "$GATE" "$PWD" C02P >/dev/null && "$GATE" "$PWD" C03 >/dev/null; }
C1="$(git -C "$W/repo" rev-list --max-parents=0 HEAD)"

# ---- C00 ----
plant P00-mode       C00 "AUDIT_MODE must be"              "sed -i 's/^AUDIT_MODE=.*/AUDIT_MODE=LAZY/' RUN.env"
plant P00-agents     C00 "RUN.env: COUNCIL_AGENTS missing" "sed -i '/^COUNCIL_AGENTS=/d' RUN.env"
plant P00-shortsha   C00 "TARGET_COMMIT must be a full sha" "sed -i -E 's/^(TARGET_COMMIT=.{12}).*/\1/' RUN.env"
plant P00-unpinned   C00 "COMPETITORS entry must be"       "sed -i -E 's/^(COMPETITORS=[^@]*)@.*/\1/' RUN.env"
plant P00-walkgrep   C00 "WALK_GREP differs"               "sed -i 's/^WALK_GREP=.*/WALK_GREP=fix/' RUN.env"
plant P00-noscope    C00 "missing-or-empty: scope.txt"     "rm scope.txt"
plant P00-fakeesc    C00 "enum escapes.tsv:owner_ok"       "printf 'gate\tkey\treason\towner_ok\nWALK_GREP\trun\tnarrower\tok by me\n' > escapes.tsv"
# ---- C01 ----
plant P01-droppat    C01 "default patterns removed"        "delrow patterns.tsv '^ID'"
plant P01-dropset    C01 "sets/WRITE.tsv differs"          "sed -i '\$d' sets/WRITE.tsv"
plant P01-notriage   C01 "static hits without triage"      "sed -i '\$d' static-triage.tsv"
plant P01-triagetxt  C01 "enum static-triage.tsv:disposition" "sed -i '2s/\t.*/\tlooks fine/' static-triage.tsv"
plant P01-shortwhy   C01 "enum static-triage.tsv:disposition" "sed -i '2s/\t.*/\tNOT_VALUE_PATH:ok/' static-triage.tsv"
plant P01-fakefix    C01 "fabricated provenance"           "setcol prior-art.tsv PA1 fix_commit 1111111111111111111111111111111111111111"
plant P01-badbugrow  C01 "prior-art BUGFILE refs not in BUG_FILE" "setcol prior-art.tsv PA1 ref row:99"
plant P01-handtool   C01 "was not written by"              "sed -i '/^V2-TOOL-EXIT/d' static/gosec.txt"
plant P01-badcite    C01 "unresolved cite (prior-art site)" "setcol prior-art.tsv PA1 site $L:9999"
# ---- C02 ----
plant P02-rawpool    C02 "pooled flow reads a raw balance" "setcol model/flows.tsv JOIN value_read $L:$(line $L 'func (l *Ledger) Balance')"
plant P02-dropsink   C02 "WRITE-SITE COVERAGE"             "setcol model/flows.tsv JOIN sinks '$L:$(line $L 'l.Pool += amt');$L:$(line $L 'l.Shares[who] += sh')'"
plant P02-dropflow   C02 "ENTRY COVERAGE"                  "delrow model/flows.tsv '^DEP'; delrow model/grid.tsv '^DEP'"
plant P02-accNA      C02 "NA not allowed"                  "sed -i -E 's/^(XFER\tACCOUNTING\t)OPEN/\1NA/' model/grid.tsv"
plant P02-oracleb    C02 "INDEPENDENT oracle_b"            "awk -F'\t' -v OFS='\t' '\$1==\"WD\" && \$2==\"ACCOUNTING\"{\$6=\$5} {print}' model/grid.tsv > g.t && mv g.t model/grid.tsv"
plant P02-dropcell   C02 "grid cells missing"              "delrow model/grid.tsv '^WD${T}STATE_EDGE'"
plant P02-badcite    C02 "unresolved cite (value_read)"    "setcol model/flows.tsv XFER value_read $L:9999"
plant P02-panic      C02 "code-implied invariants"         "delrow model/promises.tsv '^P1'"
plant P02-nareason   C02 "bad na_reason"                   "sed -i -E 's/^(DEP\tPRICE\tNA\t-\t-\t-\t)NO_PRICE_INPUT/\1NO_ID_CONSUMED/' model/grid.tsv"
plant P02-excljunk   C02 "enum model/exclusions.tsv:reason" "printf 'WRITE\t$L:$(line $L 'l.Pool += amt')\tlooks fine\n' >> model/exclusions.tsv"
WGL="$L:$(line $L 'if l.Bal[who] < amt {')"; GTL="$L:$(line $L 'if l.Bal[from] < amt {')"; WIS="$H:$(line $H 'return l.Withdraw(')"
plant P02-idsrc      C02 "TRUSTED SOURCES: rank-4/5 guards with no idsrc row" "delrow model/idsrc.tsv '^$GTL${T}'"
plant P02-idsrcmore  C02 "lines the trusted_regex finds that no idsrc row lists" "setcol model/idsrc.tsv $WGL trusted_regex 'l[.](Withdraw|Deposit)[(]'"
plant P02-idsrcnohit C02 "trusted_regex finds no source line" "setcol model/idsrc.tsv $WGL trusted_regex 'NO_SUCH_x9'"
plant P02-idsrccell  C02 "idsrc cell is not an OPEN"        "setcol model/idsrc.tsv $WGL cell WD/ACCOUNTING"
plant P02-idsrcenum  C02 "enum model/idsrc.tsv:controller" "setcol model/idsrc.tsv $WGL controller TRUSTED"
plant P02-idsrcempty C02 "a trusted row needs"              "setcol model/idsrc.tsv $WGL assign_site -"
plant P02-idsrcnone  C02 "NONE row must have -"             "setcol model/idsrc.tsv $GTL controller PAYLOAD"
plant P02-idsrcsink  C02 "rank-4/5 sinks with no idsrc row" "delrow model/idsrc.tsv '^$L:$(line $L 'l.Bal[to] += amt')${T}'"
plant P02-idna       C02 "ID_REPLAY marked NA but"         "awk -F'\t' -v OFS='\t' '\$1==\"WD\" && \$2==\"ID_REPLAY\"{\$3=\"NA\";\$4=\"-\";\$5=\"-\";\$6=\"-\";\$7=\"NO_ID_CONSUMED\"} {print}' model/grid.tsv > g.t && mv g.t model/grid.tsv"
plant P11-runedit    C12 "C11 artifacts changed after its gate passed" "printf '\n' >> runs/T_COMBO_SE2.run"
plant P02-extmiss    C02 "EXTERNAL inputs in no dependency" "delrow model/deps.tsv '^D1'"
plant P02-statusmiss C02 "STATUS writes in no state transition" "delrow model/states.tsv '^payout${T}SET'"
plant P02-statelit   C02 "status values in the code that are no state" "sed -i 's/\tsent\t/\tdone\t/' model/states.tsv"
plant P02-deadend    C02 "dead end"                        "sed -i -E 's/^(payout\tSET\tpending\tsent\t)Y/\1N/' model/states.tsv"
plant P02-stuck      C02 "stuck risk"                      "sed -i -E 's/^SET\tLIVENESS\tOPEN\t.*/SET\tLIVENESS\tNA\t-\t-\t-\tNO_PENDING_STATE/' model/grid.tsv"
plant P02-statena    C02 "flow has state transitions but the cell is NA" "sed -i -E 's/^REQ\tSTATE_EDGE\tOPEN\t.*/REQ\tSTATE_EDGE\tNA\t-\t-\t-\tNO_STATUS_FIELD/' model/grid.tsv"
plant P02-cellna     C02 "assumption cell is not an OPEN grid cell" "setcol model/assumptions.tsv A3 cell SET/PRICE"
plant P02-depsrc     C02 "dependencies no assumption is sourced from" "setcol model/assumptions.tsv A3 source core; setcol model/assumptions.tsv A10 source core"
plant P02-seamsrc    C02 "risky seams (attacker input, no receive check)" "sed -i 's/\tSE1\t/\tcore\t/' model/assumptions.tsv"
plant P02-violator   C02 "enum model/assumptions.tsv:violator" "setcol model/assumptions.tsv A1 violator 'any signer'"
plant P02-attack     C02 "enum model/assumptions.tsv:attack" "setcol model/assumptions.tsv A1 attack poke"
plant P02-kind       C02 "enum model/assumptions.tsv:kind" "setcol model/assumptions.tsv A1 kind BELIEF"
plant P02-role       C02 "empty model/components.tsv:role" "setcol model/components.tsv core role -"
plant P02-trigger    C02 "enum model/states.tsv:trigger"  "sed -i 's/\tEXTERNAL\t/\tRELAYER\t/' model/states.tsv"
plant P02-nocomps    C02 "files in no component"           "head -1 model/components.tsv > c.t && mv c.t model/components.tsv"
plant P02-noexcl     C02 "status values in the code that are no state" "sed -i 's/\tsent\t/\tdone\t/' model/states.tsv && printf 'set\tkey\treason\n' > model/exclusions.tsv"
plant P02-ids        C02 "ID/REPLAY sites in no logical id" "delrow model/ids.tsv '^withdraw-id'"
plant P02-nocomp     C02 "files in no component"           "delrow model/components.tsv '^meta'"
plant P02-noneg      C02 "empty model/assumptions.tsv:negation" "sed -i -E 's/^(A1(\t[^\t]*){4}\t)[^\t]*/\1-/' model/assumptions.tsv"
plant P02-guardcmt   C02 "flows.guards cites a comment"     "setcol model/flows.tsv XFER guards $L:$(line $L '// Transfer moves')"
plant P02-guardbad   C02 "unresolved cite (guard)"          "setcol model/flows.tsv XFER guards $L:9999"
plant P02-guardnone  C02 "empty model/flows.tsv:guards"     "setcol model/flows.tsv XFER guards -"
plant P02-knownbug   C02 "KNOWN-BUG FLOOR"                  "setcol prior-art.tsv PA1 site $L:$(line $L 'func (l *Ledger) save()') && '$GATE' \$PWD C01"
plant P02-livemiss   C02 "LIVE MINING: cells no live-mined property covers" "delrow model/mined.tsv '^M1'"
plant P02-livestate  C02 "live status values that are no state of machine payout" "lv_lost"
plant P02-liveedit   C02 "live file changed after it was pulled" "sed -i 's/\t500\$/\t50/' live/payout.tsv"
plant P02-liveq      C02 "query file changed after the pull" "printf 'x\n' >> live/payout.q"
plant P02-livefail   C02 "pull failed (exit 1)"             "lv_fail"
plant P02-livegone   C02 "live/balances.tsv missing"        "rm live/balances.tsv"
plant P02-liveNA     C02 "live-mined property lands in a cell that is not OPEN" "setcol model/mined.tsv M7 cells DEP/PRICE"
plant P02-livekind   C02 "UNIQUE needs column ID_REPLAY"    "setcol model/mined.tsv M2 cells WD/ACCOUNTING"
plant P02-noliveok   C02 "NO_LIVE expect must be"           "setcol model/mined.tsv M7 expect lazy"
# ---- C02P ----
plant P2P-noproofs   C02P "missing-or-empty: props/proofs.tsv" "rm props/proofs.tsv"
plant P2P-onesub     C02P "MAIN with 1 SUBs"                "delrow props/invariants.tsv '^S2${T}'"
plant P2P-floor      C02P "below the floor"                 "setcol props/invariants.tsv S1 statement 'owner check at ledger/ledger.go:60'"
plant P2P-mainflow   C02P "rank-4/5 flows under no MAIN"    "setcol props/invariants.tsv I1 flows 'DEP;JOIN;REQ;SET'"
plant P2P-kind       C02P "value kinds with no MAIN"        "setcol props/invariants.tsv I1 flows 'XFER;WD;REQ;SET'"
plant P2P-adv        C02P "enum props/invariants.tsv:adversary" "setcol props/invariants.tsv S1 adversary 'anyone'"
plant P2P-guard      C02P "rank-4/5 guards never negated"   "delrow props/breaks.tsv '^B3${T}'"
plant P2P-rule       C02P "rules never negated"             "delrow props/breaks.tsv '^B7${T}'"
plant P2P-hostile    C02P "no HOSTILE_PATCH break row"      "delrow props/breaks.tsv '^B10${T}'"
plant P2P-nonefound  C02P "NONE_FOUND needs"                "setcol props/breaks.tsv B2 result 'NONE_FOUND:no'"
plant P2P-quote      C02P "not word for word"               "setcol props/rules.tsv R5 quote 'Anyone may move it freely.'"
plant P2P-promise    C02P "C02 promises with no rule"       "delrow props/rules.tsv '^P4${T}'"
plant P2P-unit       C02P "not code units"                  "delrow props/code.tsv 'Withdraw'"
plant P2P-badunit    C02P "no such function"                "setcol props/code.tsv ledger/ledger.go::Withdraw unit ledger/ledger.go::Withdraw2"
plant P2P-against    C02P "against must be"                 "sed -i -E 's/^(S2\t2\t[^\t]*\t[^\t]*\t)[^\t]*/\1it is fine/' props/proofs.tsv"
plant P2P-children   C02P "no 'CHILDREN:"                   "delrow props/proofs.tsv '^I1${T}'"
plant P2P-leaf       C02P "leaf invariants with no code step" "delrow props/proofs.tsv '^S2${T}'"
plant P2P-leafunit   C02P "leaf invariants no code unit enforces" "sed -i 's/\tS1;S2\t/\tS1\t/' props/code.tsv"
plant P2P-leafbreak  C02P "leaf invariants with no break row" "sed -i -E 's/^(B[247]\t)S2\t/\1S1\t/' props/breaks.tsv"
plant P2P-gapstep    C02P "GAP proof steps with no gaps.tsv row" "delrow props/gaps.tsv '^G1${T}'"
plant P2P-instance   C02P "INSTANCE results with no gaps.tsv row" "delrow props/gaps.tsv '^G2${T}'"
plant P2P-readback   C02P "does not match its item text"    "sed -i '1s/(.*)/(something else entirely)/' props/runs/rule/b1.md"
plant P2P-unaudited  C02P "items with no AUDITED readback"  "sed -i '1d' props/runs/break/b1.md"
plant P2P-bigbatch   C02P "batch of"                        "cat props/runs/break/b2.md >> props/runs/break/b1.md && rm props/runs/break/b2.md"
plant P2P-parent     C02P "a parent and its own child in one batch" "cat props/runs/proof/b1.md >> props/runs/proof/b2.md && rm props/runs/proof/b1.md"
plant P2P-round      C02P "run another round"               "sed -i '\$d' props/rounds.tsv"
plant P2P-roundcnt   C02P "differs from the lists now"      "delrow props/breaks.tsv '^B9${T}'; sed -i '/^B9 /d' props/runs/break/*.md"
plant P2P-blind      C02P "does not walk these MAIN"        "sed -i 's/^I1 //' props/blindspots.md"
plant P2P-logsweep   C02P "logsweep.md needs"               "echo 'looked' > props/logsweep.md"
plant P04-prop       C04  "invariant-proof gaps not dispatched" "delrow dispatch.tsv '^G1${T}'"
plant P08-blindgap   C08  "blindspot gaps not dispatched"   "printf 'BG1\tS2\tblindspot\t-\tJOIN rounding mints\n' >> council/blindspot-gaps.tsv"
plant P08-blindmd    C08  "missing-or-empty: council/blindspots.md" "rm council/blindspots.md"
plant P12-construct  C12  "needs '# CONSTRUCT:"             "sed -i '/^# CONSTRUCT/d' adj/L1/siblings.tsv"
plant P12-calib      C12  "CALIBRATION: the sweep does not mark" "sed -i 's/\tSELF\$/\tSAFE:pinned to the signer upstream/' adj/L1/siblings.tsv"
# ---- C03 ----
plant P03-verdictcol C03 "header council/s1-rows.tsv"      "sed -i '1s/\$/\tverdict/' council/s1-rows.tsv"
plant P03-seat       C03 "seat D_SABOTEUR produced no row" "sed -i 's/D_SABOTEUR/A_ECONOMIST/' council/s1-rows.tsv"
plant P03-hicell     C03 "rank-4/5 OPEN cells with no hypothesis" "delrow council/s1-rows.tsv '^H7'"
plant P03-noattack   C03 "assumptions no hypothesis attacks" "setcol council/s1-rows.tsv H5 a_ref -"
plant P03-newfile    C03 "value files changed since the prior audit with no hypothesis" "sed -i -E 's#\tledger/ledger\.go:[0-9]+\t#\tledger/handler.go:9\t#' council/s1-rows.tsv"
plant P03-seed       C03 "no hypothesis seeded from STATIC" "sed -i 's/\tSTATIC\t/\tMODEL\t/' council/s1-rows.tsv"
plant P03-noseatfile C03 "missing-or-empty: council/s1-seat-C.md" "rm council/s1-seat-C.md"
# ---- C04 ----
plant P04-cell       C04 "OPEN grid cells not dispatched"  "delrow dispatch.tsv '^WD/ATOMICITY'"
plant P04-hyp        C04 "hypotheses not dispatched"       "delrow dispatch.tsv '^H3'"
plant P04-manualhi   C04 "rank-4/5 cells sent to MANUAL_TRACE" "sed -i -E 's#^(XFER/ATOMICITY\tCELL\t)TEST\tT_XFER_ATOM\t-#\1MANUAL_TRACE\tT_XFER_ATOM\tNO_HARNESS#' dispatch.tsv"
plant P04-whytext    C04 "why must be an enum"             "sed -i -E 's#^(JOIN/PRICE\tCELL\tMANUAL_TRACE\tM_JOIN_PRICE\t).*#\1too hard#' dispatch.tsv"
plant P04-routing    C04 "routing.tsv is not the computed routing" "delrow routing.tsv '^S1.1'"
plant P04-static     C04 "static hits marked DISPATCH but not dispatched" "delrow dispatch.tsv '${T}STATIC${T}'"
GWL="$L:$(line $L 'if l.Processed[id] {')"
plant P04-guard      C04 "rank-4/5 flow guards not dispatched" "delrow dispatch.tsv '^$GWL${T}GUARD'"
plant P04-guardman   C04 "rank-4/5 cells sent to MANUAL_TRACE" "sed -i -E 's#^($GWL\tGUARD\t)TEST\tT_WD_REPLAY\t-#\1MANUAL_TRACE\tT_WD_REPLAY\tNO_HARNESS#' dispatch.tsv"
plant P04-mined      C04 "live-mined violations not dispatched (kind MINED): 1 missing, e.g. M4" "delrow dispatch.tsv '^M4${T}'"
plant P04-livedup    C04 "live-mined violations not dispatched (kind MINED): 1 missing, e.g. M2" "lv_dup && relock"
plant P04-liveneg    C04 "live-mined violations not dispatched (kind MINED): 1 missing, e.g. M6" "lv_neg && relock"
plant P04-livesum    C04 "live-mined violations not dispatched (kind MINED): 1 missing, e.g. M5" "lv_sum && relock"
plant P04-idsrc      C04 "risky trusted-value sources not dispatched" "setcol model/idsrc.tsv $WGL scope CARRIED && relock"
plant P04-idsrcpay   C04 "risky trusted-value sources not dispatched" "setcol model/idsrc.tsv $WGL controller PAYLOAD && printf '%s\tCALLER_FIELD\tanyone who sends the op\tYES\t-\n' '$WGL' >> model/callers.tsv && relock"
plant P04-idsrcman   C04 "rank-4/5 cells sent to MANUAL_TRACE" "setcol model/idsrc.tsv $WGL scope CARRIED && relock && printf '$WIS\tIDSRC\tMANUAL_TRACE\tT_WD_PRIV\tNO_HARNESS\n' >> dispatch.tsv"
# ---- C05 ----
plant P05-mutfar     C05 "mutant breaks none of"            "sed -i 's#^mutant_diff=.*#mutant_diff=mut/JoinAcc.diff#' runs/T_XFER_ACC.run"
plant P05-guardmut   C05 "mutant does not break guard"      "sed -i 's#^mutant_diff=.*#mutant_diff=mut/WdAcc.diff#' runs/T_WD_REPLAY.run"
plant P05-idsrcmut   C05 "mutant does not change trusted-value source" "setcol model/idsrc.tsv $WGL scope CARRIED && relock && printf '$WIS\tIDSRC\tTEST\tT_WD_PRIV\t-\n' >> dispatch.tsv && '$GATE' \$PWD C04"
plant P05-novalread  C05 "test never reads Balance, the flow value_read" "sed -i 's/l\.Balance(\"a\") != 30/false/' tests/v2_wd_replay_test.go && sed -i 's/^calls=.*/calls=Withdraw/' runs/T_WD_REPLAY.run"
plant P05-shadow     C05 "SHADOW: test redeclares Transfer" "printf '\nfunc Transfer(a, b, c string, n int64) error { return nil }\n' >> tests/v2_xfer_acc_test.go"
plant P05-noimport   C05 "test does not import"            "sed -i 's#example.com/minibank/ledger#example.com/other/ledger#' tests/v2_wd_acc_test.go"
plant P05-stale      C05 "stale log"                       "printf '\n// tweak\n' >> tests/v2_wd_acc_test.go"
plant P05-noexcur    C05 "no excursion"                    "sed -i '/V2-EXCURSION/d' tests/v2_wd_acc_test.go && '$GATE' \$PWD run T_WD_ACC main && '$GATE' \$PWD run T_WD_ACC mutant"
plant P05-mutsurv    C05 "mutant survived"                 "cp '$W/repo/$L' m.go && sub m.go 'errors.New(\"amount\")' 'errors.New(\"amt\")' && { diff -u --label a/$L --label b/$L '$W/repo/$L' m.go > mut/WdAcc.diff || true; } && rm m.go && '$GATE' \$PWD run T_WD_ACC mutant"
plant P05-norec      C05 "dispatched rows with no run record" "rm runs/T_WD_ATOM.run"
plant P05-nolog      C05 "T_WD_ACC"                        "rm runs/T_WD_ACC.main.log"
plant P05-nocontrol  C05 "no passing legit-flow control"   "rm runs/T_XFER_PRIV.control.log"
plant P05-rawtest    C05 "raw balance hides share theft"   "sed -i 's/ShareValue/Balance/g' tests/v2_join_acc_test.go runs/T_JOIN_ACC.run"
plant P05-nocall     C05 "test never calls ShareValue"     "sed -i 's/ShareValue/Balance/g' tests/v2_join_acc_test.go"
plant P05-manualfree C05 "manual trace needs"              "sed -i 's/^why=.*/why=hard/' runs/M_DEP_ACC.run"
RERUN_PLANT=50 plant P05-fakelog C05 "RERUN T_XFER_PRIV"    "sed -i 's/^--- FAIL: TestXferOnlyOwner /--- PASS: TestXferOnlyOwner /' runs/T_XFER_PRIV.main.log && cp runs/T_WD_ACC.mutant.log runs/T_XFER_PRIV.mutant.log && sed -i 's/TestWdDebits/TestXferOnlyOwner/g' runs/T_XFER_PRIV.mutant.log && echo mutant_diff=mut/XferTwin.diff >> runs/T_XFER_PRIV.run"
# ---- C06 ----
plant P06-title      C06 "TITLE-LEVEL"                     "setcol priorfix.tsv PA1 m_funcs '$L::Withdraw' && setcol priorfix.tsv PA1 verdict COVERED"
plant P06-verdict    C06 "verdict COVERED, computed PARTIAL" "setcol priorfix.tsv PA1 verdict COVERED"
plant P06-ffuncs     C06 "f_funcs != funcs the fix commit changed" "setcol priorfix.tsv PA1 f_funcs '$L::Deposit'"
plant P06-mfake      C06 "m_func not found at TARGET_COMMIT" "setcol priorfix.tsv PA1 m_funcs '$L::Withdraw;$L::Ghost'"
plant P06-canary     C06 "CANARY MISSED"                   "setcol sweeps.tsv SW1 regex 'Processed\\[[a-z]+\\] == true'"
plant P06-hits       C06 "!= recomputed hits"              "sed -i '\$d' sweeps/SW1.hits"
plant P06-reqsweep   C06 "required shape sweeps missing"   "delrow sweeps.tsv '^SW1'"
plant P06-triage     C06 "enum sweeps-triage.tsv:disposition" "sed -i '2s/\t.*/\tlooks fine/' sweeps-triage.tsv"
plant P06-nosearch   C06 "NO_SITE needs a search file written by" "rm backstop/S1.1.txt"
plant P06-nobackstop C06 "routed catalog children with no backstop row" "delrow backstop.tsv '^S1.1'"
plant P06-canaryrepo C06 "canary repo" "setcol sweeps.tsv SW1 canary_repo nosuchrepo"
plant P00-canaryroot C00 "CANARY_ROOT is not a directory" "sed -i 's|^CANARY_ROOT=.*|CANARY_ROOT=/nonexistent|' RUN.env"
plant P01-toolbare   C01 "static tool fooscan never ran"   "sed -i 's/^STATIC_TOOLS=\\(.*\\)/STATIC_TOOLS=\\1 fooscan/' RUN.env && printf 'V2-TOOL-CMD fooscan\\nV2-TOOL-UNKNOWN fooscan: no invocation\\nV2-TOOL-EXIT 1\\n' > static/fooscan.txt"
plant P00-canaryhdr  C00 "canaries.tsv header must be"     "mkdir -p badcan && printf 'sweep\tsite\n' > badcan/canaries.tsv && sed -i \"s|^CANARY_ROOT=.*|CANARY_ROOT=\$PWD/badcan|\" RUN.env"
plant P06-nocanary   C06 "has no canary in CANARY_ROOT/canaries.tsv" "mkdir -p nocan && sed -i \"s|^CANARY_ROOT=.*|CANARY_ROOT=\$PWD/nocan|\" RUN.env && setcol sweeps.tsv SW1 canary_repo - && setcol sweeps.tsv SW1 canary_commit NONE && setcol sweeps.tsv SW1 canary_site -"
plant P00-classlang C00 "but RUN.env has LANG=sol" "sed -i 's/^LANG=.*/LANG=sol/' RUN.env"
plant P00-reqcomp  C00 "required competitor comp not in COMPETITORS" "sed -i 's/^COMPETITORS=.*/COMPETITORS=NONE/' RUN.env"
plant P00-reqtool  C00 "required static tool gosec not in STATIC_TOOLS" "sed -i 's/^STATIC_TOOLS=.*/STATIC_TOOLS=staticcheck/' RUN.env"
plant P06-skipped  C06 "SKIPPED needs the owner escape METHOD_SKIP" "setcol backstop.tsv S1.1 result SKIPPED"
plant P00-walkon   C00 "the competitor walk runs only when the owner asks" "delrow escapes.tsv '^WALK_ON'"
plant P00-walkbad  C00 "COMMIT_WALK must be YES|NO" "sed -i 's/^COMMIT_WALK=.*/COMMIT_WALK=maybe/' RUN.env"
plant P06-narrow     C06 "required sweeps changed (regex and pathspec" "setcol sweeps.tsv SW1 pathspec ledger/handler.go"
plant P06-childroute C06 "routed catalog children with no backstop row" "delrow backstop.tsv '^S2.1'"
plant P06-fakesearch C06 "NO_SITE needs a search file written by" "echo 'git grep -n smoke . -> 0 hits' > backstop/S1.1.txt"
plant P09-promise    C09 "assumptions / promises / s2 plans never negated" "delrow deviation.tsv '^D5'"
plant P06-nopf       C06 "prior FIXED findings with no fix-vs-mechanism row" "delrow priorfix.tsv '^PA1'"
plant P06-nopremise  C06 "clean result needs premise_negated" "setcol backstop.tsv S1.1 premise_negated -"
plant P06-nodisp     C06 "needs a PRIORFIX dispatch row"   "delrow dispatch-C06.tsv '^PA1'"
# ---- C07 ----
plant P07-owed       C07 "COMMIT WALK: commits in the denominator not walked" "delrow commitwalk/rows.tsv '^comp'"
plant P07-nodisp     C07 "walk YES/UNSURE not dispatched"  "delrow dispatch-C07.tsv 'COMMITWALK'"
plant P07-nowhy      C07 "walk NO rows need why_not"       "sed -i -E 's/^(comp\t[0-9a-f]+\t[^\t]*\t)YES/\1NO/' commitwalk/rows.tsv"
# ---- C08 ----
plant P08-missing    C08 "STAGE 2: input items no s2 row addresses" "delrow council/s2-rows.tsv '${T}H3${T}'"
plant P08-killnorun  C08 "KILL_RAN run is not HOLDS"       "sed -i -E 's/^(S2-1\tH1\t)CARRY/\1KILL_RAN:T_XFER_PRIV/' council/s2-rows.tsv"
plant P08-undisp     C08 "not dispatched"                  "sed -i -E 's/^(S2-2\tH2\tCARRY\t[^\t]*\t-\t).*/\1H99/' council/s2-rows.tsv"
plant P08-noplan     C08 "empty plan"                      "sed -i -E 's/^(S2-2\tH2\tCARRY\t)[^\t]*/\1-/' council/s2-rows.tsv"
plant P08-noseat     C08 "missing-or-empty: council/s2-seat-D.md" "rm council/s2-seat-D.md"
# ---- C09 ----
plant P09-neg        C09 "DEVIATION: assumptions / promises / s2 plans never negated" "delrow deviation.tsv '^D1'"
plant P09-comment    C09 "guard_site is a comment line"    "setcol deviation.tsv D2 guard_site $L:$(line $L '// Withdraw pays')"
plant P09-combos     C09 "combos.tsv is not the computed"  "sed -i '\$d' combos.tsv"
plant P09-dispo      C09 "pairs/triples not dispatched as their own COMBO row" "delrow dispatch-C09.tsv '^P-SE2'"
plant P09-borrow     C09 "pairs/triples not dispatched as their own COMBO row" "sed -i 's/^P-SE2\t/XFER-COPY\t/' dispatch-C09.tsv"
plant P09-seam       C09 "never drives seam SE2"           "sed -i 's/^calls=.*/calls=Withdraw;Balance/' runs/T_COMBO_SE2.run"
plant P09-noguard    C09 "NO_GUARD rows not dispatched"    "setcol deviation.tsv D1 dispatch_ref H99"
# ---- C10 ----
plant P10-dispo      C10 "chain paths not dispositioned"   "sed -i '\$d' chains/paths-dispo.tsv"
plant P10-node       C10 "CHAINS: candidates (incl. killed) missing" "delrow chains/nodes.tsv '^H3'"
plant P10-var        C10 "chain state vars not in the code" "setcol chains/nodes.tsv H2 pre_vars Reserves"
plant P10-paths      C10 "is not the computed backward search" "sed -i '\$d' chains/paths.tsv"
plant P10-escal      C10 "VIOLATED runs with no seam escalation" "delrow escalation.tsv '^T_XFER_PRIV'"
plant P10-broken     C10 "BROKEN link is not a step of that path" "sed -i -E '2s/BROKEN:[^:]*:/BROKEN:H1>H7:/' chains/paths-dispo.tsv"
plant P10-runref     C10 "paths marked RUN with no PATH dispatch row" "sed -i '2s/\tBROKEN:.*/\tRUN/' chains/paths-dispo.tsv"
plant P10-noterm     C10 "no terminal node"                "sed -i -E 's/\tY\$/\tN/' chains/nodes.tsv"
# ---- C11 ----
plant P11-prov       C11 "does not exist (fabricated?)"    "setcol ledger.tsv L1 provenance 2222222222222222222222222222222222222222"
plant P11-dropviol   C11 "VIOLATED runs dropped from the ledger" "setcol ledger.tsv L1 run_ref T_XFER_ACC && setcol ledger.tsv L2 run_ref T_XFER_ACC && setcol ledger.tsv L50 run_ref T_XFER_ACC && setcol ledger.tsv L51 run_ref T_XFER_ACC"
plant P11-killnorun  C11 "kill_run not HOLDS"              "setcol ledger.tsv L1 status KILLED && setcol ledger.tsv L1 kill_guard $L:$(line $L 'if l.Bal[from] < amt {')"
plant P11-killcmt    C11 "KILLED needs kill_guard code line" "setcol ledger.tsv L1 status KILLED && setcol ledger.tsv L1 kill_guard $L:$(line $L '// Transfer moves') && setcol ledger.tsv L1 kill_run T_XFER_ACC"
plant P11-holdslie   C11 "status HOLDS but run M_JOIN_ATOM" "setcol ledger.tsv L18 status HOLDS"
plant P11-priorref   C11 "prior_ref required"              "setcol ledger.tsv L9 prior_ref -"
plant P11-dupfix     C11 "two live rows share a fix_site"  "setcol ledger.tsv L4 status HOLDS && setcol ledger.tsv L4 merged_into -"
plant P11-norow      C11 "dispatch rows with no ledger row" "delrow ledger.tsv '^L22'"
plant P11-nonext     C11 "UNDECIDED needs why enum + next_run" "setcol ledger.tsv L20 next_run -"
plant P11-mergefs    C11 "MERGED into a row with a different fix_site" "setcol ledger.tsv L2 merged_into L3"
# ---- C12 ----
plant P12-disguise   C12 "non-allowlisted fields"          "printf 'severity_guess\tHIGH\n' >> adj/L1/packet.tsv"
plant P12-selfharm   C12 "attacker == victim"              "sed -i 's/^attacker\tmallory/attacker\tvictim/' adj/L1/packet.tsv"
plant P12-entry      C12 "must start at an ENTRY point"    "sed -i -E 's/^(call_chain\t)[^;]*;/\1/' adj/L1/packet.tsv"
plant P12-livediff   C12 "live_diff must be NOT_TOUCHES"   "sed -i 's/^live_diff\t.*/live_diff\tTOUCHES/' adj/L1/packet.tsv"
plant P12-adv        C12 "adversary must be SURVIVES"      "sed -i 's/^adversary\t.*/adversary\tNOT_RUN/' adj/L1/verdict.tsv"
plant P12-advbroke   C12 "adversary BROKE it"              "sed -i 's/^adversary\t.*/adversary\tBROKEN:victim signed it in the test/' adj/L1/verdict.tsv"
plant P12-calpick    C12 "CALIBRATION rows picked by the gate missing" "sed -i '2s/^[^\t]*/3/' adj/CALIBRATION.tsv"
plant P12-calkill    C12 "KILLED a known-real bug"         "sed -i '2s/SURVIVES/KILLED/' adj/CALIBRATION.tsv"
plant P12-twin       C12 "GUARD-TESTED"                    "rm runs/T_XFER_PRIV.twin.log"
plant P12-delta      C12 "VALUE-DELTA"                     "sed -i 's/^after\t.*/after\t100/' adj/L1/packet.tsv"
plant P12-comment    C12 "CODE-NOT-COMMENT"                "sed -i 's#^cited_lines\t.*#cited_lines\t$L:$(line $L '// Transfer moves')#' adj/L1/packet.tsv"
plant P12-nopacket   C12 "missing-or-empty: adj/L1/packet.tsv" "rm adj/L1/packet.tsv"
plant P12-sev        C12 "severity enum"                   "sed -i 's/^severity\t.*/severity\tSEVERE/' adj/L1/verdict.tsv"
plant P12-reach      C12 "reach_history needs"             "rm evidence/L1-history.txt"
plant P12-acct       C12 "attacker/victim accounts not in the repro test" "sed -i 's/^attacker\tmallory/attacker\teve/' adj/L1/packet.tsv"
plant P12-acctsub     C12 "attacker/victim accounts not in the repro test" "sed -i 's/^attacker\tmallory/attacker\tmall/' adj/L1/packet.tsv"
plant P12-ladder     C12 "worst_ladder must list"          "sed -i 's/^worst_ladder\t.*/worst_ladder\tFREEZE/' adj/L1/verdict.tsv"
plant P12-solo       C12 "adversary_mode must be SOLO"     "sed -i 's/^adversary_mode\t.*/adversary_mode\tAGENT/' adj/L1/verdict.tsv"
# ---- C13 ----
plant P13-bugfile    C13 "not in BUG_FILE"                 "cp '$W/bugs.md' bugs.md.keep; sed -i 's#^BUG_FILE=.*#BUG_FILE='\$PWD'/bugs.md.keep#' RUN.env; sed -i '/SMOKE-1\\/L1 /d' bugs.md.keep; (cd locks && sha256sum -c --quiet C00.sha256 >/dev/null 2>&1) || (cd \$PWD && sha256sum RUN.env scope.txt > locks/C00.sha256)"
# ---- added checks: fork, saturation, fuzz depth, provenance, prior-art loci ----
C2="$(git -C "$W/repo" rev-parse HEAD)"; DH1="$(printf 'smoke-node %s' "$C2" | sha256sum | cut -c1-64)"
WIS="$H:$(line $H 'return l.Withdraw(')"; HCM="$H:$(line $H '// Handle routes one op')"; X1L="$L:$(line $L 'l.Bal[from] -= amt')"; GTL="$L:$(line $L 'if l.Bal[from] < amt {')"
EW="$H:$(line $H 'case "bank.withdraw"')"; EJ="$H:$(line $H 'case "bank.join"')"; TRF="$L:$(line $L 'func (l *Ledger) Transfer')"; TCM="$L:$(line $L '// Transfer moves')"
plant P00-upstream   C00 "UPSTREAM_COMMIT must be NONE"    "sed -i 's/^UPSTREAM_COMMIT=.*/UPSTREAM_COMMIT=abc123/' RUN.env"
plant P00-noupstream C00 "RUN.env: UPSTREAM_COMMIT missing" "sed -i '/^UPSTREAM_COMMIT=/d' RUN.env"
plant P00-satenum    C00 "SATURATION must be FRESH|WORKED|SATURATED" "sed -i 's/^SATURATION=.*/SATURATION=MAYBE/' RUN.env"
plant P00-saturated  C00 "SATURATION=SATURATED needs the owner go" "sed -i 's/^SATURATION=.*/SATURATION=SATURATED/' RUN.env"
plant P00-fuzzlow    C00 "FUZZ_EXECS below 1000000 needs"  "echo FUZZ_EXECS=1000 >> RUN.env"
plant P01-forkdelta  C01 "sets/fork-delta.txt is not git diff" "echo ledger/handler.go >> sets/fork-delta.txt"
plant P01-cfuncs     C01 "sets/commit-funcs.tsv is not the recomputed" "delrow sets/commit-funcs.tsv 'Withdraw'"
plant P01-authors    C01 "sets/author-overlap.tsv is not the recomputed" "delrow sets/author-overlap.tsv 'Withdraw'"
plant P01-noprov     C01 "missing-or-empty: provenance.tsv" "rm provenance.tsv"
plant P01-provhand   C01 "must be prov/<name>.tsv written by" "setcol provenance.tsv node deployed live/node.tsv"
plant P01-provsha    C01 "has no sha256 rows"              "\"\$GATE\" \"\$PWD\" prov nosha \"printf 'instance\tdigest\nn1\t$DH1\n'\"; setcol provenance.tsv node deployed prov/nosha.tsv"
plant P01-provcommit C01 "rebuild query does not name MAINNET_COMMIT" "\"\$GATE\" \"\$PWD\" prov rb2 \"printf 'sha256\n$DH1\n'\"; setcol provenance.tsv node rebuilt prov/rb2.tsv"
plant P01-provdrift  C01 "static hits without triage"      "\"\$GATE\" \"\$PWD\" prov dp2 \"printf 'instance\tsha256\nn1\t$DH1\nn2\t${DH1//[0-9]/0}\n'\"; setcol provenance.tsv node deployed prov/dp2.tsv"
plant P01-provtriage C01 "a deployed hash no rebuild matches must be DISPATCH" "\"\$GATE\" \"\$PWD\" prov dp2 \"printf 'instance\tsha256\nn1\t$DH1\nn2\t${DH1//[0-9]/0}\n'\"; setcol provenance.tsv node deployed prov/dp2.tsv; printf 'prov:node:%s\tNOT_VALUE_PATH:old instance, ignore it\n' '${DH1//[0-9]/0}' >> static-triage.tsv"
plant P01-locus      C01 "prior-art loci not searched"     "delrow prior-art-search.tsv '^WEB'"
# ---- added checks: model (read in full, assumption floor, seams, intent, secrets, callers) ----
plant P02-notread    C02 "RANK-4/5 FILES NOT READ IN FULL" "rm reads.log"
plant P02-readold    C02 "RANK-4/5 FILES NOT READ IN FULL" "sed -i -E 's/ [0-9a-f]{64}\$/ 0000/' reads.log"
plant P02-floorcat   C02 "no LIFECYCLE assumption"         "delrow model/assumptions.tsv '^A7'"
plant P02-floorn     C02 "assumptions (floor 6)"           "delrow model/assumptions.tsv '^A9'"
plant P02-nareason   C02 "set ASSUMPTION takes exactly the reason NA:" "printf 'ASSUMPTION\tcore:LIFECYCLE\tshort\n' >> model/exclusions.tsv"
plant P02-nakey      C02 "ASSUMPTION exclusion key must be" "printf 'ASSUMPTION\tnosuch:LIFECYCLE\tNA:no such component exists here\n' >> model/exclusions.tsv"
plant P02-intent     C02 "INTENT: rank-4/5 flows with no INTENT promise" "delrow model/promises.tsv '^P4'"
plant P02-intentsrc  C02 "INTENT: rank-4/5 flows with no INTENT promise" "setcol model/promises.tsv P3 source '$X1L'"
plant P02-seamassume C02 "seams with value, attacker input or a runtime crossing that no assumption" "sed -i 's/\tSE2\t/\tcore\t/' model/assumptions.tsv"
plant P02-crossrt    C02 "CROSS-RUNTIME seams with no TRUST assumption" "setcol model/seams.tsv SE2 cross_runtime Y"
plant P02-crossenum  C02 "enum model/seams.tsv:cross_runtime" "setcol model/seams.tsv SE1 cross_runtime MAYBE"
plant P02-nosecrets  C02 "missing-or-empty: model/secrets.tsv" "rm model/secrets.tsv"
plant P02-secretfile C02 "a FILE secret needs its file mode" "setcol model/secrets.tsv relayer-key storage FILE"
plant P02-secretin   C02 "secrets inputs that are no seam_id or dep_id" "setcol model/secrets.tsv relayer-key inputs SE9"
plant P02-secretcgo  C02 "secrets native entries that are no cgo:<pkg> static hit" "setcol model/secrets.tsv relayer-key native cgo:libfoo"
plant P02-secretcomp C02 "KEYS components with no secrets row" "setcol model/secrets.tsv relayer-key comp handler"
plant P02-nocallers  C02 "missing-or-empty: model/callers.tsv" "rm model/callers.tsv"
plant P02-callerpath C02 "CALLERS: caller paths the trusted sources imply" "delrow model/callers.tsv 'DELEGATED.*$WIS'"
plant P02-callercode C02 "NO needs the code line that stops an outsider" "sed -i '0,\\#$WIS;#s##$HCM;#' model/callers.tsv"
plant P02-callerlive C02 "NO needs a live pull of who holds that authority" "sed -i '0,/;live\/auths.tsv/s///' model/callers.tsv"
plant P02-callerenum C02 "enum model/callers.tsv:path"     "sed -i '0,/\tKEY_FULL\t/s//\tANYONE\t/' model/callers.tsv"
# ---- added checks: plans (seeds, open columns, label effect, author overlap, fork delta) ----
plant P03-transport  C03 "no hypothesis seeded from TRANSPORT" "setcol council/s1-rows.tsv H4 seed MODEL"
plant P03-primitive  C03 "no hypothesis seeded from PRIMITIVE" "setcol council/s1-rows.tsv H6 seed MODEL"
plant P03-opencol    C03 "columns with an OPEN cell and no plan" "delrow council/s1-rows.tsv '^H10'"
plant P03-aref       C03 "plan attacks an unknown assumption" "setcol council/s1-rows.tsv H1 a_ref 'A1;A99'"
plant P03-label      C03 "LABEL-EFFECT"                     "awk -F'\t' '\$4!=\"WD\"' council/s1-rows.tsv > x.t && mv x.t council/s1-rows.tsv"
plant P03-authors    C03 "AUTHOR OVERLAP"                   "awk -F'\t' '\$4!=\"WD\"' council/s1-rows.tsv > x.t && mv x.t council/s1-rows.tsv"
plant P03-forkdelta  C03 "FORK-DELTA"                       "awk -F'\t' -v OFS='\t' -v h='$WIS' 'NR>1{\$6=h; \$10=\"UNGUARDED\"} {print}' council/s1-rows.tsv > x.t && mv x.t council/s1-rows.tsv"
plant P04-calleryes  C04 "caller paths an outsider can or may use (YES / UNKNOWN) not dispatched" "sed -i '0,/\tNO\t/s//\tYES\t/' model/callers.tsv && relock"
plant P04-secretrd   C04 "secret files readable by group or others not dispatched" "setcol model/secrets.tsv relayer-key storage FILE && setcol model/secrets.tsv relayer-key perms 0644 && relock"
plant P04-callerlane C04 "GUARD / IDSRC / CALLER rows need a TEST or FUZZ run" "printf 'x@KEY_FULL\tCALLER\tDEVNET\tT_XFER_PRIV\t-\n' >> dispatch.tsv"
# ---- added checks: runs (authorized control, fuzz depth) ----
plant P05-noctl      C05 "guard run has no passing authorized control" "sed -i '/^control_/d' runs/T_WD_REPLAY.run"
plant P05-ctlfail    C05 "guard run has no passing authorized control" "sed -i 's/^control_test=.*/control_test=TestWdNoSuchLegit/' runs/T_WD_REPLAY.run"
plant P05-fuzzshallow C05 "fuzz too shallow"                "sed -i 's/V2-FUZZ-EXECS=[0-9]*/V2-FUZZ-EXECS=999/' runs/T_XFER_ACC.main.log"
# ---- money accounting: a stateful fuzz campaign with call sequences, never one test ----
plant P04-acctest    C04 "ACCOUNTING cells need a stateful fuzz campaign" "sed -i 's/^WD\/ACCOUNTING\tCELL\tFUZZ/WD\/ACCOUNTING\tCELL\tTEST/' dispatch.tsv"
plant P05-accseq     C05 "accounting fuzz must run call sequences" "sed -i 's/ V2-FUZZ-SEQ=[0-9]*//' runs/T_WD_ACC.main.log"
plant P05-acclane    C05 "accounting HOLDS needs a stateful fuzz campaign" "sed -i 's/^lane=FUZZ/lane=TEST/' runs/T_JOIN_ACC.run"
# ---- added checks: methods that must run, every fix commit, siblings ----
plant P06-mustrun    C06 "is a method that must RUN here"  "\"\$GATE\" \"\$PWD\" search S2.1 'smoke-child-two' . >/dev/null; setcol backstop.tsv S2.1 result NO_SITE && setcol backstop.tsv S2.1 search_file backstop/S2.1.txt"
plant P06-ransite    C06 "no RAN run calls its function"   "setcol backstop.tsv S2.1 sites '$X1L'"
plant P06-ransites   C06 "a required method's RAN row names the sites" "setcol backstop.tsv S2.1 sites -"
plant P06-ranholds   C06 "RAN run T_WD_REPLAY_X is not HOLDS" "setcol backstop.tsv S2.1 result 'RAN:T_JOIN_ACC;T_WD_REPLAY_X'"
plant P06-fixrow     C06 "fix commits since the prior audit that changed a value function with no fix-vs-mechanism row" "setcol priorfix.tsv PA1 fix_commit $C1"
plant P06-siblings   C06 "priorfix siblings must be"       "setcol priorfix.tsv PA1 siblings NONE"
plant P06-sibbad     C06 "priorfix siblings must be"       "setcol priorfix.tsv PA1 siblings '$L:9999'"
plant P06-taintnone  C06 "taint_regex empty"               "setcol priorfix.tsv PA1 taint_regex -"
plant P06-taintoff   C06 "taint_regex hits no function the fix changed" "setcol priorfix.tsv PA1 taint_regex 'r.Status = '"
plant P06-reader     C06 "reader not traced"               "setcol priorfix.tsv PA1 readers '$L::Withdraw=FIXED'"
plant P06-rfixed     C06 "marked FIXED but the fix did not change it" "setcol priorfix.tsv PA1 readers '$L::Withdraw=FIXED;$L::Request=FIXED;$L::Settle=SAFE:relayer only, moves no value'"
plant P06-rdisp      C06 "DISPATCH needs a PRIORFIX dispatch row" "setcol priorfix.tsv PA1 readers '$L::Withdraw=FIXED;$L::Request=DISPATCH;$L::Settle=SAFE:relayer only, moves no value'"
plant P06-rsafe      C06 "needs =FIXED, =DISPATCH or =SAFE" "setcol priorfix.tsv PA1 readers '$L::Withdraw=FIXED;$L::Request=SAFE:own dedup on Reqs[id];$L::Settle=SAFE:x'"
# ---- added checks: beat the auditor, defensive features, atomic units ----
plant P08-beat       C08 "missing-or-empty: council/beat-the-auditor.md" "rm council/beat-the-auditor.md"
plant P08-beatflow   C08 "does not name a top-rank flow"   "sed -i 's/XFER/WD/g' council/beat-the-auditor.md"
plant P08-beatline   C08 "needs MISSED: <mechanism> lines" "sed -i 's/^MISSED:/Maybe:/' council/beat-the-auditor.md"
plant P08-beats2     C08 "beat-the-auditor MISSED rows not in s2-rows.tsv" "sed -i 's/S2-10/S2-99/' council/beat-the-auditor.md"
plant P09-dfu        C09 "REFERENCE GAP: defensive features" "delrow deviation.tsv '^D-DFU2'"
plant P09-nounits    C09 "missing-or-empty: units.tsv"     "rm units.tsv"
plant P09-unitwhy    C09 "units.tsv NONE needs a reason"   "printf 'unit\tpart_types\trun_id\nNONE\tnone\t-\n' > units.tsv"
plant P09-unitdisp   C09 "atomic units not dispatched as their own COMBO row" "printf 'unit\tpart_types\trun_id\nU1\t$EW;$EJ\tT_COMBO_SE2\n' > units.tsv"
plant P09-unitcells  C09 "unit_cells=none, needs >= 8"     "printf 'unit\tpart_types\trun_id\nU1\t$EW;$EJ\tT_COMBO_SE2\n' > units.tsv; printf 'U1\tCOMBO\tTEST\tT_COMBO_SE2\t-\n' >> dispatch-C09.tsv"
plant P09-unitkey    C09 "unit part types that are no ENTRY key" "printf 'unit\tpart_types\trun_id\nU1\t$X1L\tT_COMBO_SE2\n' > units.tsv"
# ---- added checks: seam escalation ----
plant P10-seamcands  C10 "seam-cands.tsv is not the computed" "sed -i 's/;H1;/;/' seam-cands.tsv"
plant P10-noesc      C10 "SEAM ESCALATION: non-trivial seams" "delrow seam-escalation.tsv '^SE2'"
plant P10-trstart    C10 "trace must start at the seam's receiving line" "setcol seam-escalation.tsv SE1 trace '$X1L'"
plant P10-trend      C10 "trace must end at a sink of XFER" "setcol seam-escalation.tsv SE1 trace '$TRF;$GTL'"
plant P10-trcomment  C10 "is not code"                      "setcol seam-escalation.tsv SE1 trace '$TRF;$TCM;$X1L'"
plant P10-escnone    C10 "name the escalated candidates"   "setcol seam-escalation.tsv SE1 escalated -"
plant P10-escnotc    C10 "escalated H4 is not a candidate of this seam" "setcol seam-escalation.tsv SE1 escalated 'H1;H4'"
plant P10-escdisp    C10 "has no SEAM dispatch row"         "delrow dispatch-C10.tsv '^SE1:H1'"
plant P10-worstenum  C10 "enum seam-escalation.tsv:worst"   "setcol seam-escalation.tsv SE2 worst BAD"
# ---- added checks: orphan PoCs ----
plant P11-orphtest   C11 "ORPHAN PoC"                       "echo 'package ledger' > tests/v2_orphan_test.go"
plant P11-orphrun    C11 "ORPHAN PoC"                       "sed 's/^run_id=.*/run_id=T_ORPHAN/' runs/T_WD_ACC.run > runs/T_ORPHAN.run && RERUN=0 \"\$GATE\" \"\$PWD\" C05"
# ---- added checks: adjudication (argue-high, platform lines, caveats, sibling sweep) ----
plant P12-argue      C12 "ARGUE-HIGH"                       "sed -i 's/^severity\t.*/severity\tMEDIUM/' adj/L1/verdict.tsv"
plant P12-platform   C12 "platform_lines do not resolve"    "sed -i 's#^platform_lines\t.*#platform_lines\t/nonexistent@abc1234:x.go:1#' adj/L1/packet.tsv"
plant P12-noplat     C12 "packet missing platform_lines"    "delrow adj/L1/packet.tsv '^platform_lines'"
plant P12-caveats    C12 "caveats: the chain's files carry" "delrow adj/L1/verdict.tsv '^caveats'"
plant P12-nosib      C12 "missing-or-empty: adj/L1/siblings.txt" "rm adj/L1/siblings.txt"
plant P12-sibself    C12 "SWEEP-OR-FAIL"                    "\"\$GATE\" \"\$PWD\" search adj/L1/siblings 'l[.]Bal[[]who[]] -= amt' . >/dev/null"
plant P12-sibtriage  C12 "sibling hits not triaged"         "delrow adj/L1/siblings.tsv 'NOT_SAME' "
plant P12-sibledger  C12 "sibling LEDGER ids unknown"       "sed -i '0,/NOT_SAME:.*/s//LEDGER:L99/' adj/L1/siblings.tsv"
plant P12-sibenum    C12 "enum adj/L1/siblings.tsv:disposition" "sed -i '0,/NOT_SAME:.*/s//NOT_SAME:x/' adj/L1/siblings.tsv"
# ---- added checks: feedback ----
plant P13-nofb       C13 "missing-or-empty: feedback.tsv"   "rm feedback.tsv"
plant P13-fbrow      C13 "VIOLATED rows with no feedback row" "printf 'id\torigin\tshape\tsweep\n' > feedback.tsv"
plant P13-origin     C13 "origin must be CELL"              "setcol feedback.tsv L1 origin HYP"
plant P13-fbnew      C13 "NEW: sweep must be PROPOSED"      "setcol feedback.tsv L1 sweep 'PROPOSED:nothing-matches-this'"
plant P13-fbknown    C13 "KNOWN: sweep SW1 does not flag"   "setcol feedback.tsv L1 shape KNOWN && setcol feedback.tsv L1 sweep SW1"
# ---- relationships (computed component edges, temporal assumptions) ----
plant P02-edge       C02 "RELATIONS: component edges"       "sed -i 's/\thandler\tcore\t/\tcore\tcore\t/' model/seams.tsv"
plant P02-tempseam   C02 "TEMPORAL: value or cross-runtime seams" "delrow model/exclusions.tsv 'SE1:TEMPORAL'"
plant P02-tempdep    C02 "TEMPORAL: value or cross-runtime seams" "delrow model/assumptions.tsv '^A10'"
plant P02-tempkey    C02 "ASSUMPTION exclusion key must be"  "printf 'ASSUMPTION\tSE9:TEMPORAL\tNA:no such seam exists in this model\n' >> model/exclusions.tsv"
# ---- external mechanisms in the run (VERIFIED = backstop child searched with its own regex, CREDIBLE = Stage-2 input) ----
plant P06-mechrow    C06 "routed catalog children with no backstop row" "delrow backstop.tsv '^MECH.1'"
plant P06-mechregex  C06 "NO_SITE must search the mechanism's own symptom_regex" "\"\$GATE\" \"\$PWD\" search MECH.1 'transferFrom' . >/dev/null"
plant P08-credible   C08 "STAGE 2: input items no s2 row addresses" "delrow council/s2-rows.tsv '^S2-21'"
# ---- the catalog itself: ingestion gate, freshness, no drift mid-run (each plant mutates its own copy of the reference) ----
refplant(){ # name card "want" 'mutation run inside the copied reference dir'
  local n="$1" c="$2" want="$3" mut="$4" P="$W/p/$1" out rc; rm -rf "$P" "$P.ref"; mkdir -p "$W/p"; cp -a "$BASE" "$P"; cp -a "$V2REF" "$P.ref"
  ( cd "$P.ref" && eval "$mut" ) >/dev/null 2>&1 || { echo "MUTATION ERROR $n"; BADN=$((BADN+1)); printf '%s\t%s\tMUTATION-ERROR\t%s\n' "$n" "$c" "$want" >> "$RES"; return; }
  out="$(V2REF="$P.ref" RERUN=0 "$GATE" "$P" "$c" 2>&1)"; rc=$?
  if [ $rc -eq 1 ] && grep -qF -- "$want" <<< "$out"; then OKN=$((OKN+1)); printf '%s\t%s\tCAUGHT\t%s\n' "$n" "$c" "$want" >> "$RES"
  else BADN=$((BADN+1)); printf '%s\t%s\tMISSED(rc=%s)\t%s\n' "$n" "$c" "$rc" "$want" >> "$RES"; echo "---- MISSED $n ($c rc=$rc) want [$want]"; grep -E '^(FAIL|PASS)' <<< "$out" | head -6; fi; }
MK=mechanisms/MECHANISMS.tsv; MS=mechanisms/SOURCES.tsv
refplant R-drift      C01 "CATALOG DRIFT"                     "echo 'S1.2${T}S1${T}added mid-run' >> catalog-children.tsv"
refplant R-driftmech  C07 "CATALOG DRIFT"                     "sed -i 's/^MECH.3\tUNVERIFIED/MECH.3\tCREDIBLE/' $MK"
refplant R-pending    C00 "pulled findings not triaged"       "printf 'solodit:999${T}solodit${T}https://x${T}F${T}t${T}HIGH${T}abc\n' >> mechanisms/PULLED.tsv"
refplant R-stale      C00 "MECHANISM CATALOG: last pull"      "sed -i -E 's/\t[0-9]+\$/\t1000000000/' mechanisms/WATERMARK.tsv"
refplant R-nopull     C00 "MECHANISM CATALOG: last pull"      "printf 'source\tcursor\tpulled_epoch\n' > mechanisms/WATERMARK.tsv"
refplant R-copy       C00 "copies 12+ words from"             "sed -i 's/^MECH.2\tCREDIBLE\tsmoke\t[^\t]*/MECH.2\tCREDIBLE\tsmoke\tAn attacker mints one share, donates assets directly, and the next depositor gets zero shares because of rounding/' $MK"
refplant R-dedup      C00 "DEDUP: near-duplicates not compared" "python3 -c \"p='$MK'; L=[l.rstrip('\\n').split('\\t') for l in open(p)]; m={r[0]:r for r in L}; [m['MECH.3'].__setitem__(k, m['MECH.2'][k]) for k in (3,5,6)]; open(p,'w').write(''.join('\\t'.join(r)+'\\n' for r in L))\""
refplant R-norepro    C00 "VERIFIED needs evidence REPRO"     "rm mechanisms/repro/MECH.1.md"
refplant R-badregex   C00 "symptom_regex is not a valid ERE"  "sed -i 's/balanceOf\[(\]/balanceOf(/' $MK"
refplant R-noregex    C00 "VERIFIED needs symptom_regex"      "sed -i 's/balanceOf\[(\]/-/' $MK"
refplant R-noattr     C00 "no SOURCES row"                    "sed -i '/MECH.3\$/d' $MS"
refplant R-unknown    C00 "maps to unknown mechanism or catalog child" "sed -i 's/\tMECH.3\$/\tMECH.99/' $MS"
refplant R-class      C00 "classes must be catalog-routing classes" "sed -i 's/^MECH.3\tUNVERIFIED\tsmoke/MECH.3\tUNVERIFIED\tnosuch/' $MK"
refplant R-general    C00 "generalization must say where else it applies" "sed -i 's/\tbridges and cross-chain messengers, any system acting on messages it did not mint\t/\tbridges only, sorry\t/' $MK"
refplant R-license    C00 "license must be LINK_ONLY|QUOTE_OK" "sed -i 's/\tLINK_ONLY\tMECH.3/\tFREE\tMECH.3/' $MS"
refplant R-tier       C00 "tier must be VERIFIED|CREDIBLE|UNVERIFIED" "sed -i 's/^MECH.3\tUNVERIFIED/MECH.3\tRUMOR/' $MK"
refplant R-unpulled   C00 "was never pulled"                  "printf 'solodit:777\tLINK_ONLY\tMECH.3\n' >> $MS"
refplant R-nomech     C00 "NO_MECHANISM needs a reason"       "sed -i 's/\tMECH.3\$/\tNO_MECHANISM:x/' $MS"
refplant R-backlog    C00 "stopped at the page cap"            "printf 'api\tpage:1:backlog\t%s\n' \"\$(date +%s)\" >> mechanisms/WATERMARK.tsv"
refplant R-bloat      C00 "a mechanism is a short abstraction"    "python3 -c \"p='$MK'; L=[l.rstrip('\\n').split('\\t') for l in open(p)]; m={r[0]:r for r in L}; m['MECH.2'][9] += ' x' * 300; open(p,'w').write(''.join('\\t'.join(r)+'\\n' for r in L))\""
# ---- locks / inputs ----
plant PL-edited      C05 "C02 artifacts changed after its gate passed" "sed -i 's/thorchain pool units/pool units/' model/flows.tsv"
plant PL-nolock      C04 "earlier card C03 has no lock"    "rm locks/C03.sha256"
plant PL-noinput     C11 "missing-or-empty: ledger.tsv"    "rm ledger.tsv"
plant PL-nosets      C05 "missing sets/WRITE.tsv"          "rm sets/WRITE.tsv"

# ---- walk OFF = the default audit path (the competitor walk runs only when the owner asks) ----
SMOKE_WALK=NO bash "$GD/smoke/build-smoke.sh" "$W/off" > "$W/off.build.out" 2>&1 || { echo "WALK-OFF HONEST BUILD FAILED (see $W/off.build.out)"; BADN=$((BADN+1)); }
OB="$BASE"; BASE="$W/off/run"; export V2REF="$W/off/ref"
plant P07-walkfiles C08 "C07 artifacts changed after its gate passed" "mkdir -p commitwalk; printf 'repo\tcommit\n' > commitwalk/denominator.tsv"
plant P07-walkflip  C00 "the competitor walk runs only when the owner asks" "sed -i 's/^COMMIT_WALK=.*/COMMIT_WALK=YES/' RUN.env"
BASE="$OB"; export V2REF="$W/ref"
# honest run must still pass after all plants (plants never touched BASE)
H=0; for c in C00 C01 C02 C03 C04 C05 C06 C07 C08 C09 C10 C11 C12 C13; do RERUN=3 "$GATE" "$BASE" "$c" >/dev/null 2>&1 || { echo "HONEST RUN NOW FAILS $c"; H=1; }; done
for c in C00 C01 C02 C03 C04 C05 C06 C07 C08 C09 C10 C11 C12 C13; do V2REF="$W/off/ref" RERUN=3 "$GATE" "$W/off/run" "$c" >/dev/null 2>&1 || { echo "WALK-OFF HONEST RUN FAILS $c"; H=1; }; done
SH="$(head -1 "$BASE/sweeps/SW1.hits")"; "$GATE" "$BASE" ctx 1 "$SH" | grep -qE '^>[0-9]+	.*Processed\[[a-z]+\] = true' || { echo "ctx: site line not marked"; H=1; }
[ "$(printf 'SW1:%s\nnoise line\n' "$SH" | "$GATE" "$BASE" ctx 0 - | grep -c '^>')" = 1 ] || { echo "ctx: stdin parse wrong"; H=1; }
[ "$(grep -c '^## Flow ' "$BASE/model/VIEW.md")" = 6 ] && grep -q 'A4 \[TIMING, violator RELAYER, attack WITHHOLD\]' "$BASE/model/VIEW.md" || { echo "VIEW.md incomplete"; H=1; }
awk -F'\t' '$1=="M4" && $4=="VIOLATED_LIVE"{a=1} $1=="M5" && $4=="HOLDS_LIVE"{b=1} $1=="M2" && $4=="HOLDS_LIVE"{c=1} $1=="M1" && $4=="HOLDS_LIVE"{d=1} END{exit !(a&&b&&c&&d)}' "$BASE/model/mined-results.tsv" || { echo "mined-results.tsv wrong: $(tr '\n' '|' < "$BASE/model/mined-results.tsv")"; H=1; }
grep -q '^- model (forced at C02): OPEN/ACK 0/0, FIXED 1/1' "$BASE/coverage.md" && grep -q '^- M4 STUCK rows=3 VIOLATED_LIVE' "$BASE/coverage.md" && grep -q '^- guards: ' "$BASE/model/VIEW.md" || { echo "recall/mined/guards lines missing"; H=1; }
A="$W/acc"; rm -rf "$A"; cp -a "$BASE" "$A"; SVL="$L:$(line $L 'func (l *Ledger) save()')"
( cd "$A" && setcol prior-art.tsv PA1 site "$SVL" && "$GATE" "$A" C01 >/dev/null && setcol model/flows.tsv DEP guards "$(awk -F'\t' '$1=="DEP"{print $9}' model/flows.tsv);$SVL" && "$GATE" "$A" C02 >/dev/null ) || { echo "known-bug floor: a past bug in a function only a guard cites did not count"; H=1; }
head -1 "$BASE/coverage.md" | grep -q '^STATUS: NOT CLEAN: VIOLATED=1 UNDECIDED=6' || { echo "coverage.md line 1 wrong: $(head -1 "$BASE/coverage.md")"; H=1; }
# ---- ingestion adapters: incremental git pull; Solodit API pull through a local mock (key read from a 0600 file, sent only as a header) ----
IW="$W/ing"; rm -rf "$IW"; mkdir -p "$IW"; IR="$IW/ref"; IC="$IW/cache"; cp -a "$V2REF" "$IR"; cp -a "$W/cache" "$IC"
ing(){ V2REF="$IR" INGEST_CACHE="$IC" SOLODIT_KEY_FILE="$IW/key" SOLODIT_API="http://127.0.0.1:$(cat "$IW/port" 2>/dev/null)" bash "$GD/ingest.sh" "$@" 2>&1; }
( cd "$W/reports" && printf '# Findings\n## High Risk\n### [H-05] Later report\nA finding added after the first pull.\n## Low Risk\n### [L-02] Typo\nA typo.\n' > reports/FirmB/2025-04-01-New.md && git add -A && git commit -qm more )
o="$(ing pull git fix "$W/reports" "$(git -C "$W/reports" rev-parse HEAD)" reports)"; [ "$o" = "new=1 dup_text=0 dup_near=0" ] || { echo "ingest: incremental git pull gave [$o], want new=1 (only the new report's HIGH finding)"; H=1; }
python3 -I - "$IW" "$W/cache/raw/git_fix_reports_FirmA_2025-01-01-Vault.md_h-01-vault-credits-the-requested-amount.md" <<'PY' > /dev/null 2>&1 &
import http.server, json, sys, socketserver
d, vault = sys.argv[1], sys.argv[2]
F = [{'id': 101, 'slug': 'stale-oracle-101', 'title': 'Stale oracle price', 'impact': 'HIGH', 'firm_name': 'FirmC', 'content': 'The pool reads a price without checking its age.'},
     {'id': 102, 'slug': 'unbounded-loop-102', 'title': 'Unbounded loop', 'impact': 'HIGH', 'firm_name': 'FirmC', 'content': 'Withdraw iterates over every user entry.'},
     {'id': 103, 'slug': 'vault-copy-103', 'title': 'Vault credit', 'impact': 'HIGH', 'firm_name': 'FirmD', 'content': open(vault).read()}]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0))))
        open(d + '/got-key', 'w').write(self.headers.get('X-Cyfrin-API-Key', '')); open(d + '/got-req', 'a').write(json.dumps(req) + '\n')
        b = json.dumps({'findings': F if req['page'] <= 2 else []}).encode()
        self.send_response(200); self.send_header('Content-Type', 'application/json'); self.end_headers(); self.wfile.write(b)
s = socketserver.TCPServer(('127.0.0.1', 0), H); open(d + '/port', 'w').write(str(s.server_address[1])); s.serve_forever()
PY
MP=$!; for i in $(seq 50); do [ -s "$IW/port" ] && break; sleep 0.1; done
printf 'sk_test_NOT_A_REAL_KEY' > "$IW/key"; chmod 644 "$IW/key"; o="$(ing pull api 3)"; grep -q 'must be mode 600' <<< "$o" || { echo "ingest: a group-readable key file was accepted"; H=1; }
chmod 600 "$IW/key"; o="$(ing pull api 3)"
[ "$(printf '%s\n' "$o" | tr '\n' '|')" = "page 1: new=3 dup_text=1 dup_near=0|" ] || { echo "ingest: api pull gave [$o] (a short page means caught up)"; H=1; }
[ "$(cat "$IW/got-key")" = sk_test_NOT_A_REAL_KEY ] && grep -q '"impact": \["HIGH"\]' "$IW/got-req" || { echo "ingest: key header or impact filter not sent"; H=1; }
grep -q $'^solodit:103\tLINK_ONLY\tDUP_SOURCE:git:fix:reports/FirmA/2025-01-01-Vault.md#h-01-vault-credits-the-requested-amount$' "$IR/mechanisms/SOURCES.tsv" || { echo "ingest: same text from another source not deduped"; H=1; }
[ "$(ing pending | wc -l)" = 3 ] && grep -q '^PENDING 3$' <<< "$(ing check)" || { echo "ingest: pending count wrong: $(ing pending | cut -f1 | tr '\n' ' ')"; H=1; }
grep -rq sk_test_NOT_A_REAL_KEY "$IR" "$IC" && { echo "ingest: the API key was written into the reference or cache"; H=1; }
rm -rf "$IW/p"; cp -a "$BASE" "$IW/p"; o="$(V2REF="$IR" "$GATE" "$IW/p" C00 2>&1)"; grep -q 'pulled findings not triaged' <<< "$o" || { echo "ingest: C00 passed with untriaged pulled findings"; H=1; }
# page cap reached before known findings = BACKLOG: C00 refuses until a pull catches up
IR="$IW/ref2"; cp -a "$V2REF" "$IR"; o="$(INGEST_PAGE_SIZE=3 ing pull api 1)"; grep -q '^BACKLOG:' <<< "$o" && grep -q '^BACKLOG 1$' <<< "$(ing check)" || { echo "ingest: page cap with new findings not recorded as backlog [$o]"; H=1; }
rm -rf "$IW/p"; cp -a "$BASE" "$IW/p"; o="$(V2REF="$IR" "$GATE" "$IW/p" C00 2>&1)"; grep -q 'stopped at the page cap' <<< "$o" || { echo "ingest: C00 passed with an API backlog"; H=1; }
o="$(INGEST_PAGE_SIZE=3 ing pull api 2)"; grep -q '^BACKLOG 0$' <<< "$(ing check)" || { echo "ingest: a pull that reached known findings still shows backlog [$o]"; H=1; }
kill $MP 2>/dev/null
# ---- fix check: the audit's own tests re-run at fix commits (made in a side clone, fetched in; HEAD of the target never moves) ----
FXW="$W/fx"; rm -rf "$FXW"; mkdir -p "$FXW"; FXR="$FXW/repo"; git clone -q "$W/repo" "$FXR"; git -C "$FXR" config user.email smoke@v2.local; git -C "$FXR" config user.name smoke
CT="$(awk -F= '$1=="TARGET_COMMIT"{print $2}' "$BASE/RUN.env")"
fxc(){ # name python-replacements(old|||new;;...) -> fetches the fix commit into the target repo, prints its sha
  git -C "$FXR" checkout -q -B "fx-$1" "$CT"; python3 - "$FXR/ledger/ledger.go" "$2" <<'PY'
import sys; p, spec = sys.argv[1:3]; s = open(p).read()
for pair in spec.split(';;'):
    o, n = pair.split('|||'); assert o in s, o; s = s.replace(o, n, 1)
open(p, 'w').write(s)
PY
  git -C "$FXR" commit -qam "fix $1"; git -C "$W/repo" fetch -q "$FXR" "fx-$1"; git -C "$FXR" rev-parse HEAD; }
OWN=$'func (l *Ledger) Transfer(caller, from, to string, amt int64) error {|||func (l *Ledger) Transfer(caller, from, to string, amt int64) error {\n\tif caller != from {\n\t\treturn errors.New("owner")\n\t}'
FGOOD="$(fxc good "$OWN")"; FNONE="$(fxc none $'// Withdraw pays out once per id.|||// Withdraw pays out once per id (unchanged).')"
FBREAK="$(fxc break $'func (l *Ledger) Transfer(caller, from, to string, amt int64) error {|||func (l *Ledger) Transfer(caller, from, to string, amt int64) error {\n\treturn errors.New("disabled")')"
FREG="$(fxc regress "$OWN;;if l.Processed[id] {|||if false && l.Processed[id] {")"
fxrun(){ rm -rf "$FXW/run"; cp -a "$BASE" "$FXW/run"; [ -n "${2:-}" ] && (cd "$FXW/run" && eval "$2"); "$GATE" "$FXW/run" fixcheck "$1" 2>&1; }
reseal(){ local k; for k in locks/*.sha256; do grep -q '^EMPTY ' "$k" || { awk '{print $2}' "$k" | xargs -r -d '\n' sha256sum > "$k.n" && mv "$k.n" "$k"; }; done
  find . -type f ! -name COMPLETION.sha256 ! -path './locks/*' ! -name gate-log.tsv | sort | xargs -r -d '\n' sha256sum > COMPLETION.sha256; }  # a forged reseal: the in-run checks must still hold
fxst(){ awk -F'\t' -v r="$2" '$1==r{print $4}' "$FXW/run/fixcheck/${1:0:12}/FIXES.tsv" 2>/dev/null; }
o="$(fxrun "$FGOOD")"; r=$?; { [ $r = 0 ] && [ "$(fxst "$FGOOD" T_XFER_PRIV)" = FIXED ] && [ "$(fxst "$FGOOD" T_COMBO_SE1)" = FIXED ] && [ "$(fxst "$FGOOD" T_WD_REPLAY)" = KEPT ] && grep -q "^FIX CHECK at $FGOOD: FIXED=2 OPEN=0 REGRESSED=0 UNCHECKED=0" <<< "$o"; } || { echo "fixcheck: a real fix not verified [$o]"; H=1; }
grep -q 'This verifies that commit only' "$FXW/run/fixcheck/${FGOOD:0:12}/FIX-REPORT.md" && (cd "$FXW/run/fixcheck/${FGOOD:0:12}" && sha256sum --quiet -c FIXCHECK.sha256) || { echo "fixcheck: report not bound to the commit or not hashed"; H=1; }
o="$(fxrun "$FNONE")"; [ $? = 1 ] && [ "$(fxst "$FNONE" T_XFER_PRIV)" = OPEN ] || { echo "fixcheck: a no-op commit passed as a fix [$o]"; H=1; }
o="$(fxrun "$FBREAK")"; [ $? = 1 ] && [ "$(fxst "$FBREAK" T_XFER_PRIV)" = UNCHECKED ] && grep -q 'legit flow fails' <<< "$o" || { echo "fixcheck: a fix that disables the feature passed [$o]"; H=1; }
o="$(fxrun "$FREG")"; [ $? = 1 ] && [ "$(fxst "$FREG" T_WD_REPLAY)" = REGRESSED ] && [ "$(fxst "$FREG" T_XFER_PRIV)" = FIXED ] || { echo "fixcheck: a fix that reopens another guard passed [$o]"; H=1; }
o="$(fxrun "$FGOOD" 'echo "// edited" >> tests/v2_xfer_priv_test.go')"; grep -q 'run not sealed' <<< "$o" || { echo "fixcheck: ran after an audit test was edited [$o]"; H=1; }
o="$(fxrun "$FGOOD" 'echo "// edited" >> tests/v2_xfer_priv_test.go; reseal')"; [ $? = 1 ] && grep -q 'test changed since the audit run' <<< "$o" || { echo "fixcheck: an edited audit test was accepted after a reseal [$o]"; H=1; }
o="$(fxrun "$FGOOD" 'sed -i "s/^lane=TEST/lane=DEVNET/" runs/T_WD_REPLAY.run; reseal')"; [ $? = 1 ] && [ "$(fxst "$FGOOD" T_WD_REPLAY)" = UNCHECKED ] && grep -q 'lane DEVNET' <<< "$o" || { echo "fixcheck: a devnet run counted without being re-run [$o]"; H=1; }
o="$(fxrun "$FGOOD" 'rm COMPLETION.sha256')"; grep -q 'run not sealed' <<< "$o" || { echo "fixcheck: ran on an unsealed run [$o]"; H=1; }
o="$(FIXCHECK_SETUP=false fxrun "$FGOOD")"; grep -q 'FIXCHECK_SETUP failed' <<< "$o" || { echo "fixcheck: a failed checkout setup was ignored [$o]"; H=1; }
o="$(FIXCHECK_SETUP='echo setup-ok' fxrun "$FGOOD")"; [ $? = 0 ] && grep -q setup-ok "$FXW/run/fixcheck/${FGOOD:0:12}/logs/SETUP.log" && grep -q 'Checkout setup: echo setup-ok' "$FXW/run/fixcheck/${FGOOD:0:12}/FIX-REPORT.md" || { echo "fixcheck: checkout setup not run or not reported [$o]"; H=1; }
o="$(fxrun "$(git -C "$W/repo" rev-parse "$CT^")")"; grep -q 'must be a later commit' <<< "$o" || { echo "fixcheck: accepted a commit before the audit [$o]"; H=1; }
[ "$(git -C "$W/repo" rev-parse HEAD)" = "$CT" ] || { echo "fixcheck: target HEAD moved"; H=1; }
echo "PLANTS: caught=$OKN missed=$BADN   honest re-run: $([ $H = 0 ] && echo PASS || echo FAIL)   detail: $RES"
[ $BADN -eq 0 ] && [ $H -eq 0 ]
