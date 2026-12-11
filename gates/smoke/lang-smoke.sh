#!/usr/bin/env bash
# Language-layer smoke: for each LANG, fake run logs in that test runner's real output format and check the gate's verdicts.
# Cheap (no build, no model): proves test-result parsing, import check and shadow check per language.
set -u; GATE="$(cd "$(dirname "$0")/.." && pwd)/v2gate.sh"; W="${1:?work dir}"; rm -rf "$W"; mkdir -p "$W"
C=0123456789abcdef0123456789abcdef01234567; bad=0
mk(){ # lang modpath test-name call testfile-body pass-line fail-line run-header-line
  local L="$1" RD="$W/$1" P="$6" F="$7" H="$8" SH="$9"; mkdir -p "$RD/runs"
  printf 'RUN_ID=lang-%s\nTARGET_COMMIT=%s\nLANG=%s\nMODULE_PATH=%s\n' "$L" "$C" "$L" "$2" > "$RD/RUN.env"
  printf '%s\n' "$5" > "$RD/runs/t.ok"; printf '%s\n' "$5" "$SH" > "$RD/runs/t.shadow"; printf '%s\n' "${5//$2/zz-not-it}" > "$RD/runs/t.noimp"
  local id tf; for id in HOLD VIOL SHAD NOIMP NAME; do
    tf="runs/t.ok"; [ $id = SHAD ] && tf=runs/t.shadow; [ $id = NOIMP ] && tf=runs/t.noimp
    local tn="$3"; [ $id = NAME ] && tn="${3}2"
    printf 'lane=TEST\nworkdir=/nonexistent\ncmd=true\ntest_file=%s\ntest_name=%s\ncalls=%s\ncontrol_test=%s\n' "$tf" "$tn" "$4" "$3" > "$RD/runs/$id.run"
    local sha; sha="$(sha256sum "$RD/$tf" | cut -c1-64)"
    hd(){ printf 'V2-RUN-ID %s\nV2-MODE %s\nV2-COMMIT %s\nV2-CMD x\nV2-TEST-SHA %s\nV2-DIRTY %s\n%s\n' "$id" "$1" "$C" "$sha" "$2" "$H"; }
    if [ $id = VIOL ]; then { hd main ""; printf '%s\nV2-EXIT 1\n' "$F"; } > "$RD/runs/$id.main.log"; { hd control ""; printf '%s\nV2-EXIT 0\n' "$P"; } > "$RD/runs/$id.control.log"
    else { hd main ""; printf 'V2-EXCURSION bal=5\n%s\nV2-EXIT 0\n' "$P"; } > "$RD/runs/$id.main.log"; { hd mutant " M src/x"; printf '%s\nV2-EXIT 1\n' "$F"; } > "$RD/runs/$id.mutant.log"; fi
  done
  "$GATE" "$RD" verdicts >/dev/null 2>&1
  local want got; for want in HOLD:HOLDS VIOL:VIOLATED SHAD:UNSEARCHED NOIMP:UNSEARCHED NAME:UNSEARCHED; do
    got="$(awk -F'\t' -v i="${want%%:*}" '$1==i{print $2" ("$3")"}' "$RD/runs/VERDICTS.tsv")"
    case "$got" in "${want#*:} "*) echo "ok   $L ${want%%:*}: $got";; *) echo "MISS $L ${want%%:*}: want ${want#*:} got [$got]"; bad=$((bad+1));; esac; done; }
mk go github.com/acme/bank TestV2Drain Transfer $'package b\nimport (\n\t"testing"\n\t"github.com/acme/bank/ledger"\n)\nfunc TestV2Drain(t *testing.T) { ledger.Transfer(1) }' \
  '--- PASS: TestV2Drain (0.00s)' '--- FAIL: TestV2Drain (0.00s)' '=== RUN   TestV2Drain' $'func Transfer(a int) {}'
mk sol src/ test_V2Drain withdraw $'import {Bank} from "src/Bank.sol";\ncontract T { function test_V2Drain() public { bank.withdraw(1); } }' \
  '[PASS] test_V2Drain() (gas: 4321)' '[FAIL: assertion failed: 1 != 2] test_V2Drain() (gas: 99)' 'Ran 1 test for test/T.t.sol:T' $'function withdraw(uint a) public {}'
mk ts '$lib/' V2_drain swap $'import { swap } from \'$lib/sendswap/swap\';\nit(\'V2_drain\', () => { swap(1) })' \
  'ok 1 - src/v2.test.ts > v2 > V2_drain # time=1.20ms' 'not ok 1 - src/v2.test.ts > v2 > V2_drain # time=1.20ms' 'TAP version 13' $'const swap = (a) => a'
mk rust sp1_helios v2_drain verify $'use sp1_helios::verify;\n#[test]\nfn v2_drain() { verify(1); }' \
  'test tests::v2_drain ... ok' 'test tests::v2_drain ... FAILED' 'running 1 test' $'fn verify(a: u8) {}'
echo "LANG SMOKE: misses=$bad"; [ $bad -eq 0 ]
