#!/usr/bin/env bash
# AUDIT METHOD V2 gate. It reads machine artifacts, recomputes every set it can, and never trusts a count I typed.
#   v2gate.sh <rundir> C00 .. C13, C02P    gate one card (needs the locks of every earlier card; C02P runs after C02)
#   v2gate.sh <rundir> compute             write sets/* from patterns.tsv at TARGET_COMMIT
#   v2gate.sh <rundir> static              run the static tools for LANG into static/
#   v2gate.sh <rundir> run <run_id> <mode> execute runs/<run_id>.run (mode: main|mutant|control|twin)
#   v2gate.sh <rundir> derive              write routing.tsv, combos.tsv, chains/paths.tsv, commitwalk/denominator.tsv
#   v2gate.sh <rundir> verdicts            write runs/VERDICTS.tsv (the only place a verdict is made)
#   v2gate.sh <rundir> report              write coverage.md + COMPLETION.sha256
#   v2gate.sh <rundir> fixcheck <commit>   after C13: re-run every finding and HOLDS test at a fix commit; writes fixcheck/<sha12>/ (FIXED / OPEN / REGRESSED / KEPT / UNCHECKED)
#   v2gate.sh <rundir> slice <component>   work list for one component (its keys in every computed set + its seams)
#   v2gate.sh <rundir> view                write model/VIEW.md (also written by every C02 run)
#   v2gate.sh <rundir> status              last gate result per card
#   v2gate.sh <rundir> live <name> <height> <cmd...>  run a read-only live query; writes live/<name>.tsv with a header the gate re-checks (C02 mining)
#   v2gate.sh <rundir> prov <name> <cmd...>          same as live, for build provenance (C01): writes prov/<name>.tsv (deployed hashes, or a rebuild at MAINNET_COMMIT)
#   v2gate.sh <rundir> read <file>...      print whole files at TARGET_COMMIT with line numbers and log each read in reads.log (C02 checks rank-4/5 files were read in full)
#   v2gate.sh <rundir> search <id|path> <regex>  record a whole-scope search (backstop/<id>.txt, or <path>.txt when the id has a '/', e.g. adj/L1/siblings)
#   v2gate.sh <rundir> ctx <n> <file:line>... | -   print +-n lines around many sites at TARGET_COMMIT in one call (read-only; '-' = sites from stdin, first file:line per line)
# Exit 0 = PASS. Any missing input is a FAIL that names the file.
set -u -o pipefail
export LC_ALL=C
V2="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REF="${V2REF:-$V2/reference}"   # catalog routing/children, required sweeps, class patterns (smoke test points this elsewhere)
RD="${1:?usage: v2gate.sh <rundir> <card|command>}"; CMD="${2:?card or command}"; shift 2
[ -d "$RD" ] || { echo "FAIL no run dir: $RD"; exit 2; }
RD="$(cd "$RD" && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT; trap 'echo "FAIL $CMD aborted (fatal error above)"; exit 2' TERM
FAILS=0; CARD="$CMD"
fail(){ echo "FAIL $CARD $*"; FAILS=$((FAILS+1)); }
ok(){ echo "ok   $CARD $*"; }

# ---------- run header ----------
kv(){ [ -f "$RD/RUN.env" ] || return 0; awk -v k="$1" '{sub(/\r$/,"")} index($0,k"=")==1{print substr($0,length(k)+2); exit}' "$RD/RUN.env"; }
REPO="$(kv TARGET_REPO)"; C="$(kv TARGET_COMMIT)"; LNG="$(kv LANG)"; MODE="$(kv AUDIT_MODE)"
G(){ git -C "$REPO" "$@"; }
CG(){ local r="$1"; shift; if [ "$r" = . ]; then G "$@"; else git -C "$(kv CANARY_ROOT)/$r" "$@"; fi; }   # a canary proves the regex, in the repo where the past bug lived
# canaries are private to the team that has the bugs: CANARY_ROOT/canaries.tsv (never in the method repo) gives repo, commit and site per sweep
CANH=$'class\tsweep_id\tcanary_repo\tcanary_commit\tcanary_site'
canrow(){ local f; f="$(kv CANARY_ROOT)/canaries.tsv"; if [ -s "$f" ]; then clean "$f" | awk -F'\t' -v c="$1" -v i="$2" 'NR>1 && $1==c && $2==i{print $3"\t"$4"\t"$5; f=1; exit} END{if(!f) print "-\tNONE\t-"}'; else printf -- '-\tNONE\t-\n'; fi; }
# language layer: gates/lang/<LANG>.env (source globs, test-file regexes, test-output style, static-hit regexes, import / redeclare regexes)
NOMATCH='V2-NO-LANG-MATCH-x9'; SRC_GLOBS=""; TEST_RE="$NOMATCH"; TEST_FILE_RE="$NOMATCH"; OUTCOME=none; LOC_RE="$NOMATCH"; VULN_RE="$NOMATCH"; IMPORT_RE="$NOMATCH"; DECL_RE="$NOMATCH"
[ -n "$LNG" ] && [ -f "$V2/gates/lang/$LNG.env" ] && . "$V2/gates/lang/$LNG.env"
tsub(){ local s="$1" k="$2" v="$3" o=""; while [[ "$s" == *"$k"* ]]; do o="$o${s%%"$k"*}$v"; s="${s#*"$k"}"; done; printf '%s' "$o$s"; }
rx_lit(){ printf '%s' "$1" | sed 's#[][\.*^$+?(){}|]#\\&#g'; }
SP=(); [ -f "$RD/scope.txt" ] && mapfile -t SP < <(grep -v -e '^#' -e '^[[:space:]]*$' "$RD/scope.txt" | tr -d '\r')

# ---------- TSV helpers (header = first non-comment line; CRLF stripped) ----------
clean(){ grep -v -e '^#' -e '^[[:space:]]*$' "$1" 2>/dev/null | tr -d '\r'; }
body(){ clean "$1" | tail -n +2; }
need(){ local f r=0; for f in "$@"; do [ -s "$RD/$f" ] || { fail "missing-or-empty: $f"; r=1; }; done; return $r; }
hdr(){ local got; got="$(clean "$RD/$1" | head -1)"; [ "$got" = "$2" ] || { fail "header $1: want [$2] got [$got]"; return 1; }; }
col(){ clean "$RD/$1" | awk -F'\t' -v c="$2" 'NR==1{for(i=1;i<=NF;i++) if($i==c) k=i; next} {print (k? $k : "")}'; }
cols(){ clean "$RD/$1" | awk -F'\t' -v a="$2" -v b="$3" 'NR==1{for(i=1;i<=NF;i++){if($i==a) x=i; if($i==b) y=i}; next} {print $x"\t"$y}'; }
enum(){ local bad; bad="$(col "$1" "$2" | awk -v re="^($3)\$" '!($0 ~ re){print NR":["$0"]"}' | head -5 | tr '\n' ' ')"; [ -z "$bad" ] || fail "enum $1:$2 not in ($3): $bad"; }
filled(){ local bad; bad="$(col "$1" "$2" | awk '$0=="" || $0=="-" {print NR}' | head -8 | tr '\n' ' ')"; [ -z "$bad" ] || fail "empty $1:$2 at data rows: $bad"; }
uniq_col(){ local d; d="$(col "$1" "$2" | sort | uniq -d | head -5 | tr '\n' ' ')"; [ -z "$d" ] || fail "duplicate $1:$2: $d"; }
splitl(){ tr ';' '\n' | sed 's/^ *//;s/ *$//' | grep -v -e '^$' -e '^-$' || true; }
minus(){ comm -23 <(sort -u "$1") <(sort -u "$2"); }
# owner escape MODEL_GAP <component | flow/cell>: in C02 only, drop gap items of that component (path, "comp:", "comp>", ">comp") or that exact item; printed as a note and under Escapes used
mgap_drop(){ local in="$TMP/mgin"; cat > "$in"; if [ "$CARD" != C02 ] || [ ! -s "$RD/escapes.tsv" ]; then cat "$in"; return; fi
  clean "$RD/escapes.tsv" | awk -F'\t' 'NR>1 && $1=="MODEL_GAP" && $4 ~ /^OWNER-OK 20[0-9][0-9]-[0-9][0-9]-[0-9][0-9]/{print $2}' > "$TMP/mgk"; [ -s "$TMP/mgk" ] || { cat "$in"; return; }
  comp_of < "$in" | paste "$in" - | awk -F'\t' -v kf="$TMP/mgk" -v nf="$TMP/mgn" 'BEGIN{while((getline l < kf)>0) k[l]=1}
    {c=$NF; s=$0; sub(/\t[^\t]*$/,"",s); d=(c in k) || (s in k); for(x in k) if(index(s,x":")==1 || index(s,x">")==1 || index(s,">"x)) d=1; if(d) print s >> nf; else print s}'; }
gap(){ # label have-file want-file : every line of want must be in have
  local m; m="$(minus "$3" "$2" | mgap_drop)"; [ -z "$m" ] || fail "$1: $(printf '%s\n' "$m" | wc -l) missing, e.g. $(printf '%s\n' "$m" | head -4 | tr '\n' ' ')"; }
# whole-token match of an id inside a file (an id must never match as a prefix: L1 vs L18)
has_tok(){ local re; re="$(printf '%s' "$1" | sed 's/[][\.*^$/+?(){}|]/\\&/g')"; grep -q -E "(^|[^A-Za-z0-9_])${re}([^A-Za-z0-9_]|\$)" "$2"; }
esc(){ clean "$RD/escapes.tsv" | awk -F'\t' -v g="$1" -v k="$2" 'NR>1 && $1==g && $2==k && $4 ~ /^OWNER-OK 20[0-9][0-9]-[0-9][0-9]-[0-9][0-9]/{f=1} END{exit !f}'; }

# ---------- code at TARGET_COMMIT ----------
blob(){ local p="$1" c; c="$TMP/blob/$(printf %s "$2:$p" | sha1sum | cut -c1-16)"; mkdir -p "$TMP/blob"
  if [ ! -e "$c" ] && [ ! -e "$c.x" ]; then G show "$2:$p" > "$c" 2>/dev/null || { rm -f "$c"; : > "$c.x"; }; fi
  [ -e "$c" ] && echo "$c"; }
cite_line(){ local f="${1%:*}" l="${1##*:}" b t; [[ "$l" =~ ^[0-9]+$ ]] || return 1; b="$(blob "$f" "${2:-$C}")" || return 1; [ -n "$b" ] || return 1
  t="$(sed -n "${l}p" "$b")"; [ -n "${t//[[:space:]]/}" ] || return 1; printf '%s\n' "$t"; }
cites(){ local lab="$1" allow="${2:-}" x bad=""; while IFS= read -r x; do [ -z "$x" ] && continue
    [ -n "$allow" ] && [[ "$x" =~ ^($allow)$ ]] && continue; cite_line "$x" >/dev/null || bad="$bad $x"; done
  [ -z "$bad" ] || fail "unresolved cite ($lab) at ${C:0:12}:$(echo $bad | cut -c1-240)"; }
is_comment(){ cite_line "$1" | gq -E '^[[:space:]]*(//|/\*|\*|#|<!--)'; }
funcs_at(){ local js=0; [[ "$2" =~ \.(js|mjs|cjs|ts|tsx|svelte)$ ]] && js=1; G show "$1:$2" 2>/dev/null | awk -v js=$js '{s=$0}
  s ~ /^func[ \t]/ {sub(/^func[ \t]*(\([^)]*\)[ \t]*)?/,"",s); if(match(s,/^[A-Za-z_][A-Za-z0-9_]*/)) print NR"\t"substr(s,1,RLENGTH); next}
  s ~ /^[ \t]*(export[ \t]+)?(default[ \t]+)?(async[ \t]+)?function[ \t]*\*?[ \t]*[A-Za-z_$]/ {sub(/^[ \t]*(export[ \t]+)?(default[ \t]+)?(async[ \t]+)?function[ \t]*\*?[ \t]*/,"",s); if(match(s,/^[A-Za-z_$][A-Za-z0-9_$]*/)) print NR"\t"substr(s,1,RLENGTH); next}
  s ~ /^[ \t]*(export[ \t]+)?(const|let)[ \t]+[A-Za-z_$][A-Za-z0-9_$]*[ \t]*(:[^=]*)?=[ \t]*(async[ \t]*)?(function[ \t(*]|\([^)]*\)[ \t]*(:[^=]*)?=>|\([^)]*$|[A-Za-z_$][A-Za-z0-9_$]*[ \t]*=>)/ {sub(/^[ \t]*(export[ \t]+)?(const|let)[ \t]+/,"",s); if(match(s,/^[A-Za-z_$][A-Za-z0-9_$]*/)) print NR"\t"substr(s,1,RLENGTH); next}
  js==1 && s ~ /^[ \t]*[A-Za-z_$][A-Za-z0-9_$]*(\.[A-Za-z_$][A-Za-z0-9_$]*)+[ \t]*=[ \t]*(async[ \t]+)?(function[ \t(*]|\([^)]*\)[ \t]*=>|\([^)]*$|[A-Za-z_$][A-Za-z0-9_$]*[ \t]*=>)/ {sub(/^[ \t]*/,"",s); if(match(s,/^[A-Za-z_$][A-Za-z0-9_$.]*/)) print NR"\t"substr(s,1,RLENGTH); next}
  js==1 && s ~ /^[ \t]+((public|private|protected|static|override|async)[ \t]+)*\*?[A-Za-z_$][A-Za-z0-9_$]*[ \t]*\(/ && s !~ /^[ \t]*(if|for|while|switch|catch|function|return|with|else|do|await|new|typeof|throw|yield|delete|void|super|this)[ \t(]/ && (s ~ /\)[ \t]*(:[^={]*)?\{[ \t]*$/ || s ~ /^[ \t]+(public|private|protected|static|override|async)[ \t]/) {sub(/^[ \t]+((public|private|protected|static|override|async)[ \t]+)*\*?/,"",s); if(match(s,/^[A-Za-z_$][A-Za-z0-9_$]*/)) print NR"\t"substr(s,1,RLENGTH); next}
  s ~ /^[ \t]*(pub(\([a-z]+\))?[ \t]+)?(const[ \t]+)?(async[ \t]+)?(unsafe[ \t]+)?fn[ \t]+[A-Za-z_]/ {sub(/^.*fn[ \t]+/,"",s); if(match(s,/^[A-Za-z_][A-Za-z0-9_]*/)) print NR"\t"substr(s,1,RLENGTH)}'; }
func_of(){ local k; k="$TMP/fn/$(printf %s "$1:$2" | sha1sum | cut -c1-16)"; mkdir -p "$TMP/fn"; [ -e "$k" ] || funcs_at "$1" "$2" > "$k"
  awk -F'\t' -v l="$3" -v f="$2" '$1<=l{n=$2} END{print f"::"(n?n:"_TOP")}' "$k"; }
fname(){ echo "${1##*::}"; }
catalog_sha(){ (cd "$REF" && find . -type f | LC_ALL=C sort | xargs -r -d '\n' sha256sum | sha256sum | cut -c1-64); }
# reference/mechanisms/MECHANISMS.tsv rows routed to a class: tier VERIFIED (catalog children, C06) or CREDIBLE (discovery prompts, C08)
mechs(){ [ -s "$REF/mechanisms/MECHANISMS.tsv" ] || return 0; awk -F'\t' -v c="$1" -v t="$2" 'NR>1 && $2==t{n=split($3,a,";"); for(i=1;i<=n;i++) if(a[i]==c || a[i]=="always"){print $1; break}}' "$REF/mechanisms/MECHANISMS.tsv"; }
# gq = grep -q that reads all of its input. Under pipefail an early exit (grep -q, head) SIGPIPEs the writer (141):
# a check 'x | grep -q y || fail' then fails on a match, and 'x | head -3 | grep -q . && fail' skips a real failure.
gq(){ grep "$@" >/dev/null; }
has_func(){ funcs_at "$C" "${1%%::*}" | cut -f2 | gq -x "${1##*::}"; }

# site lists -> sorted unique file::func (NONE/UNGUARDED/- skipped)
fnl(){ local x; while IFS= read -r x; do [ -z "$x" ] && continue; [[ "$x" =~ ^(NONE|UNGUARDED|-)$ ]] && continue; func_of "$C" "${x%:*}" "${x##*:}"; done | sort -u; }
comp_of(){ cols $M/components.tsv comp pathspec > "$TMP/cps"; awk -v pf="$TMP/cps" 'BEGIN{while((getline l < pf)>0){split(l,a,"\t"); n++; c[n]=a[1]; p[n]=a[2]}} {k="(none)"; for(i=1;i<=n;i++) if(index($0,p[i])==1){k=c[i]; break}; print k}'; }
model_sites(){ { local c; for c in entry sinks value_read guards; do col $M/flows.tsv $c; done; col $M/states.tsv site; col $M/states.tsv guard; col $M/ids.tsv sites
  col $M/seams.tsv site_from; col $M/seams.tsv site_to; col $M/deps.tsv sites; col $M/promises.tsv source; } | splitl; }
pa_rows(){ clean "$RD/prior-art.tsv" | awk -F'\t' 'NR>1 && $4!="-"{print $1"\t"$5"\t"$4}' | while IFS=$'\t' read -r p s x; do printf '%s\t%s\t%s\n' "$p" "$s" "$(func_of "$C" "${x%:*}" "${x##*:}")"; done; }
recall(){ pa_rows | awk -F'\t' -v ff="$1" -v s="^(${2:-.*})\$" 'BEGIN{while((getline l < ff)>0) h[l]=1} $2 ~ s{n++; if(h[$3]) k++} END{printf "%d/%d", k, n}'; }
# old-side lines a unified diff changes (an added line counts as the line before it)
mut_lines(){ awk '/^diff /{h=0; next} /^--- (a\/|\/dev\/null)/{h=0; next} /^\+\+\+ /{f=$2; sub(/^b\//,"",f); if(f=="/dev/null") f=""; next}
  /^@@ /{split($2,a,","); o=substr(a[1],2)+0; h=1; next} f!="" && h{c=substr($0,1,1); if(c=="-"){print f":"o; o++} else if(c=="+"){print f":"(o>1?o-1:1)} else if(c==" "){o++}}' "$1" 2>/dev/null | sort -u; }
# ---------- live records (C02 mining): pulled only through v2gate.sh live, so the header proves query and data are unchanged ----------
LVRE='^# V2-LIVE at=([0-9]+) exit=([0-9]+) q=([0-9a-f]{64}) out=([0-9a-f]{64})$'
do_live(){ local dir=live; [ "${1:-}" = --prov ] && { dir=prov; shift; }; local n="${1:-}" at="${2:-}"; [[ "$n" =~ ^[A-Za-z0-9_.-]+$ && "$at" =~ ^[0-9]+$ && $# -gt 2 ]] || { echo "usage: v2gate.sh <rundir> live <name> <block_or_height> <command...>"; exit 2; }; shift 2
  mkdir -p "$RD/$dir"; local q="$RD/$dir/$n.q" o="$RD/$dir/$n.tsv" rc; printf '%s\n' "$*" > "$q"
  local t; for t in $*; do (cd "$RD" && [ -f "$t" ] && [ "$(wc -c < "$t")" -lt 200000 ] && grep -qI . "$t" && { echo "## file $t (query script as pulled)"; cat "$t"; }) >> "$q"; done
  (cd "$RD" && bash -c "$*") > "$TMP/lv" 2> "$RD/$dir/$n.err"; rc=$?
  { echo "# V2-LIVE at=$at exit=$rc q=$(sha256sum < "$q" | cut -c1-64) out=$(sha256sum < "$TMP/lv" | cut -c1-64)"; cat "$TMP/lv"; } > "$o"
  echo "wrote $o data_rows=$(($(wc -l < "$TMP/lv")-1)) exit=$rc"; }
lv_check(){ local f="$RD/$1" h qs os; [ -s "$f" ] || { echo "$1 missing (pull it with v2gate.sh live)"; return 1; }; h="$(head -1 "$f")"
  [[ "$h" =~ $LVRE ]] || { echo "$1 was not written by v2gate.sh live"; return 1; }
  [ "${BASH_REMATCH[2]}" = 0 ] || { echo "$1 pull failed (exit ${BASH_REMATCH[2]})"; return 1; }; qs="${BASH_REMATCH[3]}"; os="${BASH_REMATCH[4]}"
  [ "$(sha256sum < "${f%.tsv}.q" 2>/dev/null | cut -c1-64)" = "$qs" ] || { echo "$1 query file changed after the pull"; return 1; }
  [ "$(tail -n +2 "$f" | sha256sum | cut -c1-64)" = "$os" ] || { echo "$1 live file changed after it was pulled"; return 1; }; }
lv_col(){ tail -n +2 "$RD/$1" | tr -d '\r' | awk -F'\t' -v c="$2" 'NR==1{for(i=1;i<=NF;i++) if($i==c) k=i; if(!k) exit 3; next} {print $k}'; }
# whole-file reads at TARGET_COMMIT, logged so C02 can check every rank-4/5 file was read in full (a grep hit is not a read)
do_read(){ [ $# -gt 0 ] || { echo "usage: v2gate.sh <rundir> read <file>..."; exit 2; }; local f b; for f in "$@"; do b="$(blob "$f" "$C")"; [ -n "$b" ] || { echo "=== $f: not in TARGET_COMMIT"; continue; }
    echo "=== $f @${C:0:12} ($(wc -l < "$b") lines)"; awk '{printf "%d\t%s\n", NR, $0}' "$b"; printf 'V2-READ %s %s %s\n' "$C" "$f" "$(sha256sum < "$b" | cut -c1-64)" >> "$RD/reads.log"; done; }

# ---------- computed sets ----------
SETS="WRITE ENTRY ID PANIC SWALLOW STATUS EXTERNAL"
default_patterns(){ body "$V2/gates/patterns/$LNG.tsv" | cut -f1,2; [ -s "$REF/class-patterns/$(kv TARGET_CLASS).tsv" ] && body "$REF/class-patterns/$(kv TARGET_CLASS).tsv" | cut -f1,2; :; }
compute_set(){ local re; body "$RD/patterns.tsv" | awk -F'\t' -v n="$1" '$1==n{print $2}' | while IFS= read -r re; do
    { G grep -n -I -E -e "$re" "$C" -- "${SP[@]}" 2>"$TMP/gerr"; [ $? -le 1 ] || { echo "FATAL git grep failed for pattern [$re]: $(head -1 "$TMP/gerr")" >&2; kill -TERM $$; }; } | sed "s|^$C:||" | awk '{k=$0; sub(/:.*/,"",k); r=$0; sub(/^[^:]*:/,"",r); l=r; sub(/:.*/,"",l); t=r; sub(/^[^:]*:/,"",t); gsub(/\t/," ",t); sub(/^ +/,"",t); print k":"l"\t"substr(t,1,160)}'
  done | sort -t"$(printf '\t')" -k1,1 -u; }
EMPTY_TREE=4b825dc642cb6eb9a060e54bf8d69288fbee4904
# file list at C under scope.txt (ls-tree ignores ':!' excludes, so diff against the empty tree); a git error is fatal, never an empty set
files_set(){ local o; o="$(G diff --name-only "$EMPTY_TREE" "$C" -- "${SP[@]}")" || { echo "FATAL git rejected scope.txt / TARGET_COMMIT" >&2; exit 2; }; [ -n "$o" ] || { echo "FATAL scope.txt matches no file at TARGET_COMMIT" >&2; exit 2; }; printf '%s\n' "$o" | sort; }
value_files(){ local s; for s in WRITE ENTRY ID; do body "$RD/sets/$s.tsv" | cut -f1 | sed 's/:[0-9]*$//'; done | sort -u; }

do_compute(){
  [ -s "$RD/patterns.tsv" ] || { echo "FAIL compute: missing patterns.tsv"; exit 2; }
  mkdir -p "$RD/sets"; files_set > "$RD/sets/files.txt"
  local s; for s in $SETS; do { printf 'key\ttext\n'; compute_set "$s"; } > "$RD/sets/$s.tsv"; echo "set $s: $(body "$RD/sets/$s.tsv" | wc -l)"; done
  local p; p="$(kv PRIOR_AUDIT_COMMIT)"; if [ -n "$p" ] && [ "$p" != NONE ]; then G diff --name-only "$p" "$C" -- "${SP[@]}" | sort > "$RD/sets/author-delta.txt"; else : > "$RD/sets/author-delta.txt"; fi
  fork_delta > "$RD/sets/fork-delta.txt"; commit_funcs > "$RD/sets/commit-funcs.tsv"; author_overlap > "$RD/sets/author-overlap.tsv"
  echo "files: $(wc -l < "$RD/sets/files.txt")  author-delta: $(wc -l < "$RD/sets/author-delta.txt")  fork-delta: $(wc -l < "$RD/sets/fork-delta.txt")  value-changing commits: $(body "$RD/sets/commit-funcs.tsv" | cut -f1 | sort -u | wc -l)  author overlaps: $(body "$RD/sets/author-overlap.tsv" | wc -l)"; }
# files the fork changed against its upstream parent (UPSTREAM_COMMIT fetched into TARGET_REPO), or empty
fork_delta(){ local u; u="$(kv UPSTREAM_COMMIT)"; [ -n "$u" ] && [ "$u" != NONE ] && G diff --name-only "$u" "$C" -- "${SP[@]}" | sort; :; }
# value functions at TARGET_COMMIT: every function that holds a WRITE, ENTRY or ID key
value_funcs(){ local s; for s in WRITE ENTRY ID; do body "$RD/sets/$s.tsv" | cut -f1; done | fnl; }
# every commit since the prior audit x the value functions it changed (label-effect: the title does not matter, the change does)
commit_funcs(){ printf 'commit\tauthor\tfunc\n'; local p h a; p="$(kv PRIOR_AUDIT_COMMIT)"; [ -n "$p" ] && [ "$p" != NONE ] || return 0
  value_funcs > "$TMP/vfn"; [ -s "$TMP/vfn" ] || return 0
  G log --no-merges --format='%H %ae' "$p..$C" -- "${SP[@]}" | while read -r h a; do
    G show -U0 --format= "$h" -- "${SP[@]}" | TRE="$TEST_RE" awk '/^\+\+\+ b\//{f=substr($0,7); if(f ~ ENVIRON["TRE"]) f=""} /^\+\+\+ \/dev\/null/{f=""} f!="" && /^@@/{split($3,x,","); s=substr(x[1],2); n=(x[2]==""?1:x[2]); if(n==0) n=1; for(i=0;i<n;i++) print f"\t"s+i}' | sort -u |
      while IFS=$'\t' read -r fl ln; do func_of "$h" "$fl" "$ln"; done | sort -u | grep -x -F -f "$TMP/vfn" | sed "s|^|$h\t$a\t|"; done; }
# value functions changed since the prior audit whose code has two or more authors (changers since, plus who wrote its lines at the prior audit)
author_overlap(){ printf 'func\tauthors\n'; local p fn f nm s e; p="$(kv PRIOR_AUDIT_COMMIT)"; [ -n "$p" ] && [ "$p" != NONE ] || return 0
  body "$RD/sets/commit-funcs.tsv" | cut -f3 | sort -u | while IFS= read -r fn; do f="${fn%%::*}"; nm="${fn##*::}"
    { body "$RD/sets/commit-funcs.tsv" | awk -F'\t' -v x="$fn" '$3==x{print $2}'
      read -r s e < <(funcs_at "$p" "$f" | awk -F'\t' -v n="$nm" 'f && !e{e=$1-1} $2==n && !f{f=$1} END{if(f) print f" "(e?e:"$")}')
      if [ -n "${s:-}" ]; then [ "$e" = '$' ] && e="$(G show "$p:$f" | wc -l)"; G blame --line-porcelain -L "$s,$e" "$p" -- "$f" 2>/dev/null | sed -n 's/^author-mail <\(.*\)>$/\1/p'; fi; } | sort -u > "$TMP/au"
    [ "$(wc -l < "$TMP/au")" -ge 2 ] && printf '%s\t%s\n' "$fn" "$(paste -sd';' "$TMP/au")"; done; :; }

# ---------- static tools ----------
do_static(){
  [ "$(G rev-parse HEAD)" = "$(G rev-parse "$C^{commit}")" ] || { echo "FAIL static: checkout TARGET_COMMIT first (tools read the work tree)"; exit 2; }
  [ -z "$(G status --porcelain --untracked-files=no)" ] || { echo "FAIL static: work tree dirty"; exit 2; }
  command -v go >/dev/null && PATH="$PATH:$(go env GOPATH)/bin"
  mkdir -p "$RD/static"; local t out; for t in $(kv STATIC_TOOLS); do out="$RD/static/$t.txt"
    { echo "V2-TOOL-CMD $t"; echo "V2-TOOL-COMMIT $(G rev-parse HEAD)"
      local probe; case "$t" in race|cgodeps) probe="go version";; pnpmaudit) probe="pnpm --version";; npmaudit) probe="npm --version";; cargoaudit) probe="cargo audit --version";; clippy) probe="cargo clippy --version";; *) probe="command -v $t";; esac
      if ! (cd "$REPO" && eval "$probe") >/dev/null 2>&1; then echo "V2-TOOL-MISSING $t"; echo "V2-TOOL-EXIT 127"; continue; fi
      case "$t" in
        slither) (cd "$REPO" && slither . 2>&1);;
        pnpmaudit) (cd "$REPO" && pnpm audit 2>&1);;
        npmaudit) (cd "$REPO" && npm audit 2>&1);;
        cargoaudit) (cd "$REPO" && cargo audit 2>&1);;
        clippy) (cd "$REPO" && cargo clippy --all-targets 2>&1);;
        govulncheck) (cd "$REPO" && govulncheck ./... 2>&1);;
        gosec) (cd "$REPO" && gosec -fmt text -quiet ./... 2>&1);;
        staticcheck) (cd "$REPO" && staticcheck ./... 2>&1);;
        nilaway) (cd "$REPO" && nilaway ./... 2>&1);;
        race) (cd "$REPO" && go test -race -count=1 $(kv RACE_PKGS) 2>&1);;
        cgodeps) (cd "$REPO" && go list -deps -f '{{if or .CgoFiles .CFiles .CXXFiles .SwigFiles}}V2-CGO {{.ImportPath}} {{with .Module}}{{.Path}}@{{.Version}}{{end}}{{end}}' ./... 2>&1);;
        semgrep) local sc; sc="$(kv SEMGREP_CONFIG)"; (cd "$REPO" && semgrep scan --metrics=off --config "${sc:-p/default}" . 2>&1);;
        aderyn) (cd "$REPO" && aderyn --stdout . 2>&1);;
        myth) (cd "$REPO" && git ls-files '*.sol' | grep -v -E '(^|/)(test|tests|script|lib|node_modules)/|\.t\.sol$' | while IFS= read -r f; do echo "V2-MYTH-FILE $f"; myth analyze "$f" --execution-timeout 300 2>&1; done);;
        codeql) local cl; case "$LNG" in go) cl=go;; ts) cl=javascript;; rust) cl=rust;; *) cl="";; esac
          if [ -z "$cl" ]; then echo "V2-TOOL-UNKNOWN codeql has no language for LANG=$LNG"; false
          else codeql database create "$RD/static/codeql-db" --language="$cl" --source-root="$REPO" --overwrite 2>&1 && codeql database analyze "$RD/static/codeql-db" --download --format=csv --output="$RD/static/codeql.csv" "codeql/$cl-queries" 2>&1 && cat "$RD/static/codeql.csv"; fi;;
        *) echo "V2-TOOL-UNKNOWN $t: v2gate.sh has no invocation for it (a bare run only prints help)"; false;;
      esac; echo "V2-TOOL-EXIT $?"; } > "$out"; echo "static $t -> $(grep -c . "$out") lines"; done; }
