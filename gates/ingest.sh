#!/usr/bin/env bash
# Mechanism ingestion: external findings -> reusable mechanisms in reference/mechanisms/ (never raw entries).
#   ingest.sh pull api [pages]                 Solodit findings API, newest first, INGEST_PAGE_SIZE per page (default 100), until caught up or [pages] (default 1; stopping early = BACKLOG).
#                                              Key: SOLODIT_KEY_FILE (default ~/.config/lbf-audit/solodit.key, mode 600); never printed, never in argv.
#                                              INGEST_IMPACT (default HIGH; e.g. HIGH,MEDIUM), SOLODIT_SORT (default Recency), SOLODIT_API (base URL).
#   ingest.sh pull git <name> <url> [sha] [pathspec]   a git repo of audit reports at a pinned commit, split into one item per finding
#                                              (### headings under severity sections), filtered by INGEST_IMPACT;
#                                              later pulls take only report files added or changed since the last pulled commit.
# Dedup is automatic at pull time: same normalized text, or 5-word-shingle overlap >= 0.70 with an earlier item of another report
# (the same finding re-reported) = DUP_SOURCE of it. Two findings of one report are never merged here: that is triage (same mechanism).
#   ingest.sh pending | show <source_id> | check
# Raw finding text stays in INGEST_CACHE (default ~/.cache/lbf-audit/ingest), outside the repo: report licenses differ.
# The catalog keeps our own wording plus a link; check fails on any 12-word run copied from a LINK_ONLY source.
set -uo pipefail
V2="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; REF="${V2REF:-$V2/reference}"; MD="$REF/mechanisms"
CACHE="${INGEST_CACHE:-$HOME/.cache/lbf-audit/ingest}"; CMD="${1:-}"; shift || true
PH=$'source_id\torigin\turl\tfirm\ttitle\timpact\tcontent_sha'; SH=$'source_id\tlicense\tmech'; WH=$'source\tcursor\tpulled_epoch'
MH=$'mech_id\ttier\tclasses\troot_cause\tpreconditions\tmechanism\tviolated_assumption\tsymptom\tsymptom_regex\tgeneralization\ttest_strategy\tseverity_conditions\tevidence\tcompared\tdistinct_because'
init(){ mkdir -p "$MD" "$CACHE/raw"; local f h; for f in PULLED:"$PH" SOURCES:"$SH" WATERMARK:"$WH" MECHANISMS:"$MH"; do h="${f#*:}"; [ -s "$MD/${f%%:*}.tsv" ] || printf '%s\n' "$h" > "$MD/${f%%:*}.tsv"; done; }
rawf(){ printf '%s/raw/%s.md' "$CACHE" "$(printf %s "$1" | tr -c 'A-Za-z0-9._-' '_')"; }
mark(){ awk -F'\t' -v OFS='\t' -v s="$1" -v c="$2" -v t="$(date +%s)" 'NR==1{print; next} $1!=s{print} END{print s, c, t}' "$MD/WATERMARK.tsv" > "$MD/.wm" && mv "$MD/.wm" "$MD/WATERMARK.tsv"; }
# add normalized items (TSV on stdin: id origin url firm title impact, raw text already in the cache) to PULLED; same text as a known item = DUP_SOURCE
add_items(){ local t; t="$(mktemp)"; cat > "$t"; python3 -I - "$MD" "$CACHE" "$t" <<'PY'
import sys, os, re, hashlib, csv
md, cache = sys.argv[1], sys.argv[2]
def rows(p): return [l.rstrip('\n').split('\t') for l in open(p)][1:]
def rawf(i): return os.path.join(cache, 'raw', re.sub(r'[^A-Za-z0-9._-]', '_', i) + '.md')
pulled = rows(md + '/PULLED.tsv'); known = {r[0] for r in pulled}; bysha = {}
rep = {r[0]: r[2][11:] for r in rows(md + '/SOURCES.tsv') if r[2].startswith('DUP_SOURCE:')}
def words(t): return re.findall(r'[a-z0-9]+', t.lower())
def sh(t):
    w = words(t); return {hash(' '.join(w[j:j + 5])) for j in range(len(w) - 4)}
SH, IDX = {}, {}
def index(i, s):
    SH[i] = s
    for x in s: IDX.setdefault(x, []).append(i)
for r in pulled:
    bysha.setdefault(r[6], r[0])
    if r[0] not in rep and os.path.exists(rawf(r[0])): index(r[0], sh(open(rawf(r[0]), errors='replace').read()))
def near(s, me):  # an earlier item from another report sharing >= 70% of 5-word shingles (Jaccard): the same finding re-reported
    c = {}
    for x in s:
        L = IDX.get(x, ())
        if len(L) <= 50:
            for i in L:
                if i.split('#')[0] != me.split('#')[0]: c[i] = c.get(i, 0) + 1
    best = max(c, key=lambda i: c[i] / len(s | SH[i]), default=None)
    return best if best and c[best] / len(s | SH[best]) >= 0.70 else None
new = dup = dnear = 0
with open(md + '/PULLED.tsv', 'a') as P, open(md + '/SOURCES.tsv', 'a') as S:
    for line in open(sys.argv[3]):
        f = line.rstrip('\n').split('\t')
        if len(f) != 6 or f[0] in known: continue
        body = open(rawf(f[0]), errors='replace').read()
        sha = hashlib.sha256(' '.join(words(body)).encode()).hexdigest(); s = sh(body)
        f = [re.sub(r'[\t\n]', ' ', x).strip()[:160] or '-' for x in f]
        P.write('\t'.join(f + [sha]) + '\n'); known.add(f[0]); new += 1
        d = bysha.get(sha); k = 'text'
        if not d and s: d = near(s, f[0]); k = 'near'
        if d:
            d = rep.get(d, d); rep[f[0]] = d; bysha.setdefault(sha, d); S.write(f'{f[0]}\tLINK_ONLY\tDUP_SOURCE:{d}\n')
            if k == 'text': dup += 1
            else: dnear += 1
        else:
            bysha[sha] = f[0]
            if s: index(f[0], s)
print(f'new={new} dup_text={dup} dup_near={dnear}')
PY
local r=$?; rm -f "$t"; return $r; }
pull_api(){ local pages="${1:-1}" kf="${SOLODIT_KEY_FILE:-$HOME/.config/lbf-audit/solodit.key}" api="${SOLODIT_API:-https://solodit.cyfrin.io/api/v1/solodit}" hd p
  [ -s "$kf" ] || { echo "FAIL no API key file $kf (Solodit profile > API Keys; save it there with mode 600)"; exit 1; }
  [ "$(stat -c %a "$kf")" = 600 ] || { echo "FAIL $kf must be mode 600"; exit 1; }
  hd="$(mktemp)"; chmod 600 "$hd"; trap "rm -f '$hd'" EXIT; printf 'X-Cyfrin-API-Key: %s\n' "$(tr -d '\r\n' < "$kf")" > "$hd"
  mkdir -p "$CACHE/api"
  for p in $(seq 1 "$pages"); do
    curl -sS --fail-with-body -X POST "$api/findings" -H @"$hd" -H 'Content-Type: application/json' \
      -d "{\"page\":$p,\"pageSize\":${INGEST_PAGE_SIZE:-100},\"filters\":{\"impact\":[$(printf '"%s",' $(tr ',' ' ' <<< "${INGEST_IMPACT:-HIGH}") | sed 's/,$//')],\"sortField\":\"${SOLODIT_SORT:-Recency}\",\"sortDirection\":\"Desc\"}}" > "$CACHE/api/page-$p.json" || { echo "FAIL API page $p: $(head -c 300 "$CACHE/api/page-$p.json")"; exit 1; }
    it="$(normalize_api "$CACHE/api/page-$p.json")" || { echo "$it"; exit 1; }
    out="$(printf '%s\n' "$it" | sed '/^$/d' | add_items)" || exit 1; echo "page $p: $out"
    # caught up = a page with nothing new (we reached what we already have) or a short page (end of results)
    [ "${out%% *}" = new=0 ] || [ "$(printf '%s\n' "$it" | sed '/^$/d' | wc -l)" -lt "${INGEST_PAGE_SIZE:-100}" ] && { mark api "page:$p:caught_up"; return; }; done
  mark api "page:$pages:backlog"; echo "BACKLOG: page cap $pages reached before known findings; pull again with more pages"; }
