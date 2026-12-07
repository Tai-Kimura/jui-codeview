#!/bin/zsh
# Measures every scenario once (off screen). Each shot is taken after a 10 s settle and carries the footprint
# measured from outside. Results: build/results.jsonl and build/run-all.txt; stills: build/shots/; logs: build/logs/.
# S4 is measured a second time (its stills go to a scratch folder that is removed afterwards).
set -e
cd ${0:A:h}/..
mkdir -p build/logs
: > build/results.jsonl
echo "--- run-all $(date +%H:%M:%S)" >> build/pids.txt
for s in S1 S2 S3 S4 S5 S5x KEYS; do python3 tools/measure.py $s > build/logs/run-$s.out 2>&1; done
SHOTS_DIR=$PWD/build/s4-repeat python3 tools/measure.py S4 --suffix=-repeat > build/logs/run-S4-repeat.out 2>&1
rm -rf build/s4-repeat
python3 tools/measure.py ALL --close-tabs > build/logs/run-ALL.out 2>&1
python3 tools/measure.py S3 --appearance light --suffix=-light > build/logs/run-S3-light.out 2>&1
python3 tools/measure.py S4 --appearance light --suffix=-light > build/logs/run-S4-light.out 2>&1
NOSHOT=1 python3 tools/measure.py S5 --frontmost --cpu=60 --suffix=-frontmost > build/logs/run-S5-frontmost.out 2>&1
python3 - <<'PY' > build/run-all.txt
import json
for l in open("build/results.jsonl"):
    r = json.loads(l); r.pop("lines", None); print(json.dumps(r, ensure_ascii=False))
PY
echo FINISHED >> build/run-all.txt