static_hits(){ # tool:file:line for hits in value files + every vuln id + every race hit + every swallow site in value files
  value_files > "$TMP/vf"; local f t
  for f in "$RD"/static/*.txt; do [ -e "$f" ] || continue; t="$(basename "$f" .txt)"
    grep -o -E "$LOC_RE" "$f" | sed -E -e "s|^$REPO/||" -e 's|^\./||' -e 's/#L?([0-9]+)$/:\1/' | sort -u | while IFS= read -r x; do
      if [ "$t" = race ] || grep -qxF "${x%:*}" "$TMP/vf"; then grep -qxF "${x%:*}" "$RD/sets/files.txt" && echo "$t:$x"; fi; done
    grep -o -E "$VULN_RE" "$f" | sort -u | sed "s|^|$t:|"
    awk '$1=="V2-CGO"{print "cgo:"$2}' "$f" | sort -u
  done
  body "$RD/sets/SWALLOW.tsv" | cut -f1 | while IFS= read -r x; do grep -qxF "${x%:*}" "$TMP/vf" && echo "swallow:$x"; done; prov_hits; }
# build provenance: every deployed hash (one row per deployed instance, matched by code, never by a recon list) must equal a rebuild at MAINNET_COMMIT
prov_hits(){ [ -s "$RD/provenance.tsv" ] || return 0; local a dp rb; clean "$RD/provenance.tsv" | tail -n +2 | while IFS=$'\t' read -r a dp rb; do
    lv_col "$dp" sha256 2>/dev/null | sort -u > "$TMP/pd"; lv_col "$rb" sha256 2>/dev/null | sort -u > "$TMP/pr"; comm -23 "$TMP/pd" "$TMP/pr" | sed "s|^|prov:$a:|"; done; }

# ---------- runs ----------
rk(){ awk -v k="$2" '{sub(/\r$/,"")} index($0,k"=")==1{print substr($0,length(k)+2); exit}' "$RD/runs/$1.run" 2>/dev/null; }
apath(){ case "$1" in /*) echo "$1";; *) echo "$RD/$1";; esac; }
do_run(){ local id="$1" m="$2" rec="$RD/runs/$1.run"; [ -s "$rec" ] || { echo "FAIL no run record $rec"; exit 2; }
  local wd tf td cmd d log; wd="${FX_WD:-$(rk "$id" workdir)}"; tf="$(apath "$(rk "$id" test_file)")"; td="$(rk "$id" test_dest)"; cmd="$(rk "$id" cmd)"
  [ "$m" = control ] && cmd="$(rk "$id" control_cmd)"; log="${FX_LOGDIR:-$RD/runs}/$id.$m.log"
  case "$m" in main|control) d="";; mutant) d="$(apath "$(rk "$id" mutant_diff)")";; twin) d="$(apath "$(rk "$id" twin_diff)")";; *) echo "bad mode"; exit 2;; esac
  [ -d "$wd" ] && [ -n "$cmd" ] || { echo "FAIL run $id: workdir/cmd missing"; exit 2; }
  if [ -n "$td" ] && [ -s "$tf" ]; then mkdir -p "$(dirname "$wd/$td")"; cp "$tf" "$wd/$td"; fi
  if [ -n "$d" ]; then git -C "$wd" apply "$d" || { echo "FAIL run $id: diff does not apply: $d"; exit 2; }; fi
  { echo "V2-RUN-ID $id"; echo "V2-MODE $m"; echo "V2-COMMIT $(git -C "$wd" rev-parse HEAD)"; echo "V2-CMD $cmd"
    echo "V2-TEST-SHA $( [ -s "$tf" ] && sha256sum "$tf" | cut -c1-64)"
    echo "V2-DIRTY $(git -C "$wd" status --porcelain --untracked-files=no | grep -v -E "$TEST_FILE_RE" | tr '\n' ' ')"
    (cd "$wd" && bash -c "$cmd") 2>&1; echo "V2-EXIT $?"; } > "$log"
  [ -n "$d" ] && git -C "$wd" apply -R "$d"; echo "wrote $log"; }
outcome(){ local log="$1" t="$2" p f; [ -s "$log" ] || { echo NONE; return; }; [[ "$t" =~ ^[A-Za-z0-9_]+$ ]] || { echo NONE; return; }
  case "$OUTCOME" in
    gotest) grep -q -E "^=== RUN +$t\$" "$log" || { echo NONE; return; }; p="^--- PASS: $t "; f="^--- FAIL: $t ";;
    forge) p="^\[PASS\] $t\("; f="^\[FAIL[^]]*\] $t\(";;
    cargo) p="^test ([A-Za-z0-9_]+::)*$t \.\.\. ok\$"; f="^test ([A-Za-z0-9_]+::)*$t \.\.\. FAILED\$";;
    tap) p="^ok [0-9]+ - (.* > )?$t( # .*)?\$"; f="^not ok [0-9]+ - (.* > )?$t( # .*)?\$";;
    *) echo NONE; return;;
  esac
  if grep -q -E "$f" "$log"; then echo FAIL; elif grep -q -E "$p" "$log"; then echo PASS; else echo NONE; fi; }
loghead(){ grep -m1 "^$2 " "$1" 2>/dev/null | cut -d' ' -f2- ; }
lognum(){ grep -o -E "$2=[0-9]+" "$1" 2>/dev/null | head -1 | cut -d= -f2; }
excursion(){ grep -o -E 'V2-EXCURSION [A-Za-z0-9_]+=[0-9]+' "$1" 2>/dev/null | head -1 | sed 's/.*=//'; }
verdict_of(){ # run_id -> verdict<TAB>reason
  local id="$1" r="$RD/runs/$1" lane tf tn; lane="$(rk "$id" lane)"; tf="$(apath "$(rk "$id" test_file)")"; tn="$(rk "$id" test_name)"
  [ -s "$r.run" ] || { printf 'MISSING\tno run record\n'; return; }
  case "$lane" in
    MANUAL_TRACE) if [ -s "$(apath "$(rk "$id" trace_file)")" ] && [ -n "$(rk "$id" next_run)" ] && [[ "$(rk "$id" why)" =~ ^(NO_HARNESS|NEEDS_DEVNET|NEEDS_LIVE_STATE|NEEDS_L1_BROADCAST|ORACLE_NOT_WRITTEN)$ ]]
      then printf 'UNDECIDED\t%s\n' "$(rk "$id" why)"; else printf 'UNSEARCHED\tmanual trace needs trace_file, why enum, next_run\n'; fi; return;;
    DEVNET|LIVE_READ) local lg="$r.main.log" want="$C"; [ "$lane" = LIVE_READ ] && want="$(kv MAINNET_COMMIT)"
      [ "$(loghead "$lg" V2-COMMIT)" = "$want" ] || { printf 'UNSEARCHED\tlog commit != %s\n' "${want:0:12}"; return; }
      grep -q -E 'V2-ASSERT [^ ]+ VIOLATED' "$lg" && { printf 'VIOLATED\tassert\n'; return; }
      if grep -q -E 'V2-ASSERT [^ ]+ HOLDS' "$lg" && [ "$(excursion "$lg")" -gt 0 ] 2>/dev/null; then printf 'HOLDS\tassert+excursion\n'; else printf 'UNSEARCHED\tno assert or no excursion\n'; fi; return;;
    TEST|FUZZ) :;;
    *) printf 'UNSEARCHED\tbad lane %s\n' "$lane"; return;;
  esac
  [ -s "$tf" ] || { printf 'UNSEARCHED\ttest file missing\n'; return; }
  local mp f; mp="$(kv MODULE_PATH)"; grep -q -E "$(tsub "$IMPORT_RE" @M@ "$(rx_lit "$mp")")" "$tf" || { printf 'UNSEARCHED\ttest does not import %s (shadow model?)\n' "$mp"; return; }
  for f in $(rk "$id" calls | tr ';' ' '); do
    grep -q -E "$(tsub "$DECL_RE" @F@ "$f")" "$tf" && { printf 'UNSEARCHED\tSHADOW: test redeclares %s\n' "$f"; return; }
    grep -q -E "(^|[^A-Za-z0-9_])$f\(" "$tf" || { printf 'UNSEARCHED\ttest never calls %s\n' "$f"; return; }; done
  [ -n "$(rk "$id" calls)" ] || { printf 'UNSEARCHED\tcalls= empty\n'; return; }
  local fl vr vf; for fl in $(run_flows "$id"); do vr="$(clean "$RD/model/flows.tsv" | awk -F'\t' -v f="$fl" '$1==f && $5=="Y"{print $6}')"; [ -z "$vr" ] && continue
    vf="$(fname "$(func_of "$C" "${vr%:*}" "${vr##*:}")")"; grep -q -E "(^|[^A-Za-z0-9_])$vf\(" "$tf" || { printf 'UNSEARCHED\tpooled flow %s: test never reads %s (raw balance hides share theft)\n' "$fl" "$vf"; return; }; done
  run_rows "$id" > "$TMP/vrows"; local rkd rw fl cn vr2 vf2; while IFS=$'\t' read -r rkd rw; do case "$rkd" in CELL) fl="${rw%%/*}"; cn="${rw#*/}";;
      HYP) fl="$(clean "$RD/council/s1-rows.tsv" | awk -F'\t' -v h="$rw" '$1==h{print $4}')"; cn="$(clean "$RD/council/s1-rows.tsv" | awk -F'\t' -v h="$rw" '$1==h{print $5}')";; *) continue;; esac
    [[ "$cn" =~ ^(ACCOUNTING|ATOMICITY|PRIVILEGE|PRICE|ID_REPLAY)$ ]] || continue; vr2="$(clean "$RD/model/flows.tsv" | awk -F'\t' -v f="$fl" '$1==f{print $6}')"; [ -z "$vr2" ] && continue
    vf2="$(fname "$(func_of "$C" "${vr2%:*}" "${vr2##*:}")")"; grep -q -E "(^|[^A-Za-z0-9_])$vf2\(" "$tf" || { printf 'UNSEARCHED\t%s: test never reads %s, the flow value_read (what the victim holds)\n' "$rw" "$vf2"; return; }; done < "$TMP/vrows"
  local lg="$r.main.log" o; o="$(outcome "$lg" "$tn")"
  [ "$(loghead "$lg" V2-COMMIT)" = "$C" ] || { printf 'UNSEARCHED\tmain log not at TARGET_COMMIT\n'; return; }
  [ "$(loghead "$lg" V2-TEST-SHA)" = "$(sha256sum "$tf" | cut -c1-64)" ] || { printf 'UNSEARCHED\ttest changed after its run (stale log)\n'; return; }
  [ -z "$(loghead "$lg" V2-DIRTY | tr -d ' ')" ] || { printf 'UNSEARCHED\tmain run on modified source\n'; return; }
  case "$o" in
    PASS) [ "$(excursion "$lg")" -gt 0 ] 2>/dev/null || { printf 'UNSEARCHED\tno excursion (danger zone never reached)\n'; return; }
      # conservation is a property of call sequences: one call, or one test, cannot show an accounting desync that needs two
      if awk -F'\t' '$1=="CELL" && $2 ~ /\/ACCOUNTING$/{f=1} END{exit !f}' "$TMP/vrows"; then local sq
        [ "$lane" = FUZZ ] || { printf 'UNSEARCHED\taccounting HOLDS needs a stateful fuzz campaign (lane FUZZ), not one test\n'; return; }
        sq="$(lognum "$lg" V2-FUZZ-SEQ)"; [ -n "$sq" ] && [ "$sq" -ge 2 ] || { printf 'UNSEARCHED\taccounting fuzz must run call sequences (V2-FUZZ-SEQ=<calls per sequence>, at least 2)\n'; return; }; fi
      if [ "$lane" = FUZZ ]; then local mn ex fx; mn="$(lognum "$lg" V2-FUZZ-MIN)"; { [ -n "$mn" ] && [ "$mn" -le 1 ]; } || [ -n "$(rk "$id" fuzz_reason)" ] || { printf 'UNSEARCHED\tfuzz never went to 0/1 and no fuzz_reason\n'; return; }
        ex="$(lognum "$lg" V2-FUZZ-EXECS)"; fx="$(kv FUZZ_EXECS)"; fx="${fx:-1000000}"; [ -n "$ex" ] && [ "$ex" -ge "$fx" ] || { printf 'UNSEARCHED\tfuzz too shallow: V2-FUZZ-EXECS=%s, floor FUZZ_EXECS=%s\n' "${ex:-none}" "$fx"; return; }; fi
      [ "$(outcome "$r.mutant.log" "$tn")" = FAIL ] || { printf 'UNSEARCHED\tmutant survived or not run (test is a no-op)\n'; return; }
      [ -n "$(loghead "$r.mutant.log" V2-DIRTY | tr -d ' ')" ] || { printf 'UNSEARCHED\tmutant run did not change source\n'; return; }
      mut_lines "$(apath "$(rk "$id" mutant_diff)")" > "$TMP/vml"; fnl < "$TMP/vml" > "$TMP/vmf"
      # an outsider-attack run (guard, trusted source, caller path) passes only beside a passing authorized control, and one mutant proves one guard line
      if awk -F'\t' '$1=="GUARD"||$1=="IDSRC"||$1=="CALLER"{f=1} END{exit !f}' "$TMP/vrows"; then
        [ "$(outcome "$r.control.log" "$(rk "$id" control_test)")" = PASS ] && [ "$(loghead "$r.control.log" V2-COMMIT)" = "$C" ] && [ -z "$(loghead "$r.control.log" V2-DIRTY | tr -d ' ')" ] || { printf 'UNSEARCHED\tguard run has no passing authorized control (the legit caller must succeed through the same harness)\n'; return; }
        [ "$(awk -F'\t' '$1=="GUARD"||$1=="IDSRC"||$1=="CALLER"{x=$2; sub(/@.*/,"",x); print x}' "$TMP/vrows" | sort -u | grep -x -F -f "$TMP/vml" | wc -l)" -le 1 ] || { printf 'UNSEARCHED\tmutant breaks several guard rows at once (each guard line needs its own killed mutant)\n'; return; }; fi
      while IFS=$'\t' read -r rkd rw; do case "$rkd" in
          GUARD) grep -qx -F "$rw" "$TMP/vml" || { printf 'UNSEARCHED\tmutant does not break guard %s (a GUARD run must remove or flip that line)\n' "$rw"; return; }; continue;;
          IDSRC) grep -qx -F "$rw" "$TMP/vml" || { printf 'UNSEARCHED\tmutant does not change trusted-value source %s (an IDSRC run must change that line)\n' "$rw"; return; }; continue;;
          CALLER) grep -qx -F "${rw%@*}" "$TMP/vml" || { printf 'UNSEARCHED\tmutant does not break guard %s of caller path %s\n' "${rw%@*}" "${rw##*@}"; return; }; continue;;
          CELL) clean "$RD/model/flows.tsv" | awk -F'\t' -v f="${rw%%/*}" '$1==f{print $2";"$3";"$6";"$9}' | splitl | fnl > "$TMP/vaf";;
          HYP) clean "$RD/council/s1-rows.tsv" | awk -F'\t' -v h="$rw" '$1==h{print $6";"$10}' | splitl | fnl > "$TMP/vaf";;
          *) continue;; esac
        [ -n "$(comm -12 "$TMP/vaf" "$TMP/vmf")" ] || { printf 'UNSEARCHED\tmutant breaks none of %s own code (%s): break its guard, site or sinks\n' "$rw" "$(tr '\n' ' ' < "$TMP/vaf" | cut -c1-120)"; return; }; done < "$TMP/vrows"
      printf 'HOLDS\tpass+excursion+mutant-killed\n';;
    FAIL) [ "$(outcome "$r.control.log" "$(rk "$id" control_test)")" = PASS ] && [ "$(loghead "$r.control.log" V2-COMMIT)" = "$C" ] && [ -z "$(loghead "$r.control.log" V2-DIRTY | tr -d ' ')" ] || { printf 'UNSEARCHED\tno passing legit-flow control at TARGET_COMMIT\n'; return; }
      printf 'VIOLATED\tfail+control-pass\n';;
    *) printf 'UNSEARCHED\tno test result in log\n';;
  esac; }