# Solodit JSON -> items. Field names are read defensively; an unknown shape stops the pull instead of dropping findings.
normalize_api(){ python3 -I - "$1" "$CACHE" <<'PY'
import sys, json, os, re
d = json.load(open(sys.argv[1])); cache = sys.argv[2]
L = d if isinstance(d, list) else next((d[k] for k in ('findings', 'data', 'results', 'items') if isinstance(d.get(k), list)), None)
if L is None: sys.exit('FAIL unknown API shape, top keys: %s' % list(d)[:12])
def g(f, *ks):
    for k in ks:
        v = f.get(k)
        if isinstance(v, dict): v = v.get('name') or v.get('value')
        if isinstance(v, list) and v and isinstance(v[0], dict): v = v[0].get('name') or v[0].get('value')
        if v not in (None, '', []): return str(v)
    return ''
for f in L:
    i = g(f, 'id', 'slug'); body = g(f, 'content', 'description', 'body', 'summary')
    if not i or not body: sys.exit('FAIL finding without id or text, keys: %s' % sorted(f)[:20])
    sid = 'solodit:' + i; slug = g(f, 'slug') or i
    open(os.path.join(cache, 'raw', re.sub(r'[^A-Za-z0-9._-]', '_', sid) + '.md'), 'w').write(body)
    url = g(f, 'source_link', 'github_link', 'pdf_link', 'url') or 'https://solodit.cyfrin.io/issues/' + slug
    print('\t'.join([sid, 'solodit', url, g(f, 'firm_name', 'auditfirms_auditfirm', 'firm', 'audit_firm') or '-', g(f, 'title') or '-', g(f, 'impact', 'severity') or '-']))
PY
}
pull_git(){ local n="${1:?name}" u="${2:?url}" sha="${3:-}" ps="${4:-.}" d cur
  d="$CACHE/git/$n"; [ -d "$d/.git" ] || git clone -q "$u" "$d" || { echo "FAIL clone $u"; exit 1; }
  git -C "$d" fetch -q origin || { echo "FAIL fetch $u"; exit 1; }; [ -n "$sha" ] || sha="$(git -C "$d" rev-parse origin/HEAD)"
  git -C "$d" cat-file -e "$sha^{commit}" 2>/dev/null || { echo "FAIL $sha not in $u"; exit 1; }
  cur="$(awk -F'\t' -v s="git:$n" '$1==s{print $2}' "$MD/WATERMARK.tsv")"; cur="${cur:-4b825dc642cb6eb9a060e54bf8d69288fbee4904}"
  git -C "$d" diff -z --name-only --diff-filter=AM "$cur" "$sha" -- "$ps" | split_reports "$d" "$sha" "$n" "${u%.git}" | add_items || exit 1
  mark "git:$n" "$sha"; }
