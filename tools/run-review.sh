#!/bin/zsh -f
# Runs the change review tests (docs/verify/04-viewer-review.md 13): tools/run-review.sh [--with-actions]
# Builds into build/ first. For each variant of 13.5, in the table's order: build the throwaway repository with
# tools/review-fixture.py, run the REVIEW scenario through tools/measure.py, compare with --check. press runs last and
# only with --with-actions (a build with V4). When every variant matches: the measurements of 13.6 (REVIEW and REVIEW0
# once each, three pairs, frontmost, 30-second CPU window; the footprint on the median) and the stills of 13.7 (light and dark), then "REVIEW ALL OK".
# Logs: build/logs/run-review-<variant>.out. No network; nothing outside build/ is written.
# Every run of the viewer (each variant, both sides of each measured pair, each still) gets its own empty HOME,
# build/fixtures/review-home/<name>: other processes write to the shared results folder under the real HOME, and
# review-fixture.py --check looks for the viewer's writes in the run's HOME (REVIEW_HOME) instead (04 13.1, 13.4).
# -f: the user's startup files (aliases, functions, options) are not read when the script is run as a file.
# Run as a file only: started any other way (zsh -c "$(<…)"), $0 is not the script and every path below would be wrong.
[[ ${0:A} == */tools/run-review.sh && -f ${0:A} ]] || { print "REVIEW CANNOT ATTEMPT: run tools/run-review.sh as a file"; exit 2 }
HERE=${0:A:h}
ROOT=${HERE:h}                         # the one base: every path below is built from the script's place
cd -- "$ROOT" || exit 2
# build and build/fixtures are folders of their own, not links that lead elsewhere (before anything is made under build/)
[[ ! -L "$ROOT/build" && ! -L "$ROOT/build/fixtures" ]] || { print "REVIEW CANNOT ATTEMPT: build or build/fixtures is a link"; exit 2 }
WITH_ACTIONS=0
[[ ${1:-} == --with-actions ]] && WITH_ACTIONS=1
# kept on purpose (another build or another shots folder, as for a red sample), but said
for v in CODEVIEW_BIN SHOTS_DIR; do
  [[ -n ${(P)v:-} ]] && print -r -- "REVIEW note: $v=${(P)v}"
done

# 04 13.4: the real ~/.local/state/jsonui-test is not compared because the viewer builds its paths from ~ and
# NSHomeDirectory only (both follow the run's HOME). Stop before anything runs if Sources has code that reads the
# real home some other way (untracked and ignored files too: build.sh builds every Sources/*.swift). The inherited
# git variables are dropped: with GIT_DIR left, git would search another repository and pass.
real_home_code=$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR -u GIT_OBJECT_DIRECTORY \
  -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_NAMESPACE -u GIT_PREFIX \
  git -C "$ROOT" grep --untracked --no-exclude-standard -nE 'getpwuid|pw_dir|NSUserName|homeDirectory\(forUser|homeDirectoryForCurrentUser|NSHomeDirectoryForUser' -- Sources)
case $? in
  0) print "REVIEW CANNOT ATTEMPT: Sources has code that builds a path from the real HOME (04 13.4):"; print -r -- "$real_home_code"; exit 2 ;;
  1) ;;
  *) print "REVIEW CANNOT ATTEMPT: git grep over Sources failed"; exit 2 ;;
esac
# 09 V6-24: TextKit 1's layoutManager is asked of no text view but the chat's own (Chat*.swift: a reply's tables and
# the command box are laid out by TextKit 1 on purpose). Asked of the code's text view, it turns the view to TextKit 1
# for good: textLayoutManager is nil and lineFrames stops the app (12-06). -w: textLayoutManager is another word. A
# line that is only a comment (// …, which says it is never asked) is no use of it
tk1_code=$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR -u GIT_OBJECT_DIRECTORY \
  -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_NAMESPACE -u GIT_PREFIX \
  git -C "$ROOT" grep --untracked --no-exclude-standard -nw 'layoutManager' -- Sources ':!Sources/Chat*.swift')