run_flows(){ dispatch_all | awk -F'\t' -v r="$1" '$4==r{print $2"\t"$1}' | while IFS=$'\t' read -r k row; do case "$k" in CELL) echo "${row%%/*}";; HYP) clean "$RD/council/s1-rows.tsv" | awk -F'\t' -v h="$row" '$1==h{print $4}';; esac; done | sort -u; }
run_rows(){ dispatch_all | awk -F'\t' -v r="$1" '$4==r{print $2"\t"$1}'; }
do_verdicts(){ mkdir -p "$RD/runs"; { printf 'run_id\tverdict\treason\n'; for f in "$RD"/runs/*.run; do [ -e "$f" ] || continue; id="$(basename "$f" .run)"; printf '%s\t%s\n' "$id" "$(verdict_of "$id")"; done; } > "$RD/runs/VERDICTS.tsv"; }
V(){ awk -F'\t' -v i="$1" '$1==i{print $2}' "$RD/runs/VERDICTS.tsv" 2>/dev/null; }

# ---------- dispatch (all cards) ----------
dispatch_all(){ local f; for f in "$RD"/dispatch.tsv "$RD"/dispatch-C*.tsv; do [ -e "$f" ] && body "$f"; done; }
DH=$'row_id\tkind\tlane\trun_id\twhy'
check_dispatch_file(){ local f="$1"; hdr "$f" "$DH" || return; enum "$f" kind 'HYP|CELL|GUARD|IDSRC|CALLER|MINED|STATIC|PROP|PRIORFIX|CATALOG|SWEEP|COMMITWALK|S2|DEV|COMBO|PATH|SEAM'
  enum "$f" lane 'TEST|FUZZ|DEVNET|LIVE_READ|MANUAL_TRACE'; filled "$f" run_id
  clean "$RD/$f" | awk -F'\t' 'NR>1 && (($3=="MANUAL_TRACE") != ($5 ~ /^(NO_HARNESS|NEEDS_DEVNET|NEEDS_LIVE_STATE|NEEDS_L1_BROADCAST|ORACLE_NOT_WRITTEN)$/)){print NR-1}' | gq . && fail "$f: why must be an enum exactly when lane=MANUAL_TRACE"
  clean "$RD/$f" | awk -F'\t' 'NR>1 && ($2=="GUARD"||$2=="IDSRC"||$2=="CALLER") && $3!~/^(TEST|FUZZ|MANUAL_TRACE)$/{print $1}' | gq . && fail "$f: GUARD / IDSRC / CALLER rows need a TEST or FUZZ run (a mutant breaks the guard) or MANUAL_TRACE"
  local ax; ax="$(clean "$RD/$f" | awk -F'\t' 'NR>1 && $2=="CELL" && $1 ~ /\/ACCOUNTING$/ && $3=="TEST"{print $1}' | head -3 | tr '\n' ' ')"
  [ -n "$ax" ] && fail "$f: ACCOUNTING cells need a stateful fuzz campaign (lane FUZZ), a DEVNET run or MANUAL_TRACE, never one TEST: $ax"; :; }
in_dispatch(){ dispatch_all | awk -F'\t' -v k="$1" '$2==k{print $1}'; }

# ---------- derived files ----------
do_derive(){
  local cls; cls="$(kv TARGET_CLASS)"
  if [ -n "$cls" ]; then { printf 'child\tparent\n'; route_children "$cls"; } > "$RD/routing.tsv"; fi
  if [ -s "$RD/model/seams.tsv" ]; then derive_combos; fi
  if [ -s "$RD/chains/nodes.tsv" ]; then derive_paths; fi
  if [ -s "$RD/model/seams.tsv" ] && [ -s "$RD/council/s1-rows.tsv" ]; then derive_seam_cands > "$RD/seam-cands.tsv"; fi
  if [ "$(kv COMMIT_WALK)" = YES ] && [ -n "$(kv COMPETITORS)" ] && [ "$(kv COMPETITORS)" != NONE ]; then derive_walk; fi; echo derived; }
derive_combos(){ clean "$RD/model/seams.tsv" | awk -F'\t' 'NR>1{s=($6=="Y")+($7=="Y")+($8=="N"||$8=="BOTH_ASSUME")+($9=="Y"); print $1"\t"$2"\t"$3"\t"s}' > "$TMP/sc"
  clean "$RD/model/assumptions.tsv" 2>/dev/null | awk -F'\t' 'NR>1{print $3}' | sort -u > "$TMP/asrc"
  { printf 'combo_id\tseams\tscore\n'
    awk -F'\t' -v af="$TMP/asrc" 'BEGIN{while((getline l < af)>0) a[l]=1} $4>=2 || a[$1]{print "P-"$1"\t"$1"\t"$4}' "$TMP/sc"
    awk -F'\t' 'NR==FNR{a[NR]=$0; n=NR; next} END{for(i=1;i<=n;i++) for(j=1;j<=n;j++) if(i!=j){split(a[i],x,"\t"); split(a[j],y,"\t"); if(x[3]==y[2] && x[2]!=y[3]) print "T-"x[1]"-"y[1]"\t"x[1]";"y[1]"\t"x[4]+y[4]}}' "$TMP/sc" "$TMP/sc" | sort -t"$(printf '\t')" -k3,3nr -k1,1 > "$TMP/tri"
    head -5 "$TMP/tri"; } > "$RD/combos.tsv"
  { printf 'combo_id\tseams\tscore\n'; tail -n +6 "$TMP/tri"; } > "$RD/combos-cut.tsv"; }
# every candidate (plan, Stage-2 row, deviation; killed ones too) touching a non-trivial seam: a site in a seam end function, or an attack on an assumption sourced from the seam
derive_seam_cands(){ printf 'seam_id\tcandidates\n'; local sid sf st fs
  clean "$RD/model/seams.tsv" | awk -F'\t' 'NR>1 && ($6=="Y"||$7=="Y"||$9=="Y"){print $1"\t"$4"\t"$5}' | while IFS=$'\t' read -r sid sf st; do
    { func_of "$C" "${sf%:*}" "${sf##*:}"; func_of "$C" "${st%:*}" "${st##*:}"; } | sort -u > "$TMP/sef"
    clean "$RD/model/assumptions.tsv" | awk -F'\t' -v s="$sid" 'NR>1 && $3==s{print $1}' | sort -u > "$TMP/sea"
    printf '%s\t%s\n' "$sid" "$({ clean "$RD/council/s1-rows.tsv" | awk -F'\t' 'NR>1{print $1"\t"$6";"$10"\t"$8}'; clean "$RD/council/s2-rows.tsv" 2>/dev/null | awk -F'\t' 'NR>1{print $1"\t"$5"\t-"}'
      clean "$RD/deviation.tsv" 2>/dev/null | awk -F'\t' 'NR>1{print $1"\t"$4"\t"$2}'; } | while IFS=$'\t' read -r id sites ar; do
      if printf '%s\n' "$sites" | splitl | grep -v -x -E 'UNGUARDED|NO_GUARD|NONE' | fnl | gq -x -F -f "$TMP/sef" || printf '%s\n' "$ar" | splitl | gq -x -F -f "$TMP/sea"; then echo "$id"; fi; done | sort -u | paste -sd';')"; done; }
# component edges: a value function defined in one component, called (Name( after a non-identifier char) from a file of another component
derive_edges(){ printf 'from\tto\tfunc\n'; local vf f n to cf fr
  value_funcs | grep -v '::_TOP$' | while IFS= read -r vf; do f="${vf%%::*}"; n="${vf##*::}"; [ ${#n} -ge 3 ] || continue; to="$(echo "$f" | comp_of)"; [ "$to" = "(none)" ] && continue
    G grep -l -I -E "(^|[^A-Za-z0-9_])${n}[(]" "$C" -- "${SP[@]}" 2>/dev/null | sed "s|^$C:||" | while IFS= read -r cf; do fr="$(echo "$cf" | comp_of)"; [ "$fr" != "$to" ] && [ "$fr" != "(none)" ] && printf '%s\t%s\t%s\n' "$fr" "$to" "$vf"; done; done | sort -u; }
derive_paths(){ # backward search from terminal nodes, depth <= K (default 4), every path of >= 2 nodes
  local K; K="$(kv CHAIN_K)"; K="${K:-4}"
  local CAP; CAP="$(kv CHAIN_CAP)"; CAP="${CAP:-300}"
  clean "$RD/chains/nodes.tsv" | awk -F'\t' -v K="$K" -v CAP="$CAP" 'NR==1{next} {id[NR]=$1; pre[NR]=$2; eff[NR]=$3; term[NR]=$4; n=NR}
    function inter(a,b,  i,j,x,y,m){m=split(a,x,";"); split(b,y,";"); for(i=1;i<=m;i++){ if(x[i]=="") continue; for(j in y) if(y[j]==x[i]) return 1}; return 0}
    function walk(v,path,d,  u){ if(d>=2){ if(++cnt>CAP){cut++; return}; print path }; if(d>=K) return; for(u=2;u<=n;u++) if(u!=v && index(";"path";",";"id[u]";")==0 && inter(eff[u],pre[v])) walk(u, id[u]";"path, d+1) }
    END{for(v=2;v<=n;v++) if(term[v]=="Y"){cnt=0; walk(v,id[v],1)}; print "paths cut by CHAIN_CAP: "cut+0 > "/dev/stderr"}' 2>"$RD/chains/paths-cut.txt" | sort -u | awk 'BEGIN{print "path_id\tnodes"} {printf "X%04d\t%s\n", NR, $0}' > "$RD/chains/paths.tsv"; }
derive_walk(){ local g; g="$(kv WALK_GREP)"; mkdir -p "$RD/commitwalk"; { printf 'repo\tcommit\n'
  for pr in $(kv COMPETITORS | tr ',' ' '); do local n="${pr%%:*}" r="${pr#*:}" p h b; p="${r%@*}"; h="${r##*@}"; b="$(kv WALK_BASE | tr ',' '\n' | awk -F: -v n="$n" '$1==n{print $2}')"
    if [ -z "$b" ] || [ "$b" = ROOT ]; then git -C "$p" log --format=%H -i -E --grep="$g" "$h"; else git -C "$p" log --format=%H -i -E --grep="$g" "$b..$h"; fi | sed "s|^|$n\t|"; done; } > "$RD/commitwalk/denominator.tsv"; }

# ---------- locks + log ----------
CARDS="C00 C01 C02 C02P C03 C04 C05 C06 C07 C08 C09 C10 C11 C12 C13"
declare -A ART=([C00]="RUN.env scope.txt escapes.tsv catalog.sha256" [C01]="patterns.tsv sets static static-triage.tsv prior-art.tsv prior-art-search.tsv provenance.tsv prov" [C02]="model live" [C02P]="props"
 [C03]="council/s1-rows.tsv council/s1-seat-A.md council/s1-seat-B.md council/s1-seat-C.md council/s1-seat-D.md council/s1-grid.md" [C04]="dispatch.tsv routing.tsv"
 [C05]="runs" [C06]="priorfix.tsv sweeps.tsv sweeps sweeps-triage.tsv backstop.tsv backstop dispatch-C06.tsv" [C07]="commitwalk dispatch-C07.tsv"
 [C08]="council/s2-rows.tsv council/s2-seat-A.md council/s2-seat-B.md council/s2-seat-C.md council/s2-seat-D.md council/beat-the-auditor.md council/blindspots.md council/blindspot-gaps.tsv dispatch-C08.tsv"
 [C09]="deviation.tsv combos.tsv combos-cut.tsv units.tsv dispatch-C09.tsv" [C10]="chains escalation.tsv seam-escalation.tsv seam-cands.tsv dispatch-C10.tsv" [C11]="ledger.tsv runs" [C12]="adj" [C13]="feedback.tsv coverage.md")
lockfiles(){ local a; for a in ${ART[$1]}; do [ -e "$RD/$a" ] && (cd "$RD" && find "$a" -type f ! -name VERDICTS.tsv ! -name '*.lock'); done | sort; }
check_locks(){ local c; for c in $CARDS; do [ "$c" = "$1" ] && break
    if [ ! -s "$RD/locks/$c.sha256" ]; then fail "earlier card $c has no lock (run its gate first)"; continue; fi
    if [ "$(cat "$RD/locks/$c.sha256")" = "EMPTY $c" ]; then [ -z "$(lockfiles "$c")" ] || fail "$c artifacts changed after its gate passed: re-run $c and every later card"; continue; fi
    (cd "$RD" && sha256sum -c --quiet "locks/$c.sha256" >/dev/null 2>&1) || fail "$c artifacts changed after its gate passed: re-run $c and every later card"; done; }
write_lock(){ mkdir -p "$RD/locks"; local new="$TMP/lock" seen=0 c; (cd "$RD" && lockfiles "$1" | xargs -r -d '\n' sha256sum) > "$new"; [ -s "$new" ] || echo "EMPTY $1" > "$new"
  if [ -s "$RD/locks/$1.sha256" ] && ! cmp -s "$new" "$RD/locks/$1.sha256"; then for c in $CARDS; do [ $seen = 1 ] && rm -f "$RD/locks/$c.sha256"; [ "$c" = "$1" ] && seen=1; done; echo "note: $1 changed, later locks cleared"; fi
  cp "$new" "$RD/locks/$1.sha256"; }
glog(){ printf '%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$CARD" "$1" "$FAILS" >> "$RD/gate-log.tsv"; }

# ======================= CARD GATES =======================
g_C00(){ need RUN.env scope.txt || return
  local k; for k in RUN_ID TARGET_REPO TARGET_COMMIT PRIOR_AUDIT_COMMIT UPSTREAM_COMMIT MAINNET_COMMIT SATURATION AUDIT_MODE COUNCIL_AGENTS LANG MODULE_PATH BUG_FILE TARGET_CLASS STATIC_TOOLS COMMIT_WALK RAW_BALANCE_FUNCS CANARY_ROOT; do [ -n "$(kv $k)" ] || fail "RUN.env: $k missing"; done
  [[ "$MODE" =~ ^(INTERNAL|EXTERNAL)$ ]] || fail "AUDIT_MODE must be INTERNAL|EXTERNAL"
  [[ "$(kv COUNCIL_AGENTS)" =~ ^(YES|NO)$ ]] || fail "COUNCIL_AGENTS must be YES|NO (owner answers at start)"
  [ -s "$V2/gates/patterns/$LNG.tsv" ] || fail "no V2 patterns for LANG=$LNG"
  [ -s "$V2/gates/lang/$LNG.env" ] || fail "no V2 language file gates/lang/$LNG.env"
  [[ "$C" =~ ^[0-9a-f]{40}$ ]] && G cat-file -e "$C^{commit}" 2>/dev/null || fail "TARGET_COMMIT must be a full sha present in TARGET_REPO"
  [ "$(G rev-parse HEAD 2>/dev/null)" = "$C" ] || fail "TARGET_REPO HEAD != TARGET_COMMIT"
  local p m b; p="$(kv PRIOR_AUDIT_COMMIT)"; [ "$p" = NONE ] || G merge-base --is-ancestor "$p" "$C" 2>/dev/null || fail "PRIOR_AUDIT_COMMIT not an ancestor of TARGET_COMMIT"
  m="$(kv MAINNET_COMMIT)"; [[ "$m" =~ ^NONE: ]] || G cat-file -e "$m^{commit}" 2>/dev/null || fail "MAINNET_COMMIT must be a sha in the repo or NONE:<reason>"
  local u; u="$(kv UPSTREAM_COMMIT)"; [ "$u" = NONE ] || { [[ "$u" =~ ^[0-9a-f]{40}$ ]] && G cat-file -e "$u^{commit}" 2>/dev/null; } || fail "UPSTREAM_COMMIT must be NONE (not a fork) or the full sha of the upstream parent, fetched into TARGET_REPO"
  [[ "$(kv SATURATION)" =~ ^(FRESH|WORKED|SATURATED)$ ]] || fail "SATURATION must be FRESH|WORKED|SATURATED"
  [ "$(kv SATURATION)" = SATURATED ] && { esc SATURATED_GO run || fail "SATURATION=SATURATED needs the owner go before any model work (owner escape SATURATED_GO run)"; }
  local fx; fx="$(kv FUZZ_EXECS)"; [ -z "$fx" ] || [[ "$fx" =~ ^[0-9]+$ ]] || fail "FUZZ_EXECS must be a number"; [ -n "$fx" ] && [ "$fx" -lt 1000000 ] 2>/dev/null && { esc FUZZ_SHALLOW run || fail "FUZZ_EXECS below 1000000 needs the owner escape FUZZ_SHALLOW run"; }
  b="$(kv BUG_FILE)"; [ "$b" = NONE ] || [ -s "$b" ] || fail "BUG_FILE not found: $b"
  # external mechanisms: the catalog this run uses is fully ingested, fresh, and pinned (later cards fail on any change: no drift mid-run)
  local io; io="$(bash "$V2/gates/ingest.sh" check 2>&1)" || fail "MECHANISM CATALOG: ingest.sh check fails: $(grep '^FAIL' <<< "$io" | head -3 | tr '\n' ';')"
  local pe; pe="$(sed -n 's/^PENDING //p' <<< "$io")"; [ "${pe:-0}" -eq 0 ] || esc INGEST_PENDING run || fail "MECHANISM CATALOG: $pe pulled findings not triaged (ingest.sh pending); a run starts on a fully ingested catalog (owner escape INGEST_PENDING run)"
  local ag mx; ag="$(sed -n 's/^AGE_DAYS //p' <<< "$io")"; mx="$(kv INGEST_MAX_DAYS)"; mx="${mx:-30}"; [ -n "$ag" ] && [ "$ag" -le "$mx" ] || esc INGEST_STALE run || fail "MECHANISM CATALOG: last pull ${ag:-never} days ago, limit $mx: pull first (ingest.sh pull ...) or owner escape INGEST_STALE run"
  local bl; bl="$(sed -n 's/^BACKLOG //p' <<< "$io")"; [ "${bl:-0}" -eq 0 ] || esc INGEST_BACKLOG run || fail "MECHANISM CATALOG: $bl source(s) stopped at the page cap before reaching findings already pulled: pull again with more pages (owner escape INGEST_BACKLOG run)"
  catalog_sha > "$RD/catalog.sha256"
  awk -F'\t' -v c="$(kv TARGET_CLASS)" '$1==c{f=1} END{exit !f}' "$REF/catalog-routing.tsv" || fail "TARGET_CLASS not in catalog-routing.tsv"
  local cl; cl="$(awk -F'\t' -v c="$(kv TARGET_CLASS)" '$1==c{print $3}' "$REF/catalog-routing.tsv")"
  [ -n "$cl" ] && [ "$cl" = "$LNG" ] || fail "TARGET_CLASS $(kv TARGET_CLASS) is for LANG=${cl:-?} but RUN.env has LANG=$LNG (class decides which catalog children and sweeps are required)"
  [ ${#SP[@]} -gt 0 ] || fail "scope.txt has no pathspec"
  [ -d "$(kv CANARY_ROOT)" ] || fail "CANARY_ROOT is not a directory (your local folder: canaries.tsv plus the clones it names)"
  [ ! -e "$(kv CANARY_ROOT)/canaries.tsv" ] || [ "$(clean "$(kv CANARY_ROOT)/canaries.tsv" | head -1)" = "$CANH" ] || fail "CANARY_ROOT/canaries.tsv header must be: $(tr '\t' ' ' <<< "$CANH")"
  [[ "$(kv COMMIT_WALK)" =~ ^(YES|NO)$ ]] || fail "COMMIT_WALK must be YES|NO (NO unless the owner asked for the competitor walk)"
  if [ "$(kv COMMIT_WALK)" = YES ]; then esc WALK_ON run || fail "COMMIT_WALK=YES: the competitor walk runs only when the owner asks for it (owner escape WALK_ON run)"
  local k2; for k2 in COMPETITORS WALK_BASE WALK_GREP; do [ -n "$(kv $k2)" ] || fail "RUN.env: $k2 missing (needed when COMMIT_WALK=YES)"; done
  [ "$(kv WALK_GREP)" = "$(cat "$V2/gates/walk-grep.txt")" ] || esc WALK_GREP run || fail "WALK_GREP differs from V2 default (owner escape needed)"
  local pr; for pr in $(kv COMPETITORS | tr ',' ' '); do [ "$pr" = NONE ] && continue
    [[ "$pr" =~ ^[a-z0-9_-]+:/[^@]+@[0-9a-f]{40}$ ]] || { fail "COMPETITORS entry must be name:/abs/path@<40-hex pinned head>: $pr"; continue; }
    r="${pr#*:}"; git -C "${r%@*}" cat-file -e "${pr##*@}^{commit}" 2>/dev/null || fail "competitor head not in repo: $pr"; done
  [[ " $(kv STATIC_TOOLS) " == *" race "* ]] && [ -z "$(kv RACE_PKGS)" ] && fail "STATIC_TOOLS has race: RACE_PKGS required"
  local rq nm; for f in competitors-required.tsv static-required.tsv; do [ -s "$REF/$f" ] || fail "reference/$f missing"; done
  rq="$(awk -F'\t' -v c="$(kv TARGET_CLASS)" 'NR>1 && $1==c{print $2}' "$REF/competitors-required.tsv")"
  for nm in $rq; do [ "$nm" = - ] && continue; [[ ",$(kv COMPETITORS)," == *",$nm:"* ]] || esc COMPETITOR_SKIP "$nm" || fail "required competitor $nm not in COMPETITORS (class $(kv TARGET_CLASS); owner escape COMPETITOR_SKIP $nm)"; done; fi
  rq="$(awk -F'\t' -v c="$(kv TARGET_CLASS)" 'NR>1 && $1==c{print $2}' "$REF/static-required.tsv")"
  for nm in $rq; do [ "$nm" = - ] && continue; [[ " $(kv STATIC_TOOLS) " == *" $nm "* ]] || esc TOOL_SKIP "$nm" || fail "required static tool $nm not in STATIC_TOOLS (owner escape TOOL_SKIP $nm)"; done
  if [ -s "$RD/escapes.tsv" ]; then hdr escapes.tsv $'gate\tkey\treason\towner_ok'; enum escapes.tsv owner_ok 'OWNER-OK 20[0-9]{2}-[0-9]{2}-[0-9]{2}.*'; fi; }

g_C01(){ need patterns.tsv sets/files.txt prior-art.tsv static-triage.tsv || return
  hdr patterns.tsv $'set\tregex\tnote'; gap "default patterns removed" <(body "$RD/patterns.tsv" | cut -f1,2) <(default_patterns)
  diff -q <(files_set) "$RD/sets/files.txt" >/dev/null || fail "sets/files.txt is not the file list at TARGET_COMMIT"
  local s; for s in $SETS; do need "sets/$s.tsv" || continue; compute_set "$s" | cut -f1 > "$TMP/c.$s"
    diff -q "$TMP/c.$s" <(body "$RD/sets/$s.tsv" | cut -f1) >/dev/null || fail "sets/$s.tsv differs from the recomputed set ($(minus "$TMP/c.$s" <(body "$RD/sets/$s.tsv" | cut -f1) | wc -l) dropped)"; done
  local p; p="$(kv PRIOR_AUDIT_COMMIT)"; [ "$p" = NONE ] || diff -q <(G diff --name-only "$p" "$C" -- "${SP[@]}" | sort) "$RD/sets/author-delta.txt" >/dev/null || fail "sets/author-delta.txt is not git diff PRIOR..TARGET"
  diff -q <(fork_delta) "$RD/sets/fork-delta.txt" >/dev/null 2>&1 || fail "sets/fork-delta.txt is not git diff UPSTREAM..TARGET (run compute)"
  commit_funcs > "$TMP/cf"; diff -q "$TMP/cf" "$RD/sets/commit-funcs.tsv" >/dev/null 2>&1 || fail "sets/commit-funcs.tsv is not the recomputed commit x value-function list (run compute)"
  author_overlap > "$TMP/ao"; diff -q "$TMP/ao" "$RD/sets/author-overlap.tsv" >/dev/null 2>&1 || fail "sets/author-overlap.tsv is not the recomputed author overlap (run compute)"
  local t; for t in $(kv STATIC_TOOLS); do need "static/$t.txt" || continue
    grep -q '^V2-TOOL-EXIT ' "$RD/static/$t.txt" || fail "static/$t.txt was not written by 'v2gate.sh static'"
    [ "$(loghead "$RD/static/$t.txt" V2-TOOL-COMMIT)" = "$C" ] || fail "static/$t.txt ran on another commit"
    grep -q '^V2-TOOL-MISSING' "$RD/static/$t.txt" && { esc TOOL_MISSING "$t" || fail "static tool $t not installed (install it or owner escape)"; }
    grep -q '^V2-TOOL-UNKNOWN' "$RD/static/$t.txt" && fail "static tool $t never ran: $(grep -m1 '^V2-TOOL-UNKNOWN' "$RD/static/$t.txt" | cut -d' ' -f2-)"; done
  hdr static-triage.tsv $'hit\tdisposition'; enum static-triage.tsv disposition 'DISPATCH|DUP_OF:.+|NOT_VALUE_PATH:.{8,}'
  static_hits | sort -u > "$TMP/hits"; gap "static hits without triage" <(col static-triage.tsv hit) "$TMP/hits"
  clean "$RD/static-triage.tsv" | awk -F'\t' 'NR>1 && $1 ~ /^prov:/ && $2!="DISPATCH"{print $1}' | head -3 > "$TMP/pv"; [ -s "$TMP/pv" ] && fail "a deployed hash no rebuild matches must be DISPATCH (the audited source is not what runs): $(tr '\n' ' ' < "$TMP/pv")"
  # build provenance: what runs is what we audit (deployed hashes per instance vs a rebuild at MAINNET_COMMIT)
  local mc; mc="$(kv MAINNET_COMMIT)"; if [[ ! "$mc" =~ ^NONE ]]; then if need provenance.tsv && hdr provenance.tsv $'artifact\tdeployed\trebuilt'; then
    [ -n "$(body "$RD/provenance.tsv")" ] || fail "provenance.tsv has no artifact (list every deployed binary, image, contract code and bundle)"
    clean "$RD/provenance.tsv" | tail -n +2 | while IFS=$'\t' read -r a dp rb; do local x v; for x in "$dp" "$rb"; do
        [[ "$x" =~ ^prov/[A-Za-z0-9_.-]+\.tsv$ ]] || { echo "$a: $x must be prov/<name>.tsv written by 'v2gate.sh prov'"; continue; }
        v="$(lv_check "$x")" || { echo "$a: $v"; continue; }; lv_col "$x" sha256 > "$TMP/ph" 2>/dev/null && [ -s "$TMP/ph" ] || echo "$a: $x has no sha256 rows"; done
      grep -q -F "${mc:0:12}" "$RD/${rb%.tsv}.q" 2>/dev/null || echo "$a: rebuild query does not name MAINNET_COMMIT ${mc:0:12} (rebuild what mainnet runs)"; done > "$TMP/pb"
    [ -s "$TMP/pb" ] && fail "provenance: $(head -3 "$TMP/pb" | tr '\n' ';')"; fi; fi
  hdr prior-art.tsv $'pa_id\tsource\tref\tsite\tstatus\tfix_commit'; uniq_col prior-art.tsv pa_id
  enum prior-art.tsv source 'BUGFILE|REPO_AUDIT|PRIOR_RUN|PUBLIC'; enum prior-art.tsv status 'FIXED|OPEN|ACK'
  local bf; bf="$(kv BUG_FILE)"; if [ "$bf" != NONE ]; then
    clean "$RD/prior-art.tsv" | awk -F'\t' 'NR>1 && $2=="BUGFILE"{print $3}' | while IFS= read -r r; do grep -q -E "^\| *${r#row:} *\|" "$bf" || echo "$r"; done > "$TMP/badref"
    [ -s "$TMP/badref" ] && fail "prior-art BUGFILE refs not in BUG_FILE: $(head -3 "$TMP/badref" | tr '\n' ' ')"; fi
  G ls-tree -r --name-only "$C" | grep -i -E '(^|/)audits?/|audit[^/]*\.(pdf|md)$' | sort > "$TMP/ra"; gap "audit reports inside the repo not in prior-art" <(clean "$RD/prior-art.tsv" | awk -F'\t' '$2=="REPO_AUDIT"{print $3}') "$TMP/ra"
  clean "$RD/prior-art.tsv" | awk -F'\t' 'NR>1 && $6!="-"{print $6}' | while IFS= read -r h; do G cat-file -e "$h^{commit}" 2>/dev/null || echo "$h"; done > "$TMP/badh"
  [ -s "$TMP/badh" ] && fail "prior-art fix_commit does not exist (fabricated provenance?): $(head -3 "$TMP/badh" | tr '\n' ' ')"
  clean "$RD/prior-art.tsv" | awk -F'\t' 'NR>1 && $5=="FIXED" && $6=="-"{print $1}' | gq . && fail "prior-art FIXED rows need fix_commit"
  cites "prior-art site" < <(col prior-art.tsv site | grep -v '^-$')
  # prior art is searched in every place it can hide, not only the repo (no false FRESH)
  if need prior-art-search.tsv && hdr prior-art-search.tsv $'locus\tquery\thits'; then enum prior-art-search.tsv locus 'ORG_REPOS|BOUNTY_PAGE|AUDITOR_INDEX|WEB|OTHER'; filled prior-art-search.tsv query; enum prior-art-search.tsv hits '[0-9]+'
    gap "prior-art loci not searched" <(col prior-art-search.tsv locus) <(printf '%s\n' ORG_REPOS BOUNTY_PAGE AUDITOR_INDEX WEB); fi; }

M=model
COLS="ACCOUNTING ID_REPLAY STATE_EDGE ATOMICITY PRIVILEGE PRICE LIVENESS"
g_C02(){ need $M/components.tsv $M/flows.tsv $M/grid.tsv $M/ids.tsv $M/promises.tsv $M/assumptions.tsv $M/seams.tsv $M/exclusions.tsv $M/deps.tsv $M/states.tsv || return
  hdr $M/components.tsv $'comp\tpathspec\trole'; uniq_col $M/components.tsv comp; filled $M/components.tsv role
  grep -v -E "$TEST_RE" "$RD/sets/files.txt" > "$TMP/src"; col $M/components.tsv pathspec > "$TMP/ps"
  awk -v pf="$TMP/ps" 'BEGIN{while((getline l < pf)>0) if(l!="") p[++n]=l} {for(i=1;i<=n;i++) if(index($0,p[i])==1) next; print}' "$TMP/src" > "$TMP/nocomp"; [ -s "$TMP/nocomp" ] && fail "files in no component: $(wc -l < "$TMP/nocomp"), e.g. $(head -3 "$TMP/nocomp" | tr '\n' ' ')"
  hdr $M/exclusions.tsv $'set\tkey\treason'; enum $M/exclusions.tsv set 'WRITE|ENTRY|ID|PANIC|STATUS|EXTERNAL|ASSUMPTION|RELATION'; enum $M/exclusions.tsv reason 'TEST_ONLY|LOG_OR_METRIC|CACHE_REBUILDABLE|READ_ONLY|DEAD_CODE|DUP_OF:.+|NA:.{8,}'
  local s; for s in WRITE ENTRY ID PANIC STATUS EXTERNAL; do clean "$RD/$M/exclusions.tsv" | awk -F'\t' -v s="$s" '$1==s{print $2}' > "$TMP/x.$s"; body "$RD/sets/$s.tsv" | cut -f1 > "$TMP/k.$s"
    gap "exclusions name keys that are not in set $s" "$TMP/k.$s" "$TMP/x.$s"; done
  hdr $M/flows.tsv $'flow_id\tentry\tsinks\tvalue_kind\tpooled\tvalue_read\texternal_ref\trank\tguards'; uniq_col $M/flows.tsv flow_id; enum $M/flows.tsv flow_id '[A-Za-z0-9_.-]+'
  enum $M/flows.tsv value_kind 'GROUP|COUNTER|LINEAR|BAND|OWNED'; enum $M/flows.tsv pooled 'Y|N'; enum $M/flows.tsv rank '[1-5]'; filled $M/flows.tsv external_ref
  gap "flow entry not an ENTRY key" "$TMP/k.ENTRY" <(col $M/flows.tsv entry); col $M/flows.tsv sinks | splitl > "$TMP/sinks"; gap "flow sink not a WRITE key" "$TMP/k.WRITE" "$TMP/sinks"
  cites "value_read" < <(col $M/flows.tsv value_read)
  filled $M/flows.tsv guards; col $M/flows.tsv guards | splitl | grep -v -x NONE > "$TMP/guards"; cites "guard" < "$TMP/guards"
  while IFS= read -r g; do is_comment "$g" && echo "$g"; done < "$TMP/guards" > "$TMP/gcm"; [ -s "$TMP/gcm" ] && fail "flows.guards cites a comment, not a check: $(head -2 "$TMP/gcm" | tr '\n' ' ')"
  gap "WRITE-SITE COVERAGE: write sites in no flow and not excluded" <(cat "$TMP/sinks" "$TMP/x.WRITE") "$TMP/k.WRITE"
  gap "ENTRY COVERAGE: entry points in no flow and not excluded" <(col $M/flows.tsv entry; cat "$TMP/x.ENTRY") "$TMP/k.ENTRY"
  local raw; raw="$(kv RAW_BALANCE_FUNCS | tr ',' '\n')"; cols $M/flows.tsv pooled value_read | awk -F'\t' '$1=="Y"{print $2}' | while IFS= read -r v; do
    fn="$(fname "$(func_of "$C" "${v%:*}" "${v##*:}")")"; printf '%s\n' "$raw" | gq -x "$fn" && echo "$v ($fn)"; done > "$TMP/rawpool"
  [ -s "$TMP/rawpool" ] && fail "pooled flow reads a raw balance as the victim's value (share value hides theft): $(head -2 "$TMP/rawpool" | tr '\n' ' ')"
  hdr $M/grid.tsv $'flow_id\tcolumn\tstatus\tpredicate\toracle_a\toracle_b\tna_reason'
  enum $M/grid.tsv column "$(tr ' ' '|' <<< "$COLS")"; enum $M/grid.tsv status 'OPEN|NA'
  col $M/flows.tsv flow_id | while IFS= read -r f; do for c in $COLS; do echo "$f/$c"; done; done > "$TMP/cells"
  clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR>1{print $1"/"$2}' > "$TMP/gcells"; gap "grid cells missing (every flow x 7 columns)" "$TMP/gcells" "$TMP/cells"
  [ -z "$(sort "$TMP/gcells" | uniq -d)" ] || fail "grid has duplicate cells"
  clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR>1{
    if(($2=="ACCOUNTING"||$2=="ATOMICITY") && $3!="OPEN") print "NA not allowed: "$1"/"$2
    if($3=="OPEN" && ($4==""||$4=="-"||$5==""||$5=="-")) print "OPEN cell needs predicate+oracle_a: "$1"/"$2
    if($2=="ACCOUNTING" && ($6==""||$6=="-"||$6==$5)) print "ACCOUNTING needs an INDEPENDENT oracle_b: "$1
    if($3=="NA"){ ok=($2=="PRICE"&&$7=="NO_PRICE_INPUT")||($2=="ID_REPLAY"&&$7=="NO_ID_CONSUMED")||($2=="STATE_EDGE"&&$7=="NO_STATUS_FIELD")||($2=="PRIVILEGE"&&$7=="NO_PRIVILEGED_STEP")||($2=="LIVENESS"&&$7=="NO_PENDING_STATE"); if(!ok) print "bad na_reason: "$1"/"$2" "$7 } }' | head -5 > "$TMP/gb"
  [ -s "$TMP/gb" ] && fail "grid: $(tr '\n' ';' < "$TMP/gb")"
  while IFS= read -r k; do func_of "$C" "${k%:*}" "${k##*:}"; done < "$TMP/k.ID" | sort -u > "$TMP/idf"
  clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR>1 && $2=="ID_REPLAY" && $3=="NA"{print $1}' | while IFS= read -r fl; do
    clean "$RD/$M/flows.tsv" | awk -F'\t' -v f="$fl" '$1==f{print $2";"$3}' | splitl | while IFS= read -r x; do func_of "$C" "${x%:*}" "${x##*:}"; done | sort -u | comm -12 - "$TMP/idf" | sed "s|^|$fl: |"; done > "$TMP/idna"
  [ -s "$TMP/idna" ] && fail "ID_REPLAY marked NA but the flow's own function consumes an id/replay key: $(head -3 "$TMP/idna" | tr '\n' ' ')"
  hdr $M/ids.tsv $'logical_id\tsites\tflow_ids'; col $M/ids.tsv sites | splitl > "$TMP/idsites"
  gap "ID/REPLAY sites in no logical id and not excluded" <(cat "$TMP/idsites" "$TMP/x.ID") "$TMP/k.ID"; cites "id site" < "$TMP/idsites"
  hdr $M/promises.tsv $'promise_id\tsource\tkind\tpredicate\tflow_id'; enum $M/promises.tsv kind 'DOC|COMMENT|CODE_IMPLIED|TEST_AS_SPEC|README|INTENT'; filled $M/promises.tsv predicate
  gap "code-implied invariants (panic/unreachable) not lifted to promises" <(clean "$RD/$M/promises.tsv" | awk -F'\t' '$3=="CODE_IMPLIED"{print $2}'; cat "$TMP/x.PANIC") "$TMP/k.PANIC"
  hdr $M/seams.tsv $'seam_id\tfrom_comp\tto_comp\tsite_from\tsite_to\tvalue_crosses\tattacker_input\tchecked_on_receive\tcross_runtime'
  enum $M/seams.tsv value_crosses 'Y|N'; enum $M/seams.tsv attacker_input 'Y|N'; enum $M/seams.tsv checked_on_receive 'Y|N|BOTH_ASSUME'; enum $M/seams.tsv cross_runtime 'Y|N'
  cites "seam site" < <({ col $M/seams.tsv site_from; col $M/seams.tsv site_to; }); gap "seam component unknown" <(col $M/components.tsv comp) <({ col $M/seams.tsv from_comp; col $M/seams.tsv to_comp; })
  # --- external dependencies: every external input site belongs to one (computed denominator: EXTERNAL set)
  local D=$M/deps.tsv; hdr $D $'dep_id\tkind\tsites\ttrusted_for'; uniq_col $D dep_id; enum $D kind 'CHAIN|ORACLE|RPC|LIB|DB|CONFIG|OPERATOR|PEER'; filled $D trusted_for
  col $D sites | splitl > "$TMP/depsites"; cites "dep site" < "$TMP/depsites"
  gap "EXTERNAL inputs in no dependency and not excluded" <(cat "$TMP/depsites" "$TMP/x.EXTERNAL") "$TMP/k.EXTERNAL"
  # --- state machines: every status write is a transition; every status value in code is a state; no dead ends; stuck states force LIVENESS
  # from=NEW is the creation step (not a state)
  local S=$M/states.tsv; hdr $S $'machine\tflow_id\tfrom\tto\tto_terminal\ttrigger\tsite\tguard'; enum $S to_terminal 'Y|N'; enum $S trigger 'USER|SYSTEM|TIMEOUT|ADMIN|EXTERNAL'
  gap "state flow unknown" <(col $M/flows.tsv flow_id) <(col $S flow_id); cites "state site" < <(col $S site); cites "state guard" 'NONE' < <(col $S guard)
  gap "STATUS writes in no state transition and not excluded" <(col $S site; cat "$TMP/x.STATUS") "$TMP/k.STATUS"
  body "$RD/sets/STATUS.tsv" | awk -F'\t' -v xf="$TMP/x.STATUS" 'BEGIN{while((getline l < xf)>0) x[l]=1} !x[$1]{print $2}' | grep -o -E '"[A-Za-z][A-Za-z0-9_-]*"' | tr -d '"' | grep -v -i -x status | sort -u > "$TMP/lit"
  gap "status values in the code that are no state in states.tsv" <({ col $S from; col $S to; }) "$TMP/lit"
  clean "$RD/$S" | awk -F'\t' 'NR>1{has[$1"|"$3]=1; if($5=="N") need[$1"|"$4]=1} END{for(k in need) if(!has[k]) print k}' > "$TMP/dead"
  [ -s "$TMP/dead" ] && fail "non-terminal state with no exit (dead end): $(head -3 "$TMP/dead" | tr '\n' ' ')"
  clean "$RD/$S" | awk -F'\t' 'NR>1 && $3!="NEW"{k=$1"|"$3; fl[k]=fl[k]" "$2; if($6=="SYSTEM"||$6=="TIMEOUT"||$6=="ADMIN") ok[k]=1} END{for(k in fl) if(!ok[k]){n=split(fl[k],a," "); for(i=1;i<=n;i++) print a[i]"\t"k}}' | sort -u |
    while IFS=$'\t' read -r f k; do clean "$RD/$M/grid.tsv" | awk -F'\t' -v f="$f" '$1==f && $2=="LIVENESS" && $3=="OPEN"{o=1} END{exit !o}' || echo "$k (flow $f)"; done > "$TMP/stuck"
  [ -s "$TMP/stuck" ] && fail "state only exits when a user/outside party acts (stuck risk) and the flow's LIVENESS cell is not OPEN: $(head -3 "$TMP/stuck" | tr '\n' ' ')"
  clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR==FNR{if(FNR>1) h[$2]=1; next} FNR>1 && h[$1] && ($2=="STATE_EDGE"||$2=="LIVENESS") && $3=="NA"{print $1"/"$2}' <(clean "$RD/$S") - > "$TMP/sna"
  [ -s "$TMP/sna" ] && fail "flow has state transitions but the cell is NA: $(tr '\n' ' ' < "$TMP/sna")"
  # --- assumptions: the tracking record; each one lands in an OPEN cell (so it is dispatched and run), sourced from a component, dependency or seam
  local A=$M/assumptions.tsv; hdr $A $'a_id\tkind\tsource\tassumption\tviolator\tnegation\tcell\tattack'; uniq_col $A a_id; filled $A assumption; filled $A negation
  enum $A kind 'TRUST|ORDER|TIMING|SHARED_STATE|INPUT_SHAPE|CONFIG|ECONOMIC|CRYPTO|VALUE|STATE_SPACE|LIFECYCLE|SIDE_EFFECT'
  enum $A violator 'USER|RELAYER|WITNESS|NODE_OPERATOR|COLLUDING_MEMBERS|ADMIN|GOVERNANCE|DONOR|TOKEN_DEPLOYER|EXTERNAL_CHAIN|DEPENDENCY|NETWORK|TIME'
  enum $A attack 'FUZZ|REPLAY|REORDER|MALFORM|WITHHOLD|EQUIVOCATE|COLLUDE|STALE|FORGE|INJECT|RACE|MISCONFIG'
  gap "assumption source is no component, dep_id or seam_id" <(col $M/components.tsv comp; col $D dep_id; col $M/seams.tsv seam_id) <(col $A source)
  gap "assumption cell is not an OPEN grid cell (an assumption must become a test)" <(clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR>1 && $3=="OPEN"{print $1"/"$2}') <(col $A cell)
  gap "dependencies no assumption is sourced from" <(col $A source) <(col $D dep_id)
  gap "risky seams (attacker input, no receive check) no assumption is sourced from" <(col $A source) <(clean "$RD/$M/seams.tsv" | awk -F'\t' 'NR>1 && (($7=="Y" && ($8=="N"||$8=="BOTH_ASSUME")) || $9=="Y"){print $1}')
  # --- trusted-value sources: a right check on a value an outsider can produce is no check (a guard required an empty sender, meant for system calls; the op loop set the sender empty for one op type and kept it for the next op of the same transaction).
  # Every rank-4/5 guard names the value it trusts (who, key level, data origin, config) and the gate lists every line that produces it.
  cols $M/flows.tsv rank guards | awk -F'\t' '$1>=4{print $2}' | splitl | grep -v -x NONE | sort -u > "$TMP/tg"
  # a client once paid the vault that one node named: every rank-4/5 sink also names where its value goes.
  cols $M/flows.tsv rank sinks | awk -F'\t' '$1>=4{print $2}' | splitl | sort -u > "$TMP/ts"
  if [ -s "$TMP/tg" ] || [ -s "$TMP/ts" ]; then local I=$M/idsrc.tsv; if need $I && hdr $I $'guard\ttrusted\ttrusted_regex\tassign_site\tcontroller\tscope\tcell'; then
    enum $I controller 'SIGNATURE|WEAK_SIGNATURE|ENGINE_FIXED|OP_TYPE|PAYLOAD|UNSIGNED|EXTERNAL|CONFIG|-'; enum $I scope 'PER_ITEM|CARRIED|ONCE|-'
    gap "TRUSTED SOURCES: rank-4/5 guards with no idsrc row (trusted NONE only for a pure amount / status / replay check)" <(col $I guard) "$TMP/tg"
    gap "TRUSTED SOURCES: rank-4/5 sinks with no idsrc row (trusted = where the value goes; NONE only for a line that credits nobody)" <(col $I guard) "$TMP/ts"
    clean "$RD/$I" | awk -F'\t' 'NR>1{ if($2=="NONE"){ if($3$4$5$6$7!="-----") print "NONE row must have - in every other column: "$1 }
      else if($2==""||$2=="-"||$3==""||$3=="-"||$4==""||$4=="-"||$5=="-"||$6=="-"||$7==""||$7=="-") print "a trusted row needs trusted_regex, assign_site, controller, scope and cell: "$1 }' | head -3 > "$TMP/ib"
    [ -s "$TMP/ib" ] && fail "idsrc: $(tr '\n' ';' < "$TMP/ib")"
    cites "idsrc assign_site" < <(clean "$RD/$I" | awk -F'\t' 'NR>1 && $2!="NONE" && $4!="-"{print $4}')
    clean "$RD/$M/flows.tsv" | awk -F'\t' 'NR>1 && $8>=4{n=split($9";"$3,a,";"); for(i=1;i<=n;i++){g=a[i]; gsub(/^ +| +$/,"",g); if(g!="") print $1"\t"g}}' > "$TMP/fg"
    clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR>1 && $2=="PRIVILEGE" && $3=="OPEN"{print $1}' > "$TMP/opv"
    clean "$RD/$I" | awk -F'\t' -v fgf="$TMP/fg" -v opf="$TMP/opv" 'BEGIN{while((getline l < fgf)>0){split(l,a,"\t"); fg[a[1]"|"a[2]]=1} while((getline l < opf)>0) op[l]=1}
      NR>1 && $2!="NONE" && $7!="-"{f=$7; sub(/\/.*/,"",f); if($7!=f"/PRIVILEGE" || !op[f] || !fg[f"|"$1]) print $1" -> "$7}' | head -3 > "$TMP/ic"
    [ -s "$TMP/ic" ] && fail "idsrc cell is not an OPEN <flow>/PRIVILEGE cell of a flow that lists the guard or sink: $(tr '\n' ' ' < "$TMP/ic")"
    clean "$RD/$I" | awk -F'\t' 'NR>1 && $2!="NONE" && $3!="-"{print $1"\t"$2"\t"$3}' | sort -u > "$TMP/irx"; : > "$TMP/inohit"; : > "$TMP/imiss"
    while IFS=$'\t' read -r g tv rx; do
      { G grep -n -I -E -e "$rx" "$C" -- "${SP[@]}" 2>/dev/null || :; } | sed "s|^$C:||" | awk -F: '{print $1"\t"$2}' | while IFS=$'\t' read -r f l; do [[ "$f" =~ $TEST_RE ]] || echo "$f:$l"; done | sort -u > "$TMP/ihit"
      [ -s "$TMP/ihit" ] || echo "$tv [$rx]" >> "$TMP/inohit"
      clean "$RD/$I" | awk -F'\t' -v g="$g" -v t="$tv" 'NR>1 && $1==g && $2==t{print $4}' | sort -u > "$TMP/ilist"
      minus "$TMP/ihit" "$TMP/ilist" | sed "s|^|$tv: |" >> "$TMP/imiss"; done < "$TMP/irx"
    [ -s "$TMP/inohit" ] && fail "trusted_regex finds no source line (the trusted value is produced somewhere: widen the regex): $(head -3 "$TMP/inohit" | tr '\n' ' ')"
    [ -s "$TMP/imiss" ] && fail "TRUSTED SOURCES: lines the trusted_regex finds that no idsrc row lists: $(wc -l < "$TMP/imiss") missing, e.g. $(head -3 "$TMP/imiss" | tr '\n' ' ')"
    # --- who can be the caller: every way to become the party a trusted row believes in, and whether an outsider can take it (proven from code, and live state for authority paths)
    clean "$RD/$I" | awk -F'\t' 'NR>1 && $2!="NONE"{print $1"\t"$5}' | sort -u > "$TMP/gctl"
    if [ -s "$TMP/gctl" ]; then local CL=$M/callers.tsv; if need $CL && hdr $CL $'guard\tpath\twho_may\tcan_outsider\tevidence'; then
      enum $CL path 'KEY_FULL|KEY_WEAK|DELEGATED|NESTED_CALL|L2_SIGNER|SYSTEM|CALLER_FIELD|PEER|RPC|CONFIG|ADMIN'; enum $CL can_outsider 'NO|YES|UNKNOWN'; filled $CL who_may
      gap "CALLERS: trusted guards or sinks with no caller-path row" <(col $CL guard) <(cut -f1 "$TMP/gctl")
      gap "callers rows for a guard with no trusted idsrc row" <(cut -f1 "$TMP/gctl") <(col $CL guard)
      # each controller implies a path; a key path also implies the delegation path (delegates, approvals and authority grants act for the key holder)
      awk -F'\t' 'BEGIN{m["SIGNATURE"]="KEY_FULL"; m["WEAK_SIGNATURE"]="KEY_WEAK"; m["ENGINE_FIXED"]="SYSTEM"; m["OP_TYPE"]="CALLER_FIELD"; m["PAYLOAD"]="CALLER_FIELD"; m["UNSIGNED"]="CALLER_FIELD"; m["CONFIG"]="CONFIG"}
        ($2 in m){print $1"\t"m[$2]} $2=="SIGNATURE"||$2=="WEAK_SIGNATURE"{print $1"\tDELEGATED"}' "$TMP/gctl" | sort -u > "$TMP/wantp"
      clean "$RD/$CL" | awk -F'\t' 'NR>1{print $1"\t"$2}' | sort -u > "$TMP/havep"
      gap "CALLERS: caller paths the trusted sources imply with no row (guard / path)" "$TMP/havep" "$TMP/wantp"
      awk -F'\t' '$2=="EXTERNAL"{print $1}' "$TMP/gctl" | sort -u | while IFS= read -r g; do awk -F'\t' -v g="$g" '$1==g && ($2=="RPC"||$2=="PEER"){f=1} END{exit !f}' "$TMP/havep" || echo "$g"; done | mgap_drop > "$TMP/gext"
      [ -s "$TMP/gext" ] && fail "CALLERS: EXTERNAL sources with no RPC or PEER caller row: $(head -3 "$TMP/gext" | tr '\n' ' ')"
      local mcc; mcc="$(kv MAINNET_COMMIT)"
      clean "$RD/$CL" | tail -n +2 | while IFS=$'\t' read -r g pth wm co ev; do [ "$co" = NO ] || continue; local nc=0 nl=0 x
        while IFS= read -r x; do if [[ "$x" =~ ^live/ ]]; then lv_check "$x" >/dev/null && nl=$((nl+1)); elif cite_line "$x" >/dev/null && ! is_comment "$x"; then nc=$((nc+1)); fi; done < <(printf '%s\n' "$ev" | splitl)
        [ $nc -gt 0 ] || echo "$g $pth: NO needs the code line that stops an outsider on this path"
        if [[ "$pth" =~ ^(KEY_FULL|KEY_WEAK|DELEGATED|ADMIN)$ ]] && [[ ! "$mcc" =~ ^NONE ]] && [ $nl -eq 0 ]; then echo "$g $pth: NO needs a live pull of who holds that authority now (live/<name>.tsv)"; fi; done > "$TMP/cb"
      [ -s "$TMP/cb" ] && fail "callers: $(head -3 "$TMP/cb" | tr '\n' ';')"; fi; fi
  fi; fi
  # --- read in full: every file holding a rank-4/5 entry, sink, guard or value read was printed whole by 'v2gate.sh read' at TARGET_COMMIT (a grep hit is not a read)
  clean "$RD/$M/flows.tsv" | awk -F'\t' 'NR>1 && $8>=4{print $2";"$3";"$6";"$9}' | splitl | grep -v -x NONE | sed 's/:[0-9]*$//' | sort -u > "$TMP/hf"
  awk -v c="$C" '$1=="V2-READ" && $2==c{print $3"\t"$4}' "$RD/reads.log" 2>/dev/null | sort -u > "$TMP/rdl"
  while IFS= read -r f; do b="$(blob "$f" "$C")"; [ -n "$b" ] && grep -qx -F "$f	$(sha256sum < "$b" | cut -c1-64)" "$TMP/rdl" || echo "$f"; done < "$TMP/hf" > "$TMP/unread"
  [ -s "$TMP/unread" ] && fail "RANK-4/5 FILES NOT READ IN FULL (v2gate.sh \$RD read <file>): $(wc -l < "$TMP/unread"), e.g. $(head -3 "$TMP/unread" | tr '\n' ' ')"
  # --- assumption floor: every rank-4/5 component has >= 6 assumptions covering the 6 categories (or an NA line in exclusions.tsv: set ASSUMPTION, key <comp>:<CATEGORY>, reason NA:<why>)
  comp_of < "$TMP/hf" | grep -v -x '(none)' | sort -u > "$TMP/hc"
  clean "$RD/$M/exclusions.tsv" | awk -F'\t' 'NR>1 && (($1=="ASSUMPTION") != ($3 ~ /^NA:.{8,}$/)){print $2}' | head -3 > "$TMP/xa"; [ -s "$TMP/xa" ] && fail "exclusions: set ASSUMPTION takes exactly the reason NA:<why, 8+ chars>, other sets never NA: $(tr '\n' ' ' < "$TMP/xa")"
  clean "$RD/$M/exclusions.tsv" | awk -F'\t' 'NR>1 && $1=="ASSUMPTION"{print $2}' > "$TMP/xan"
  { col $M/seams.tsv seam_id; col $D dep_id; } > "$TMP/sdi"
  awk -F: -v hf="$TMP/hc" -v sf="$TMP/sdi" 'BEGIN{while((getline l < hf)>0) h[l]=1; while((getline l < sf)>0) sd[l]=1} !((h[$1] && $2 ~ /^(VALUE|ORDER|TRUST|STATE_SPACE|LIFECYCLE|SIDE_EFFECT|FLOOR)$/) || (sd[$1] && $2=="TEMPORAL")){print}' "$TMP/xan" | head -3 > "$TMP/xab"; [ -s "$TMP/xab" ] && fail "ASSUMPTION exclusion key must be <rank-4/5 comp>:VALUE|ORDER|TRUST|STATE_SPACE|LIFECYCLE|SIDE_EFFECT|FLOOR or <seam|dep>:TEMPORAL: $(tr '\n' ' ' < "$TMP/xab")"
  cols $M/components.tsv comp pathspec > "$TMP/cps"; clean "$RD/$M/seams.tsv" | awk -F'\t' 'NR>1{print $1"\t"$2"\n"$1"\t"$3}' > "$TMP/sc2"
  clean "$RD/$D" | awk -F'\t' 'NR>1{n=split($3,a,";"); for(i=1;i<=n;i++){x=a[i]; sub(/:[0-9]*$/,"",x); gsub(/^ +| +$/,"",x); print $1"\t"x}}' | while IFS=$'\t' read -r d x; do printf '%s\t%s\n' "$d" "$(echo "$x" | comp_of)"; done > "$TMP/dc2"
  clean "$RD/$A" | awk -F'\t' -v sf="$TMP/sc2" -v df="$TMP/dc2" -v hf="$TMP/hc" -v xf="$TMP/xan" '
    BEGIN{while((getline l < sf)>0){split(l,a,"\t"); sc[a[1]]=sc[a[1]]" "a[2]" "} while((getline l < df)>0){split(l,a,"\t"); dc[a[1]]=dc[a[1]]" "a[2]" "} while((getline l < hf)>0) h[l]=1; while((getline l < xf)>0) na[l]=1
      cat["VALUE"]="VALUE"; cat["ECONOMIC"]="VALUE"; cat["ORDER"]="ORDER"; cat["TIMING"]="ORDER"; cat["SHARED_STATE"]="ORDER"; cat["TRUST"]="TRUST"; cat["CRYPTO"]="TRUST"; cat["CONFIG"]="TRUST"
      cat["STATE_SPACE"]="STATE_SPACE"; cat["INPUT_SHAPE"]="STATE_SPACE"; cat["LIFECYCLE"]="LIFECYCLE"; cat["SIDE_EFFECT"]="SIDE_EFFECT"}
    NR>1{for(c in h) if($3==c || index(sc[$3]," "c" ") || index(dc[$3]," "c" ")){n[c]++; got[c"|"cat[$2]]=1}}
    END{for(c in h){ if(n[c]+0<6 && !na[c":FLOOR"]) print c": "n[c]+0" assumptions (floor 6)"; split("VALUE ORDER TRUST STATE_SPACE LIFECYCLE SIDE_EFFECT",k," "); for(i=1;i<=6;i++) if(!got[c"|"k[i]] && !na[c":"k[i]]) print c": no "k[i]" assumption"}}' | sort | mgap_drop | head -6 > "$TMP/afl"
  [ -s "$TMP/afl" ] && fail "ASSUMPTION FLOOR (rank-4/5 components: >= 6 target-peculiar assumptions, one per category, or an NA line): $(tr '\n' ';' < "$TMP/afl")"
  # --- seams: every non-trivial seam (value crosses, attacker input or a runtime boundary) carries a trust assumption; a cross-runtime seam carries a TRUST one (what the receiver re-authenticates)
  gap "seams with value, attacker input or a runtime crossing that no assumption is sourced from" <(col $A source) <(clean "$RD/$M/seams.tsv" | awk -F'\t' 'NR>1 && ($6=="Y"||$7=="Y"||$9=="Y"){print $1}')
  gap "CROSS-RUNTIME seams with no TRUST assumption (does the receiver re-authenticate what the sender's semantics do not guarantee?)" <(clean "$RD/$A" | awk -F'\t' 'NR>1 && $2=="TRUST"{print $3}') <(clean "$RD/$M/seams.tsv" | awk -F'\t' 'NR>1 && $9=="Y"{print $1}')
  # --- relationships: every computed component edge is a seam (or excluded); every value / cross-runtime seam and every dependency has a temporal assumption
  derive_edges > "$RD/$M/EDGES.tsv"
  gap "RELATIONS: component edges (a value function of one component called from another, model/EDGES.tsv) with no seam and no exclusion (set RELATION, key <from>><to>)" <({ clean "$RD/$M/seams.tsv" | awk -F'\t' 'NR>1{print $2">"$3}'; clean "$RD/$M/exclusions.tsv" | awk -F'\t' 'NR>1 && $1=="RELATION"{print $2}'; }) <(body "$RD/$M/EDGES.tsv" | awk -F'\t' '{print $1">"$2}' | sort -u)
  { clean "$RD/$A" | awk -F'\t' 'NR>1 && $2 ~ /^(ORDER|TIMING|SHARED_STATE|LIFECYCLE)$/{print $3}'; awk -F: '$2=="TEMPORAL"{print $1}' "$TMP/xan"; } > "$TMP/thave"
  gap "TEMPORAL: value or cross-runtime seams and dependencies with no ORDER / TIMING / SHARED_STATE / LIFECYCLE assumption (late, twice, out of order, after a restart?) and no ASSUMPTION <id>:TEMPORAL NA line" "$TMP/thave" <({ clean "$RD/$M/seams.tsv" | awk -F'\t' 'NR>1 && ($6=="Y"||$9=="Y"){print $1}'; col $D dep_id; } | sort -u)
  # --- intended behavior: every rank-4/5 flow has an INTENT promise sourced at its entry (what it must do, who may call it)
  clean "$RD/$M/flows.tsv" | awk -F'\t' 'NR>1 && $8>=4{print $1"\t"$2}' | sort -u > "$TMP/hfe"
  gap "INTENT: rank-4/5 flows with no INTENT promise at their entry (what it must do and who may call it)" <(clean "$RD/$M/promises.tsv" | awk -F'\t' 'NR>1 && $3=="INTENT"{print $5"\t"$2}') "$TMP/hfe"
  # --- secrets and runtime: every key-holding component names its secrets, storage, outside inputs and native code
  clean "$RD/$M/components.tsv" | awk -F'\t' 'NR>1 && $3 ~ /KEYS:/{print $1}' | sort -u > "$TMP/kc"
  if [ -s "$TMP/kc" ]; then local SE=$M/secrets.tsv; if need $SE && hdr $SE $'secret\tcomp\tstorage\tperms\tinputs\tnative'; then
    filled $SE secret; enum $SE storage 'FILE|ENV|KMS|HSM|MEMORY|DB|OTHER'; enum $SE perms '0[0-7]{3}|-'
    gap "KEYS components with no secrets row" <(col $SE comp) "$TMP/kc"; gap "secrets row in a component whose role has no KEYS:" "$TMP/kc" <(col $SE comp)
    clean "$RD/$SE" | awk -F'\t' 'NR>1 && $3=="FILE" && $4=="-"{print $1}' | gq . && fail "secrets: a FILE secret needs its file mode (perms)"
    gap "secrets inputs that are no seam_id or dep_id" <(col $M/seams.tsv seam_id; col $D dep_id; echo NONE) <(col $SE inputs | splitl)
    col static-triage.tsv hit > "$TMP/sth"; gap "secrets native entries that are no cgo:<pkg> static hit" <(cat "$TMP/sth"; echo NONE) <(col $SE native | splitl)
    clean "$RD/$SE" | awk -F'\t' 'NR>1 && $5!="NONE" && $6!="NONE"{print $6}' | splitl | sort -u | while IFS= read -r n; do clean "$RD/static-triage.tsv" | awk -F'\t' -v n="$n" '$1==n && $2=="DISPATCH"{f=1} END{exit !f}' || echo "$n"; done > "$TMP/nd"
    [ -s "$TMP/nd" ] && fail "outside data reaches native code in a key-holding process: those static hits must be DISPATCH: $(head -3 "$TMP/nd" | tr '\n' ' ')"; fi; fi
  [ -s "$RD/$M/rank-why.md" ] || fail "model/rank-why.md missing (one line per rank-4/5 flow)"
  # --- known-bug floor (blind): every past-bug site sits in a function some model row cites; the FAIL names components only, never the bug
  model_sites | fnl > "$TMP/mfn"; echo "known-bug recall (model): $(recall "$TMP/mfn")"
  pa_rows | awk -F'\t' -v ff="$TMP/mfn" 'BEGIN{while((getline l < ff)>0) h[l]=1} !h[$3]{sub(/::.*/,"",$3); print $3}' | comp_of | sort | uniq -c | awk '{printf "%s(%s) ",$2,$1}' > "$TMP/pamiss"
  [ -s "$TMP/pamiss" ] && fail "KNOWN-BUG FLOOR: past-bug sites in functions no model row cites, by component: $(cat "$TMP/pamiss")(blind: name the checks of that component's flows in flows.guards and model it deeper)"
  g_mined; do_view; }
