#!/usr/bin/env python3
"""Reads run records and specs and prints how docs/verify/04-viewer-review.md 8.5.1 step 4 sorts each unexecuted
branch inside a method with exclusions (the prototype of 14.2). Read only; standard library only; no network.

    python3 tools/check-excerpt-rule.py <record folder> <app folder>

<record folder>: a folder of records (<screen>.<platform>.run.json, as jsonui-test verify run writes them).
<app folder>: the app's folder (the one with jui.config.json); the screen's spec is read from its spec_directory.

One line per unexecuted branch (suppressed is null) whose owner is a method with exclusions:
    <path>:<line> <method> rule=<the status that matched, else -> excerpt=<the excerpt's first line>
The exclusions used: excludedOutcomes entries with by "unreachable" or "unexpressible", for the record's platform
(no platforms = every platform), whose status is three digits; the first whose status appears in the excerpt as
(?<![0-9A-Za-z_])<status>(?![0-9A-Za-z_]) wins (8.5.1 steps 2-4; "unit" exclusions are not used).
Records of other kinds, unreadable files and screens without a spec are skipped with a line on standard error.
"""
import json
import os
import re
import sys


def spec_dir(app):
    try:
        cfg = json.load(open(os.path.join(app, "jui.config.json"), encoding="utf-8"))
    except (OSError, ValueError):
        return None
    d = cfg.get("spec_directory")
    return os.path.join(app, d) if isinstance(d, str) else None


def exclusions(spec, method, platform):
    """[(status, …)] in written order for one method: unreachable / unexpressible, this platform, three digits."""
    m = (((spec.get("branchContracts") or {}).get("methods") or {}).get(method)) or {}
    out = []
    for _op, statuses in (m.get("excludedOutcomes") or {}).items():
        if not isinstance(statuses, dict):
            continue
        for status, e in statuses.items():
            if not isinstance(e, dict) or e.get("by") not in ("unreachable", "unexpressible"):
                continue
            plats = e.get("platforms")
            if isinstance(plats, list) and platform not in plats:
                continue
            if re.fullmatch(r"[0-9]{3}", str(status)):
                out.append(str(status))
    return out


def main():
    if len(sys.argv) != 3:
        print(__doc__.strip().split("\n\n")[1], file=sys.stderr)
        return 2
    records, app = sys.argv[1], sys.argv[2]
    sd = spec_dir(app)
    if not sd:
        print(f"no spec_directory in {os.path.join(app, 'jui.config.json')}", file=sys.stderr)
        return 2
    specs = {}
    for name in sorted(os.listdir(records)):
        if not name.endswith(".run.json"):
            continue
        try:
            rec = json.load(open(os.path.join(records, name), encoding="utf-8"))
        except (OSError, ValueError):
            print(f"skipped {name}: unreadable", file=sys.stderr)
            continue
        if rec.get("kind") != "run":
            continue
        screen, platform = rec.get("screen", ""), rec.get("platform", "")
        if screen not in specs:
            try:
                specs[screen] = json.load(open(os.path.join(sd, screen + ".spec.json"), encoding="utf-8"))
            except (OSError, ValueError):
                specs[screen] = None
                print(f"skipped {name}: no readable spec for its screen", file=sys.stderr)
        spec = specs[screen]
        if spec is None:
            continue
        un = rec.get("unexecuted") or {}
        if not un.get("measured"):
            continue
        for b in un.get("branches") or []:
            if b.get("suppressed") is not None:
                continue
            owner = b.get("owner") or {}
            if owner.get("kind") != "method":
                continue
            ex = exclusions(spec, owner.get("name", ""), platform)
            if not ex:
                continue
            excerpt = (b.get("excerpt") or "").split("\n")[0]
            hit = next((s for s in ex if re.search(r"(?<![0-9A-Za-z_])" + s + r"(?![0-9A-Za-z_])", b.get("excerpt") or "")), "-")
            print(f"{b.get('path', '')}:{(b.get('start') or {}).get('line', 0)} {owner.get('name', '')} rule={hit} excerpt={excerpt}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