(( $? <= 1 )) || { print "REVIEW CANNOT ATTEMPT: git grep over Sources failed"; exit 2 }
tk1_code=$(print -r -- "$tk1_code" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//')
[[ -z $tk1_code ]] || { print "REVIEW FAIL: Sources asks TextKit 1's layoutManager outside the chat's text views (09 V6-24):"; print -r -- "$tk1_code"; exit 1 }
# and inside them, the three lines there are now (a reply's tables' height, the command box's lines twice): one more
# is a new use of TextKit 1 to look at
tk1_chat=$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR -u GIT_OBJECT_DIRECTORY \
  -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_NAMESPACE -u GIT_PREFIX \
  git -C "$ROOT" grep --untracked --no-exclude-standard -nw 'layoutManager' -- 'Sources/Chat*.swift')
(( $? <= 1 )) || { print "REVIEW CANNOT ATTEMPT: git grep over Sources failed"; exit 2 }
tk1_chat=$(print -r -- "$tk1_chat" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//')
tk1_n=0; [[ -n $tk1_chat ]] && tk1_n=${#${(f)tk1_chat}}
(( tk1_n == 3 )) || { print "REVIEW FAIL: TextKit 1's layoutManager in the chat's text views on $tk1_n lines, not 3 (09 V6-24):"; print -r -- "$tk1_chat"; exit 1 }

mkdir -p build/logs
./build.sh > build/logs/run-review-build.txt 2>&1 || { print "REVIEW CANNOT ATTEMPT: ./build.sh failed (build/logs/run-review-build.txt)"; exit 2 }
F=$ROOT/build/fixtures/review
H=$ROOT/build/fixtures/review-home      # not under $F: a HOME inside the sandbox closes 05 11's gate

newhome() {   # $1: the run's name. Makes build/fixtures/review-home/<name> anew, empty, and exports it as REVIEW_HOME
  emulate -L zsh                       # no word splitting or glob of the values, whatever the user's options are
  [[ $1 =~ '^[A-Za-z0-9][A-Za-z0-9-]*$' ]] || { print -r -- "REVIEW CANNOT ATTEMPT: no HOME for the name '$1'"; return 1 }
  # build and build/fixtures are folders of their own, not links that lead elsewhere (checked before anything is made)
  [[ ! -L "$ROOT/build" && ! -L "$ROOT/build/fixtures" ]] || { print "REVIEW CANNOT ATTEMPT: build or build/fixtures is a link"; return 1 }
  mkdir -p -- "$H" || return 1
  local h="$H/$1"
  # removed only when it is a folder of its own right under build/fixtures/review-home/ (no link leads elsewhere)
  [[ "${h:A}" == "${H:A}/$1" && "${H:A}" == "${ROOT:A}/build/fixtures/review-home" ]] || { print -r -- "REVIEW CANNOT ATTEMPT: $h is not under build/fixtures/review-home/"; return 1 }
  rm -rf -- "$h" && mkdir -- "$h" || return 1
  export REVIEW_HOME="$h"
}

inhome() {    # runs "$@" with HOME (and CFFIXED_USER_HOME, which NSHomeDirectory follows) at REVIEW_HOME, git without
              # the user's settings and with a neutral name (for the git the viewer runs itself), and without the
              # variables that would point the viz folder, the XDG state and config (git's global excludes and
              # attributes) or the record and result folders back at the real side
  [[ -n ${REVIEW_HOME:-} ]] || { print "REVIEW CANNOT ATTEMPT: REVIEW_HOME is not set"; return 2 }
  HOME=$REVIEW_HOME CFFIXED_USER_HOME=$REVIEW_HOME \
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null \
  GIT_AUTHOR_NAME='CodeView Test' GIT_COMMITTER_NAME='CodeView Test' \
  GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_EMAIL=test@example.invalid \
  env -u JUI_VIZ_HOME -u XDG_STATE_HOME -u XDG_CONFIG_HOME -u JSONUI_TEST_VERIFY_DIR -u JSONUI_TEST_RESULTS_DIR \
  "$@"
}

fixture() {   # $1: the variant
  python3 tools/review-fixture.py --variant $1 > build/logs/run-review-$1.fixture 2>&1 || { tail -1 build/logs/run-review-$1.fixture; return 1 }
}

viewer() {    # $1: suffix; the rest: extra measure.py options. The project opened is scenarios.json's (repo, or wt-feat).
  local suffix=$1; shift
  local root=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["project"])' $F/scenarios.json)
  TZ=Asia/Tokyo \
  SCENARIOS=$F/scenarios.json \
  MEASURE_STATE=$F/state \
  inhome python3 tools/measure.py REVIEW --roots $root --no-viz --no-actions \
    --verify-dir $F/verify \
    --results-dir $F/results \
    --transcripts-dir $F/transcripts \
    --suffix=-$suffix "$@"
}

one() {       # $1: the variant; the rest: environment for the run
  local v=$1; shift
  newhome $v || return 1
  fixture $v || return 1
  local since=$( [[ -f build/results.jsonl ]] && wc -l < build/results.jsonl || echo 0 )
  ( export NOSHOT=1 "$@"; viewer $v --settle=1 --cpu=5 ) > build/logs/run-review-$v.out 2>&1
  python3 tools/review-fixture.py --check $v --since $since
}

failed=0
one fresh REVIEW_TABCLOSE=1 || failed=1      # 11 5j: the branch change's tab closed in the background
for v in again edit norecords stale malformed nosession big corrupt newer; do
  one $v || failed=1
done
one foreign REVIEW_FOREIGN=1 || failed=1
for v in unpushed broken request-page request-agent request-peer untracked; do
  one $v || failed=1
done
one open-worktree || failed=1
one open-nested || failed=1
one sub || failed=1          # the app in a submodule: its main checkout's uncommitted edit and a branch (no E9)
one g1fail REVIEW_G1_FAIL=1 || failed=1
one gitfail "V_GITFAIL=rev-parse|--git-common-dir|timeout" || failed=1
one gitfail-noscreen "V_GITFAIL=rev-parse|--git-common-dir|timeout" || failed=1
one gitfail-two "V_GITFAIL=rev-parse|--git-common-dir|timeout" || failed=1
one gitfail-run "V_GITFAIL=rev-parse|--git-common-dir|timeout" || failed=1
one late || failed=1
one merge REVIEW_MERGE=1 || failed=1
one failed-gone REVIEW_FAILED_GONE=1 || failed=1
one nocommit REVIEW_NOCOMMIT=1 || failed=1
one failed-keep REVIEW_FAILED_KEEP=1 || failed=1
# 10.1: the shown page is built again after its working tree changes (the scenario calls the tick itself)
newhome rebuild && fixture rebuild && { since=$( [[ -f build/results.jsonl ]] && wc -l < build/results.jsonl || echo 0 )
  ( export NOSHOT=1 REVIEW_REBUILD=1; viewer rebuild --settle=1 --cpu=5 ) > build/logs/run-review-rebuild.out 2>&1
  python3 tools/review-fixture.py --check rebuild --since $since } || failed=1
if (( WITH_ACTIONS )); then
  one press || failed=1
  one acted || failed=1          # 05 2.2 (1): a page with an earlier merge record shows its line under the button
fi
(( failed )) && { print "REVIEW SOME FAILED"; exit 1 }

# 13.6: the measurements (fresh, frontmost, a 30-second CPU window): REVIEW and REVIEW0 once each, three pairs.
# The footprint difference is judged on the median of the three pairs; the other limits on every pair.
# Both sides of a pair run with the same environment: one HOME, measure<i>, for the pair. The measured pairs (REVIEW
# and REVIEW0 both) and the stills are not checked with --check.
MEASURE_SINCE=$( [[ -f build/results.jsonl ]] && wc -l < build/results.jsonl || echo 0 )
for i in 1 2 3; do
  newhome measure$i || exit 1
  fixture fresh || exit 1          # every pair from a fresh state: the page opens with no decision and opens its two diff tabs
  NOSHOT=1 viewer measure$i --frontmost --cpu=30 > build/logs/run-review-measure$i.out 2>&1
  NOSHOT=1 TZ=Asia/Tokyo SCENARIOS=$F/scenarios.json MEASURE_STATE=$F/state \
    inhome python3 tools/measure.py REVIEW0 --roots $F/repo --no-viz --no-actions --verify-dir $F/verify --results-dir $F/results \
    --transcripts-dir $F/transcripts --suffix=-measure$i --frontmost --cpu=30 > build/logs/run-review-measure0-$i.out 2>&1
done
MEASURE_SINCE=$MEASURE_SINCE python3 - <<'EOF' || exit 1
import json, os, re, statistics
rows = {}
since = int(os.environ["MEASURE_SINCE"])          # only the rows these pairs wrote
for i, line in enumerate(open("build/results.jsonl", encoding="utf-8")):
    if i < since:
        continue
    try:
        d = json.loads(line)
    except ValueError:
        continue
    rows[d.get("scenario")] = d
bad, diffs, cpus = [], [], []
for i in (1, 2, 3):
    r, r0 = rows.get(f"REVIEW-measure{i}"), rows.get(f"REVIEW0-measure{i}")
    if not r or not r0:
        print(f"REVIEW MEASURE FAIL: pair {i} is missing in build/results.jsonl"); raise SystemExit(1)
    for x in (r, r0):
        if x.get("error") or x.get("gone") is not True:
            print(f"REVIEW MEASURE FAIL: pair {i}: {x.get('scenario')}: {x.get('error') or 'the process was not seen to end'}"); raise SystemExit(1)
    fp, fp0 = r.get("footprint_mb"), r0.get("footprint_mb")
    cpu, cpu0 = r.get("idle_cpu_pct"), r0.get("idle_cpu_pct")     # percent: the limit is 0.05 points
    built = list_ms = None
    for l in r.get("lines", []):
        m = re.fullmatch(r"REVIEW built b\|\|feat/register-409 .* in ([0-9]+) ms", l)
        if m: built = int(m.group(1))
        m = re.fullmatch(r"REVIEW list: .* in ([0-9]+) ms", l)
        if m: list_ms = int(m.group(1))
    print(f"REVIEW MEASURE pair {i}: footprint={fp}-{fp0} MB cpu={cpu}-{cpu0} built={built} ms list={list_ms} ms")
    if fp is None or fp0 is None: bad.append(f"pair {i}: no footprint")
    else: diffs.append(fp - fp0)
    # 13.6: idle CPU on the median of the pairs (0.05 points), and no pair over 0.10 (a large regression)
    if cpu is None or cpu0 is None: bad.append(f"pair {i}: no idle CPU")
    else:
        cpus.append(cpu - cpu0)
        if cpu - cpu0 > 0.10: bad.append(f"pair {i}: idle CPU {cpu} - {cpu0} (0.10 for one pair)")
    if built is None or built > 1500: bad.append(f"pair {i}: REVIEW built {built} ms (1,500)")
    if list_ms is None or list_ms > 3000: bad.append(f"pair {i}: REVIEW list {list_ms} ms (3,000)")
if cpus:
    cmed = statistics.median(cpus)
    print(f"REVIEW MEASURE idle CPU median {round(cmed, 3)} points")
    if cmed > 0.05: bad.append(f"idle CPU median {round(cmed, 3)} (0.05)")
if diffs:
    med = statistics.median(diffs)
    print(f"REVIEW MEASURE footprint median {med} MB")
    if med > 9: bad.append(f"footprint median {med} MB (9 MB)")      # 13.6
if bad:
    print("REVIEW MEASURE FAIL: " + "; ".join(bad)); raise SystemExit(1)
EOF

# 13.7: the stills, light and dark (each with a HOME of its own name)
newhome fresh-light && fixture fresh || exit 1
viewer fresh-light --appearance light --settle=1 --cpu=1 > build/logs/run-review-light.out 2>&1
newhome fresh-dark && fixture fresh || exit 1
viewer fresh-dark --appearance dark --settle=1 --cpu=1 > build/logs/run-review-dark.out 2>&1
print "REVIEW ALL OK"
