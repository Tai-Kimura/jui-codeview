#!/bin/zsh
# The spec view against the raw JSON: stills (SPEC), then one process per file and view (SPEC1) for footprint and
# idle CPU, one light still, then the attributes beside the page (ATTR stills, one SPEC1 run with them open).
# Targets: the "SPEC" block of scenarios.local.json (mid / large / component specs and their lines) and its "ATTR"
# block (layout node ids). Results: build/spec-results.jsonl, stills: build/shots/SPEC*.png and ATTR*.png, logs:
# build/logs/. Every PID is recorded in build/pids.txt and stopped by measure.py.
set -e
cd ${0:A:h}/..
mkdir -p build/logs
OUT=build/spec-results.jsonl
: > $OUT
echo "--- run-spec $(date +%H:%M:%S)" >> build/pids.txt
python3 tools/measure.py SPEC > build/logs/run-SPEC.out 2>&1
tail -1 build/logs/run-SPEC.out >> $OUT
for f in mid large component; do
  SPEC1_FILE=$f SPEC1_RAW=1 python3 tools/measure.py SPEC1 --suffix=-$f-raw > build/logs/run-SPEC1-$f-raw.out 2>&1
  tail -1 build/logs/run-SPEC1-$f-raw.out >> $OUT
  SPEC1_FILE=$f python3 tools/measure.py SPEC1 --suffix=-$f-view > build/logs/run-SPEC1-$f-view.out 2>&1
  tail -1 build/logs/run-SPEC1-$f-view.out >> $OUT
done
SPEC1_FILE=mid python3 tools/measure.py SPEC1 --appearance light --suffix=-mid-view-light --cpu=5 > build/logs/run-SPEC1-light.out 2>&1
tail -1 build/logs/run-SPEC1-light.out >> $OUT
# the attributes beside the page: stills of the "ATTR" block's nodes and the two borders dragged, then the first node measured
python3 tools/measure.py ATTR > build/logs/run-ATTR.out 2>&1
tail -1 build/logs/run-ATTR.out >> $OUT
ATTR1=$(python3 -c "import json; print(json.load(open('${SCENARIOS:-scenarios.local.json}'))['ATTR']['ids'][0])")
SPEC1_FILE=mid SPEC1_ATTR=$ATTR1 python3 tools/measure.py SPEC1 --suffix=-mid-attr > build/logs/run-SPEC1-attr.out 2>&1
tail -1 build/logs/run-SPEC1-attr.out >> $OUT
echo FINISHED >> $OUT