# --- live mining: real records at MAINNET_COMMIT checked against the model (every machine, logical id, LIVENESS cell, GROUP/COUNTER flow)
g_mined(){ local MI=$M/mined.tsv mc id k d fd ex cl want c v n r m ac mx f2 c2 s1 s2; mc="$(kv MAINNET_COMMIT)"
  if [[ "$mc" =~ ^NONE ]]; then ok "live mining OFF (MAINNET_COMMIT=$mc: nothing deployed)"; return; fi
  need $MI || return; hdr $MI $'m_id\tkind\tdata\tfield\texpect\tcells' || return; uniq_col $MI m_id; enum $MI kind 'ENUM|UNIQUE|NONNEG|SUM_EQ|STUCK|NO_LIVE'
  clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR>1 && $3=="OPEN"{print $1"/"$2}' > "$TMP/mopen"
  { clean "$RD/$M/states.tsv" | awk -F'\t' 'NR>1{print $2"/STATE_EDGE"}'; clean "$RD/$M/ids.tsv" | awk -F'\t' 'NR>1{n=split($3,a,";"); for(i=1;i<=n;i++) print a[i]"/ID_REPLAY"}'
    grep -x -E '[^/]+/LIVENESS' "$TMP/mopen"; clean "$RD/$M/flows.tsv" | awk -F'\t' 'NR>1 && ($4=="GROUP"||$4=="COUNTER"){print $1"/ACCOUNTING"}'; } | sort -u > "$TMP/mreq"
  col $MI cells | splitl | sort -u > "$TMP/mcells"
  gap "LIVE MINING: cells no live-mined property covers (every state machine, logical id, LIVENESS cell, GROUP/COUNTER flow; NO_LIVE needs a reason)" "$TMP/mcells" "$TMP/mreq"
  gap "live-mined property lands in a cell that is not OPEN" "$TMP/mopen" "$TMP/mcells"
  clean "$RD/$MI" | tail -n +2 | while IFS=$'\t' read -r id k d fd ex cl; do
    want=""; case "$k" in ENUM) want=STATE_EDGE;; UNIQUE) want=ID_REPLAY;; STUCK) want=LIVENESS;; NONNEG|SUM_EQ) want=ACCOUNTING;; esac
    for c in $(splitl <<< "$cl"); do [ -z "$want" ] || [ "${c#*/}" = "$want" ] || echo "BAD $id: $k needs column $want, not $c"; done
    if [ "$k" = NO_LIVE ]; then [[ "$ex" =~ ^(NOT_PERSISTED|NO_READ_API)$ ]] || echo "BAD $id: NO_LIVE expect must be NOT_PERSISTED|NO_READ_API"; printf 'R\t%s\t%s\t-\tNO_LIVE\t%s\n' "$id" "$k" "$ex"; continue; fi
    [[ "$d" =~ ^live/[A-Za-z0-9_.-]+\.tsv$ ]] || { echo "BAD $id: data must be live/<name>.tsv"; continue; }
    v="$(lv_check "$d")" || { echo "BAD $id: $v"; continue; }; lv_col "$d" "$fd" > "$TMP/mv" || { echo "BAD $id: $d has no column $fd"; continue; }; n=$(wc -l < "$TMP/mv")
    case "$k" in
      ENUM) clean "$RD/$M/states.tsv" | awk -F'\t' -v m="$ex" 'NR>1 && $1==m{if($3!="NEW") print $3; print $4}' | sort -u > "$TMP/mst"
        [ -s "$TMP/mst" ] || { echo "BAD $id: $ex is no machine in states.tsv"; continue; }
        v="$(sort -u "$TMP/mv" | comm -23 - "$TMP/mst" | head -5 | tr '\n' ' ')"; [ -z "$v" ] || echo "BAD $id: live status values that are no state of machine $ex (the model missed them): $v"
        printf 'R\t%s\t%s\t%s\tHOLDS_LIVE\tvalues seen: %s\n' "$id" "$k" "$n" "$(sort -u "$TMP/mv" | head -12 | tr '\n' ' ')";;
      UNIQUE) col $M/ids.tsv logical_id | gq -x -F -- "$ex" || { echo "BAD $id: $ex is no logical_id in ids.tsv"; continue; }
        v="$(sort "$TMP/mv" | uniq -d | head -3 | tr '\n' ' ')"; [ -z "$v" ] && r=HOLDS_LIVE || r=VIOLATED_LIVE; printf 'R\t%s\t%s\t%s\t%s\tduplicates: %s\n' "$id" "$k" "$n" "$r" "${v:-none}";;
      NONNEG) grep -v -x -E -- '-?[0-9]+(\.[0-9]+)?' "$TMP/mv" | gq . && { echo "BAD $id: $fd has non-numeric values"; continue; }
        v="$(awk '$1+0<0{n++} END{print n+0}' "$TMP/mv")"; [ "$v" = 0 ] && r=HOLDS_LIVE || r=VIOLATED_LIVE; printf 'R\t%s\t%s\t%s\t%s\t%s negative\n' "$id" "$k" "$n" "$r" "$v";;
      SUM_EQ) [[ "$ex" =~ ^(live/[A-Za-z0-9_.-]+\.tsv):([A-Za-z0-9_]+)$ ]] || { echo "BAD $id: SUM_EQ expect must be live/<other>.tsv:<column>"; continue; }
        f2="${BASH_REMATCH[1]}"; c2="${BASH_REMATCH[2]}"; v="$(lv_check "$f2")" || { echo "BAD $id: $v"; continue; }
        lv_col "$f2" "$c2" > "$TMP/mv2" || { echo "BAD $id: $f2 has no column $c2"; continue; }
        cat "$TMP/mv" "$TMP/mv2" | grep -v -x -E -- '-?[0-9]+' | gq . && { echo "BAD $id: SUM_EQ needs integer smallest-unit values"; continue; }
        s1="$({ echo 0; cat "$TMP/mv"; } | paste -sd+ | BC_LINE_LENGTH=0 bc)"; s2="$({ echo 0; cat "$TMP/mv2"; } | paste -sd+ | BC_LINE_LENGTH=0 bc)"
        [ "$s1" = "$s2" ] && r=HOLDS_LIVE || r=VIOLATED_LIVE; printf 'R\t%s\t%s\t%s\t%s\tsum %s=%s vs %s=%s\n' "$id" "$k" "$n" "$r" "$fd" "$s1" "$c2" "$s2";;
      STUCK) [[ "$ex" =~ ^([A-Za-z0-9_.-]+):([A-Za-z0-9_]+):([0-9]+)$ ]] || { echo "BAD $id: STUCK expect must be <machine>:<age_column>:<max_age>"; continue; }
        m="${BASH_REMATCH[1]}"; ac="${BASH_REMATCH[2]}"; mx="${BASH_REMATCH[3]}"
        clean "$RD/$M/states.tsv" | awk -F'\t' -v m="$m" 'NR>1 && $1==m && $5=="Y"{print $4}' | sort -u > "$TMP/mterm"; [ -s "$TMP/mterm" ] || { echo "BAD $id: machine $m has no terminal state"; continue; }
        lv_col "$d" "$ac" > "$TMP/mage" || { echo "BAD $id: $d has no column $ac"; continue; }
        v="$(paste "$TMP/mv" "$TMP/mage" | awk -F'\t' -v tf="$TMP/mterm" -v mx="$mx" 'BEGIN{while((getline l < tf)>0) t[l]=1} !t[$1] && $2+0>mx+0{n++} END{print n+0}')"
        [ "$v" = 0 ] && r=HOLDS_LIVE || r=VIOLATED_LIVE; printf 'R\t%s\t%s\t%s\t%s\t%s records not terminal after %s %s\n' "$id" "$k" "$n" "$r" "$v" "$mx" "$ac";;
    esac; done > "$TMP/mres"
  sed -n 's/^BAD //p' "$TMP/mres" > "$TMP/mbad"; [ -s "$TMP/mbad" ] && fail "live mining: $(head -4 "$TMP/mbad" | tr '\n' ';')"
  { printf 'm_id\tkind\trows\tresult\tdetail\n'; grep '^R' "$TMP/mres" | cut -f2-; } > "$RD/$M/mined-results.tsv"
  awk -F'\t' 'NR>1{c[$4]++} END{printf "live mining:"; for(k in c) printf " %s=%d", k, c[k]; print ""}' "$RD/$M/mined-results.tsv"; }
