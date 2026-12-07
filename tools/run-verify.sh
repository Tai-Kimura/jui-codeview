#!/bin/zsh
# Runs the verification tests: tools/run-verify.sh [model|ui] [test …] passes its arguments to tools/run-verify.py.
# With no argument: model, then ui.
# tools/run-verify.sh perf: no pass or fail; runs the verification scenarios through tools/measure.py for the
# performance lines and the stills (docs/verify/03-viewer-ui.md 10.4). Logs in build/logs/run-<scenario><suffix>.out,
# the last line of each run in build/verify-results.jsonl.
HERE=${0:A:h}
cd $HERE/..
if [[ $# -eq 0 ]]; then
  python3 tools/keys-doc.py --check || exit $?     # docs/keys.md is what KeyMap.table gives
  python3 tools/run-verify.py model || exit $?
  exec python3 tools/run-verify.py ui
fi
if [[ $1 != perf ]]; then
  exec python3 tools/run-verify.py "$@"
fi

OUT=$PWD/build/fixtures/verify
LOGS=$PWD/build/logs
JSONL=$PWD/build/verify-results.jsonl
mkdir -p $LOGS
typeset -A F

fixture() {   # $1: the case (all | none)
  local line
  F=()
  for line in "${(@f)$(python3 tools/verify-fixture.py $OUT --case $1)}"; do
    [[ $line == *=* ]] && F[${line%%=*}]=${line#*=}
  done
  [[ -n ${F[repo]} && -n ${F[verify]} && -n ${F[scenario]} ]] || { print "VERIFY CANNOT ATTEMPT: verify-fixture.py --case $1"; exit 2 }
}

measure() {   # $1: scenario, $2: suffix, the rest: more arguments
  local s=$1 suf=$2; shift 2
  local log=$LOGS/run-$s$suf.out
  TZ=Asia/Tokyo SCENARIOS=${F[scenario]} python3 tools/measure.py $s --suffix=$suf "$@" \
    --no-viz --no-actions --verify-dir ${F[verify]} --results-dir ${F[results]} ${F[repo]} > $log 2>&1
  tail -n 1 $log >> $JSONL
}

# 2: the scenarios, dark then light
fixture all
for s in VBOARD VPART VLEGEND; do
  measure $s ""
  measure $s -light --appearance light
done
measure VKEYS ""
measure VRACE ""
# 3: memory against the spec page
for p in board part large; do V1_PAGE=$p measure V1 -$p; done
SPEC1_FILE=mid measure SPEC1 -v-doc
SPEC1_FILE=large measure SPEC1 -v-doc-large
# 4: VSTALE: rewrite one input while the viewer waits at STATE VSTALE-wait
log=$LOGS/run-VSTALE.out
TZ=Asia/Tokyo SCENARIOS=${F[scenario]} python3 tools/measure.py VSTALE --frontmost \
  --no-viz --no-actions --verify-dir ${F[verify]} --results-dir ${F[results]} ${F[repo]} > $log 2>&1 &
pid=$!
for i in {1..300}; do
  grep -q 'STATE VSTALE-wait' $log 2>/dev/null && break
  sleep 0.2
done
if grep -q 'STATE VSTALE-wait' $log; then
  printf '\n' >> ${F[repo]}/web/src/viewmodels/RegisterViewModel.ts
else
  print "VSTALE: no STATE VSTALE-wait within 60 s"
fi
wait $pid
tail -n 1 $log >> $JSONL
# 5: the changed samples (V_SHORT=1)
fixture none
V_SHORT=1 measure VBOARD -none
V_SHORT=1 measure VPART -none
fixture all
printf '{' > ${F[verify]}/${F[key]}/register.ios.run.json
V_SHORT=1 measure VBOARD -broken
fixture all
python3 -c 'import json, sys; p = sys.argv[1]; c = json.load(open(p)); c.get("VERIFY", {}).pop("tags", None); json.dump(c, open(p, "w"), ensure_ascii=False, indent=2)' ${F[scenario]}
V_SHORT=1 measure VBOARD -notags
print FINISHED
