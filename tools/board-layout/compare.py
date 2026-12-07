#!/usr/bin/env python3
"""Compares two layouts of the 構成図 (the format of layout_ref.py): the reference's and another one's.

    python3 compare.py <reference layout(s).json> <other layout(s).json>

Each file holds one layout object or a list of them (lists are compared item by item).  The script reads these two
files and nothing else.  It prints the first differences and exits 0 (the same) or 1 (different); 2 for a file it
cannot read.

THE RULES OF THE COMPARISON
  numbers   two numbers are the same when they differ by no more than TOL = 0.01 + 1e-6.  (The reference rounds
            every point to 2 decimals; 0.01 allows the last digit, 1e-6 the binary noise of a sum.)  true and
            false are not numbers: true where the reference has 1 is a difference.  1 and 1.0 are the same.
  boxes     the same set of ids; per id the same column and x, y, w, h.  The order in the list is not compared.
  edges     matched by their two ends (from, to), never by position; the same number of points; every point.
  band      both absent (null), or y and h.
  labels    matched by (target, text); x, y, w, h.
  the rest  name, page, dense; width, bottom; geom (colW, gap, boardW, X).
  check     the checkpoints: cost, Hlim (numbers, or null in both); corridor_gap, corridor_lines, free_lines,
            layout, second_pass, dense_by_height, tracks (exactly; null where the reference has null, as on a
            board without parts).
  not compared: notes, group, group_room.
An answer that is not a layout (a list, a string, a box that is no object, a point that is no pair of numbers)
is a difference, never an error of this script: compare() does not raise.
Python 3 standard library only."""
import json
import math
import sys

TOL = 0.01 + 1e-6
MAX_SHOWN = 12


def _num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)


def _same(a, b):
    """numbers within TOL; anything else by _eq"""
    if _num(a) and _num(b):
        return abs(a - b) <= TOL
    return _eq(a, b)


def _eq(a, b):
    """exactly the same JSON value: true is not 1, a list is not a string; 1 and 1.0 are the same number"""
    if isinstance(a, bool) or isinstance(b, bool):
        return isinstance(a, bool) and isinstance(b, bool) and a == b
    if _num(a) and _num(b):
        return a == b
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(_eq(p, q) for p, q in zip(a, b))
    if isinstance(a, dict) and isinstance(b, dict):
        return set(a) == set(b) and all(_eq(a[k], b[k]) for k in a)
    if isinstance(a, str) and isinstance(b, str):
        return a == b
    return a is None and b is None


def _show(v):
    try:
        s = json.dumps(v, ensure_ascii=False)
    except (TypeError, ValueError):
        s = repr(v)
    return s if len(s) <= 200 else s[:200] + "..."


def _obj(v):
    return v if isinstance(v, dict) else {}


def _list(v):
    return v if isinstance(v, list) else []


def _key(v):
    """a value that can be a dict key (an id that is a list or an object becomes its text)"""
    return v if isinstance(v, (str, int, float, bool)) or v is None else _show(v)


def _rect(where, a, b, out):
    for k in ("x", "y", "w", "h"):
        if not _same(a.get(k), b.get(k)):
            out.append("%s: %s %s, reference %s" % (where, k, _show(b.get(k)), _show(a.get(k))))


def _exact(where, a, b, out):
    if not _eq(a, b):
        out.append("%s: %s, reference %s" % (where, _show(b), _show(a)))


def compare(ref, got):
    """the list of differences between the reference layout and the other one ([] when they are the same).
    Never raises."""
    try:
        return _compare(ref, got)
    except Exception as ex:                       # a shape nobody thought of is a difference, not a crash
        return ["the answer cannot be read as a layout (%s)" % type(ex).__name__]