# one generated file the later cards read instead of 10 tables (never hand-edited; rewritten by every C02 run)
do_view(){ local o="$RD/$M/VIEW.md" f
  { echo "# MODEL VIEW: written by v2gate.sh from model/*.tsv, never hand-edited. run=$(kv RUN_ID) target=${C:0:12}"
    echo; echo "## Dependencies (external inputs we trust)"; body "$RD/$M/deps.tsv" | awk -F'\t' '{print "- "$1" ["$2"] trusted for: "$4" | sites: "$3}'
    echo; echo "## Seams"; body "$RD/$M/seams.tsv" | awk -F'\t' '{print "- "$1": "$2" -> "$3" value="$6" attacker_input="$7" checked_on_receive="$8" cross_runtime="$9" | "$4" -> "$5}'
    for f in $(body "$RD/$M/flows.tsv" | sort -t$'\t' -k8,8nr -k1,1 | cut -f1); do
      body "$RD/$M/flows.tsv" | awk -F'\t' -v f="$f" '$1==f{print "\n## Flow "$1" (rank "$8", "$4", pooled="$5")\n- entry: "$2"\n- sinks: "$3"\n- value_read: "$6"\n- guards: "$9"\n- reference: "$7}'
      echo "### Open cells (each one is dispatched and run)"; body "$RD/$M/grid.tsv" | awk -F'\t' -v f="$f" '$1==f && $3=="OPEN"{print "- "$2": "$4" | oracle: "$5" vs "$6}'
      echo "### NA cells"; body "$RD/$M/grid.tsv" | awk -F'\t' -v f="$f" '$1==f && $3=="NA"{print "- "$2": "$7}'
      echo "### Assumptions landing here"; body "$RD/$M/assumptions.tsv" | awk -F'\t' -v f="$f" 'index($7,f"/")==1{print "- "$1" ["$2", violator "$5", attack "$8"] from "$3": "$4" | if false: "$6" -> "$7}'
      echo "### States"; body "$RD/$M/states.tsv" | awk -F'\t' -v f="$f" '$2==f{print "- "$1": "$3" -> "$4" ["$6"] at "$7" guard="$8" terminal="$5}'
    done
    [ -s "$RD/$M/mined-results.tsv" ] && { echo; echo "## Live-mined properties (real records at MAINNET_COMMIT; VIOLATED_LIVE is dispatched in C04)"; body "$RD/$M/mined-results.tsv" | awk -F'\t' '{print "- "$1" "$2" rows="$3" "$4": "$5}'; }
    echo; echo "## Logical IDs (every consuming site)"; body "$RD/$M/ids.tsv" | awk -F'\t' '{print "- "$1": "$2" (flows "$3")"}'
    echo; echo "## Promises"; body "$RD/$M/promises.tsv" | awk -F'\t' '{print "- "$1" ["$3"] "$4" ("$2", flow "$5")"}'
    [ -s "$RD/$M/callers.tsv" ] && { echo; echo "## Who can be the caller (per trusted guard or sink)"; body "$RD/$M/callers.tsv" | awk -F'\t' '{print "- "$1" via "$2": may = "$3"; outsider can = "$4" | "$5}'; }
    [ -s "$RD/$M/secrets.tsv" ] && { echo; echo "## Secrets in key-holding processes"; body "$RD/$M/secrets.tsv" | awk -F'\t' '{print "- "$1" in "$2" ("$3", perms "$4") outside inputs: "$5" native: "$6}'; }
  } > "$o"; }
# catalog search record: NO_SITE is accepted only with this machine-written file
do_search(){ local o="$RD/backstop/$1.txt"; case "$1" in */*) [[ "$1" =~ ^[A-Za-z0-9_./-]+$ && "$1" != *..* ]] || { echo "bad search path $1"; exit 2; }; o="$RD/$1.txt";; esac; mkdir -p "$(dirname "$o")"
  { echo "V2-SEARCH-COMMIT $C"; echo "V2-SEARCH-REGEX $2"; echo "V2-SEARCH-PATHSPEC scope.txt"; echo "git grep -n -I -E -e '$2' $C -- <scope.txt>"
    G grep -n -I -E -e "$2" "$C" -- "${SP[@]}" 2>/dev/null | sed "s|^$C:||" > "$TMP/sh"; echo "V2-SEARCH-HITS $(wc -l < "$TMP/sh")"; cat "$TMP/sh"; } >> "$o"; echo "appended to $o"; }
# work list for one component: every computed key inside it + the seams that touch it
do_slice(){ local comp="$1" ps s; ps="$(clean "$RD/$M/components.tsv" | awk -F'\t' -v c="$comp" '$1==c{print $2}')"; [ -n "$ps" ] || { echo "unknown component $comp"; exit 2; }
  echo "# work list for component $comp ($ps)"; for s in $SETS; do echo "## $s"; body "$RD/sets/$s.tsv" | awk -F'\t' -v p="$ps" 'index($1,p)==1{print "- "$1"  "$2}'; done
  echo "## seams"; body "$RD/$M/seams.tsv" | awk -F'\t' -v c="$comp" '$2==c || $3==c{print "- "$0}'; }

# ---------- C02P: critical invariants, four lists, proofs, gaps ----------
P=props
props_items(){ case "$1" in proof) cols $P/invariants.tsv inv_id statement;; break) cols $P/breaks.tsv brk_id pattern;; rule) cols $P/rules.tsv rule_id quote;; code) cols $P/code.tsv unit what;; esac; }
is_cite(){ [[ "$1" =~ ^[^[:space:]]+:[0-9]+$ ]] && cite_line "$1" >/dev/null; }
mains(){ clean "$RD/$P/invariants.tsv" | awk -F'\t' 'NR>1 && $2=="MAIN"{print $1}'; }
# a blindspot file walks every MAIN invariant and ends with the finding that would surprise most
check_blindspots(){ local m; mains | while IFS= read -r m; do has_tok "$m" "$RD/$1" || echo "$m"; done > "$TMP/bsm"
  [ -s "$TMP/bsm" ] && fail "$1 does not walk these MAIN invariants: $(head -4 "$TMP/bsm" | tr '\n' ' ')"
  grep -q -E '^SURPRISE: .{8,}' "$RD/$1" || fail "$1 needs a 'SURPRISE: <the finding that would surprise most tomorrow>' line"; :; }
g_C02P(){ local I=$P/invariants.tsv B=$P/breaks.tsv R=$P/rules.tsv U=$P/code.tsv F=$P/proofs.tsv GP=$P/gaps.tsv lens rf
  need $I $B $R $U $F $GP $P/rounds.tsv $P/blindspots.md $P/logsweep.md || return
  hdr $I $'inv_id\tlevel\tparent\tstatement\tadversary\tflows' || return; hdr $B $'brk_id\tinv_id\tsource\tsite\tpattern\tresult' || return
  hdr $R $'rule_id\tinv_id\tsource\tquote' || return; hdr $U $'unit\tinv_id\twhat' || return
  hdr $F $'inv_id\tstep\tclaim\tsite\tagainst\tverdict' || return; hdr $GP $'gap_id\tinv_id\tlens\tsite\twhat' || return
  hdr $P/rounds.tsv $'round\trules\tinvariants\tunits\tbreaks' || return
  uniq_col $I inv_id; uniq_col $B brk_id; uniq_col $R rule_id; uniq_col $U unit; uniq_col $GP gap_id
  enum $I level 'MAIN|SUB'; enum $B source 'NEGATE_GUARD|NEGATE_RULE|CLASS|HOSTILE_PATCH|OPEN'; enum $F verdict 'STEP_HOLDS|GAP'; enum $GP lens 'proof|break|rule|code|blindspot'
  filled $I statement; filled $I adversary; filled $B pattern; filled $R quote; filled $U what; filled $GP what
  col $I adversary | splitl | grep -v -x -E 'HOLDER|COMPONENT_OWNER|INSIDER|OUTSIDER|OPERATOR|UPSTREAM' | sort -u | head -3 > "$TMP/pa" || true
  [ -s "$TMP/pa" ] && fail "enum $I:adversary (;-list of HOLDER COMPONENT_OWNER INSIDER OUTSIDER OPERATOR UPSTREAM): $(tr '\n' ' ' < "$TMP/pa")"
  # the tree: every SUB leads up to a MAIN, every MAIN has two SUBs
  cols $I inv_id parent > "$TMP/pmap"; col $I inv_id | sort -u > "$TMP/inv"
  clean "$RD/$I" | awk -F'\t' 'NR>1{lv[$1]=$2; pa[$1]=$3} END{for(k in lv){ if(lv[k]=="MAIN"){ if(pa[k]!="-") print k" (a MAIN has parent -)"; continue }
      if(!(pa[k] in lv)){ print k" (parent "pa[k]" unknown)"; continue }; x=k; d=0; while(d<40 && (x in lv) && lv[x]=="SUB"){ x=pa[x]; d++ }; if(!(x in lv) || lv[x]!="MAIN") print k" (does not lead up to a MAIN)"; nc[pa[k]]++ }
    for(k in lv) if(lv[k]=="MAIN" && nc[k]+0<2) print k" (MAIN with "nc[k]+0" SUBs, needs 2)"}' > "$TMP/tree"
  [ -s "$TMP/tree" ] && fail "invariant tree: $(head -4 "$TMP/tree" | tr '\n' ';')"
  # floor: statements and patterns name mechanisms, never a file:line
  { clean "$RD/$I" | awk -F'\t' 'NR>1 && $4 ~ /[A-Za-z0-9_\/.-]+\.[A-Za-z]+:[0-9]+/{print $1}'; clean "$RD/$B" | awk -F'\t' 'NR>1 && $5 ~ /[A-Za-z0-9_\/.-]+\.[A-Za-z]+:[0-9]+/{print $1}'; } | head -4 > "$TMP/fl"
  [ -s "$TMP/fl" ] && fail "below the floor (an invariant statement or break pattern names a mechanism or pattern, never a file:line): $(tr '\n' ' ' < "$TMP/fl")"
  # flows: every rank-4/5 flow and every used value kind sits under a MAIN
  col $M/flows.tsv flow_id | sort -u > "$TMP/fids"; gap "invariant flows not in flows.tsv" "$TMP/fids" <(col $I flows | splitl)
  clean "$RD/$I" | awk -F'\t' 'NR>1 && $2=="MAIN"{print $6}' | splitl | sort -u > "$TMP/mf"
  cols $M/flows.tsv flow_id rank | awk -F'\t' '$2>=4{print $1}' > "$TMP/hi"; gap "rank-4/5 flows under no MAIN invariant (MAIN flows column)" "$TMP/mf" "$TMP/hi"
  cols $M/flows.tsv flow_id value_kind | awk -F'\t' -v mf="$TMP/mf" 'BEGIN{while((getline l < mf)>0) m[l]=1} {a[$2]=1; if(m[$1]) c[$2]=1} END{for(k in a) if(!c[k]) print k}' > "$TMP/vk"
  [ -s "$TMP/vk" ] && fail "value kinds with no MAIN invariant over a flow of that kind: $(tr '\n' ' ' < "$TMP/vk")"
  for x in "$B:inv_id:break rows" "$R:inv_id:rules" "$F:inv_id:proof steps" "$GP:inv_id:gaps"; do IFS=: read -r f c l <<< "$x"; gap "$l on unknown invariants" "$TMP/inv" <(col "$f" "$c"); done
  gap "code units on unknown invariants" "$TMP/inv" <(col $U inv_id | splitl)
  # breaks: every rank-4/5 guard and every rule negated; every MAIN has a CLASS and a HOSTILE_PATCH row; every hunt has a result
  col $R rule_id | sort -u > "$TMP/rid"
  clean "$RD/$B" | awk -F'\t' 'NR>1 && $3=="NEGATE_GUARD"{print $4}' | sort -u > "$TMP/ng"; cites "NEGATE_GUARD site" < "$TMP/ng"
  cols $M/flows.tsv rank guards | awk -F'\t' '$1>=4{print $2}' | splitl | grep -v -x NONE | sort -u > "$TMP/hig" || true
  gap "rank-4/5 guards never negated (NEGATE_GUARD row, site = the guard line)" "$TMP/ng" "$TMP/hig"
  clean "$RD/$B" | awk -F'\t' 'NR>1 && $3=="NEGATE_RULE"{print $4}' | sort -u > "$TMP/nr"
  gap "NEGATE_RULE sites that are not a rule_id" "$TMP/rid" "$TMP/nr"; gap "rules never negated (NEGATE_RULE row, site = the rule_id)" "$TMP/nr" "$TMP/rid"
  clean "$RD/$I" | awk -F'\t' 'NR>1{lv[$1]=$2; pa[$1]=$3} END{for(k in lv){x=k; d=0; while(d<40 && (x in lv) && lv[x]=="SUB"){x=pa[x]; d++}; print k"\t"x}}' > "$TMP/root"
  for s in CLASS HOSTILE_PATCH; do clean "$RD/$B" | awk -F'\t' -v s=$s -v rf="$TMP/root" 'BEGIN{while((getline l < rf)>0){split(l,a,"\t"); r[a[1]]=a[2]}} NR>1 && $3==s{print r[$2]}' | sort -u > "$TMP/hp"
    gap "MAIN invariants with no $s break row (on the MAIN or one of its SUBs)" "$TMP/hp" <(mains); done
  clean "$RD/$B" | tail -n +2 | while IFS=$'\t' read -r id iv so st pt rs; do
    case "$rs" in INSTANCE:*) is_cite "${rs#INSTANCE:}" || echo "$id INSTANCE site does not resolve";; NONE_FOUND:*) [ ${#rs} -ge 31 ] || echo "$id NONE_FOUND needs the variants, inputs and code tried";;
      *) echo "$id result must be INSTANCE:<file:line> or NONE_FOUND:<what was tried>";; esac
    case "$so" in NEGATE_GUARD|NEGATE_RULE) ;; *) [ "$st" = - ] || is_cite "$st" || echo "$id site must be - or a resolving file:line";; esac; done > "$TMP/br"
  grep -q . "$TMP/br" && fail "breaks: $(head -4 "$TMP/br" | tr '\n' ';')"
  # rules: sources resolve; a quote from a file is word for word (near the cited line); every C02 promise is a rule
  col $M/promises.tsv promise_id | sort -u > "$TMP/prm"
  clean "$RD/$R" | tail -n +2 | while IFS=$'\t' read -r id iv so qt; do
    [ ${#qt} -ge 8 ] || { echo "$id quote too short"; continue; }
    if [[ "$so" =~ ^https?:// ]]; then continue; fi; is_cite "$so" || { echo "$id source must be a resolving file:line or a URL"; continue; }
    grep -qx -F -- "$id" "$TMP/prm" && continue
    b="$(blob "${so%:*}" "$C")"; awk -v l="${so##*:}" -v q="$qt" 'function n(s){gsub(/[ \t]+/," ",s); return s} NR>=l-6 && NR<=l+6{s=$0; sub(/^[ \t]*(\/\/+|#+|\*+|\/\*+|--|;+|<!--)?[ \t]*/,"",s); w=w" "s} END{exit !(index(n(w), n(q))>0)}' "$b" || echo "$id quote is not word for word within 6 lines of $so"
  done > "$TMP/rl"; grep -q . "$TMP/rl" && fail "rules: $(head -4 "$TMP/rl" | tr '\n' ';')"
  gap "C02 promises with no rule (rule_id = the promise_id)" "$TMP/rid" "$TMP/prm"
  # code: units exist, were read whole, and cover every function with a rank-4/5 sink or guard
  col $U unit | while IFS= read -r u; do f="${u%%::*}"; fn="${u##*::}"; [ "$u" != "$f" ] && [ -n "$fn" ] || { echo "$u (unit = file::func)"; continue; }
    [ -n "$(blob "$f" "$C")" ] || { echo "$u (file not in TARGET_COMMIT)"; continue; }; [ "$fn" = _TOP ] || has_func "$u" || echo "$u (no such function at TARGET_COMMIT)"; done > "$TMP/un"
  grep -q . "$TMP/un" && fail "code units: $(head -4 "$TMP/un" | tr '\n' ';')"
  clean "$RD/$M/flows.tsv" | awk -F'\t' 'NR==1{for(i=1;i<=NF;i++) h[$i]=i; next} $h["rank"]>=4{print $h["sinks"]";"$h["guards"]}' | splitl | fnl > "$TMP/hiu"
  gap "functions holding a rank-4/5 sink or guard that are not code units" <(col $U unit) "$TMP/hiu"
  awk -v c="$C" '$1=="V2-READ" && $2==c{print $3}' "$RD/reads.log" 2>/dev/null | sort -u > "$TMP/rd"; gap "code-unit files never read whole (v2gate.sh read <file>)" "$TMP/rd" <(col $U unit | sed 's/::.*//' | sort -u)
  # proofs: every invariant argued; a parent also argues its children together; every step names the code and what the value is tied to
  clean "$RD/$F" | tail -n +2 | while IFS=$'\t' read -r iv sp cl st ag vd; do
    [[ "$sp" =~ ^[0-9]+$ ]] || echo "$iv step [$sp] must be a number"
    if [[ "$cl" =~ ^CHILDREN:\ ?.{8,} ]]; then [ "$st" = - ] || is_cite "$st" || echo "$iv/$sp site"; continue; fi
    [ ${#cl} -ge 8 ] || echo "$iv/$sp claim empty"; is_cite "$st" || echo "$iv/$sp site must resolve (the code that does this step)"
    is_cite "$ag" || grep -qx -F -- "$ag" "$TMP/rid" || [[ "$ag" =~ ^(STATE|CONFIG|INPUT|CONST|SIGNED):.{3,} ]] || echo "$iv/$sp against must be a resolving file:line, a rule_id or STATE: CONFIG: INPUT: CONST: SIGNED:<name>"
  done > "$TMP/pf"; grep -q . "$TMP/pf" && fail "proof steps: $(head -4 "$TMP/pf" | tr '\n' ';')"
  clean "$RD/$F" | awk -F'\t' 'NR>1{print $1"/"$2}' | sort | uniq -d | head -3 > "$TMP/pd"; [ -s "$TMP/pd" ] && fail "duplicate proof steps: $(tr '\n' ' ' < "$TMP/pd")"
  clean "$RD/$I" | awk -F'\t' 'NR>1 && $3!="-"{print $3}' | sort -u > "$TMP/par"
  gap "invariants with children and no 'CHILDREN: <why they give the parent>' step" <(clean "$RD/$F" | awk -F'\t' 'NR>1 && $3 ~ /^CHILDREN:/{print $1}') "$TMP/par"
  gap "leaf invariants no code unit enforces (code.tsv inv_id)" <(col $U inv_id | splitl) <(minus "$TMP/inv" "$TMP/par")
  gap "leaf invariants with no break row" <(col $B inv_id) <(minus "$TMP/inv" "$TMP/par")
  gap "leaf invariants with no code step in proofs.tsv" <(clean "$RD/$F" | awk -F'\t' 'NR>1 && $3 !~ /^CHILDREN:/{print $1}') <(minus "$TMP/inv" "$TMP/par")
  # gaps: every GAP step and every INSTANCE is a gap; gap sites resolve
  clean "$RD/$GP" | awk -F'\t' 'NR>1{print $2"\t"$3"\t"$4}' | sort -u > "$TMP/gk"
  gap "GAP proof steps with no gaps.tsv row (same inv_id, lens proof, same site)" "$TMP/gk" <(clean "$RD/$F" | awk -F'\t' 'NR>1 && $6=="GAP"{print $1"\tproof\t"$4}')
  gap "INSTANCE results with no gaps.tsv row (same inv_id, lens break, site = the instance)" "$TMP/gk" <(clean "$RD/$B" | awk -F'\t' 'NR>1 && $6 ~ /^INSTANCE:/{sub(/^INSTANCE:/,"",$6); print $2"\tbreak\t"$6}')
  col $GP site | while IFS= read -r s; do [ "$s" = - ] || is_cite "$s" || grep -qx -F -- "$s" "$TMP/rid" || echo "$s"; done > "$TMP/gs"
  [ -s "$TMP/gs" ] && fail "gap sites must be a resolving file:line, a rule_id or -: $(head -3 "$TMP/gs" | tr '\n' ' ')"
  # passes: every item of every list has an AUDITED readback in its lens; batches of 1 to 3; never a parent with its own child
  for lens in proof break rule code; do props_items $lens > "$TMP/it.$lens"; : > "$TMP/aud.$lens"
    for rf in "$RD/$P/runs/$lens"/*.md; do [ -e "$rf" ] || continue
      tr -d '\r' < "$rf" | awk -v F="$lens/$(basename "$rf")" -v itf="$TMP/it.$lens" 'BEGIN{while((getline l < itf)>0){i=index(l,"\t"); t[substr(l,1,i-1)]=substr(l,i+1)}}
        function n(s){gsub(/[ \t]+/," ",s); sub(/^ /,"",s); sub(/ $/,"",s); return tolower(s)}
        /^AUDITED /{ id=$2; if(!(id in t)){print "BAD\t"F" AUDITED "id" is not an item of this list"; next}
          p=$0; sub(/^AUDITED [^ ]+ \(/,"",p); if(p==$0 || p !~ /\)[ \t]*$/){print "BAD\t"F" AUDITED "id" needs the readback (<item text>)"; next}; sub(/\)[ \t]*$/,"",p)
          if(index(n(p), substr(n(t[id]),1,16))!=1){print "BAD\t"F" readback for "id" does not match its item text"; next}; print "AUD\t"id; b[id]=1; next}
        /^DEFERRED /{ id=$2; if(!(id in t)){print "BAD\t"F" DEFERRED "id" is not an item of this list"; next}; r=$0; sub(/^DEFERRED [^ ]+[ \t]*/,"",r); if(length(r)<8) print "BAD\t"F" DEFERRED "id" needs a reason"; b[id]=1}
        END{c=0; for(k in b){c++; print "IN\t"F"\t"k}; if(c==0) print "BAD\t"F" has no AUDITED or DEFERRED line"; if(c>3) print "BAD\t"F" batch of "c" items (1 to 3)"}' >> "$TMP/aud.$lens"; done
    grep '^BAD' "$TMP/aud.$lens" | cut -f2 | head -4 > "$TMP/bad" || true; [ -s "$TMP/bad" ] && fail "props/runs: $(tr '\n' ';' < "$TMP/bad")"
    gap "$lens items with no AUDITED readback line in props/runs/$lens/" <(awk -F'\t' '$1=="AUD"{print $2}' "$TMP/aud.$lens") <(cut -f1 "$TMP/it.$lens"); done
  awk -F'\t' '$1=="IN"{print $2"\t"$3}' "$TMP/aud.proof" | awk -F'\t' -v pm="$TMP/pmap" 'BEGIN{while((getline l < pm)>0){split(l,a,"\t"); pa[a[1]]=a[2]}} {s[$1"\t"$2]=1; f[NR]=$1; d[NR]=$2} END{for(i=1;i<=NR;i++) if((f[i]"\t"pa[d[i]]) in s) print f[i]": "d[i]" with its parent "pa[d[i]]}' > "$TMP/pc"
  [ -s "$TMP/pc" ] && fail "a parent and its own child in one batch (audit them apart): $(head -3 "$TMP/pc" | tr '\n' ';')"
  # rounds: the last round matches the lists; stop only when a round adds fewer than 3 rows, or after round 3
  clean "$RD/$P/rounds.tsv" | awk -F'\t' -v a="$(body "$RD/$R" | wc -l)" -v b="$(body "$RD/$I" | wc -l)" -v c="$(body "$RD/$U" | wc -l)" -v d="$(body "$RD/$B" | wc -l)" 'NR==1{next}
    {k++; if($1!=k) e="rounds are numbered 1, 2, 3 in order"; t[k]=$2+$3+$4+$5; r=$2; i=$3; u=$4; x=$5}
    END{ if(k==0){print "no round rows"; exit}; if(e!="") print e; if(k>3) print "at most 3 rounds"
      if(r!=a||i!=b||u!=c||x!=d) print "last round ("r" "i" "u" "x") differs from the lists now ("a" "b" "c" "d")"
      if(k<3 && t[k]-t[k-1]>=3) print "round "k" added "t[k]-t[k-1]" rows: run another round"}' > "$TMP/rnd"
  [ -s "$TMP/rnd" ] && fail "rounds.tsv: $(tr '\n' ';' < "$TMP/rnd")"
  check_blindspots $P/blindspots.md
  grep -E '^FILED ' "$RD/$P/logsweep.md" | awk '{print $2}' > "$TMP/ls" || true; gap "logsweep FILED ids not in gaps.tsv" <(col $GP gap_id) "$TMP/ls"
  grep -q -E '^(FILED [^ ]+|NOTHING: .{8,})' "$RD/$P/logsweep.md" || fail "logsweep.md needs FILED <gap_id> lines or 'NOTHING: <why>' after re-reading every run log"; :; }