# report files (NUL list on stdin) -> one item per finding: ## <severity> sections, ### <title> findings; a file without findings = one item
split_reports(){ local t r; t="$(mktemp)"; cat > "$t"; python3 -I - "$t" "$CACHE" "$@" <<'PY'
import sys, os, re, subprocess
lst, cache, d, sha, n, url = sys.argv[1:7]
want = {x.strip().upper() for x in os.environ.get('INGEST_IMPACT', 'HIGH').split(',')}
SEV = [('CRITICAL', 'HIGH'), ('HIGH', 'HIGH'), ('MEDIUM', 'MEDIUM'), ('LOW', 'LOW'), ('GAS', 'GAS'), ('INFO', 'INFO'), ('NOTE', 'INFO'), ('QA', 'LOW')]
def sev(t):
    t = t.upper()
    for k, v in SEV:
        if re.match(r'^\W*' + k, t): return v
    return None
def raw(i): return os.path.join(cache, 'raw', re.sub(r'[^A-Za-z0-9._-]', '_', i) + '.md')
for f in open(lst, errors='replace').read().split('\0'):
    if not re.search(r'\.(md|txt)$', f, re.I) or re.search(r'(^|/)readme\.md$', f, re.I): continue
    t = subprocess.run(['git', '-C', d, 'show', f'{sha}:{f}'], capture_output=True, text=True, errors='replace').stdout
    firm = f.split('/')[1] if f.count('/') >= 2 else '-'; base = f'{url}/blob/{sha}/{f}'
    items, cur, sect = [], None, None
    for line in t.split('\n'):
        m = re.match(r'^(#{2,3}) +(.*)', line)
        if m and len(m.group(1)) == 2 and sev(m.group(2)): sect = sev(m.group(2)); cur = None; continue
        if m: cur = [m.group(2).strip(), sect, [line]]; items.append(cur); continue
        if cur: cur[2].append(line)
    if not items: items = [[os.path.basename(f), None, [t]]]
    seen = {}
    for title, s, body in items:
        b = '\n'.join(body); m = re.search(r'\*\*Severity:?\*\*:? *([A-Za-z]+)', b); s = sev(m.group(1)) if m and sev(m.group(1)) else s
        if s and s not in want: continue
        slug = re.sub(r'[^a-z0-9]+', '-', title.lower()).strip('-')[:60] or 'finding'; seen[slug] = seen.get(slug, 0) + 1
        i = f'git:{n}:{f}#{slug}' + (f'-{seen[slug]}' if seen[slug] > 1 else '')
        open(raw(i), 'w').write(b)
        print('\t'.join([i, 'git:' + n, base, firm, title, s or '-']))
PY
r=$?; rm -f "$t"; return $r; }
pending(){ python3 -I - "$MD" "$CACHE" "$REF" <<'PY'
import sys, os, re, signal
signal.signal(signal.SIGPIPE, signal.SIG_DFL)
md, cache, ref = sys.argv[1:4]
def rows(p): return [l.rstrip('\n').split('\t') for l in open(p)][1:]
STOP = set('that this with from when then into over have their there which while where only other more than they does will been were what each must also because after before function contract'.split())
def bag(t): return {w for w in re.findall(r'[a-z0-9_]+', t.lower()) if len(w) >= 4 and w not in STOP}
done = {r[0] for r in rows(md + '/SOURCES.tsv')}
M = [(r[0], bag(' '.join(r[3:8]))) for r in rows(md + '/MECHANISMS.tsv')]
C = [(r[0], bag(r[-1])) for r in rows(ref + '/catalog-children.tsv')]
for r in rows(md + '/PULLED.tsv'):
    if r[0] in done: continue
    p = os.path.join(cache, 'raw', re.sub(r'[^A-Za-z0-9._-]', '_', r[0]) + '.md')
    b = bag(r[4] + ' ' + (open(p, errors='replace').read()[:3000] if os.path.exists(p) else ''))
    sc = sorted(((len(b & x) / len(x) if x else 0, i) for i, x in M + C if len(x) >= 3), reverse=True)[:2]
    print('\t'.join(r[:2] + [r[4], r[5], 'near=' + ','.join(f'{i}:{v:.2f}' for v, i in sc)]))
PY
}
check(){ python3 -I - "$MD" "$REF" "$CACHE" <<'PY'
import sys, os, re, time
md, ref, cache = sys.argv[1:4]; fails = []
def tab(n, hdr):
    p = os.path.join(md, n)
    if not os.path.exists(p): fails.append(f'missing {n}'); return []
    L = [l.rstrip('\n').split('\t') for l in open(p) if l.strip()]
    if not L or '\t'.join(L[0]) != hdr: fails.append(f'header {n}'); return []
    bad = [r[0] for r in L[1:] if len(r) != len(L[0])]
    if bad: fails.append(f'{n}: wrong column count in {bad[:3]}')
    return [dict(zip(L[0], r)) for r in L[1:] if len(r) == len(L[0])]
P = tab('PULLED.tsv', os.environ['PH']); S = tab('SOURCES.tsv', os.environ['SH']); W = tab('WATERMARK.tsv', os.environ['WH']); M = tab('MECHANISMS.tsv', os.environ['MH'])
classes = ({l.split('\t')[0] for l in open(os.path.join(ref, 'catalog-routing.tsv'))} - {'class'}) | {'always'}
children = {l.split('\t')[0]: l.rstrip('\n').split('\t')[-1] for l in open(os.path.join(ref, 'catalog-children.tsv'))}; children.pop('child', None)
mid = {m['mech_id'] for m in M}; pid = {p['source_id'] for p in P}; srcmap = {}
if len(mid) != len(M): fails.append('duplicate mech_id')
for s in S:
    if s['source_id'] not in pid: fails.append(f"SOURCES row {s['source_id']} was never pulled (PULLED.tsv is the record of what came in)")
    if s['license'] not in ('LINK_ONLY', 'QUOTE_OK'): fails.append(f"{s['source_id']} license must be LINK_ONLY|QUOTE_OK")
    v = s['mech']
    if v.startswith('DUP_SOURCE:'):
        if v[11:] not in pid: fails.append(f"{s['source_id']} DUP_SOURCE of an unknown source")
    elif v.startswith('NO_MECHANISM:'):
        if len(v) < 21: fails.append(f"{s['source_id']} NO_MECHANISM needs a reason (8+ chars)")
    else:
        for x in v.split(';'):
            if x in mid: srcmap.setdefault(x, []).append(s)
            elif x not in children: fails.append(f"{s['source_id']} maps to unknown mechanism or catalog child {x}")
if len({s['source_id'] for s in S}) != len(S): fails.append('a source is triaged twice')
STOP = set('that this with from when then into over have their there which while where only other more than they does will been were what each must also because after before'.split())
def words(t): return [w for w in re.findall(r'[a-z0-9_]+', t.lower())]
def bag(t): return {w for w in words(t) if len(w) >= 4 and w not in STOP}
TXT = ('root_cause', 'preconditions', 'mechanism', 'violated_assumption', 'symptom', 'generalization', 'test_strategy', 'severity_conditions')
for m in M:
    i = m['mech_id']
    if not re.fullmatch(r'MECH\.[0-9]+', i): fails.append(f'{i}: mech_id must be MECH.<n>')
    if m['tier'] not in ('VERIFIED', 'CREDIBLE', 'UNVERIFIED'): fails.append(f'{i}: tier must be VERIFIED|CREDIBLE|UNVERIFIED')
    cl = [c for c in m['classes'].split(';') if c]
    if not cl or [c for c in cl if c not in classes]: fails.append(f'{i}: classes must be catalog-routing classes (or always)')
    for k in TXT:
        if len(m[k].strip()) < 12: fails.append(f'{i}: {k} empty or under 12 chars')
    big = [k for k in TXT + ('symptom_regex', 'compared', 'distinct_because') if len(m[k]) > 600]
    if big: fails.append(f'{i}: {big} over 600 chars: a mechanism is a short abstraction, not a copy of the report')
    if len(m['generalization']) < 40: fails.append(f'{i}: generalization must say where else it applies (40+ chars): it is what makes a mechanism reusable')
    if i not in srcmap: fails.append(f'{i}: no SOURCES row (every mechanism keeps its attribution)')
    if m['tier'] == 'VERIFIED':
        e = m['evidence']
        if not (e.startswith('REPRO:') and os.path.isfile(os.path.join(md, e[6:])) and os.path.getsize(os.path.join(md, e[6:])) > 0): fails.append(f'{i}: VERIFIED needs evidence REPRO:<file under mechanisms/> (reproduced here or independently validated)')
        rx = m['symptom_regex']
        if rx in ('', '-'): fails.append(f'{i}: VERIFIED needs symptom_regex (what to search for in code)')
        elif os.system("grep -E -q -e %s /dev/null 2>/dev/null; [ $? -le 1 ]" % ("'" + rx.replace("'", "'\\''") + "'")) != 0: fails.append(f'{i}: symptom_regex is not a valid ERE')
# dedup: every near-duplicate mechanism or catalog child must be named in compared, with distinct_because
for m in M:
    b = bag(m['root_cause'] + ' ' + m['mechanism'] + ' ' + m['violated_assumption']); near = []
    for o in M:
        if o is m: continue
        c = bag(o['root_cause'] + ' ' + o['mechanism'] + ' ' + o['violated_assumption'])
        if b and c and len(b & c) / len(b | c) >= 0.5: near.append(o['mech_id'])
    for cid, title in children.items():
        t = bag(title)
        if len(t) >= 3 and len(t & b) / len(t) >= 0.6: near.append(cid)
    comp = set(x for x in m['compared'].split(';') if x and x != '-')
    miss = [x for x in near if x not in comp]
    if miss: fails.append(f"{m['mech_id']}: DEDUP: near-duplicates not compared: {miss[:4]} (map the source there instead, or name them in compared with distinct_because)")
    if comp and len(m['distinct_because']) < 20: fails.append(f"{m['mech_id']}: compared needs distinct_because (20+ chars)")
# licensing: no 12-word run of a LINK_ONLY source's text in the mechanisms it feeds
nocache = 0
for i, ss in srcmap.items():
    m = next(x for x in M if x['mech_id'] == i); mw = words(' '.join(m[k] for k in TXT))
    grams = {' '.join(mw[j:j + 12]) for j in range(len(mw) - 11)}
    for s in ss:
        if s['license'] != 'LINK_ONLY': continue
        p = os.path.join(cache, 'raw', re.sub(r'[^A-Za-z0-9._-]', '_', s['source_id']) + '.md')
        if not os.path.exists(p): nocache += 1; continue
        bw = words(open(p, errors='replace').read())
        if grams & {' '.join(bw[j:j + 12]) for j in range(len(bw) - 11)}: fails.append(f"{i}: copies 12+ words from {s['source_id']} (LINK_ONLY): write the mechanism in your own words")
for f in fails: print('FAIL', f)
print('PENDING', len(pid - {s['source_id'] for s in S}))
ep = max([int(w['pulled_epoch']) for w in W if w['pulled_epoch'].isdigit()] or [0])
print('AGE_DAYS', (int(time.time()) - ep) // 86400 if ep else 99999)
print('COPY_CHECK_NO_CACHE', nocache)
print('BACKLOG', sum(1 for w in W if w['cursor'].endswith(':backlog')))
print('MECHANISMS', ' '.join(f"{t}={sum(1 for m in M if m['tier'] == t)}" for t in ('VERIFIED', 'CREDIBLE', 'UNVERIFIED')))
sys.exit(1 if fails else 0)
PY
}
export PH SH WH MH
case "$CMD" in
  pull) init; case "${1:-}" in api) shift; pull_api "$@";; git) shift; pull_git "$@";; *) echo "usage: ingest.sh pull api [pages] | pull git <name> <url> [sha] [pathspec]"; exit 2;; esac;;
  pending) pending;;
  show) cat "$(rawf "${1:?source_id}")";;
  check) [ -d "$MD" ] || { echo "FAIL no $MD (run ingest.sh pull first)"; exit 1; }; check;;
  *) sed -n '2,10p' "$0"; exit 2;;
esac