def _compare(ref, got):
    out = []
    if not isinstance(ref, dict) or not isinstance(got, dict):
        return ["not a layout object"]
    for k in ("name", "page", "dense"):
        _exact(k, ref.get(k), got.get(k), out)
    for k in ("width", "bottom"):
        if not _same(ref.get(k), got.get(k)):
            out.append("%s: %s, reference %s" % (k, _show(got.get(k)), _show(ref.get(k))))
    ga, gb = _obj(ref.get("geom")), _obj(got.get("geom"))
    if not isinstance(got.get("geom"), dict):
        out.append("geom: %s is not an object" % _show(got.get("geom")))
    for k in ("colW", "gap", "boardW"):
        if not _same(ga.get(k), gb.get(k)):
            out.append("geom.%s: %s, reference %s" % (k, _show(gb.get(k)), _show(ga.get(k))))
    xa, xb = _list(ga.get("X")), gb.get("X")
    if not isinstance(xb, list) or len(xa) != len(xb) or any(not _same(p, q) for p, q in zip(xa, xb)):
        out.append("geom.X: %s, reference %s" % (_show(xb), _show(xa)))

    # ---- boxes, by id
    def by_id(L, what):
        d = {}
        if not isinstance(L.get("boxes"), list):
            out.append("%s: boxes is not a list" % what)
        for b in _list(L.get("boxes")):
            if not isinstance(b, dict):
                out.append("%s: a box that is no object: %s" % (what, _show(b)))
                continue
            i = _key(b.get("id"))
            if i in d:
                out.append("%s: box %s twice" % (what, i))
            d[i] = b
        return d
    ba, bb = by_id(ref, "reference"), by_id(got, "other")
    for i in ba:
        if i not in bb:
            out.append("box %s: missing" % i)
    for i in bb:
        if i not in ba:
            out.append("box %s: not in the reference" % i)
    for i, a in ba.items():
        b = bb.get(i)
        if b is None:
            continue
        if not _eq(a.get("id"), b.get("id")) or not _eq(a.get("col"), b.get("col")):
            out.append("box %s: col %s, reference %s" % (i, _show(b.get("col")), _show(a.get("col"))))
        _rect("box %s" % i, a, b, out)

    # ---- edges, by their two ends
    def by_ends(L, what):
        d = {}
        if not isinstance(L.get("edges"), list):
            out.append("%s: edges is not a list" % what)
        for e in _list(L.get("edges")):
            if not isinstance(e, dict):
                out.append("%s: a line that is no object: %s" % (what, _show(e)))
                continue
            k = (_key(e.get("from")), _key(e.get("to")))
            if k in d:
                out.append("%s: line %s -> %s twice" % (what, k[0], k[1]))
            d[k] = e.get("points")
        return d
    ea, eb = by_ends(ref, "reference"), by_ends(got, "other")
    for k in ea:
        if k not in eb:
            out.append("line %s -> %s: missing" % k)
    for k in eb:
        if k not in ea:
            out.append("line %s -> %s: not in the reference" % k)
    for k, pa in ea.items():
        if k not in eb:
            continue
        pb = eb[k]
        pa = _list(pa)
        if not isinstance(pb, list):
            out.append("line %s -> %s: points is not a list: %s" % (k[0], k[1], _show(pb)))
            continue
        if len(pa) != len(pb):
            out.append("line %s -> %s: %d points, reference %d: %s, reference %s"
                       % (k[0], k[1], len(pb), len(pa), _show(pb), _show(pa)))
            continue
        for n, (p, q) in enumerate(zip(pa, pb)):
            if not (isinstance(q, list) and len(q) == 2 and _num(q[0]) and _num(q[1])
                    and _same(p[0], q[0]) and _same(p[1], q[1])):
                out.append("line %s -> %s: point %d is %s, reference %s" % (k[0], k[1], n, _show(q), _show(p)))
                break

    # ---- band
    da, db = ref.get("band"), got.get("band")
    if da is None or db is None or not isinstance(db, dict):
        if not (da is None and db is None):
            out.append("band: %s, reference %s" % (_show(db), _show(da)))
    else:
        for k in ("y", "h"):
            if not _same(da.get(k), db.get(k)):
                out.append("band.%s: %s, reference %s" % (k, _show(db.get(k)), _show(da.get(k))))

    # ---- labels, by (target, text)
    def by_text(L, what):
        d = {}
        if not isinstance(L.get("labels"), list):
            out.append("%s: labels is not a list" % what)
        for l in _list(L.get("labels")):
            if not isinstance(l, dict):
                out.append("%s: a label that is no object: %s" % (what, _show(l)))
                continue
            k = (_key(l.get("target")), _key(l.get("text")))
            if k in d:
                out.append("%s: label %s '%s' twice" % (what, k[0], k[1]))
            d[k] = l
        return d
    la, lb = by_text(ref, "reference"), by_text(got, "other")
    for k in la:
        if k not in lb:
            out.append("label %s '%s': missing" % k)
    for k in lb:
        if k not in la:
            out.append("label %s '%s': not in the reference" % k)
    for k, a in la.items():
        if k in lb:
            _rect("label %s '%s'" % k, a, lb[k], out)

    # ---- checkpoints
    ca, cb = _obj(ref.get("check")), _obj(got.get("check"))
    if not isinstance(got.get("check"), dict):
        out.append("check: %s is not an object" % _show(got.get("check")))
    for k in ("cost", "Hlim"):
        if not _same(ca.get(k), cb.get(k)):
            out.append("check.%s: %s, reference %s" % (k, _show(cb.get(k)), _show(ca.get(k))))
    for k in ("corridor_gap", "corridor_lines", "free_lines", "layout", "second_pass", "dense_by_height", "tracks"):
        _exact("check.%s" % k, ca.get(k), cb.get(k), out)
    return out


def _load(path):
    with open(path, encoding="utf-8") as f:
        d = json.load(f)
    return d if isinstance(d, list) else [d]


def main(argv):
    if len(argv) != 2:
        sys.stdout.write(__doc__ + "\n")
        return 2
    try:
        A, B = _load(argv[0]), _load(argv[1])
    except (OSError, ValueError) as ex:
        sys.stdout.write("cannot read: %s\n" % ex)
        return 2
    bad = 0
    if len(A) != len(B):
        sys.stdout.write("DIFFERENT: %d layouts, reference %d\n" % (len(B), len(A)))
        bad += 1
    for i, (a, b) in enumerate(zip(A, B)):
        d = compare(a, b)
        if d:
            bad += 1
            sys.stdout.write("DIFFERENT %s (%d differences)\n" % (a.get("name", i) if isinstance(a, dict) else i, len(d)))
            for line in d[:MAX_SHOWN]:
                sys.stdout.write("   " + line + "\n")
            if len(d) > MAX_SHOWN:
                sys.stdout.write("   ... and %d more\n" % (len(d) - MAX_SHOWN))
    sys.stdout.write("%d layouts compared, %d different\n" % (min(len(A), len(B)), bad))
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