g_C03(){ need council/s1-rows.tsv council/s1-seat-A.md council/s1-seat-B.md council/s1-seat-C.md council/s1-seat-D.md council/s1-grid.md || return
  local f=council/s1-rows.tsv; hdr $f $'hyp_id\tseat\tseed\tflow_id\tcolumn\tsite\tlaw\ta_ref\treach_mode\tguard_evaded' || return; uniq_col $f hyp_id
  enum $f seat 'A_ECONOMIST|B_MECHANIC|C_INSIDER|D_SABOTEUR'; enum $f seed 'MODEL|FIXLOG|STATIC|INCIDENT|FUZZ|PRIMITIVE|TRANSPORT'; enum $f column "$(tr ' ' '|' <<< "$COLS")"
  enum $f reach_mode 'DETERMINISTIC|RACE'; filled $f law; cites "hyp site" < <(col $f site); cites "guard_evaded" 'UNGUARDED' < <(col $f guard_evaded)
  gap "hyp flow unknown" <(col $M/flows.tsv flow_id) <(col $f flow_id)
  gap "assumptions no hypothesis attacks" <(col $f a_ref | splitl) <(col $M/assumptions.tsv a_id)
  gap "plan attacks an unknown assumption" <(col $M/assumptions.tsv a_id) <(col $f a_ref | splitl)
  gap "columns with an OPEN cell and no plan (one plan at least per bug class the model leaves open)" <(col $f column) <(clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR>1 && $3=="OPEN"{print $2}' | sort -u)
  cols $M/flows.tsv flow_id rank | awk -F'\t' '$2>=4{print $1}' > "$TMP/hi"; clean "$RD/$M/grid.tsv" | awk -F'\t' -v hf="$TMP/hi" 'BEGIN{while((getline l < hf)>0) h[l]=1} NR>1 && h[$1] && $3=="OPEN"{print $1"/"$2}' > "$TMP/hicells"
  gap "rank-4/5 OPEN cells with no hypothesis" <(clean "$RD/$f" | awk -F'\t' 'NR>1{print $4"/"$5}') "$TMP/hicells"
  local seatset; seatset="$(col $f seat | sort -u)"; local s; for s in A_ECONOMIST B_MECHANIC C_INSIDER D_SABOTEUR; do grep -qx "$s" <<<"$seatset" || fail "seat $s produced no row"; done
  local sd="MODEL FIXLOG STATIC TRANSPORT"; [ "$(kv PRIOR_AUDIT_COMMIT)" = NONE ] || sd="$sd PRIMITIVE"
  local seedset; seedset="$(col $f seed | sort -u)"; for s in $sd; do grep -qx "$s" <<<"$seedset" || fail "no hypothesis seeded from $s"; done
  value_files | grep -v -E "$TEST_RE" | grep -x -F -f "$RD/sets/author-delta.txt" > "$TMP/newv" 2>/dev/null
  gap "value files changed since the prior audit with no hypothesis site in them" <(col $f site | sed 's/:[0-9]*$//' | sort -u) "$TMP/newv"
  value_files | grep -v -E "$TEST_RE" | grep -x -F -f "$RD/sets/fork-delta.txt" > "$TMP/forkv" 2>/dev/null
  gap "FORK-DELTA: value files the fork changed against its upstream with no hypothesis site in them" <(col $f site | sed 's/:[0-9]*$//' | sort -u) "$TMP/forkv"
  # label-effect: every commit since the prior audit that changed a value function needs a plan in a function it changed, whatever its title says
  clean "$RD/$f" | awk -F'\t' 'NR>1{print $6";"$10}' | splitl | fnl > "$TMP/pfn"
  body "$RD/sets/commit-funcs.tsv" 2>/dev/null | awk -F'\t' -v pf="$TMP/pfn" 'BEGIN{while((getline l < pf)>0) h[l]=1} {c[$1]=1; if(h[$3]) ok[$1]=1} END{for(k in c) if(!ok[k]) print substr(k,1,12)}' | sort > "$TMP/lab"
  [ -s "$TMP/lab" ] && fail "LABEL-EFFECT: commits since the prior audit that change a value function with no plan in any function they changed: $(wc -l < "$TMP/lab"), e.g. $(head -4 "$TMP/lab" | tr '\n' ' ')"
  gap "AUTHOR OVERLAP: value functions changed on code another author wrote, with no plan in them" "$TMP/pfn" <(body "$RD/sets/author-overlap.tsv" 2>/dev/null | cut -f1)
  [ "$(kv COUNCIL_AGENTS)" = YES ] && { need council/s1-workflow-run.txt; }; :; }

g_C04(){ need dispatch.tsv routing.tsv || return; check_dispatch_file dispatch.tsv; uniq_col dispatch.tsv row_id
  diff -q <(do_derive_routing_only) "$RD/routing.tsv" >/dev/null || fail "routing.tsv is not the computed routing for TARGET_CLASS (run derive)"
  gap "hypotheses not dispatched" <(col dispatch.tsv row_id) <(col council/s1-rows.tsv hyp_id)
  clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR>1 && $3=="OPEN"{print $1"/"$2}' > "$TMP/open"; gap "OPEN grid cells not dispatched" <(col dispatch.tsv row_id) "$TMP/open"
  clean "$RD/static-triage.tsv" | awk -F'\t' 'NR>1 && $2=="DISPATCH"{print $1}' > "$TMP/sd"; gap "static hits marked DISPATCH but not dispatched" <(col dispatch.tsv row_id) "$TMP/sd"
  gap "invariant-proof gaps not dispatched (kind PROP, row_id = gap_id)" <(in_dispatch PROP) <(col props/gaps.tsv gap_id)
  [ -s "$RD/$M/mined-results.tsv" ] && gap "live-mined violations not dispatched (kind MINED)" <(clean "$RD/dispatch.tsv" | awk -F'\t' 'NR>1 && $2=="MINED"{print $1}') <(body "$RD/$M/mined-results.tsv" | awk -F'\t' '$4=="VIOLATED_LIVE"{print $1}')
  cols $M/flows.tsv rank guards | awk -F'\t' '$1>=4{print $2}' | splitl | grep -v -x NONE | sort -u > "$TMP/hig"
  gap "rank-4/5 flow guards not dispatched (kind GUARD, row_id = the guard line; its run's mutant must break that line)" <(clean "$RD/dispatch.tsv" | awk -F'\t' 'NR>1 && $2=="GUARD"{print $1}') "$TMP/hig"
  if [ -s "$RD/$M/idsrc.tsv" ]; then clean "$RD/$M/idsrc.tsv" | awk -F'\t' 'NR>1 && $2!="NONE" && ($5!~/^(SIGNATURE|ENGINE_FIXED)$/ || $6=="CARRIED"){print $4}' | sort -u > "$TMP/irisk"
    gap "risky trusted-value sources not dispatched (kind IDSRC, row_id = the source line; its run's mutant must change that line)" <(clean "$RD/dispatch.tsv" | awk -F'\t' 'NR>1 && $2=="IDSRC"{print $1}') "$TMP/irisk"; fi
  if [ -s "$RD/$M/callers.tsv" ]; then clean "$RD/$M/callers.tsv" | awk -F'\t' 'NR>1 && ($4=="YES"||$4=="UNKNOWN"){print $1"@"$2}' > "$TMP/cyes"
    gap "caller paths an outsider can or may use (YES / UNKNOWN) not dispatched (kind CALLER, row_id = <guard>@<path>)" <(in_dispatch CALLER) "$TMP/cyes"; fi
  if [ -s "$RD/$M/secrets.tsv" ]; then clean "$RD/$M/secrets.tsv" | awk -F'\t' 'NR>1 && $3=="FILE" && $4 ~ /^0[0-7]([4-7][0-7]|[0-7][4-7])$/{print "secret:"$1}' > "$TMP/sread"
    gap "secret files readable by group or others not dispatched (row_id = secret:<name>)" <(dispatch_all | cut -f1) "$TMP/sread"; fi
  cols $M/flows.tsv flow_id rank | awk -F'\t' '$2>=4{print $1}' > "$TMP/hi"
  clean "$RD/dispatch.tsv" | awk -F'\t' -v hf="$TMP/hi" 'BEGIN{while((getline l < hf)>0) h[l]=1} NR>1 && $2=="CELL" && $3=="MANUAL_TRACE"{split($1,a,"/"); if(h[a[1]]) print $1} NR>1 && ($2=="GUARD"||$2=="IDSRC"||$2=="CALLER") && $3=="MANUAL_TRACE"{print $1}' | while IFS= read -r r; do esc MANUAL_RANK "$r" || echo "$r"; done > "$TMP/mr"
  [ -s "$TMP/mr" ] && fail "rank-4/5 cells sent to MANUAL_TRACE (needs a real run or owner escape): $(head -3 "$TMP/mr" | tr '\n' ' ')"; :; }
do_derive_routing_only(){ printf 'child\tparent\n'; route_children "$(kv TARGET_CLASS)"; }
# routing tokens are parents (all their children) or single child ids; the class row plus the "always" row
route_children(){ local p; { awk -F'\t' -v c="$1" 'NR>1 && $1==c{print $2}' "$REF/catalog-na.tsv" 2>/dev/null; echo "-"; } > "$TMP/na"
  { for p in $(awk -F'\t' -v c="$1" '$1==c || $1=="always"{print $2}' "$REF/catalog-routing.tsv" | tr ' ' '\n' | sort -u); do
    awk -F'\t' -v p="$p" 'NR>1 && ($2==p || $1==p){print $1"\t"$2}' "$REF/catalog-children.tsv"; done; mechs "$1" VERIFIED | sed 's/$/\tMECH/'; } | sort -u | awk -F'\t' -v nf="$TMP/na" 'BEGIN{while((getline l < nf)>0) n[l]=1} !n[$1]'; }

runs_gate(){ # every dispatch row so far has a run record and a computed verdict
  local df; for df in "$RD"/dispatch-C*.tsv; do [ -e "$df" ] && check_dispatch_file "$(basename "$df")"; done
  dispatch_all | cut -f1 | sort | uniq -d | gq . && fail "a row_id is dispatched twice across dispatch files"
  do_verdicts; dispatch_all | awk -F'\t' '{print $4}' | sort -u > "$TMP/want"; gap "dispatched rows with no run record" <(ls "$RD/runs" 2>/dev/null | sed -n 's/\.run$//p') "$TMP/want"
  awk -F'\t' -v wf="$TMP/want" 'BEGIN{while((getline l < wf)>0) w[l]=1} FNR>1 && w[$1] && ($2=="UNSEARCHED"||$2=="MISSING"){print $1" ("$3")"}' "$RD/runs/VERDICTS.tsv" > "$TMP/us"
  [ -s "$TMP/us" ] && fail "dispatched runs that searched nothing (fix the run, or send the row to MANUAL_TRACE with a why): $(head -4 "$TMP/us" | tr '\n' ';')"; :; }
g_C05(){ need dispatch.tsv || return; runs_gate
  awk -F'\t' 'NR>1{c[$2]++} END{for(k in c) printf "%s=%d ", k, c[k]}' "$RD/runs/VERDICTS.tsv"; echo
  local n="${RERUN:-3}" id lg o; awk -F'\t' 'NR>1 && ($2=="HOLDS"||$2=="VIOLATED"){print $1}' "$RD/runs/VERDICTS.tsv" | shuf -n "$n" --random-source=<(yes "$(date +%s)") > "$TMP/rr" || true
  while IFS= read -r id; do [ -z "$id" ] && continue; [[ "$(rk "$id" lane)" =~ ^(TEST|FUZZ)$ ]] || continue
    cp "$RD/runs/$id.main.log" "$TMP/keep.log"; do_run "$id" main >/dev/null 2>&1; o="$(outcome "$RD/runs/$id.main.log" "$(rk "$id" test_name)")"
    [ "$o" = "$(outcome "$TMP/keep.log" "$(rk "$id" test_name)")" ] && echo "rerun $id: same ($o)" || fail "RERUN $id gave $o, stored log says $(outcome "$TMP/keep.log" "$(rk "$id" test_name)")"
    cp "$TMP/keep.log" "$RD/runs/$id.main.log"; done < "$TMP/rr"; }

# methods that close only with a run (or a dispatched candidate): reference/method-run-required.tsv class child when (ALWAYS LIVE POOLED KEYS PRICE)
run_required(){ local cls; cls="$(kv TARGET_CLASS)"; [ -s "$REF/method-run-required.tsv" ] || return 0
  local live=N pooled=N keys=N price=N; [[ "$(kv MAINNET_COMMIT)" =~ ^NONE ]] || live=Y
  clean "$RD/$M/flows.tsv" | awk -F'\t' 'NR>1 && $5=="Y"{f=1} END{exit !f}' && pooled=Y
  clean "$RD/$M/components.tsv" | awk -F'\t' 'NR>1 && $3 ~ /KEYS:/{f=1} END{exit !f}' && keys=Y
  clean "$RD/$M/grid.tsv" | awk -F'\t' 'NR>1 && $2=="PRICE" && $3=="OPEN"{f=1} END{exit !f}' && price=Y
  awk -F'\t' -v c="$cls" -v L=$live -v P=$pooled -v K=$keys -v R=$price 'NR>1 && ($1=="always"||$1==c) && ($3=="ALWAYS" || ($3=="LIVE"&&L=="Y") || ($3=="POOLED"&&P=="Y") || ($3=="KEYS"&&K=="Y") || ($3=="PRICE"&&R=="Y")){print $2}' "$REF/method-run-required.tsv" | grep -x -F -f <(body "$RD/routing.tsv" | cut -f1) | sort -u; }
g_C06(){ need priorfix.tsv sweeps.tsv sweeps-triage.tsv backstop.tsv || return
  local f=priorfix.tsv; hdr $f $'pa_id\tfix_commit\tm_funcs\tf_funcs\tverdict\thyp_id\tsiblings\ttaint_regex\treaders' || return
  clean "$RD/prior-art.tsv" | awk -F'\t' 'NR>1 && $5=="FIXED"{print $1}' > "$TMP/fixed"; gap "prior FIXED findings with no fix-vs-mechanism row" <(col $f pa_id) "$TMP/fixed"
  enum $f verdict 'COVERED|PARTIAL|RESIDUAL|NOT_AT_PIN'
  # every fix commit since the prior audit that changed a value function gets the same fix-vs-mechanism row (pa_id FIX-<sha12>), not only the fixes a report named
  local pp; pp="$(kv PRIOR_AUDIT_COMMIT)"; if [ "$pp" != NONE ]; then G log --format=%H -i -E --grep="$(cat "$V2/gates/walk-grep.txt")" "$pp..$C" -- "${SP[@]}" | sort -u > "$TMP/fxl"
    body "$RD/sets/commit-funcs.tsv" | cut -f1 | sort -u | comm -12 - "$TMP/fxl" > "$TMP/fxv"
    gap "fix commits since the prior audit that changed a value function with no fix-vs-mechanism row (pa_id FIX-<sha12>)" <(col $f fix_commit) "$TMP/fxv"; fi
  col $f siblings | while IFS= read -r sb; do [[ "$sb" =~ ^NONE:.{8,}$ ]] && continue; [ -n "$(printf '%s\n' "$sb" | splitl)" ] || { echo "[$sb]"; continue; }
    printf '%s\n' "$sb" | splitl | while IFS= read -r x; do cite_line "$x" >/dev/null || echo "$x"; done; done > "$TMP/sib"
  [ -s "$TMP/sib" ] && fail "priorfix siblings must be the sibling sites swept (file:line list) or NONE:<why>: $(head -3 "$TMP/sib" | tr '\n' ' ')"
  clean "$RD/$f" | tail -n +2 | while IFS=$'\t' read -r pa fx mf ff vd hy sb tx rdr; do
    G cat-file -e "$fx^{commit}" 2>/dev/null || { echo "BAD $pa fix_commit $fx does not exist"; continue; }
    if ! G merge-base --is-ancestor "$fx" "$C" 2>/dev/null; then [ "$vd" = NOT_AT_PIN ] || echo "BAD $pa fix not in TARGET_COMMIT, verdict must be NOT_AT_PIN"; continue; fi
    read -r -a SRCG <<< "$SRC_GLOBS"; G show -U0 --format= "$fx" -- "${SRCG[@]}" | TRE="$TEST_RE" awk '/^\+\+\+ b\//{f=substr($0,7); if(f ~ ENVIRON["TRE"]) f=""} f!="" && /^@@/{split($3,a,","); s=substr(a[1],2); n=(a[2]==""?1:a[2]); if(n==0) n=1; for(i=0;i<n;i++) print f"\t"s+i}' | sort -u |
      while IFS=$'\t' read -r fl ln; do func_of "$fx" "$fl" "$ln"; done | sort -u > "$TMP/F"
    printf '%s\n' "$ff" | splitl | sort -u > "$TMP/Fs"; printf '%s\n' "$mf" | splitl | sort -u > "$TMP/M"
    cmp -s "$TMP/F" "$TMP/Fs" || echo "BAD $pa f_funcs != funcs the fix commit changed ($(tr '\n' ' ' < "$TMP/F"))"
    [ -s "$TMP/M" ] || { echo "BAD $pa m_funcs empty"; continue; }
    cmp -s "$TMP/M" "$TMP/F" && echo "BAD $pa TITLE-LEVEL: mechanism set == fix set (name the value-moving sites the mechanism reaches)"
    while IFS= read -r x; do has_func "$x" || echo "BAD $pa m_func not found at TARGET_COMMIT: $x"; done < "$TMP/M"
    inter="$(comm -12 "$TMP/M" "$TMP/F" | wc -l)"; all="$(wc -l < "$TMP/M")"
    local want=PARTIAL; [ "$inter" -eq "$all" ] && want=COVERED; [ "$inter" -eq 0 ] && want=RESIDUAL
    [ "$vd" = "$want" ] || echo "BAD $pa verdict $vd, computed $want (M∩F=$inter of $all)"
    if [ "$want" != COVERED ]; then [ -n "$(in_dispatch PRIORFIX | grep -x "$pa")" ] || echo "BAD $pa $want needs a PRIORFIX dispatch row"; fi
    # every function the attacker-touched value reaches at TARGET_COMMIT is a reader: changed by the fix (FIXED), dispatched (<pa_id>@<file::Func>) or SAFE:<why>
    if [ -z "$tx" ] || [ "$tx" = - ]; then echo "BAD $pa taint_regex empty (the attacker-touched value and every name it travels under)"; continue; fi
    G grep -n -I -E -e "$tx" "$C" -- "${SRCG[@]}" 2>/dev/null | sed "s|^$C:||" | cut -d: -f1,2 | while IFS=: read -r fl ln; do [[ "$fl" =~ $TEST_RE ]] || func_of "$C" "$fl" "$ln"; done | sort -u > "$TMP/RH"
    comm -12 "$TMP/RH" "$TMP/F" | gq . || echo "BAD $pa taint_regex hits no function the fix changed (name the value the fix guards)"
    printf '%s\n' "$rdr" | splitl > "$TMP/RL"; sed 's/=.*//' "$TMP/RL" | sort -u | comm -13 - "$TMP/RH" | sed "s|^|BAD $pa reader not traced (taint_regex hits it): |"
    while IFS= read -r e; do fn="${e%%=*}"; st="${e#*=}"
      case "$st" in FIXED) grep -qx -F -- "$fn" "$TMP/F" || echo "BAD $pa reader $fn marked FIXED but the fix did not change it";;
        DISPATCH) in_dispatch PRIORFIX | gq -x -F -- "$pa@$fn" || echo "BAD $pa reader $fn DISPATCH needs a PRIORFIX dispatch row $pa@$fn";;
        SAFE:????????*) ;;
        *) echo "BAD $pa reader $fn needs =FIXED, =DISPATCH or =SAFE:<why, 8+ chars>";; esac; done < "$TMP/RL"
  done > "$TMP/pf"; grep -q . "$TMP/pf" && fail "priorfix: $(head -4 "$TMP/pf" | tr '\n' ';')"
  hdr sweeps.tsv $'sweep_id\tregex\tpathspec\tcanary_repo\tcanary_commit\tcanary_site' || return
  awk -F'\t' -v c="$(kv TARGET_CLASS)" '$1==c{f=1} END{exit !f}' "$REF/sweeps-required.tsv" || fail "reference/sweeps-required.tsv has no sweep for class $(kv TARGET_CLASS) (every class needs at least one)"
  gap "required shape sweeps missing" <(col sweeps.tsv sweep_id) <(awk -F'\t' -v c="$(kv TARGET_CLASS)" '$1==c{print $2}' "$REF/sweeps-required.tsv")
  awk -F'\t' -v c="$(kv TARGET_CLASS)" '$1==c{print $2"\t"$3"\t"$4}' "$REF/sweeps-required.tsv" | while IFS= read -r want; do id="${want%%$'\t'*}"; want="$want"$'\t'"$(canrow "$(kv TARGET_CLASS)" "$id")"
    got="$(clean "$RD/sweeps.tsv" | awk -F'\t' -v i="$id" '$1==i')"; [ -z "$got" ] || [ "$got" = "$want" ] || esc SWEEP_CHANGED "$id" || echo "$id"; done > "$TMP/swc"
  [ -s "$TMP/swc" ] && fail "required sweeps changed (regex and pathspec from reference/sweeps-required.tsv, canary from CANARY_ROOT/canaries.tsv, or - NONE - when it has none; owner escape SWEEP_CHANGED): $(tr '\n' ' ' < "$TMP/swc")"
  clean "$RD/sweeps.tsv" | tail -n +2 | while IFS=$'\t' read -r id re ps cr cc cs; do
    if [ "$cc" = NONE ]; then esc CANARY_NONE "$id" || echo "BAD $id has no canary in CANARY_ROOT/canaries.tsv (add one, or owner escape CANARY_NONE)"
    elif [ "$cr" != . ] && ! git -C "$(kv CANARY_ROOT)/$cr" cat-file -e "$cc^{commit}" 2>/dev/null; then echo "BAD $id canary repo $(kv CANARY_ROOT)/$cr has no commit $cc"
    else read -r -a PSA <<< "$ps"; CG "$cr" grep -n -I -E -e "$re" "$cc" -- "${PSA[@]}" 2>/dev/null | sed "s|^$cc:||" | cut -d: -f1,2 | gq -x "$cs" || echo "BAD $id CANARY MISSED: regex does not flag $cs at ${cc:0:12} (sweep is broken)"; fi
    read -r -a PSA <<< "$ps"; G grep -n -I -E -e "$re" "$C" -- "${PSA[@]}" 2>/dev/null | sed "s|^$C:||" | cut -d: -f1,2 | sort -u > "$TMP/h.$id"
    [ -e "$RD/sweeps/$id.hits" ] || { echo "BAD $id sweeps/$id.hits missing"; continue; }
    cmp -s "$TMP/h.$id" <(sort -u "$RD/sweeps/$id.hits") || echo "BAD $id sweeps/$id.hits != recomputed hits"
    sed "s|^|$id:|" "$TMP/h.$id"; done > "$TMP/sw"
  grep '^BAD' "$TMP/sw" | gq . && fail "sweeps: $(grep '^BAD' "$TMP/sw" | head -4 | tr '\n' ';')"
  hdr sweeps-triage.tsv $'hit\tdisposition'; enum sweeps-triage.tsv disposition 'DISPATCH|SAME_AS_FIXED:.+|NOT_VALUE_PATH:.{8,}'
  gap "sweep hits without triage" <(col sweeps-triage.tsv hit) <(grep -v '^BAD' "$TMP/sw")
  clean "$RD/sweeps-triage.tsv" | awk -F'\t' 'NR>1 && $2=="DISPATCH"{print $1}' > "$TMP/swd"; gap "sweep hits marked DISPATCH not dispatched" <(dispatch_all | cut -f1) "$TMP/swd"
  hdr backstop.tsv $'child_id\tresult\tsites\tsearch_file\tpremise_negated'; enum backstop.tsv result 'CANDIDATE|NO_SITE|RAN:.+|SKIPPED'
  gap "routed catalog children with no backstop row" <(col backstop.tsv child_id) <(body "$RD/routing.tsv" | cut -f1)
  run_required > "$TMP/rreq"
  clean "$RD/backstop.tsv" | tail -n +2 | while IFS=$'\t' read -r ch rs st sf pn; do
    case "$rs" in CANDIDATE) in_dispatch CATALOG | gq -x "$ch" || echo "$ch CANDIDATE not dispatched";;
      NO_SITE) grep -q "^V2-SEARCH-COMMIT $C\$" "$(apath "$sf")" 2>/dev/null || echo "$ch NO_SITE needs a search file written by 'v2gate.sh search' at TARGET_COMMIT"
        grep -qx -F "$ch" "$TMP/rreq" && echo "$ch is a method that must RUN here (reference/method-run-required.tsv): NO_SITE is not an answer, give RAN:<runs> or CANDIDATE"
        if [[ "$ch" == MECH.* ]]; then local sx; sx="$(awk -F'\t' -v m="$ch" '$1==m{print $9}' "$REF/mechanisms/MECHANISMS.tsv")"; [ "$(grep '^V2-SEARCH-REGEX ' "$(apath "$sf")" | tail -1 | cut -d' ' -f2-)" = "$sx" ] || echo "$ch NO_SITE must search the mechanism's own symptom_regex [$sx]"; fi;;
      RAN:*) local r rr=""; for r in $(tr ';' ' ' <<< "${rs#RAN:}"); do [ "$(V "$r")" = HOLDS ] || echo "$ch RAN run $r is not HOLDS"; rr="$rr;$(rk "$r" calls)"; done
        if grep -qx -F "$ch" "$TMP/rreq"; then [ -n "$(printf '%s\n' "$st" | splitl)" ] || echo "$ch a required method's RAN row names the sites it covers"
          printf '%s\n' "$st" | splitl | while IFS= read -r x; do { cite_line "$x" >/dev/null && ! is_comment "$x"; } || { echo "$ch site $x is not code"; continue; }
            tr ';' '\n' <<< "$rr" | gq -x "$(fname "$(func_of "$C" "${x%:*}" "${x##*:}")")" || echo "$ch site $x: no RAN run calls its function"; done; fi;;
      SKIPPED) esc METHOD_SKIP "$ch" || echo "$ch SKIPPED needs the owner escape METHOD_SKIP $ch (printed in the report)";; esac
    [ "$rs" = CANDIDATE ] || { [ -n "$pn" ] && [ "$pn" != - ]; } || echo "$ch clean result needs premise_negated"; done > "$TMP/bs"
  grep -q . "$TMP/bs" && fail "backstop: $(head -4 "$TMP/bs" | tr '\n' ';')"; :; }

g_C07(){ if [ "$(kv COMMIT_WALK)" != YES ]; then ok "commit walk OFF (runs only when the owner asks; COMMIT_WALK=NO)"; return; fi
  need commitwalk/rows.tsv commitwalk/denominator.tsv || return
  if [ "$(kv COMPETITORS)" = NONE ]; then [ "$(awk -F'\t' -v c="$(kv TARGET_CLASS)" 'NR>1 && $1==c{print $2}' "$REF/competitors-required.tsv")" = - ] || esc WALK_NONE run || fail "COMPETITORS=NONE needs an owner escape"; return; fi
  local d="$TMP/den"; derive_walk >/dev/null 2>&1; cp "$RD/commitwalk/denominator.tsv" "$d"
  local f=commitwalk/rows.tsv; hdr $f $'repo\tcommit\tgoal\tapplies\tlocal_site\twhy_not\thyp_id' || return
  gap "COMMIT WALK: commits in the denominator not walked" <(clean "$RD/$f" | awk -F'\t' 'NR>1{print $1"\t"$2}') <(tail -n +2 "$d")
  enum $f applies 'YES|NO|UNSURE'; filled $f goal
  clean "$RD/$f" | awk -F'\t' 'NR>1 && $4=="NO" && ($6==""||$6=="-"){print $2}' | gq . && fail "walk NO rows need why_not"
  cites "walk local_site" < <(clean "$RD/$f" | awk -F'\t' 'NR>1 && $4!="NO"{print $5}')
  clean "$RD/$f" | awk -F'\t' 'NR>1 && $4!="NO"{print $2}' > "$TMP/wy"; gap "walk YES/UNSURE not dispatched" <(in_dispatch COMMITWALK) "$TMP/wy"; :; }

s2_inputs(){ col council/s1-rows.tsv hyp_id; clean "$RD/priorfix.tsv" | awk -F'\t' 'NR>1 && ($5=="PARTIAL"||$5=="RESIDUAL"){print $1}'
  clean "$RD/backstop.tsv" | awk -F'\t' 'NR>1 && $2=="CANDIDATE"{print $1}'; clean "$RD/commitwalk/rows.tsv" | awk -F'\t' 'NR>1 && $4!="NO"{print $2}'
  clean "$RD/sweeps-triage.tsv" | awk -F'\t' 'NR>1 && $2=="DISPATCH"{print $1}'; mechs "$(kv TARGET_CLASS)" CREDIBLE
  # only runs dispatched up to C07: a card must give the same result when re-run after later cards added rows
  local f; for f in dispatch.tsv dispatch-C06.tsv dispatch-C07.tsv; do [ -e "$RD/$f" ] && body "$RD/$f" | cut -f4; done | sort -u > "$TMP/r07"
  awk -F'\t' -v wf="$TMP/r07" 'BEGIN{while((getline l < wf)>0) w[l]=1} FNR>1 && w[$1] && ($2=="VIOLATED"||$2=="UNSEARCHED"){print $1}' "$RD/runs/VERDICTS.tsv"; }
g_C08(){ need council/s2-rows.tsv council/s2-seat-A.md council/s2-seat-B.md council/s2-seat-C.md council/s2-seat-D.md || return; do_verdicts
  local f=council/s2-rows.tsv; hdr $f $'s2_id\taddresses\taction\tplan\tsite\tdispatch_ref' || return; uniq_col $f s2_id
  enum $f action 'CARRY|NEW|MERGE:.+|KILL_RAN:.+'; s2_inputs | sort -u > "$TMP/in"; gap "STAGE 2: input items no s2 row addresses (Stage 2 is never N/A)" <(col $f addresses) "$TMP/in"
  clean "$RD/$f" | tail -n +2 | while IFS=$'\t' read -r id ad ac pl st dr; do
    case "$ac" in CARRY|NEW) [ -n "$(dispatch_all | awk -F'\t' -v r="$dr" '$1==r')" ] || echo "$id dispatch_ref $dr not dispatched"; [ -n "$pl" ] && [ "$pl" != - ] || echo "$id empty plan";;
      KILL_RAN:*) [ "$(V "${ac#KILL_RAN:}")" = HOLDS ] || echo "$id KILL_RAN run is not HOLDS (a kill needs a run)";;
      MERGE:*) col $f s2_id | gq -x "${ac#MERGE:}" || echo "$id MERGE target unknown";; esac; done > "$TMP/s2"
  grep -q . "$TMP/s2" && fail "stage2: $(head -4 "$TMP/s2" | tr '\n' ';')"
  # beat the auditor: with any prior audit, the highest-rank flow gets one dedicated "what did the last audit miss here" pass
  if [ "$(kv PRIOR_AUDIT_COMMIT)" != NONE ] || clean "$RD/prior-art.tsv" | awk -F'\t' 'NR>1 && $2!="BUGFILE"{f=1} END{exit !f}'; then
    if need council/beat-the-auditor.md; then local top; top="$(clean "$RD/$M/flows.tsv" | awk -F'\t' 'NR>1{print $8"\t"$1}' | sort -k1,1nr | awk -F'\t' 'NR==1{m=$1} $1==m{print $2}')"
      printf '%s\n' $top | while IFS= read -r t; do has_tok "$t" "$RD/council/beat-the-auditor.md" && echo ok; done | gq ok || fail "beat-the-auditor.md does not name a top-rank flow ($(echo $top))"
      grep -q -E '^(MISSED|COMPLETE): .{8,}' "$RD/council/beat-the-auditor.md" || fail "beat-the-auditor.md needs MISSED: <mechanism> lines (each also an s2 NEW row) or COMPLETE: <why the last audit is complete on this flow>"
      grep -o -E '^MISSED: .*' "$RD/council/beat-the-auditor.md" | grep -o -E 'S2-[A-Za-z0-9_-]+' | sort -u > "$TMP/bm"; grep -q '^MISSED:' "$RD/council/beat-the-auditor.md" && { [ -s "$TMP/bm" ] || fail "beat-the-auditor MISSED lines must name their s2 row (S2-<id>)"; gap "beat-the-auditor MISSED rows not in s2-rows.tsv" <(col council/s2-rows.tsv s2_id) "$TMP/bm"; }; fi; fi
  # blindspot pass with all the data: every MAIN invariant walked, every new hole a gap dispatched in dispatch-C08.tsv
  if need council/blindspots.md council/blindspot-gaps.tsv; then check_blindspots council/blindspots.md
    if hdr council/blindspot-gaps.tsv $'gap_id\tinv_id\tlens\tsite\twhat'; then enum council/blindspot-gaps.tsv lens blindspot; filled council/blindspot-gaps.tsv what
      gap "blindspot gaps on unknown invariants" <(col props/invariants.tsv inv_id) <(col council/blindspot-gaps.tsv inv_id)
      gap "blindspot gaps not dispatched (kind PROP in dispatch-C08.tsv)" <(clean "$RD/dispatch-C08.tsv" 2>/dev/null | awk -F'\t' 'NR>1 && $2=="PROP"{print $1}') <(col council/blindspot-gaps.tsv gap_id); fi; fi
  [ "$(kv COUNCIL_AGENTS)" = YES ] && need council/s2-workflow-run.txt; :; }

g_C09(){ need deviation.tsv combos.tsv || return
  local f=deviation.tsv; hdr $f $'dev_id\ttarget\tnegation\tguard_site\tdispatch_ref' || return; uniq_col $f dev_id; filled $f negation
  { col $M/assumptions.tsv a_id; col $M/promises.tsv promise_id; clean "$RD/council/s2-rows.tsv" | awk -F'\t' 'NR>1 && ($3=="CARRY"||$3=="NEW"){print $1}'; } | sort -u > "$TMP/dt"
  gap "DEVIATION: assumptions / promises / s2 plans never negated" <(col $f target) "$TMP/dt"
  [ -s "$REF/DEFENSIVE-FEATURE-UNION.md" ] || fail "reference/DEFENSIVE-FEATURE-UNION.md missing"
  awk '/^\| / && !/^\| *-/{n++} END{for(i=1;i<n;i++) print "DFU."i}' "$REF/DEFENSIVE-FEATURE-UNION.md" > "$TMP/dfu"
  gap "REFERENCE GAP: defensive features (DEFENSIVE-FEATURE-UNION.md rows, target DFU.<n>) never checked here (guard_site = where this code has it, NO_GUARD = absent, then dispatched)" <(col $f target) "$TMP/dfu"
  cites "guard_site" 'NO_GUARD' < <(col $f guard_site)
  col $f guard_site | grep -v NO_GUARD | while IFS= read -r g; do is_comment "$g" && echo "$g"; done > "$TMP/gc"; [ -s "$TMP/gc" ] && fail "guard_site is a comment line, not code: $(head -2 "$TMP/gc" | tr '\n' ' ')"
  cols $f guard_site dispatch_ref | awk -F'\t' '$1=="NO_GUARD"{print $2}' | while IFS= read -r r; do [ -n "$(dispatch_all | awk -F'\t' -v r="$r" '$1==r')" ] || echo "$r"; done > "$TMP/ng"
  [ -s "$TMP/ng" ] && fail "NO_GUARD rows not dispatched: $(head -3 "$TMP/ng" | tr '\n' ' ')"
  cp "$RD/combos.tsv" "$TMP/combos.keep"; derive_combos; cmp -s "$RD/combos.tsv" "$TMP/combos.keep" || { cp "$TMP/combos.keep" "$RD/combos.tsv"; fail "combos.tsv is not the computed pair/triple set (run derive)"; }
  gap "pairs/triples not dispatched as their own COMBO row (row_id = combo_id)" <(in_dispatch COMBO) <(body "$RD/combos.tsv" | cut -f1)
  body "$RD/combos.tsv" | cut -f1,2 | while IFS=$'\t' read -r cid sm; do r="$(dispatch_all | awk -F'\t' -v c="$cid" '$1==c && $2=="COMBO"{print $4}')"; [ -n "$r" ] || continue
      [[ "$(rk "$r" lane)" =~ ^(TEST|FUZZ)$ ]] || continue
      for se in $(tr ';' ' ' <<< "$sm"); do sf="$(clean "$RD/$M/seams.tsv" | awk -F'\t' -v s="$se" '$1==s{print $4}')"; fn="$(fname "$(func_of "$C" "${sf%:*}" "${sf##*:}")")"
        tr ';' '\n' <<< "$(rk "$r" calls)" | gq -x "$fn" || echo "$cid run $r never drives seam $se (calls= lacks $fn)"; done; done > "$TMP/cd"
  [ -s "$TMP/cd" ] && fail "combo: $(head -3 "$TMP/cd" | tr '\n' ';')"
  # atomic units: every ordered pair of part types with the failure in each position, executed (one table-driven run may do all cells)
  if need units.tsv && hdr units.tsv $'unit\tpart_types\trun_id'; then uniq_col units.tsv unit
    if [ "$(body "$RD/units.tsv" | cut -f1)" = NONE ]; then [[ "$(body "$RD/units.tsv" | cut -f2)" =~ ^.{8,}$ ]] || fail "units.tsv NONE needs a reason (8+ chars): no op ever shares a transaction, batch or call chain with another"
    else body "$RD/units.tsv" | cut -f1 | gq -x NONE && fail "units.tsv: NONE only as the single row"
      gap "unit part types that are no ENTRY key" <(body "$RD/sets/ENTRY.tsv" | cut -f1) <(col units.tsv part_types | splitl)
      gap "atomic units not dispatched as their own COMBO row (row_id = unit)" <(in_dispatch COMBO) <(col units.tsv unit)
      clean "$RD/units.tsv" | tail -n +2 | while IFS=$'\t' read -r u pt r; do local k n; k="$(printf '%s\n' "$pt" | splitl | wc -l)"; n="$(grep -o -E 'V2-EXCURSION unit_cells=[0-9]+' "$RD/runs/$r.main.log" 2>/dev/null | head -1 | sed 's/.*=//')"
        dispatch_all | awk -F'\t' -v u="$u" -v r="$r" '$1==u && $2=="COMBO" && $4==r{f=1} END{exit !f}' || echo "$u: COMBO row does not name run $r"
        [ -n "$n" ] && [ "$n" -ge $((2*k*k)) ] || echo "$u: run $r prints V2-EXCURSION unit_cells=${n:-none}, needs >= $((2*k*k)) (every ordered pair of $k part types x failure first / last)"; done > "$TMP/un"
      [ -s "$TMP/un" ] && fail "units: $(head -3 "$TMP/un" | tr '\n' ';')"; fi; fi; :; }

g_C10(){ need chains/nodes.tsv chains/paths.tsv chains/paths-dispo.tsv escalation.tsv || return; do_verdicts
  local f=chains/nodes.tsv; hdr $f $'node_id\tpre_vars\teff_vars\tterminal' || return; enum $f terminal 'Y|N'; uniq_col $f node_id
  { col council/s1-rows.tsv hyp_id; col council/s2-rows.tsv s2_id; col deviation.tsv dev_id; } | sort -u > "$TMP/nodes"
  gap "CHAINS: candidates (incl. killed) missing as graph nodes" <(col $f node_id) "$TMP/nodes"
  { col $f pre_vars; col $f eff_vars; } | splitl | sort -u | while IFS= read -r v; do G grep -q -w -F -e "$v" "$C" -- "${SP[@]}" 2>/dev/null || echo "$v"; done > "$TMP/vv"
  [ -s "$TMP/vv" ] && fail "chain state vars not in the code: $(head -4 "$TMP/vv" | tr '\n' ' ')"
  col $f terminal | gq -x Y || fail "no terminal node (no victim value is ever reached?)"
  cp "$RD/chains/paths.tsv" "$TMP/p.keep"; derive_paths; cmp -s "$RD/chains/paths.tsv" "$TMP/p.keep" || { cp "$TMP/p.keep" "$RD/chains/paths.tsv"; fail "chains/paths.tsv is not the computed backward search (K=$(kv CHAIN_K)); run derive"; }
  echo "chain graph: nodes=$(body "$RD/$f" | wc -l) paths=$(body "$RD/chains/paths.tsv" | wc -l) K=$(kv CHAIN_K)"
  hdr chains/paths-dispo.tsv $'path_id\tdisposition'; enum chains/paths-dispo.tsv disposition 'RUN|BROKEN:[^:]+>[^:]+:.{8,}'
  gap "chain paths not dispositioned" <(col chains/paths-dispo.tsv path_id) <(body "$RD/chains/paths.tsv" | cut -f1)
  awk -F'\t' 'NR==FNR{if(FNR>1) n[$1]=";"$2";"; next} FNR>1 && $2 ~ /^BROKEN:/{split(substr($2,8),a,":"); split(a[1],l,">"); if(index(n[$1], ";"l[1]";"l[2]";")==0) print $1" "a[1]}' \
    <(clean "$RD/chains/paths.tsv") <(clean "$RD/chains/paths-dispo.tsv") | head -3 > "$TMP/bl"; [ -s "$TMP/bl" ] && fail "BROKEN link is not a step of that path: $(tr '\n' ';' < "$TMP/bl")"
  clean "$RD/chains/paths-dispo.tsv" | awk -F'\t' 'NR>1 && $2=="RUN"{print $1}' > "$TMP/pr"; gap "paths marked RUN with no PATH dispatch row (row_id = path_id)" <(in_dispatch PATH) "$TMP/pr"
  hdr escalation.tsv $'run_id\tseams\tterminal_flow\tworst'; enum escalation.tsv worst 'DRAIN|MINT|FREEZE|HALT|DOS|DUST|NONE'
  gap "VIOLATED runs with no seam escalation" <(col escalation.tsv run_id) <(awk -F'\t' 'NR>1 && $2=="VIOLATED"{print $1}' "$RD/runs/VERDICTS.tsv")
  gap "escalation seam unknown" <(col $M/seams.tsv seam_id) <(col escalation.tsv seams | splitl)
  # seam escalation: every non-trivial seam traced from its receiving line to where value lands; candidates whose damage grows across it get their own SEAM run
  derive_seam_cands > "$TMP/scand"; cmp -s "$TMP/scand" "$RD/seam-cands.tsv" || fail "seam-cands.tsv is not the computed seam candidate set (run derive)"
  if need seam-escalation.tsv && hdr seam-escalation.tsv $'seam_id\ttrace\tterminal_flow\tworst\tescalated'; then enum seam-escalation.tsv worst 'DRAIN|MINT|FREEZE|HALT|DOS|DUST|NONE'
    gap "SEAM ESCALATION: non-trivial seams (value, attacker input or runtime crossing) with no escalation row" <(col seam-escalation.tsv seam_id) <(body "$TMP/scand" | cut -f1)
    gap "seam escalation terminal_flow unknown" <(col $M/flows.tsv flow_id) <(col seam-escalation.tsv terminal_flow)
    clean "$RD/seam-escalation.tsv" | tail -n +2 | while IFS=$'\t' read -r sid tr tf wo es; do local st; st="$(clean "$RD/$M/seams.tsv" | awk -F'\t' -v s="$sid" '$1==s{print $5}')"
      printf '%s\n' "$tr" | splitl > "$TMP/tr"; [ "$(head -1 "$TMP/tr")" = "$st" ] || echo "$sid trace must start at the seam's receiving line $st"
      clean "$RD/$M/flows.tsv" | awk -F'\t' -v f="$tf" '$1==f{print $3}' | splitl | gq -x -F "$(tail -1 "$TMP/tr")" || echo "$sid trace must end at a sink of $tf"
      while IFS= read -r x; do { cite_line "$x" >/dev/null && ! is_comment "$x"; } || echo "$sid trace line $x is not code"; done < "$TMP/tr"
      awk -F'\t' -v s="$sid" '$1==s{print $2}' "$TMP/scand" | splitl > "$TMP/sck"; printf '%s\n' "$es" | splitl > "$TMP/esc"
      [ "$wo" = NONE ] || [ -s "$TMP/esc" ] || echo "$sid worst $wo: name the escalated candidates (each gets a SEAM run)"
      while IFS= read -r x; do grep -qx -F "$x" "$TMP/sck" || echo "$sid escalated $x is not a candidate of this seam"
        in_dispatch SEAM | gq -x -F "$sid:$x" || echo "$sid escalated $x has no SEAM dispatch row (row_id $sid:$x)"; done < "$TMP/esc"; done > "$TMP/se"
    [ -s "$TMP/se" ] && fail "seam escalation: $(head -4 "$TMP/se" | tr '\n' ';')"; fi; :; }

g_C11(){ need ledger.tsv || return; runs_gate
  local f=ledger.tsv; hdr $f $'id\tsrc\ttitle\tsite\tfix_site\tflow_id\trun_ref\tstatus\twhy\tnext_run\tkill_guard\tkill_run\tprior_ref\tprovenance\tmerged_into' || return
  uniq_col $f id; enum $f status 'HOLDS|VIOLATED|UNDECIDED|KILLED|NO_DAMAGE|MERGED'
  gap "dispatch rows with no ledger row" <(col $f src) <(dispatch_all | cut -f1)
  gap "VIOLATED runs dropped from the ledger" <(col $f run_ref) <(awk -F'\t' 'NR>1 && $2=="VIOLATED"{print $1}' "$RD/runs/VERDICTS.tsv")
  cites "ledger site" < <({ col $f site; col $f fix_site; })
  clean "$RD/prior-art.tsv" | awk -F'\t' 'NR>1 && $4!="-"{print $4"\t"$1}' | while IFS=$'\t' read -r s p; do echo "$(func_of "$C" "${s%:*}" "${s##*:}")"; done | sort -u > "$TMP/pfn"
  clean "$RD/$f" | tail -n +2 | while IFS=$'\t' read -r id src ti st fs fl rr ss why nr kg kr pr pv mi; do
    v="$(V "$rr")"
    case "$ss" in HOLDS|VIOLATED) [ "$v" = "$ss" ] || echo "$id status $ss but run $rr verdict is ${v:-none}";;
      UNDECIDED) [[ "$why" =~ ^(NO_HARNESS|NEEDS_DEVNET|NEEDS_LIVE_STATE|NEEDS_L1_BROADCAST|ORACLE_NOT_WRITTEN|COULD_NOT_EXPRESS|COULD_NOT_RUN)$ ]] && [ -n "$nr" ] && [ "$nr" != - ] || echo "$id UNDECIDED needs why enum + next_run (the run that would decide it)";;
      KILLED) { cite_line "$kg" >/dev/null && ! is_comment "$kg"; } || echo "$id KILLED needs kill_guard code line"; [ "$(V "$kr")" = HOLDS ] || echo "$id KILLED: guard never attacked by a run (kill_run not HOLDS)";;
      NO_DAMAGE) [ "$v" = VIOLATED ] && awk -F'\t' -v r="$rr" '$1==r && $4=="NONE"{f=1} END{exit !f}' <(clean "$RD/escalation.tsv") || echo "$id NO_DAMAGE needs a VIOLATED run escalated to worst=NONE";;
      MERGED) awk -F'\t' -v m="$mi" -v fs="$fs" 'NR>1 && $1==m && $5==fs{f=1} END{exit !f}' <(clean "$RD/$f") || echo "$id MERGED into a row with a different fix_site";; esac
    [ "$v" = UNSEARCHED ] && [ "$ss" != UNDECIDED ] && [ "$ss" != MERGED ] && echo "$id run $rr is UNSEARCHED: status must be UNDECIDED"
    [ "$pv" = - ] || G cat-file -e "$pv^{commit}" 2>/dev/null || echo "$id provenance $pv does not exist (fabricated?)"
    grep -qxF "$(func_of "$C" "${st%:*}" "${st##*:}")" "$TMP/pfn" && { [ "$pr" != - ] && [ -n "$pr" ] || echo "$id same function as a prior finding: prior_ref required"; }
  done > "$TMP/lg"; grep -q . "$TMP/lg" && fail "ledger: $(head -5 "$TMP/lg" | tr '\n' ';')"
  clean "$RD/$f" | awk -F'\t' 'NR>1 && $8!="MERGED"{print $5}' | sort | uniq -d | head -3 > "$TMP/dup"; [ -s "$TMP/dup" ] && fail "two live rows share a fix_site (merge them): $(tr '\n' ' ' < "$TMP/dup")"
  # orphan PoCs: every test written for this run belongs to a run record, and every run record to a dispatch row
  { for t in "$RD"/tests/*; do [ -f "$t" ] || continue; grep -q -x -F -- "test_file=tests/$(basename "$t")" "$RD"/runs/*.run 2>/dev/null || echo "tests/$(basename "$t")"; done
    dispatch_all | cut -f4 | sort -u > "$TMP/dr"; for r in "$RD"/runs/*.run; do [ -e "$r" ] || continue; grep -qx -F "$(basename "$r" .run)" "$TMP/dr" || echo "runs/$(basename "$r")"; done; } > "$TMP/orph"
  [ -s "$TMP/orph" ] && fail "ORPHAN PoC: tests or runs no dispatch row owns (dispatch them or move them out of the run): $(head -4 "$TMP/orph" | tr '\n' ' ')"; :; }

PK='id entry_site call_chain cited_lines repro_run attacker victim value_read before after commit mainnet_commit live_diff guard_site platform_lines'
g_C12(){ need ledger.tsv || return; do_verdicts
  clean "$RD/ledger.tsv" | awk -F'\t' 'NR>1 && $8=="VIOLATED"{print $1"\t"$7"\t"$4}' > "$TMP/viol"
  while IFS=$'\t' read -r id rr st; do local d="adj/$id"; need "$d/packet.tsv" "$d/verdict.tsv" || continue
    p(){ awk -F'\t' -v k="$1" '$1==k{print $2}' <(clean "$RD/$d/packet.tsv"); }; q(){ awk -F'\t' -v k="$1" '$1==k{print $2}' <(clean "$RD/$d/verdict.tsv"); }
    local bad; bad="$(clean "$RD/$d/packet.tsv" | cut -f1 | grep -v -x -F -f <(tr ' ' '\n' <<< "key $PK") | tr '\n' ' ')"
    [ -z "$bad" ] || fail "$id packet carries non-allowlisted fields (verdict in disguise?): $bad"
    local k; for k in $PK; do [ -n "$(p $k)" ] || fail "$id packet missing $k"; done
    [ "$(p repro_run)" = "$rr" ] || fail "$id repro_run != ledger run_ref"
    p call_chain | splitl > "$TMP/cc"; cites "$id REACHED call_chain" < "$TMP/cc"
    body "$RD/sets/ENTRY.tsv" | cut -f1 | gq -xF "$(head -1 "$TMP/cc")" || fail "$id REACHED: call_chain must start at an ENTRY point"
    [ "$(tail -1 "$TMP/cc")" = "$st" ] || fail "$id REACHED: call_chain must end at the ledger site"
    { cat "$TMP/cc"; p cited_lines | splitl; } | while IFS= read -r x; do is_comment "$x" && echo "$x"; done > "$TMP/cm"; [ -s "$TMP/cm" ] && fail "$id CODE-NOT-COMMENT: cites comment lines: $(head -2 "$TMP/cm" | tr '\n' ' ')"
    [ "$(outcome "$RD/runs/$rr.twin.log" "$(rk "$rr" test_name)")" = PASS ] && [ -n "$(loghead "$RD/runs/$rr.twin.log" V2-DIRTY | tr -d ' ')" ] || fail "$id GUARD-TESTED: twin run (guard restored) must exist and PASS"
    [[ "$(p before)" =~ ^-?[0-9]+$ ]] && [[ "$(p after)" =~ ^-?[0-9]+$ ]] && [ "$(p before)" != "$(p after)" ] || fail "$id VALUE-DELTA: before/after must be different integers"
    [ "$(p attacker)" != "$(p victim)" ] || fail "$id attacker == victim (self-harm is not a finding)"
    local tf; tf="$(apath "$(rk "$rr" test_file)")"; has_tok "$(p attacker)" "$tf" && has_tok "$(p victim)" "$tf" || fail "$id attacker/victim accounts not in the repro test"
    [ "$(p commit)" = "$C" ] || fail "$id packet commit != TARGET_COMMIT"; [ "$(p mainnet_commit)" = "$(kv MAINNET_COMMIT)" ] || fail "$id mainnet_commit != RUN.env"
    local mc lw="NOT_TOUCHES"; mc="$(kv MAINNET_COMMIT)"; if [[ "$mc" =~ ^NONE ]]; then lw=SOURCE_ONLY; elif [ -n "$(G diff --name-only "$C" "$mc" -- $(sed 's/:[0-9]*$//' "$TMP/cc" | sort -u) 2>/dev/null)" ]; then lw=TOUCHES; fi
    [ "$(p live_diff)" = "$lw" ] || fail "$id live_diff must be $lw (computed)"
    [[ "$(q damage)" =~ ^(DRAIN|MINT|FREEZE|HALT|DOS|DUST|NONE)$ ]] || fail "$id damage enum"
    [[ "$(q severity)" =~ ^(CRITICAL|HIGH|MEDIUM|LOW|INFO)(-UNPROVEN)?$ ]] || fail "$id severity enum"
    [[ "$(q likelihood)" =~ ^(OPEN|RACE|ROLE_GATED:.+|NEEDS_STATE:.+)$ ]] || fail "$id likelihood enum"
    q worst_ladder | splitl | gq -x "$(q damage)" || fail "$id worst_ladder must list the tiers tried, incl. the chosen damage"
    [[ "$(q adversary)" =~ ^(SURVIVES|BROKEN:.{8,})$ ]] || fail "$id adversary must be SURVIVES|BROKEN:<reason> (NOT_RUN = not finished)"
    [[ "$(q adversary)" =~ ^BROKEN ]] && fail "$id adversary BROKE it: back to UNDECIDED or new repro"
    [ "$(kv COUNCIL_AGENTS)" = NO ] && [ "$(q adversary_mode)" != SOLO ] && fail "$id adversary_mode must be SOLO when no agents"
    [[ "$(q reach_history)" =~ ^(OCCURRED|FORCEABLE|NEVER): ]] && [ -s "$(apath "$(q reach_history | cut -d: -f2-)")" ] || fail "$id reach_history needs OCCURRED|FORCEABLE|NEVER:<evidence file>"
    [[ "$(q severity)" =~ ^(CRITICAL|HIGH) ]] || [[ "$(q argue_high)" =~ ^.{20,}$ ]] || fail "$id ARGUE-HIGH: below HIGH needs argue_high (the case for HIGH and what rebuts it, 20+ chars)"
    # platform behavior claims cite the platform's own source (/abs/repo@sha:file:line), or -
    if [ "$(p platform_lines)" != - ]; then p platform_lines | splitl | while IFS= read -r x; do [[ "$x" =~ ^(/[^@]+)@([0-9a-f]{7,40}):(.+):([0-9]+)$ ]] && [ -n "$(git -C "${BASH_REMATCH[1]}" show "${BASH_REMATCH[2]}:${BASH_REMATCH[3]}" 2>/dev/null | sed -n "${BASH_REMATCH[4]}p" | tr -d '[:space:]')" ] || echo "$x"; done > "$TMP/pl"
      [ -s "$TMP/pl" ] && fail "$id platform_lines do not resolve (/abs/repo@sha:file:line): $(head -2 "$TMP/pl" | tr '\n' ' ')"; fi
    # full-file caveat read: comments in the chain's files that may explain or limit the finding
    sed 's/:[0-9]*$//' "$TMP/cc" | sort -u | while IFS= read -r cf; do b="$(blob "$cf" "$C")"; [ -n "$b" ] && grep -n -i -E 'TODO|FIXME|XXX|HACK|intentional|by design|known issue|unsafe|not safe|assum' "$b" | sed "s|^|$cf:|"; done > "$RD/$d/caveats.txt"
    [ -s "$RD/$d/caveats.txt" ] && { [[ "$(q caveats)" =~ ^.{8,}$ ]] || fail "$id caveats: the chain's files carry $(wc -l < "$RD/$d/caveats.txt") caveat lines (adj/$id/caveats.txt): read them, say in caveats what they change"; }
    # sibling sweep: one search whose regex flags this site, every hit triaged
    if need "$d/siblings.txt" "$d/siblings.tsv" && hdr "$d/siblings.tsv" $'hit\tdisposition'; then
      awk '/^V2-SEARCH-COMMIT /{c=$2; k=0; inh=0} /^V2-SEARCH-HITS /{inh=1; next} inh{H[++k]=$0} END{print "C\t"c; for(i=1;i<=k;i++) print H[i]}' "$RD/$d/siblings.txt" > "$TMP/sb"
      [ "$(head -1 "$TMP/sb" | cut -f2)" = "$C" ] || fail "$id siblings.txt was not written by 'v2gate.sh search adj/$id/siblings <regex>' at TARGET_COMMIT"
      tail -n +2 "$TMP/sb" | cut -d: -f1,2 | sort -u > "$TMP/sbh"; grep -qx -F "$st" "$TMP/sbh" || fail "$id SWEEP-OR-FAIL: the sibling regex does not flag the finding's own site $st (it would miss the bug itself)"
      enum "$d/siblings.tsv" disposition 'SELF|LEDGER:.+|NOT_SAME:.{8,}|SAFE:.{8,}|BY_DESIGN:.{8,}|TEST_ONLY:.{4,}'; gap "$id sibling hits not triaged" <(col "$d/siblings.tsv" hit) "$TMP/sbh"
      { grep -q -E '^# CONSTRUCT: .{8,}' "$RD/$d/siblings.tsv" && grep -q -E '^# QUESTION: .{8,}' "$RD/$d/siblings.tsv"; } || fail "$id siblings.tsv needs '# CONSTRUCT: <the root-cause construct>' and '# QUESTION: <what every site must answer>' lines"
      clean "$RD/$d/siblings.tsv" | awk -F'\t' -v s="$st" 'NR>1 && $1==s && $2!="SELF"{f=1} END{exit !f}' && fail "$id CALIBRATION: the sweep does not mark the finding's own site $st SELF (the construct or question is wrong)"
      clean "$RD/$d/siblings.tsv" | awk -F'\t' 'NR>1 && $2 ~ /^LEDGER:/{print substr($2,8)}' > "$TMP/sbl"; gap "$id sibling LEDGER ids unknown" <(col ledger.tsv id) "$TMP/sbl"; fi
    if [ "$MODE" = EXTERNAL ]; then local us; us="$(q usage)"; { [[ "$us" =~ ^live/[A-Za-z0-9_.-]+\.tsv$ ]] && lv_check "$us" >/dev/null && [ "$(tail -n +3 "$RD/$us" | grep -c .)" -gt 0 ]; } || fail "$id EXTERNAL: usage must be a live pull (live/<name>.tsv) showing the flow is really used on-chain"; fi
  done < "$TMP/viol"
  local bf; bf="$(kv BUG_FILE)"; if [ "$bf" != NONE ]; then need adj/CALIBRATION.tsv && {
    grep -E '^\| *[0-9]+[a-z]? *\|' "$bf" | grep -i -w proven | grep -v -i -E 'unproven|not proven' | awk -F'|' '{gsub(/ /,"",$2); print $2}' |
      while IFS= read -r r; do printf '%s\t%s\n' "$(printf %s "$(kv RUN_ID)$r" | sha256sum | cut -c1-12)" "$r"; done | sort | head -3 | cut -f2 > "$TMP/cal"
    gap "CALIBRATION rows picked by the gate missing" <(col adj/CALIBRATION.tsv bug_row) "$TMP/cal"
    clean "$RD/adj/CALIBRATION.tsv" | awk -F'\t' 'NR>1 && $2!="SURVIVES"{print $1}' | gq . && fail "adjudication KILLED a known-real bug: gate is miscalibrated, stop"; }; fi; :; }

g_C13(){ need ledger.tsv || return; do_verdicts
  clean "$RD/ledger.tsv" | awk -F'\t' 'NR>1 && $8!~/^(HOLDS|VIOLATED|UNDECIDED|KILLED|NO_DAMAGE|MERGED)$/{print $1}' | gq . && fail "ledger rows without a final status"
  local bf; bf="$(kv BUG_FILE)"; if [ "$MODE" = INTERNAL ] && [ "$bf" != NONE ]; then
    clean "$RD/ledger.tsv" | awk -F'\t' 'NR>1 && ($8=="VIOLATED"||$8=="UNDECIDED"){print $1}' | while IFS= read -r i; do has_tok "$(kv RUN_ID)/$i" "$bf" || echo "$i"; done > "$TMP/nb"
    [ -s "$TMP/nb" ] && fail "VIOLATED/UNDECIDED rows not in BUG_FILE as $(kv RUN_ID)/<id>: $(head -4 "$TMP/nb" | tr '\n' ' ')"; fi
  # feedback: every VIOLATED row becomes a canary; its origin is recorded so the method learns which part found it
  if need feedback.tsv && hdr feedback.tsv $'id\torigin\tshape\tsweep'; then enum feedback.tsv shape 'NEW|KNOWN'
    clean "$RD/ledger.tsv" | awk -F'\t' 'NR>1 && $8=="VIOLATED"{print $1}' > "$TMP/vi"; gap "VIOLATED rows with no feedback row" <(col feedback.tsv id) "$TMP/vi"
    clean "$RD/feedback.tsv" | tail -n +2 | while IFS=$'\t' read -r id og sh sw; do local src st k; src="$(clean "$RD/ledger.tsv" | awk -F'\t' -v i="$id" '$1==i{print $2}')"; st="$(clean "$RD/ledger.tsv" | awk -F'\t' -v i="$id" '$1==i{print $4}')"
      k="$(dispatch_all | awk -F'\t' -v r="$src" '$1==r{print $2; exit}')"; [ "$og" = "$k" ] || echo "$id origin must be $k (the dispatch kind of $src)"
      case "$sh" in KNOWN) grep -qx -F "$st" "$RD/sweeps/$sw.hits" 2>/dev/null || echo "$id KNOWN: sweep $sw does not flag $st";;
        NEW) [[ "$sw" =~ ^PROPOSED:(.+)$ ]] && G grep -n -I -E -e "${BASH_REMATCH[1]}" "$C" -- "${st%:*}" 2>/dev/null | sed "s|^$C:||" | cut -d: -f1,2 | gq -x -F "$st" || echo "$id NEW: sweep must be PROPOSED:<regex> that flags $st (the bug is its own canary)";; esac; done > "$TMP/fb"
    [ -s "$TMP/fb" ] && fail "feedback: $(head -3 "$TMP/fb" | tr '\n' ';')"; fi
  do_report; [ -s "$RD/coverage.md" ] || fail "coverage.md not written"; :; }

do_report(){ do_verdicts; local o="$RD/coverage.md"
  local nv nu; nv="$(body "$RD/ledger.tsv" | awk -F'\t' '$8=="VIOLATED"' | wc -l)"; nu="$(body "$RD/ledger.tsv" | awk -F'\t' '$8=="UNDECIDED"' | wc -l)"
  { if [ "$nv$nu" = 00 ]; then echo "STATUS: CLEAN CANDIDATE (owner checkpoint required before anyone says clean)"; else echo "STATUS: NOT CLEAN: VIOLATED=$nv UNDECIDED=$nu"; fi
    echo "# Coverage (written by v2gate.sh report; never hand-edited)"; echo "run=$(kv RUN_ID) target=${C:0:12} mode=$MODE council_agents=$(kv COUNCIL_AGENTS) commit_walk=$(kv COMMIT_WALK) mainnet=$(kv MAINNET_COMMIT | cut -c1-12) saturation=$(kv SATURATION) upstream=$(kv UPSTREAM_COMMIT | cut -c1-12)"
    [ "$(kv COUNCIL_AGENTS)" = NO ] && echo "DECORRELATION: none. Council seats and adversary ran SOLO in one context."
    echo; echo "## Escapes used (owner-approved lines)"; [ -s "$RD/escapes.tsv" ] && body "$RD/escapes.tsv" | sed 's/^/- /' || echo "- none"
    echo; echo "## Grid cells by verdict (flow/column -> run)"; clean "$RD/dispatch.tsv" | awk -F'\t' '$2=="CELL"{print $1"\t"$4}' | while IFS=$'\t' read -r c r; do printf '%s\t%s\n' "$(cut -d/ -f2 <<< "$c")" "$(V "$r")"; done | sort | uniq -c | awk '{print "- "$2" "$3": "$1}'
    echo; echo "## Run verdicts"; awk -F'\t' 'NR>1{print $2}' "$RD/runs/VERDICTS.tsv" | sort | uniq -c | awk '{print "- "$2": "$1}'
    echo; echo "## VIOLATED by worst damage (seam escalation)"; clean "$RD/escalation.tsv" | awk -F'\t' 'NR>1{r["DRAIN"]=1;r["MINT"]=2;r["FREEZE"]=3;r["HALT"]=4;r["DOS"]=5;r["DUST"]=6;r["NONE"]=7; print r[$4]"\t"$4"\t"$1"\t"$2}' | sort -n | cut -f2- | sed 's/^/- /'
    echo; echo "## VIOLATED / UNDECIDED by origin (dispatch kind that produced the row)"; clean "$RD/ledger.tsv" | awk -F'\t' 'NR>1 && ($8=="VIOLATED"||$8=="UNDECIDED"){print $8"\t"$2}' | while IFS=$'\t' read -r stt src; do printf '%s %s\n' "$stt" "$(dispatch_all | awk -F'\t' -v r="$src" '$1==r{print $2; exit}')"; done | sort | uniq -c | awk '{print "- "$2" "$3": "$1}'
    echo "- dup rate (VIOLATED rows in the same function as a prior finding): $(clean "$RD/ledger.tsv" | awk -F'\t' 'NR>1 && $8=="VIOLATED"{n++; if($13!="-" && $13!="") d++} END{printf "%d/%d", d, n}')"
    echo; echo "## Seam edges with no pair or triple (uncovered; score < 2 and no assumption)"; { body "$RD/combos.tsv"; body "$RD/combos-cut.tsv"; } 2>/dev/null | cut -f2 | splitl | sort -u > "$TMP/cov"; body "$RD/model/seams.tsv" | cut -f1 | grep -v -x -F -f "$TMP/cov" | sed 's/^/- /'
    echo; echo "## Relationship coverage (separate from source coverage: were the links between sites found, classified and attacked?)"
    pa_rows | cut -f1,3 > "$TMP/paf"; body "$RD/runs/VERDICTS.tsv" | cut -f1,2 > "$TMP/vv"
    echo "- component edges computed: $(body "$RD/$M/EDGES.tsv" 2>/dev/null | cut -f1,2 | sort -u | wc -l); seams: $(body "$RD/$M/seams.tsv" | wc -l); RELATION exclusions: $(clean "$RD/$M/exclusions.tsv" | awk -F'\t' '$1=="RELATION"' | wc -l)"
    echo "| seam | discovered | classified (assumption kinds) | temporal | attacked (runs: verdict) | past bug at its ends |"; echo "|---|---|---|---|---|---|"
    clean "$RD/$M/seams.tsv" | tail -n +2 | while IFS=$'\t' read -r sid fc tc sf st vc ai ck cr; do
      local kinds tmp att pb ends; kinds="$(clean "$RD/$M/assumptions.tsv" | awk -F'\t' -v s="$sid" 'NR>1 && $3==s{print $2}' | sort -u | paste -sd,)"
      tmp="$(clean "$RD/$M/assumptions.tsv" | awk -F'\t' -v s="$sid" 'NR>1 && $3==s && $2 ~ /^(ORDER|TIMING|SHARED_STATE|LIFECYCLE)$/{f=1} END{print f?"Y":"-"}')"; [ "$tmp" = - ] && clean "$RD/$M/exclusions.tsv" | awk -F'\t' -v k="$sid:TEMPORAL" '$1=="ASSUMPTION" && $2==k{f=1} END{exit !f}' && tmp=NA
      att="$({ body "$RD/combos.tsv" 2>/dev/null | awk -F'\t' -v s="$sid" '{n=split($2,a,";"); for(i=1;i<=n;i++) if(a[i]==s) print $1}'; dispatch_all | awk -F'\t' -v s="$sid" 'index($1,s":")==1{print $1}'; } | while IFS= read -r r; do dispatch_all | awk -F'\t' -v r="$r" '$1==r{print $4}'; done | sort -u | while IFS= read -r r; do printf '%s:%s\n' "$r" "$(awk -F'\t' -v r="$r" '$1==r{print $2}' "$TMP/vv")"; done | paste -sd' ')"
      ends="$(printf '%s\n%s\n' "$sf" "$st" | fnl)"; pb="$(awk -F'\t' 'NR==FNR{e[$0]=1; next} e[$2]{print $1}' <(echo "$ends") "$TMP/paf" | sort -u | paste -sd,)"
      echo "| $sid $fc>$tc$([ "$cr" = Y ] && echo ' (cross-runtime)') | Y | ${kinds:--} | $tmp | ${att:--} | ${pb:--} |"; done
    echo; echo "## Seam escalation (every non-trivial seam: worst landing, escalated candidates)"; body "$RD/seam-escalation.tsv" 2>/dev/null | awk -F'\t' '{print "- "$1" -> "$3" "$4" escalated: "$5}'
    echo; echo "## Atomic units"; body "$RD/units.tsv" 2>/dev/null | awk -F'\t' '{print "- "$1" ("$2") run "$3}'
    echo; echo "## Methods that must run here (reference/method-run-required.tsv)"; run_required | while IFS= read -r ch; do echo "- $ch: $(clean "$RD/backstop.tsv" | awk -F'\t' -v c="$ch" '$1==c{print $2}')"; done
    echo; echo "## External mechanisms routed to $(kv TARGET_CLASS) (reference/mechanisms; VERIFIED = catalog children, CREDIBLE = Stage-2 prompts, UNVERIFIED = intel only)"
    for t in VERIFIED CREDIBLE UNVERIFIED; do echo "- $t: $(mechs "$(kv TARGET_CLASS)" $t | wc -l)"; done; echo "- catalog pin: $(cat "$RD/catalog.sha256" 2>/dev/null | cut -c1-16)"
    echo; echo "## Prior art by source, and the loci searched"; body "$RD/prior-art.tsv" | cut -f2 | sort | uniq -c | awk '{print "- "$2": "$1}'; body "$RD/prior-art-search.tsv" 2>/dev/null | awk -F'\t' '{print "- searched "$1": "$3" hits ("$2")"}'
    echo; echo "## UNDECIDED / UNSEARCHED (the hunt list; each names the run that would decide it)"; clean "$RD/ledger.tsv" | awk -F'\t' 'NR>1 && $8=="UNDECIDED"{print "- "$1" ["$9"] "$3" -> "$10}'
    echo; echo "## Known-bug recall (blind ruler: past-bug rows whose function each stage reached; OPEN/ACK rows are blind, FIXED rows are seeded from the fix log)"
    model_sites | fnl > "$TMP/r0"; clean "$RD/council/s1-rows.tsv" | awk -F'\t' 'NR>1{print $6";"$10}' | splitl | fnl > "$TMP/r1"
    { cat "$TMP/r1"; clean "$RD/council/s2-rows.tsv" | awk -F'\t' 'NR>1{print $5}' | splitl | fnl; } | sort -u > "$TMP/r2"
    clean "$RD/ledger.tsv" | awk -F'\t' 'NR>1 && ($8=="HOLDS"||$8=="VIOLATED"){print $4";"$5}' | splitl | fnl > "$TMP/r3"
    for x in "model (forced at C02):r0" "stage 1 plans:r1" "stage 1+2 plans:r2" "decided by a run:r3"; do echo "- ${x%%:*}: OPEN/ACK $(recall "$TMP/${x##*:}" 'OPEN|ACK'), FIXED $(recall "$TMP/${x##*:}" FIXED)"; done
    [ -s "$RD/model/mined-results.tsv" ] && { echo; echo "## Live-mined properties (NO_READ_API rows need a node DB read: owner OK)"; body "$RD/model/mined-results.tsv" | awk -F'\t' '{print "- "$1" "$2" rows="$3" "$4": "$5}'; }
    if [ -s "$RD/props/invariants.tsv" ]; then echo; echo "## Critical invariants (C02P)"
      echo "- invariants: MAIN $(body "$RD/props/invariants.tsv" | awk -F'\t' '$2=="MAIN"' | wc -l), SUB $(body "$RD/props/invariants.tsv" | awk -F'\t' '$2=="SUB"' | wc -l); rules $(body "$RD/props/rules.tsv" | wc -l); code units $(body "$RD/props/code.tsv" | wc -l)"
      echo "- break rows by source: $(body "$RD/props/breaks.tsv" | cut -f3 | sort | uniq -c | awk '{printf "%s=%s ", $2, $1}'); INSTANCE $(body "$RD/props/breaks.tsv" | awk -F'\t' '$6 ~ /^INSTANCE:/' | wc -l), NONE_FOUND $(body "$RD/props/breaks.tsv" | awk -F'\t' '$6 ~ /^NONE_FOUND:/' | wc -l)"
      echo "- proof steps $(body "$RD/props/proofs.tsv" | wc -l), GAP $(body "$RD/props/proofs.tsv" | awk -F'\t' '$6=="GAP"' | wc -l); rounds $(body "$RD/props/rounds.tsv" | wc -l)"
      echo "- gaps (C02P and C08 blindspot) by run verdict:"; { body "$RD/props/gaps.tsv"; body "$RD/council/blindspot-gaps.tsv" 2>/dev/null; } | cut -f1 | while IFS= read -r g; do r="$(dispatch_all | awk -F'\t' -v g="$g" '$1==g{print $4}')"; v="$(V "$r")"; echo "${v:-NO_RUN}"; done | sort | uniq -c | awk '{print "  - "$2": "$1}'; fi
    echo; echo "## Excluded keys by reason (owner: read these)"; body "$RD/model/exclusions.tsv" | awk -F'\t' '{print $1" "$3}' | sort | uniq -c | awk '{print "- "$2" "$3": "$1}'
    echo; echo "## Static hits triaged NOT_VALUE_PATH: $(body "$RD/static-triage.tsv" | grep -c 'NOT_VALUE_PATH')"; echo "## Sweep hits NOT_VALUE_PATH: $(body "$RD/sweeps-triage.tsv" 2>/dev/null | grep -c 'NOT_VALUE_PATH')"
    echo; echo "## Tests written for this run vs pre-existing"; for f in "$RD"/runs/*.run; do [ -e "$f" ] || continue; case "$(rk "$(basename "$f" .run)" test_file)" in /*) echo pre-existing;; "") echo none;; *) echo new;; esac; done | sort | uniq -c | awk '{print "- "$2": "$1}'
    echo; echo "## Source files no flow, run, or exclusion touches (unsearched regions)"
    { body "$RD/model/flows.tsv" | cut -f2,3,6 | tr '\t;' '\n\n'; for f in "$RD"/runs/*.run; do rk "$(basename "$f" .run)" calls; done; } | sed 's/:.*//' | grep '\.' | sort -u > "$TMP/touched"
    grep -v -E '_test\.go$' "$RD/sets/files.txt" | grep -E '\.(go|sol|rs)$' | grep -v -x -F -f "$TMP/touched" | sed 's/^/- /' | head -60
    echo; echo "## Gate log (last result per card)"; [ -s "$RD/gate-log.tsv" ] && awk -F'\t' '{l[$2]=$0} END{for(k in l) print "- "l[k]}' "$RD/gate-log.tsv" | sort
  } > "$o"; (cd "$RD" && find . -type f ! -name COMPLETION.sha256 ! -path './locks/*' ! -name gate-log.tsv | sort | xargs -r -d '\n' sha256sum) > "$RD/COMPLETION.sha256"; echo "wrote $o"; }

# ======================= dispatch on command =======================
do_ctx(){ local n="${1:-}"; [[ "$n" =~ ^[0-9]+$ ]] || { echo "usage: v2gate.sh <rundir> ctx <lines> <file:line>... | -"; exit 2; }; shift
  { if [ "$#" -eq 0 ] || [ "$1" = - ]; then cat; else printf '%s\n' "$@"; fi; } | awk 'match($0,/[^ \t:]+:[0-9]+/){print substr($0,RSTART,RLENGTH)}' | while IFS= read -r s; do
    local f="${s%:*}" l="${s##*:}"; echo "=== $s @${C:0:12}"
    G show "$C:$f" 2>/dev/null | awk -v a=$((l-n)) -v b=$((l+n)) -v m="$l" 'NR>=a && NR<=b{printf "%s%d\t%s\n",(NR==m?">":" "),NR,$0}' || echo "(not in TARGET_COMMIT)"; done; }
# ---------- fix check (after C13): the audit's own tests decide whether a fix commit closes each finding ----------
do_fixcheck(){ local F out src id v l was now why ex fx n c lane rel setup u
  # sealed = C13 passed and every card lock and the completion hash still verify (nothing in the run changed since it was gated)
  [ "$(awk -F'\t' '$2=="C13"{s=$3} END{print s}' "$RD/gate-log.tsv" 2>/dev/null)" = PASS ] && (cd "$RD" && sha256sum --quiet -c COMPLETION.sha256 >/dev/null 2>&1) || { echo "FAIL fixcheck: run not sealed (C13 must pass and COMPLETION.sha256 must verify)"; exit 1; }
  for c in $CARDS; do [ "$c" = C02P ] && ! grep -q '^## Critical invariants (C02P)' "$RD/coverage.md" 2>/dev/null && { echo "note: run sealed before C02P existed"; continue; }; [ -s "$RD/locks/$c.sha256" ] && { grep -q '^EMPTY ' "$RD/locks/$c.sha256" || (cd "$RD" && sha256sum --quiet -c "locks/$c.sha256" >/dev/null 2>&1); } || { echo "FAIL fixcheck: run not sealed ($c lock missing or no longer verifies)"; exit 1; }; done
  F="$(git -C "$REPO" rev-parse --verify -q "${1:?fix commit}^{commit}")" || { echo "FAIL fixcheck: $1 is not a commit in $REPO (fetch it first)"; exit 1; }
  [ "$F" != "$C" ] && git -C "$REPO" merge-base --is-ancestor "$C" "$F" || { echo "FAIL fixcheck: $F must be a later commit that has TARGET_COMMIT ${C:0:12} as ancestor"; exit 1; }
  out="$RD/fixcheck/${F:0:12}"; src="$out/src"; rm -rf "$out"; mkdir -p "$out/logs"
  git clone -q --shared --no-checkout "$REPO" "$src" && git -C "$src" checkout -q "$F" || { echo "FAIL fixcheck: cannot check out $F"; exit 1; }
  setup="${FIXCHECK_SETUP:-$(kv FIXCHECK_SETUP)}"; if [ -n "$setup" ]; then (cd "$src" && bash -c "$setup") > "$out/logs/SETUP.log" 2>&1 || { echo "FAIL fixcheck: FIXCHECK_SETUP failed, see $out/logs/SETUP.log"; exit 1; }; fi
  printf 'run_id\tledger_ids\twas\tnow\treason\n' > "$out/FIXES.tsv"
  awk -F'\t' 'NR>1 && ($2=="VIOLATED"||$2=="HOLDS"){print $1"\t"$2}' "$RD/runs/VERDICTS.tsv" | while IFS=$'\t' read -r id was; do
    l="$(clean "$RD/ledger.tsv" | awk -F'\t' -v r="$id" 'NR>1 && $7==r{print $1}' | paste -sd';')"; l="${l:--}"; lane="$(rk "$id" lane)"
    [[ "$lane" =~ ^(TEST|FUZZ)$ ]] || { printf '%s\t%s\t%s\tUNCHECKED\tlane %s: re-run that step by hand at the fix commit\n' "$id" "$l" "$was" "$lane" >> "$out/FIXES.tsv"; continue; }
    v="$(rk "$id" workdir)"; [ -n "$v" ] && [ -d "$v" ] && rel="$(git -C "$v" rev-parse --show-prefix 2>/dev/null)" || { printf '%s\t%s\t%s\tUNCHECKED\tworkdir is not a git checkout\n' "$id" "$l" "$was" >> "$out/FIXES.tsv"; continue; }
    v="$src/$rel"; ( FX_WD="$v" FX_LOGDIR="$out/logs" do_run "$id" main >/dev/null 2>&1 ); now=UNCHECKED; why=""
    lg="$out/logs/$id.main.log"; o="$(outcome "$lg" "$(rk "$id" test_name)")"
    if [ "$(loghead "$lg" V2-COMMIT)" != "$F" ]; then why="log not at the fix commit"
    elif [ "$(loghead "$lg" V2-TEST-SHA)" != "$(loghead "$RD/runs/$id.main.log" V2-TEST-SHA)" ]; then why="test changed since the audit run"
    elif [ -n "$(loghead "$lg" V2-DIRTY | tr -d ' ')" ]; then why="fix checkout has modified source"
    elif [ "$was" = HOLDS ]; then case "$o" in PASS) now=KEPT; why="still passes";; FAIL) now=REGRESSED; why="a guard that held at the audit commit no longer holds";; *) why="no test result";; esac
    else case "$o" in
      FAIL) now=OPEN; why="the attack still works";;
      PASS) ( FX_WD="$v" FX_LOGDIR="$out/logs" do_run "$id" control >/dev/null 2>&1 )
        if [ "$(excursion "$lg")" -gt 0 ] 2>/dev/null; then :; else why="no excursion: the test no longer reaches the attack state"; fi
        if [ -z "$why" ] && [ "$(rk "$id" lane)" = FUZZ ]; then ex="$(lognum "$lg" V2-FUZZ-EXECS)"; fx="$(kv FUZZ_EXECS)"; [ -n "$ex" ] && [ "$ex" -ge "${fx:-1000000}" ] || why="fuzz too shallow at the fix commit"; fi
        [ -z "$why" ] && { [ "$(outcome "$out/logs/$id.control.log" "$(rk "$id" control_test)")" = PASS ] || why="the legit flow fails at the fix commit (a fix that breaks the feature is not a fix)"; }
        [ -z "$why" ] && { now=FIXED; why="attack test passes, legit control passes"; };;
      *) why="no test result (build failed? see the log; FIXCHECK_SETUP prepares a fresh checkout)";; esac; fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$l" "$was" "$now" "$why" >> "$out/FIXES.tsv"; done
  n="$(awk -F'\t' 'NR>1{c[$4]++} END{printf "FIXED=%d OPEN=%d REGRESSED=%d UNCHECKED=%d KEPT=%d", c["FIXED"], c["OPEN"], c["REGRESSED"], c["UNCHECKED"], c["KEPT"]}' "$out/FIXES.tsv")"
  { echo "FIX CHECK at $F: $n"
    echo; echo "Audit run $(kv RUN_ID) at TARGET_COMMIT $C (COMPLETION.sha256 $(sha256sum < "$RD/COMPLETION.sha256" | cut -c1-16))."
    echo "Each line below is the audit's own test, unchanged, re-run at $F. This verifies that commit only: any later commit is not verified until this check is run on it."
    u="$(awk -F'\t' 'NR>1 && $2=="UNDECIDED"' "$RD/runs/VERDICTS.tsv" | wc -l)"; echo "Not covered: $u UNDECIDED run(s); no test decided them at the audit, so they stay open."; [ -n "$setup" ] && echo "Checkout setup: $setup"
    echo; echo '| run | ledger | at audit | at fix | why |'; echo '|---|---|---|---|---|'
    awk -F'\t' 'NR>1{print "| "$1" | "$2" | "$3" | "$4" | "$5" |"}' "$out/FIXES.tsv"; } > "$out/FIX-REPORT.md"
  (cd "$out" && find FIXES.tsv FIX-REPORT.md logs -type f | sort | xargs -r -d '\n' sha256sum) > "$out/FIXCHECK.sha256"; rm -rf "$src"
  head -1 "$out/FIX-REPORT.md"; awk -F'\t' 'NR>1 && $4!="FIXED" && $4!="KEPT"{print "  "$4" "$1" ("$2"): "$5}' "$out/FIXES.tsv"
  grep -q -E 'OPEN=0 REGRESSED=0 UNCHECKED=0' "$out/FIX-REPORT.md"; }

case "$CMD" in
  fixcheck) do_fixcheck "$@"; exit;;
  ctx) do_ctx "$@"; exit;;
  live) do_live "$@"; exit;;
  prov) n="${1:?name}"; shift; do_live --prov "$n" 0 "$@"; exit;;
  read) do_read "$@"; exit;;
  compute) do_compute; exit;;
  static) do_static; exit;;
  run) do_run "${1:?run_id}" "${2:-main}"; exit;;
  derive) do_derive; exit;;
  hits) static_hits | sort -u; exit;;
  slice) do_slice "${1:?component}"; exit;;
  search) do_search "${1:?child_id}" "${2:?regex}"; exit;;
  view) do_view; exit;;
  verdicts) do_verdicts; cat "$RD/runs/VERDICTS.tsv"; exit;;
  report) do_report; exit;;
  status) [ -s "$RD/gate-log.tsv" ] && awk -F'\t' '{l[$2]=$0} END{for(k in l) print l[k]}' "$RD/gate-log.tsv" | sort -k2; ls "$RD/locks" 2>/dev/null; exit;;
  C0[0-9]|C02P|C1[0-3]) :;;
  *) echo "unknown command $CMD"; exit 2;;
esac
[ "$CMD" = C00 ] || [ -n "$C" ] || { echo "FAIL $CMD RUN.env missing TARGET_COMMIT"; exit 2; }
[[ "$CMD" =~ ^C0[0-1]$ ]] || for f in sets/files.txt sets/WRITE.tsv; do [ -s "$RD/$f" ] || fail "missing $f (run compute + C01 first)"; done
check_locks "$CMD"
[ "$CMD" = C00 ] || { [ "$(catalog_sha)" = "$(cat "$RD/catalog.sha256" 2>/dev/null)" ] || fail "CATALOG DRIFT: reference/ changed since C00 pinned it (a run audits against one catalog; restore it, or re-run from C00)"; }
"g_$CMD"
[ -s "$TMP/mgn" ] && echo "note: MODEL_GAP owner escape: $(sort -u "$TMP/mgn" | wc -l) model items exempt for $(paste -sd' ' "$TMP/mgk")"
if [ "$FAILS" -eq 0 ]; then write_lock "$CMD"; glog PASS; echo "PASS $CMD"; exit 0; else glog FAIL; echo "FAIL $CMD ($FAILS)"; exit 1; fi
