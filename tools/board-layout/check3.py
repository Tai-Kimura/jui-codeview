#!/usr/bin/env python3
"""Checker for layouts of the 構成図 (the designer's tool).  It reads a graph and a layout and knows nothing of
the placement's code: tools/board-layout/layout_ref.py is the rule, this file only looks at the result.

In this package (docs/verify/11-board-wide-view.md 5g):
  - sizes are inputs: a part's "h": [normal, dense], the graph's "group": {"box", "rowH", "rowGap", "rowTop"} and
    "titleW" are taken as given; without them the heights below, a group box of 34 / 26, rows 26 high and 6 apart,
    6 under the box, and a title 264 wide;
  - an OPEN layout of a graph with group rows must carry the group box (id c1_rest) right above the first row
    (validity group_box); it is then set aside, so every other item counts as before;
  - --toggle also counts the lines drawn in both states that enter their callee at another level
    (entry_level_changed) and the band cards whose x changes (band_x_moved); it exits 0 when no card of columns
    0-4 moved, no entry level changed and no band card changed its x.

WHAT IT LOOKS AT: validity (below: all must be 0) and quality (numbers to compare two placements by): labels once
per band card, lines inside their own cards, the band title, card heights, diagonals, the ladder, framed cards,
frames around a block of cards, bundles of parallel trunks at the track pitch, horizontal bars, rails, rings,
detours, roots off their callee, the height cap, and what moves when the group is opened.

Usage
  python3 check3.py <boards.json> <layouts.json> [--svg DIR] [--pretty] [--quiet] [--gutter G] [--right R]
                    [--mark-inset N] [--full <open boards.json>] [--records FILE]
  python3 check3.py --toggle <closed layouts.json> <open layouts.json> [--pretty] [--graphs <closed boards.json>]
  python3 check3.py --self-test [--svg DIR]
  --full: the open graphs (by name) behind a CLOSED graph file.  Only the roots read it: a card that a group method
          calls has no line into it on the closed board but is not a root.  Without it roots come from the file given.
  --records FILE: also write the per-board records, TOTALS and WORST5 there (what stdout carries without --quiet)
  --svg:  marks: block frames = magenta dashes (thin = a 4-sided run inside a larger one), close parallels =
          red wash (vertical) / orange wash (horizontal) between the two tracks, detour lines = purple.

Graph file: list of {name, parts:[{id,col,kind,rows,declared,tag,verify}], edges:[{from,to,inferred,label}]}
  A part with verify "group" (id c1_rest) is the CLOSED group box.  Column-1 parts with verify unmeasured /
  noBranch are the group's methods: drawn as 26 pt rows when the group is open.

Layout file: list of
  {"name": <graph name>, "width": W, "dense": bool,
   "geom": {"colW": cw, "gap": g, "X": [x0..x4]}            (optional; default: the formula below)
   "group": "rows" | "inline"                              (optional; default rows)
   "boxes": [{"id","col","x","y","w","h"}],                (columns 0-4 and the band, col 5)
   "edges": [{"from","to","points": [[x,y], ...]}],        (one entry per graph line, same order not needed)
   "band":  {"y","h"} | null,
   "labels": [{"target": <band card id>, "x","y","w","h", "text": optional}],
   "notes": "..."}
  Old label form {"edge": [from, to], ...} is read as target = to (older files).
  Default geometry (G 20, R 0 unless --gutter / --right say otherwise):
    colW = max(104, min(220, floor((W - 32 - 4G - R) / 5)))
    gap  = min(52, max(G, floor((W - 32 - 5 colW - R) / 4)))      X_i = 16 + i (colW + gap)
    minimum page width = 32 + 5*104 + 4G + R   (below it the board keeps that width and scrolls sideways)

Required card height (Sources/VerifyBoard.swift plan()):  per = max(1, floor((colW - INSET + 3) / 13)) with
  INSET = 20 (iw = colW - 20 in the code; --mark-inset changes it), k = ceil(min(rows, 400) / per) lines
  normal: 56 + max(50, 32 + 13 k)          (k = 0 -> 106)
  dense:  44 + max(26, 13 + 13 k)          (k <= 1 -> 70, then +13 per line)
  group box (verify "group"): 34 normal, 26 dense.   Open group method rows: 26 (unless "group": "inline").

VALIDITY (all must be 0): the basic items (missing/extra/duplicate box, wrong column, outside column, card in
  band, column overlap, column too close, missing/extra edge, bad points, edge through box, label over box, label
  over label, edge not from caller / not to callee) and
  label_count        a band card whose incoming lines carry text: labels naming it != number of distinct texts
  label_extra        a label naming no band card with a labelled line (or naming nothing)
  edge_inside_own    a line more than 2 pt inside one of its own end cards
  over_band_title    a line or a label over the title rectangle x 20..20+titleW (264), bandTop+12..bandTop+27
  card_height        a card whose height differs from the required height (> 0.5 pt)
  card_width         a card of columns 0-5 not colW wide
  diagonal_segment   a segment neither horizontal nor vertical (> 0.01 pt both ways)
  --toggle: toggle_moved = cards present in both layouts whose x, y, w or h differ by > 0.5

QUALITY (new names; lower is better unless marked +):
  ladder_extra       sum over (callee, crossed column) of (distinct crossing heights - 1); ladder_worst
  ladder_pairs       (callee, column) pairs crossed at more than one height
  enclosed           cards with foreign line segments within 12 pt outside >= 3 sides, covering > half the side
  enclosed4          ... all 4 sides
  rails_v_len        length of pairs of unrelated vertical runs 0.01..4.1 pt apart (unrelated = other caller AND
                     other callee);  rails_h_len the same for horizontal runs (information)
  ring_len           line length within 5.5 pt outside a card that is not one of the line's ends
  shared_len         length (union, each stretch once) where lines with another caller AND another callee lie on
                     top of each other (different nets); shared_track_foreign_len = the pairwise sum
  shared_fanout_len  union length where lines of one caller to different callees overlap (information: buses)
  up_lines, up_rise_total, up_rise_max   callee centre above caller centre by > half the caller's height
  uturn_lines        vertical direction reverses by more than 4 pt
  bends_total, bends_mean, bends_max     orthogonal corners per line
  crossings          (pairs);  crossing_points: distinct points (1 pt)
  holes_line_n/pt, holes_empty_n/pt      gaps > 24 pt between the first and last card of a column 0-4,
                     crossed by a horizontal line spanning the column / crossed by nothing
  top_slack_by_col, top_slack_sum;  height_cols, height_total
  first_screen_n (+), first_screen_frac (+)   cards of columns 0-4 whose top < 900
  plus: callee_above, fan_above, lineonly_holes/pt, fs_c24, off_page, gaps_under_14, dense_vs_code

QUALITY, later additions (lower is better; "foreign" / "different nets" = another callee AND another caller: all lines into
one callee are one net, the lines out of one caller one family):
  block_frame        runs of 1..n consecutive cards of one column (1-4) boxed by lines that neither start nor end at
                     a card of the run: a horizontal segment across the whole column in the gap above the run (at the
                     top of the column: within 24 pt above its first card), one in the gap below it (under the last
                     card of the column: within 24 pt), and vertical segments in the gutter beside it, at most 40 pt
                     from the cards, that cover >= 60 % of the run's height.  Counted: both horizontals and at least
                     one side.  Only the largest run is counted, never the runs inside it.
  block_frame4       ... both sides (largest 4-sided runs; such a run may lie inside a larger 3-sided one)
  block_frame_tight  largest runs whose two passages are both within 24 pt of the run (information)
  block_frame_cards  cards inside the counted runs;  block_frame_runs / block_frame4_runs = [column, first id,
                     last id, cards, y of the passage above, y below, left cover, right cover, sides, empty height
                     between the passage above and the run, the same below]
  rails6_len         length where two vertical TRACKS (one x = one track) of different nets run closer than 6.0 pt
                     for more than 40 pt; every stretch of a pair of tracks once, however many lines share them
  rails6_raw_len     the same summed over pairs of lines, the way rails_v_len counts (comparison only)
  bundle_max         most tracks side by side at one height, chained by such stretches (2 = one pair; 0 = none)
  bundle_len         height over which a chain holds 3 or more tracks;  bundle_at = [x of its first track, y, tracks]
  hbar_len           as rails6_len for horizontal tracks closer than 8.0 pt for more than 40 pt;  hbar_max, hbar_at
  detour_lines       lines whose vertical travel exceeds |y_end - y_start| by more than 20 pt;  detour_len = the sum
                     of that excess;  detour_worst
  roots_not_level    roots (column 2 or 3, no caller at all, at least one callee in a later column 3-4) whose line
                     to their first callee (the callee whose card is highest) is not straight;  roots_rise = the
                     vertical travel of those lines;  roots_n = roots on the board;  roots_not_level_ids
  cap_excess_pt      the bottom of columns 0-4 minus the tallest PACKED column 0-4 (card heights + 14 between them;
                     the closed group box is one card; the opened group as rule P1 lays it out: caption 34 / dense
                     26, 6, rows 8 apart), reported when above 40 pt, else 0;  cap_excess_raw = before that test;
                     cap_excess_boards = 1 for such a board (TOTALS sum = boards);  cap_packed, cap_bottom,
                     cap_low_col (the column that ends lowest)
Python 3 standard library only.
"""
import io
import json
import math
import os
import sys

# ---------------------------------------------------------------- constants
SCREEN_H = 900.0
INSET = 2.0          # boxes are inset by this much for the "through a box" test
OWN_INSET = 2.0      # "more than 2 pt inside one of its own end cards"
END_TOL = 2.5        # an edge end must lie within this of the box border
GAP_TAGGED = 8.0
GAP_PLAIN = 6.0
EPS = 1e-6
TITLE_X0, TITLE_W, TITLE_Y0, TITLE_Y1 = 20.0, 150.0, 12.0, 27.0
ENCL_D = 12.0
RAIL_D = 4.1
RING_D = 5.5
HOLE_MIN = 24.0
UTURN_MIN = 4.0
# the measures of close lines and framed cards
BF_NEAR = 24.0       # block frame: how far above the first / below the last card of a column a passage still counts
BF_SIDE_D = 40.0     # block frame: a side line lies within this of the cards
BF_COVER = 0.6       # block frame: share of the run's height the side lines must cover
RAIL6_D = 6.0        # close parallels (vertical): tracks closer than this
HBAR_D = 8.0         # close parallels (horizontal)
PAR_MIN = 40.0       # ... for more than this length
DETOUR_MIN = 20.0    # vertical travel beyond |y_end - y_start|
STRAIGHT_TOL = 0.5   # a line is straight when its vertical travel is at most this
CAP_ALLOW = 40.0     # the cap: allowance for widened passages
PACK_GAP = 14.0      # between two cards of a packed column
# sizes of the graph being checked (inputs of the placement; set by set_sizes for every graph)
SIZES = {"box": [34.0, 26.0], "rowH": 26.0, "rowGap": 6.0, "rowTop": 6.0, "titleW": 264.0}
SIZES_DEFAULT = dict(SIZES)
GROUP_ID = "c1_rest"


def set_sizes(graph):
    SIZES.clear()
    SIZES.update(SIZES_DEFAULT)
    if graph:
        SIZES.update(graph.get("group") or {})
        if graph.get("titleW") is not None:
            SIZES["titleW"] = float(graph["titleW"])

CFG = {"gutter": 20, "right": 0, "mark_inset": 20}
GRAPHS = []
FULL = {}            # --full: name -> the open graph behind a closed graph (roots are read from it)


def geometry(L):
    g = L.get("geom")
    W = L.get("width", 1100)
    if g:
        cw = g["colW"]
        gap = g["gap"]
        X = g.get("X") or [16 + i * (cw + gap) for i in range(5)]
        return cw, gap, X
    G, R = CFG["gutter"], CFG["right"]
    cw = max(104, min(220, (W - 32 - 4 * G - R) // 5))
    gap = min(52, max(G, (W - 32 - 5 * cw - R) // 4))
    return cw, gap, [16 + i * (cw + gap) for i in range(5)]


def min_width(G=None, R=None):
    G = CFG["gutter"] if G is None else G
    R = CFG["right"] if R is None else R
    return 32 + 5 * 104 + 4 * G + R


def is_rest(p):
    return p.get("col") == 1 and p.get("verify") in ("unmeasured", "noBranch")


def required_h(p, dense, cw, group_mode="rows"):
    if p.get("verify") == "group":
        return float(SIZES["box"][1 if dense else 0])
    if is_rest(p) and group_mode != "inline":
        return float(SIZES["rowH"])
    if p.get("h") is not None:
        return float(p["h"][1 if dense else 0])
    n = min(int(p.get("rows", 0) or 0), 400)
    per = max(1, int(math.floor((cw - CFG["mark_inset"] + 3) / 13.0)))
    k = (n + per - 1) // per if n > 0 else 0
    if dense:
        return 44.0 + max(26.0, 13.0 + 13.0 * k)
    return 56.0 + max(50.0, 32.0 + 13.0 * k)


def code_dense(graph):
    per = [0] * 5
    rest = False
    for p in graph["parts"]:
        c = p.get("col", 5)
        if c < 5:
            if is_rest(p) or p.get("verify") == "group":
                rest = True
            else:
                per[c] += 1
    if rest:
        per[1] += 1
    return max(per) > 8


def part_index(pid):
    try:
        return int(str(pid).split("_")[-1])
    except ValueError:
        return 0


def has_flag(part):
    if part is None:
        return False
    if part.get("tag", "-") not in ("-", "", None):
        return True
    return part_index(part["id"]) % 4 == 3


def rect(b):
    return (b["x"], b["y"], b["x"] + b["w"], b["y"] + b["h"])


def rects_overlap(a, b, tol=0.5):
    return (min(a[2], b[2]) - max(a[0], b[0]) > tol and
            min(a[3], b[3]) - max(a[1], b[1]) > tol)


def dist_to_border(p, r):
    x, y = p
    x0, y0, x1, y1 = r
    if x0 <= x <= x1 and y0 <= y <= y1:
        return min(x - x0, x1 - x, y - y0, y1 - y)
    dx = max(x0 - x, 0, x - x1)
    dy = max(y0 - y, 0, y - y1)
    return math.hypot(dx, dy)


def clip_param(p, q, r):
    """Liang-Barsky: (t0, t1) of segment pq inside closed rect r, or None."""
    x0, y0, x1, y1 = r
    if x1 - x0 <= 0 or y1 - y0 <= 0:
        return None
    dx, dy = q[0] - p[0], q[1] - p[1]
    t0, t1 = 0.0, 1.0
    for pk, qk in ((-dx, p[0] - x0), (dx, x1 - p[0]), (-dy, p[1] - y0), (dy, y1 - p[1])):
        if abs(pk) < EPS:
            if qk < 0:
                return None
        else:
            t = qk / pk
            if pk < 0:
                t0 = max(t0, t)
            else:
                t1 = min(t1, t)
    if t1 < t0:
        return None
    return t0, t1


def seg_through_rect(p, q, r):
    """True if segment pq passes through the open interior of rect r."""
    x0, y0, x1, y1 = r
    if x1 - x0 <= 0 or y1 - y0 <= 0:
        return False
    c = clip_param(p, q, r)
    if c is None or c[1] - c[0] <= 1e-9:
        return False
    tm = (c[0] + c[1]) / 2
    mx, my = p[0] + tm * (q[0] - p[0]), p[1] + tm * (q[1] - p[1])
    return x0 < mx < x1 and y0 < my < y1


def clip_len(p, q, r):
    c = clip_param(p, q, r)
    if c is None:
        return 0.0
    return max(0.0, c[1] - c[0]) * seg_len(p, q)


def seg_len(p, q):
    return math.hypot(q[0] - p[0], q[1] - p[1])


def poly_len(pts):
    return sum(seg_len(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def turning_bends(pts):
    tot = 0.0
    dirs = []
    for i in range(len(pts) - 1):
        if seg_len(pts[i], pts[i + 1]) > 1e-6:
            dirs.append(math.atan2(pts[i + 1][1] - pts[i][1], pts[i + 1][0] - pts[i][0]))
    for i in range(len(dirs) - 1):
        d = dirs[i + 1] - dirs[i]
        while d > math.pi:
            d -= 2 * math.pi
        while d < -math.pi:
            d += 2 * math.pi
        tot += abs(d)
    return tot / (math.pi / 2)


def corners(pts):
    """Number of direction changes (an orthogonal line: its right-angle corners)."""
    dirs = []
    for i in range(len(pts) - 1):
        dx, dy = pts[i + 1][0] - pts[i][0], pts[i + 1][1] - pts[i][1]
        if math.hypot(dx, dy) > 0.01:
            d = (round(dx / math.hypot(dx, dy), 3), round(dy / math.hypot(dx, dy), 3))
            if not dirs or dirs[-1] != d:
                dirs.append(d)
    return max(0, len(dirs) - 1)


def poly_point_at(pts, cum, s):
    s = max(0.0, min(cum[-1], s))
    for i in range(len(pts) - 1):
        if cum[i + 1] >= s - 1e-9:
            Lr = cum[i + 1] - cum[i]
            t = 0 if Lr < 1e-9 else (s - cum[i]) / Lr
            return (pts[i][0] + t * (pts[i + 1][0] - pts[i][0]),
                    pts[i][1] + t * (pts[i + 1][1] - pts[i][1]))
    return tuple(pts[-1])


def poly_locate(pts, cum, P):
    best, bs = 1e18, 0.0
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        L2 = (b[0] - a[0]) ** 2 + (b[1] - a[1]) ** 2
        t = 0 if L2 < 1e-12 else max(0, min(1, ((P[0] - a[0]) * (b[0] - a[0]) + (P[1] - a[1]) * (b[1] - a[1])) / L2))
        X = (a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1]))
        d = math.hypot(X[0] - P[0], X[1] - P[1])
        if d < best:
            best, bs = d, cum[i] + t * math.sqrt(L2)
    return bs


def seg_intersections(p, q, r, s):
    d1 = (q[0] - p[0], q[1] - p[1])
    d2 = (s[0] - r[0], s[1] - r[1])
    den = d1[0] * d2[1] - d1[1] * d2[0]
    w = (r[0] - p[0], r[1] - p[1])
    L1 = math.hypot(*d1)
    L2 = math.hypot(*d2)
    if L1 < 1e-9 or L2 < 1e-9:
        return []
    if abs(den) < 1e-9 * L1 * L2:
        cross = w[0] * d1[1] - w[1] * d1[0]
        if abs(cross) / L1 > 0.5:
            return []
        tr = (w[0] * d1[0] + w[1] * d1[1]) / (L1 * L1)
        ts = ((s[0] - p[0]) * d1[0] + (s[1] - p[1]) * d1[1]) / (L1 * L1)
        lo, hi = max(0.0, min(tr, ts)), min(1.0, max(tr, ts))
        if hi - lo > 1e-9:
            return [("overlap", (hi - lo) * L1, (p[0] + lo * d1[0], p[1] + lo * d1[1]))]
        if abs(hi - lo) <= 1e-9:
            return [(p[0] + lo * d1[0], p[1] + lo * d1[1])]
        return []
    t = (w[0] * d2[1] - w[1] * d2[0]) / den
    u = (w[0] * d1[1] - w[1] * d1[0]) / den
    e = 1e-9
    if -e <= t <= 1 + e and -e <= u <= 1 + e:
        return [(p[0] + t * d1[0], p[1] + t * d1[1])]
    return []


def angle_in_ccw_arc(a, start, end):
    two = 2 * math.pi
    return 1e-3 < (a - start) % two < (end - start) % two - 1e-3


def classify_touch(A, B, P, r=3.0):
    out = []
    for E in (A, B):
        s = poly_locate(E["pts"], E["cum"], P)
        Lr = E["cum"][-1]
        if s < r * 0.999 or s > Lr - r * 0.999:
            return "touch"
        p1 = poly_point_at(E["pts"], E["cum"], s - r)
        p2 = poly_point_at(E["pts"], E["cum"], s + r)
        out.append((math.atan2(p1[1] - P[1], p1[0] - P[0]), math.atan2(p2[1] - P[1], p2[0] - P[0])))
    (a1, a2), (b1, b2) = out
    for x in (a1, a2):
        for y in (b1, b2):
            d = abs((x - y + math.pi) % (2 * math.pi) - math.pi)
            if d < math.radians(4):
                return "merge"
    in1 = angle_in_ccw_arc(b1, a1, a2)
    in2 = angle_in_ccw_arc(b2, a1, a2)
    return "cross" if in1 != in2 else "touch"


def bbox(pts):
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return (min(xs), min(ys), max(xs), max(ys))


def bbox_hit(a, b, pad=0.5):
    return a[0] <= b[2] + pad and b[0] <= a[2] + pad and a[1] <= b[3] + pad and b[1] <= a[3] + pad


def union_len(iv):
    iv = sorted(i for i in iv if i[1] > i[0])
    tot, cur0, cur1 = 0.0, None, None
    for a, b in iv:
        if cur1 is None or a > cur1:
            if cur1 is not None:
                tot += cur1 - cur0
            cur0, cur1 = a, b
        else:
            cur1 = max(cur1, b)
    if cur1 is not None:
        tot += cur1 - cur0
    return tot


def overlap_iv(p, q, r, s):
    """Collinear overlap of two orthogonal segments as (key, lo, hi); key = orientation and coordinate."""
    if abs(p[1] - q[1]) <= 0.01:
        lo = max(min(p[0], q[0]), min(r[0], s[0]))
        hi = min(max(p[0], q[0]), max(r[0], s[0]))
        return (("h", round(p[1] * 2) / 2), lo, hi)
    if abs(p[0] - q[0]) <= 0.01:
        lo = max(min(p[1], q[1]), min(r[1], s[1]))
        hi = min(max(p[1], q[1]), max(r[1], s[1]))
        return (("v", round(p[0] * 2) / 2), lo, hi)
    return (("d", round(p[0]), round(p[1])), 0.0, 0.0)


def union_keyed(ivs):
    by = {}
    for k, lo, hi in ivs:
        by.setdefault(k, []).append((lo, hi))
    return sum(union_len(v) for v in by.values())


def label_target(lb):
    if lb.get("target") is not None:
        return lb["target"]
    e = lb.get("edge")
    if e and len(e) == 2:
        return e[1]
    return None


# ---------------------------------------------------------------- checking
VKINDS = ("missing_graph", "group_box", "column_overlap", "column_too_close", "box_outside_column",
          "box_wrong_column", "card_in_band", "missing_box", "extra_box", "duplicate_box",
          "missing_edge", "extra_edge", "edge_bad_points", "edge_through_box",
          "label_overlaps_box", "label_overlaps_label", "edge_not_from_caller",
          "edge_not_to_callee",
          # later items
          "label_count", "label_extra", "edge_inside_own", "over_band_title", "card_height",
          "card_width", "diagonal_segment")


def check_layout(graph, L):
    V = {k: [] for k in VKINDS}
    warnings = []
    bad_boxes, bad_edges, bad_labels = set(), set(), set()
    name = L.get("name")
    W = L.get("width", 1100)
    dense = bool(L.get("dense", False))
    group_mode = L.get("group", "rows")
    cw, cg, X = geometry(L)
    if graph is None:
        V["missing_graph"].append(name)
        graph = {"parts": [], "edges": []}
    set_sizes(graph)
    parts = {p["id"]: p for p in graph["parts"]}
    order = {p["id"]: k for k, p in enumerate(graph["parts"])}
    closed = any(p.get("verify") == "group" for p in graph["parts"])
    boxes = {}
    for b in L.get("boxes", []):
        if b["id"] in boxes:
            V["duplicate_box"].append(b["id"])
            bad_boxes.add(b["id"])
        boxes[b["id"]] = b
    rows_open = [boxes[p["id"]] for p in graph["parts"] if is_rest(p) and p["id"] in boxes]
    if not closed and group_mode != "inline" and GROUP_ID not in parts and (rows_open or GROUP_ID in boxes):
        # the open layout: the group box stands right above the first row; then it is set aside
        gb = boxes.pop(GROUP_ID, None)
        first = min(rows_open, key=lambda b: b["y"]) if rows_open else None
        gh = float(SIZES["box"][1 if dense else 0])
        if gb is None:
            V["group_box"].append(["missing"])
        elif first is None:
            V["group_box"].append(["no rows under it"])
        elif (abs(gb["x"] - X[1]) > 0.5 or abs(gb["w"] - cw) > 0.5 or abs(gb["h"] - gh) > 0.5
              or abs(gb["y"] + gb["h"] + float(SIZES["rowTop"]) - first["y"]) > 0.5):
            V["group_box"].append([gb["x"], gb["y"], gb["w"], gb["h"], "first row at", first["y"]])
        else:
            above = [b for b in boxes.values() if b["col"] == 1 and b["y"] < gb["y"] and not is_rest(parts.get(b["id"]) or {})]
            if above and gb["y"] - max(b["y"] + b["h"] for b in above) < PACK_GAP - 1e-6:
                V["group_box"].append(["too close to the method above", gb["y"]])
        L = dict(L)
        L["boxes"] = [b for b in L.get("boxes", []) if b["id"] != GROUP_ID]
    for pid, p in parts.items():
        if pid not in boxes:
            V["missing_box"].append(pid)
    for bid in boxes:
        if bid not in parts:
            V["extra_box"].append(bid)
            bad_boxes.add(bid)
    band = L.get("band")

    for bid, b in boxes.items():
        p = parts.get(bid)
        c = b["col"]
        if p is not None and p["col"] != c:
            V["box_wrong_column"].append(bid)
            bad_boxes.add(bid)
        if c <= 4:
            x0 = X[c]
            if b["x"] < x0 - 0.5 or b["x"] + b["w"] > x0 + cw + 0.5:
                V["box_outside_column"].append(bid)
                bad_boxes.add(bid)
            if band is not None and b["y"] + b["h"] > band["y"] + 0.5:
                V["card_in_band"].append(bid)
                bad_boxes.add(bid)
        else:
            ok = any(X[i] - 0.5 <= b["x"] and b["x"] + b["w"] <= X[i] + cw + 0.5 for i in range(5))
            if band is not None and (b["y"] < band["y"] - 0.5 or b["y"] + b["h"] > band["y"] + band["h"] + 0.5):
                ok = False
            if not ok:
                V["box_outside_column"].append(bid)
                bad_boxes.add(bid)
        if p is not None:
            eh = required_h(p, dense, cw, group_mode)
            if abs(b["h"] - eh) > 0.5:
                V["card_height"].append([bid, b["h"], eh])
                bad_boxes.add(bid)
            if abs(b["w"] - cw) > 0.5:
                V["card_width"].append([bid, b["w"], cw])
                bad_boxes.add(bid)

    groups = {}
    for bid, b in boxes.items():
        key = b["col"] if b["col"] <= 4 else ("band", round(b["x"]))
        groups.setdefault(key, []).append(b)
    gaps_under_14 = 0
    for key, bs in groups.items():
        bs.sort(key=lambda b: (b["y"], b["x"]))
        for i in range(len(bs)):
            for j in range(i + 1, len(bs)):
                a, c = bs[i], bs[j]
                if c["y"] > a["y"] + a["h"] + 50:
                    break
                if rects_overlap(rect(a), rect(c), tol=0.0):
                    V["column_overlap"].append([a["id"], c["id"]])
                    bad_boxes.update((a["id"], c["id"]))
                    continue
                if j == i + 1:
                    gap = c["y"] - (a["y"] + a["h"])
                    both_rows = is_rest(parts.get(a["id"]) or {}) and is_rest(parts.get(c["id"]) or {})
                    if gap < 14 - 0.75 - 1e-6 and not both_rows:
                        gaps_under_14 += 1
                    need = GAP_TAGGED if has_flag(parts.get(c["id"])) else GAP_PLAIN
                    if both_rows:
                        need = float(SIZES["rowGap"])       # two rows of the group: the gap the graph gives (6)
                    if gap < need - 1e-6:
                        V["column_too_close"].append([a["id"], c["id"], round(gap, 2), need])
                        bad_boxes.update((a["id"], c["id"]))

    want, have = {}, {}
    for e in graph["edges"]:
        k = (e["from"], e["to"])
        want[k] = want.get(k, 0) + 1
    for e in L.get("edges", []):
        k = (e["from"], e["to"])
        have[k] = have.get(k, 0) + 1
    for k, n in want.items():
        if have.get(k, 0) < n:
            V["missing_edge"].append(list(k))
    for k, n in have.items():
        if n > want.get(k, 0):
            V["extra_edge"].append(list(k))
            bad_edges.add(k)

    title = None
    if band is not None:
        title = (TITLE_X0, band["y"] + TITLE_Y0, TITLE_X0 + float(SIZES["titleW"]), band["y"] + TITLE_Y1)

    boxlist = [(bid, rect(b)) for bid, b in boxes.items()]
    E = []
    for idx, e in enumerate(L.get("edges", [])):
        k = (e["from"], e["to"])
        pts = [tuple(map(float, p)) for p in e.get("points", [])]
        if len(pts) < 2 or poly_len(pts) < 1e-6:
            V["edge_bad_points"].append(list(k))
            bad_edges.add(k)
            continue
        fb, tb = boxes.get(e["from"]), boxes.get(e["to"])
        if fb is None or dist_to_border(pts[0], rect(fb)) > END_TOL:
            V["edge_not_from_caller"].append(list(k))
            bad_edges.add(k)
        if tb is None or dist_to_border(pts[-1], rect(tb)) > END_TOL:
            V["edge_not_to_callee"].append(list(k))
            bad_edges.add(k)
        for i in range(len(pts) - 1):
            p, q = pts[i], pts[i + 1]
            if abs(p[0] - q[0]) > 0.01 and abs(p[1] - q[1]) > 0.01:
                V["diagonal_segment"].append([k[0], k[1], i])
                bad_edges.add(k)
                break
        own = []
        for ob in {k[0], k[1]}:
            bb = boxes.get(ob)
            if bb is None:
                continue
            r = rect(bb)
            ri = (r[0] + OWN_INSET, r[1] + OWN_INSET, r[2] - OWN_INSET, r[3] - OWN_INSET)
            if any(seg_through_rect(pts[i], pts[i + 1], ri) for i in range(len(pts) - 1)):
                own.append(ob)
        if own:
            V["edge_inside_own"].append([k[0], k[1], own])
            bad_edges.add(k)
        if title and any(seg_through_rect(pts[i], pts[i + 1], title) for i in range(len(pts) - 1)):
            V["over_band_title"].append(["edge", k[0], k[1]])
            bad_edges.add(k)
        ebb = bbox(pts)
        hit = []
        for bid, r in boxlist:
            if bid in k:
                continue
            ri = (r[0] + INSET, r[1] + INSET, r[2] - INSET, r[3] - INSET)
            if not bbox_hit(ebb, ri, 0):
                continue
            for i in range(len(pts) - 1):
                if seg_through_rect(pts[i], pts[i + 1], ri):
                    hit.append(bid)
                    break
        if hit:
            V["edge_through_box"].append([k[0], k[1], hit[:5]])
            bad_edges.add(k)
            bad_boxes.update(hit)
        cum = [0.0]
        for i in range(len(pts) - 1):
            cum.append(cum[-1] + seg_len(pts[i], pts[i + 1]))
        E.append({"k": k, "pts": pts, "cum": cum, "bb": ebb, "i": idx})

    labels = L.get("labels", []) or []
    for i, lb in enumerate(labels):
        lr = rect(lb)
        for bid, r in boxlist:
            if rects_overlap(lr, r):
                V["label_overlaps_box"].append([label_target(lb), bid])
                bad_labels.add(i)
        for j in range(i + 1, len(labels)):
            if rects_overlap(lr, rect(labels[j])):
                V["label_overlaps_label"].append([label_target(lb), label_target(labels[j])])
                bad_labels.update((i, j))
        if title and rects_overlap(lr, title, tol=0.0):
            V["over_band_title"].append(["label", label_target(lb)])
            bad_labels.add(i)
    # labels: once per band card (per distinct text)
    texts = {}
    for e in graph["edges"]:
        if e.get("label"):
            texts.setdefault(e["to"], set()).add(e["label"])
    by_t = {}
    for i, lb in enumerate(labels):
        by_t.setdefault(label_target(lb), []).append(i)
    for t, ts in texts.items():
        got = by_t.get(t, [])
        if any("text" in labels[i] for i in got):
            per = {}
            for i in got:
                per[labels[i].get("text")] = per.get(labels[i].get("text"), 0) + 1
            okk = all(per.get(x, 0) == 1 for x in ts) and sum(per.values()) == len(ts)
        else:
            okk = len(got) == len(ts)
        if not okk:
            V["label_count"].append([t, len(got), len(ts)])
            bad_labels.update(got)
    for t, got in by_t.items():
        if t not in texts:
            V["label_extra"].append([t, len(got)])
            bad_labels.update(got)

    Q, enclosed_ids = quality(graph, L, boxes, parts, order, E, labels, W, dense, cw, X)
    marks = {"bf": Q.pop("_bf"), "par": Q.pop("_par"), "det": Q.pop("_det")}
    Q["gaps_under_14"] = gaps_under_14
    Q["dense_vs_code"] = int(bool(graph["parts"]) and code_dense(graph) != dense)
    Q["closed_graph"] = closed
    vcount = {k: len(v) for k, v in V.items()}
    vtotal = sum(vcount.values())
    return {"name": name, "valid": vtotal == 0, "validity_total": vtotal,
            "validity": vcount, "validity_detail": {k: v[:6] for k, v in V.items() if v},
            "quality": Q, "warnings": warnings[:8], "warnings_count": len(warnings)}, \
        (bad_boxes, bad_edges, bad_labels, enclosed_ids, marks)


def segs_of(E):
    """(edge, i, p, q, orient) for every non-null segment; orient 'h', 'v' or 'd'."""
    out = []
    for e in E:
        pts = e["pts"]
        for i in range(len(pts) - 1):
            p, q = pts[i], pts[i + 1]
            if seg_len(p, q) < 1e-6:
                continue
            o = "h" if abs(p[1] - q[1]) <= 0.01 else ("v" if abs(p[0] - q[0]) <= 0.01 else "d")
            out.append((e, i, p, q, o))
    return out


def quality(graph, L, boxes, parts, order, E, labels, W, dense, cw, X):
    Q = {}
    col = {p["id"]: p["col"] for p in graph["parts"]}
    main = [b for b in boxes.values() if b["col"] <= 4]
    allb = list(boxes.values())
    band = L.get("band")
    top0 = min([b["y"] for b in main] or [0.0])
    Q["height_cols"] = round(max([b["y"] + b["h"] for b in main] or [0]) - top0, 1)
    tot = max([b["y"] + b["h"] for b in allb] or [0])
    if band:
        tot = max(tot, band["y"] + band["h"])
    Q["height_total"] = round(tot - top0, 1)
    S = segs_of(E)
    H = [s for s in S if s[4] == "h"]
    Vs = [s for s in S if s[4] == "v"]

    def spans(y, x0, x1, lo, hi):
        """a horizontal segment at y spanning [x0, x1], with lo < y < hi"""
        for (e, i, p, q, o) in H:
            if lo < p[1] < hi and min(p[0], q[0]) <= x0 + 1 and max(p[0], q[0]) >= x1 - 1:
                return True
        return False

    # holes and top slack
    holes, slack = {}, {}
    hole_sum = excess = 0.0
    hl_n = hl_pt = he_n = he_pt = 0.0
    lo_n = lo_pt = 0.0
    for c in range(5):
        bs = sorted([b for b in main if b["col"] == c], key=lambda b: b["y"])
        if not bs:
            continue
        slack[str(c)] = round(bs[0]["y"] - top0, 1)
        biggest = 0.0
        cur = bs[0]["y"] + bs[0]["h"]
        for d in bs[1:]:
            g = d["y"] - cur
            biggest = max(biggest, g)
            excess += max(0.0, g - 24.0)
            if g > HOLE_MIN:
                if spans(None, X[c], X[c] + cw, cur, d["y"]):
                    hl_n += 1
                    hl_pt += g
                else:
                    he_n += 1
                    he_pt += g
            cur = max(cur, d["y"] + d["h"])
        holes[str(c)] = round(biggest, 1)
        hole_sum += biggest
        # xm lineonly_holes (columns 2-4, >= 120 pt, from the top)
        if c >= 2:
            cur = top0
            for b in bs:
                if b["y"] - cur >= 120 and spans(None, X[c], X[c] + cw, cur, b["y"]):
                    lo_n += 1
                    lo_pt += b["y"] - cur
                cur = max(cur, b["y"] + b["h"])
    Q["holes_by_col"] = holes
    Q["holes_sum"] = round(hole_sum, 1)
    Q["holes_excess_over_24"] = round(excess, 1)
    Q["holes_line_n"] = int(hl_n)
    Q["holes_line_pt"] = round(hl_pt, 1)
    Q["holes_empty_n"] = int(he_n)
    Q["holes_empty_pt"] = round(he_pt, 1)
    Q["lineonly_holes"] = int(lo_n)
    Q["lineonly_pt"] = round(lo_pt, 1)
    Q["top_slack_by_col"] = slack
    Q["top_slack_sum"] = round(sum(slack.values()), 1)

    # crossings / shared
    crossings, touches, foreign_overlap, fanout_overlap = 0, 0, 0.0, 0.0
    ov_iv = {"f": [], "o": []}
    cpts = []
    for i in range(len(E)):
        A = E[i]
        for j in range(i + 1, len(E)):
            B = E[j]
            if not bbox_hit(A["bb"], B["bb"]):
                continue
            same = A["k"][0] == B["k"][0] or A["k"][1] == B["k"][1]
            fan = A["k"][0] == B["k"][0] and A["k"][1] != B["k"][1]
            pts_found = []
            ov = 0.0
            ivs = []
            for a in range(len(A["pts"]) - 1):
                p, q = A["pts"][a], A["pts"][a + 1]
                sb = (min(p[0], q[0]), min(p[1], q[1]), max(p[0], q[0]), max(p[1], q[1]))
                for b in range(len(B["pts"]) - 1):
                    r, s = B["pts"][b], B["pts"][b + 1]
                    if not bbox_hit(sb, (min(r[0], s[0]), min(r[1], s[1]), max(r[0], s[0]), max(r[1], s[1]))):
                        continue
                    for Xp in seg_intersections(p, q, r, s):
                        if Xp and Xp[0] == "overlap":
                            ov += Xp[1]
                            ivs.append(overlap_iv(p, q, r, s))
                            continue
                        if not any(abs(Xp[0] - Y[0]) < 1.0 and abs(Xp[1] - Y[1]) < 1.0 for Y in pts_found):
                            pts_found.append(Xp)
            if ov > 0.5 and not same:
                foreign_overlap += ov
                ov_iv["f"].extend(ivs)
            if ov > 0.5 and fan:
                fanout_overlap += ov
                ov_iv["o"].extend(ivs)
            for P in pts_found:
                if ((math.hypot(P[0] - A["pts"][0][0], P[1] - A["pts"][0][1]) < 1.0 and
                     math.hypot(P[0] - B["pts"][0][0], P[1] - B["pts"][0][1]) < 1.0) or
                        (math.hypot(P[0] - A["pts"][-1][0], P[1] - A["pts"][-1][1]) < 1.0 and
                         math.hypot(P[0] - B["pts"][-1][0], P[1] - B["pts"][-1][1]) < 1.0)):
                    continue
                kind = classify_touch(A, B, P)
                if kind == "cross":
                    crossings += 1
                    if not any(abs(P[0] - Y[0]) < 1.0 and abs(P[1] - Y[1]) < 1.0 for Y in cpts):
                        cpts.append(P)
                elif kind == "touch" and not same:
                    touches += 1
    Q["crossings"] = crossings
    Q["crossing_points"] = len(cpts)
    Q["touches_foreign"] = touches
    Q["shared_track_foreign_len"] = round(foreign_overlap, 1)
    Q["shared_len"] = round(union_keyed(ov_iv["f"]), 1)
    Q["shared_fanout_len"] = round(union_keyed(ov_iv["o"]), 1)

    lens = [e["cum"][-1] for e in E]
    Q["edge_len_total"] = round(sum(lens), 1)
    Q["edge_len_max"] = round(max(lens or [0]), 1)

    # up, bends, u-turns, callee offsets
    up, rise, rise_tot = 0, 0.0, 0.0
    bends, nb = [], []
    callers = {}
    uturn = 0
    for e in E:
        f, t = boxes.get(e["k"][0]), boxes.get(e["k"][1])
        bends.append(turning_bends(e["pts"]))
        nb.append(corners(e["pts"]))
        dirs = []
        for a, c in zip(e["pts"], e["pts"][1:]):
            dy = c[1] - a[1]
            if abs(dy) > UTURN_MIN:
                dirs.append(1 if dy > 0 else -1)
        if any(d1 != d2 for d1, d2 in zip(dirs, dirs[1:])):
            uturn += 1
        if not f or not t:
            continue
        fc, tc = f["y"] + f["h"] / 2, t["y"] + t["h"] / 2
        if fc - tc > f["h"] / 2:
            up += 1
            rise = max(rise, fc - tc)
            rise_tot += fc - tc
        if f["col"] >= 1 and t["col"] <= 4:
            callers.setdefault(e["k"][1], []).append(fc)
    Q["edges_up"] = up
    Q["up_lines"] = up
    Q["edge_rise_max"] = round(rise, 1)
    Q["up_rise_max"] = Q["edge_rise_max"]
    Q["up_rise_total"] = round(rise_tot, 1)
    Q["uturn_lines"] = uturn
    offs = []
    for cid, cys in callers.items():
        t = boxes[cid]
        offs.append((abs(t["y"] + t["h"] / 2 - sum(cys) / len(cys)), cid))
    offs.sort(reverse=True)
    Q["callee_offset_mean"] = round(sum(o for o, _ in offs) / len(offs), 1) if offs else 0.0
    Q["callee_offset_max"] = round(offs[0][0], 1) if offs else 0.0
    Q["callee_offset_worst"] = [[c, round(o, 1)] for o, c in offs[:3]]
    Q["bends_mean"] = round(sum(bends) / len(bends), 2) if bends else 0.0
    Q["bends_max"] = round(max(bends or [0]), 2)
    Q["bends_total"] = sum(nb)
    Q["bends_per_line"] = round(sum(nb) / len(nb), 2) if nb else 0.0
    Q["bends_line_max"] = max(nb or [0])

    # first screen
    area = 0.0
    for b in allb:
        y0, y1 = max(top0, b["y"]), min(top0 + SCREEN_H, b["y"] + b["h"])
        if y1 > y0:
            area += (y1 - y0) * b["w"]
    Q["first_screen_card_area"] = round(area / (W * SCREEN_H), 3)
    Q["first_screen_cards_cols"] = round(sum(1 for b in main if b["y"] - top0 < SCREEN_H) / len(main), 3) if main else 1.0
    Q["first_screen_cards_all"] = round(sum(1 for b in allb if b["y"] - top0 < SCREEN_H) / len(allb), 3) if allb else 1.0
    Q["first_screen_n"] = sum(1 for b in main if b["y"] - top0 < SCREEN_H)
    Q["cards_cols_n"] = len(main)
    Q["first_screen_frac"] = Q["first_screen_cards_cols"]

    c1 = sorted([b for b in main if b["col"] == 1], key=lambda b: (b["y"], b["x"]))
    model = sorted([pid for pid, p in parts.items() if p["col"] == 1], key=lambda x: order[x])
    Q["col1_order_ok"] = [b["id"] for b in c1] == model

    lab_t = set(label_target(lb) for lb in labels)
    Q["labels_wanted"] = len(set(e["to"] for e in graph["edges"] if e.get("label")))
    Q["labels_missing"] = sum(1 for t in set(e["to"] for e in graph["edges"] if e.get("label")) if t not in lab_t)
    Q["labels_placed"] = len(labels)
    Q["selection_independent"] = "n/a"

    # ---- ladder: per (callee, crossed column) distinct heights
    lad = {}
    for e in E:
        a, b = e["k"]
        ca, cb = col.get(a), col.get(b)
        if ca is None or cb is None:
            continue
        for j in range(ca + 1, min(cb, 5)):
            ys = []
            for i in range(len(e["pts"]) - 1):
                p, q = e["pts"][i], e["pts"][i + 1]
                if abs(p[1] - q[1]) <= 0.01 and min(p[0], q[0]) <= X[j] + 1 and max(p[0], q[0]) >= X[j] + cw - 1:
                    ys.append(p[1])
            for y in ys:
                lst = lad.setdefault((b, j), [])
                if not any(abs(y - z) < 1.0 for z in lst):
                    lst.append(y)
    lex = sum(len(v) - 1 for v in lad.values())
    worst = sorted(((len(v), k) for k, v in lad.items()), reverse=True)
    Q["ladder_extra"] = lex
    Q["ladder_pairs"] = sum(1 for v in lad.values() if len(v) > 1)
    Q["ladder_worst"] = [[k[0], k[1], n] for n, k in worst[:3] if n > 1]
    Q["ladder_max"] = worst[0][0] if worst else 0

    # ---- enclosed cards
    enclosed_ids = []
    e4 = 0
    for bid, bx in boxes.items():
        x0, y0, x1, y1 = rect(bx)
        sides = {"t": [], "b": [], "l": [], "r": []}
        for (e, i, p, q, o) in S:
            if bid in e["k"]:
                continue
            if o == "h":
                y = p[1]
                lo, hi = max(min(p[0], q[0]), x0), min(max(p[0], q[0]), x1)
                if hi <= lo:
                    continue
                if -0.01 <= y0 - y <= ENCL_D:
                    sides["t"].append((lo, hi))
                if -0.01 <= y - y1 <= ENCL_D:
                    sides["b"].append((lo, hi))
            elif o == "v":
                x = p[0]
                lo, hi = max(min(p[1], q[1]), y0), min(max(p[1], q[1]), y1)
                if hi <= lo:
                    continue
                if -0.01 <= x0 - x <= ENCL_D:
                    sides["l"].append((lo, hi))
                if -0.01 <= x - x1 <= ENCL_D:
                    sides["r"].append((lo, hi))
        n = 0
        for s, iv in sides.items():
            full = (x1 - x0) if s in "tb" else (y1 - y0)
            if full > 0 and union_len(iv) > 0.5 * full:
                n += 1
        if n >= 3:
            enclosed_ids.append(bid)
            if n == 4:
                e4 += 1
    Q["enclosed"] = len(enclosed_ids)
    Q["enclosed4"] = e4
    Q["enclosed_ids"] = sorted(enclosed_ids)[:12]

    # ---- rails (vertical; horizontal for information)
    def rails(seglist, axis):
        rs = []
        for (e, i, p, q, o) in seglist:
            if axis == "v":
                rs.append((p[0], min(p[1], q[1]), max(p[1], q[1]), e["k"]))
            else:
                rs.append((p[1], min(p[0], q[0]), max(p[0], q[0]), e["k"]))
        rs.sort(key=lambda r: r[0])
        tot = 0.0
        for a in range(len(rs)):
            x, a0, a1, ka = rs[a]
            for b in range(a + 1, len(rs)):
                x2, b0, b1, kb = rs[b]
                if x2 - x >= RAIL_D:
                    break
                if x2 - x < 0.01 or ka[0] == kb[0] or ka[1] == kb[1]:
                    continue
                ov = min(a1, b1) - max(a0, b0)
                if ov > 0:
                    tot += ov
        return tot
    Q["rails_v_len"] = round(rails(Vs, "v"), 1)
    Q["rails_h_len"] = round(rails(H, "h"), 1)
    Q["rail_len"] = Q["rails_v_len"]

    # ---- ring: line length within 5.5 pt outside a card not its end
    ring = 0.0
    for (e, i, p, q, o) in S:
        sb = (min(p[0], q[0]), min(p[1], q[1]), max(p[0], q[0]), max(p[1], q[1]))
        for bid, bx in boxes.items():
            if bid in e["k"]:
                continue
            r = rect(bx)
            rr = (r[0] - RING_D, r[1] - RING_D, r[2] + RING_D, r[3] + RING_D)
            if not bbox_hit(sb, rr, 0):
                continue
            ring += max(0.0, clip_len(p, q, rr) - clip_len(p, q, r))
    Q["ring_len"] = round(ring, 1)
    Q["hug_len"] = Q["ring_len"]

    # ---- extras
    cb = {}
    for e in graph["edges"]:
        if e["from"] in col and e["to"] in col and col[e["from"]] < col[e["to"]] <= 4:
            cb.setdefault(e["to"], []).append(e["from"])
    ca = fs = c24 = fa = 0
    for b in allb:
        if 2 <= b["col"] <= 4:
            c24 += 1
            if b["y"] - top0 < SCREEN_H:
                fs += 1
            cs = [boxes[c] for c in cb.get(b["id"], []) if c in boxes]
            if cs and b["y"] + b["h"] <= min(c["y"] for c in cs):
                ca += 1
        if b["col"] == 3:
            fan = [boxes[e["to"]] for e in graph["edges"] if e["from"] == b["id"] and col.get(e["to"]) == 4 and e["to"] in boxes]
            if fan and min(f["y"] for f in fan) < b["y"] - 24:
                fa += 1
    Q["callee_above"] = ca
    Q["fan_above"] = fa
    Q["fs_c24"] = fs
    Q["c24"] = c24
    Q["off_page"] = sum(1 for e in E if max(p[0] for p in e["pts"]) > W - 8 + 0.5 or min(p[0] for p in e["pts"]) < 8 - 0.5)
    Q["width_bad"] = sum(1 for b in allb if abs(b["w"] - cw) > 0.5)
    Q["self_or_left"] = sum(1 for e in graph["edges"] if e["from"] == e["to"] or
                            (e["from"] in col and e["to"] in col and col[e["to"]] < col[e["from"]]))
    quality3(Q, graph, L, boxes, parts, E, H, Vs, dense, cw, X)
    return Q, set(enclosed_ids)


# ---------------------------------------------------------------- quality: close lines, framed cards
def merge_iv(iv):
    """Union of intervals as a sorted list of disjoint (lo, hi)."""
    out = []
    for a, b in sorted(i for i in iv if i[1] > i[0]):
        if out and a <= out[-1][1] + 1e-9:
            if b > out[-1][1]:
                out[-1] = (out[-1][0], b)
        else:
            out.append((a, b))
    return out


def foreign(ka, kb):
    """Two lines belong to different nets: another callee AND another caller (one callee = one net, the fan out of
    one caller = one family)."""
    return ka[0] != kb[0] and ka[1] != kb[1]


def close_parallels(seglist, axis, dist, minlen):
    """Tracks (all segments on one coordinate) of different nets that run closer than dist for more than minlen.
    Returns (stretches, raw): stretches = [(c_a, c_b, lo, hi)], every stretch of a PAIR OF TRACKS once however many
    lines share the two tracks; raw = the same summed over pairs of lines (the way rails_v_len counts)."""
    tracks = {}
    for (e, i, p, q, o) in seglist:
        if axis == "v":
            c, lo, hi = p[0], min(p[1], q[1]), max(p[1], q[1])
        else:
            c, lo, hi = p[1], min(p[0], q[0]), max(p[0], q[0])
        tracks.setdefault(round(c, 2), {}).setdefault(e["k"], []).append((lo, hi))
    for c in tracks:
        tracks[c] = [(k, merge_iv(iv)) for k, iv in tracks[c].items()]
    cs = sorted(tracks)
    out, raw = [], 0.0
    for a in range(len(cs)):
        for b in range(a + 1, len(cs)):
            d = cs[b] - cs[a]
            if d >= dist - 1e-9:
                break
            if d < 0.01:
                continue
            iv = []
            for ka, la in tracks[cs[a]]:
                for kb, lb in tracks[cs[b]]:
                    if not foreign(ka, kb):
                        continue
                    for a0, a1 in la:
                        for b0, b1 in lb:
                            lo, hi = max(a0, b0), min(a1, b1)
                            if hi > lo:
                                iv.append((lo, hi))
                                if hi - lo > minlen:
                                    raw += hi - lo
            for lo, hi in merge_iv(iv):
                if hi - lo > minlen:
                    out.append((cs[a], cs[b], lo, hi))
    return out, raw


def bundles(stretches):
    """Tracks chained by close-parallel stretches at one height.  Returns (largest chain, length where a chain
    holds 3 or more tracks, [coordinate of the largest chain's first track, height, tracks])."""
    ys = sorted(set(y for s in stretches for y in (s[2], s[3])))
    bmax, blen, at = 0, 0.0, None
    for y0, y1 in zip(ys, ys[1:]):
        if y1 - y0 <= 1e-9:
            continue
        ym = (y0 + y1) / 2
        par = {}

        def find(x):
            while par[x] != x:
                par[x] = par[par[x]]
                x = par[x]
            return x
        for s in stretches:
            if s[2] < ym < s[3]:
                for x in (s[0], s[1]):
                    par.setdefault(x, x)
                ra, rb = find(s[0]), find(s[1])
                if ra != rb:
                    par[ra] = rb
        comp = {}
        for x in par:
            comp.setdefault(find(x), []).append(x)
        for c in comp.values():
            if len(c) > bmax:
                bmax, at = len(c), [min(c), round(y0, 1), len(c)]
            if len(c) >= 3:
                blen += y1 - y0
    return bmax, blen, at


def packed_height(bs, parts, dense, group_mode):
    """Height of one column packed to the top: card heights + 14 between them.  The opened group as rule P1 lays
    it out: its caption (34, dense 26) 14 under the last contract method, 6, then the rows 8 apart."""
    if not bs:
        return 0.0
    gh = float(SIZES["box"][1 if dense else 0])
    rows = [group_mode != "inline" and is_rest(parts.get(b["id"]) or {}) for b in bs]
    tot = sum(b["h"] for b in bs)
    if rows[0]:
        tot += gh + float(SIZES["rowTop"])
    for i in range(1, len(bs)):
        if rows[i] and rows[i - 1]:
            tot += float(SIZES["rowGap"])
        elif rows[i]:
            tot += PACK_GAP + gh + float(SIZES["rowTop"])
        else:
            tot += PACK_GAP
    return tot


def block_frames(boxes, H, Vs, cw, X):
    """Runs of consecutive cards of one column boxed by lines that are not their own.
    Returns the list of runs flagged on >= 3 sides (both horizontals and a side), every run, not only the largest:
    {col, i, j, ids, y0, y1, top, bottom, left, right, sides}."""
    out = []
    for c in range(1, 5):
        bs = sorted([b for b in boxes.values() if b["col"] == c], key=lambda b: b["y"])
        n = len(bs)
        if not n:
            continue
        x0, x1 = X[c], X[c] + cw
        hs = []
        for (e, i, p, q, o) in H:
            if min(p[0], q[0]) <= x0 + 1 and max(p[0], q[0]) >= x1 - 1:
                hs.append((p[1], e["k"]))
        if len(hs) < 2:
            continue
        # slot g = the gap above card g (g = n: under the last card)
        slots = []
        for g in range(n + 1):
            if g == 0:
                lo, hi = bs[0]["y"] - BF_NEAR, bs[0]["y"]
            elif g == n:
                lo, hi = bs[-1]["y"] + bs[-1]["h"], bs[-1]["y"] + bs[-1]["h"] + BF_NEAR
            else:
                lo, hi = bs[g - 1]["y"] + bs[g - 1]["h"], bs[g]["y"]
            slots.append([(y, k) for y, k in hs if lo - 0.01 <= y <= hi + 0.01])
        lo_l = max(x0 - BF_SIDE_D, X[c - 1] + cw)
        hi_r = min(x1 + BF_SIDE_D, X[c + 1]) if c < 4 else x1 + BF_SIDE_D
        vl, vr = [], []
        for (e, i, p, q, o) in Vs:
            x = p[0]
            if lo_l - 0.01 <= x < x0:
                vl.append((min(p[1], q[1]), max(p[1], q[1]), e["k"]))
            elif x1 < x <= hi_r + 0.01:
                vr.append((min(p[1], q[1]), max(p[1], q[1]), e["k"]))

        def cover(vs, ids, y0, y1):
            iv = [(max(a, y0), min(b, y1)) for a, b, k in vs if k[0] not in ids and k[1] not in ids]
            return sum(b - a for a, b in merge_iv(iv)) / (y1 - y0) if y1 > y0 else 0.0
        for i in range(n):
            if not slots[i]:
                continue
            for j in range(i, n):
                if not slots[j + 1]:
                    continue
                ids = set(b["id"] for b in bs[i:j + 1])
                top = [y for y, k in slots[i] if k[0] not in ids and k[1] not in ids]
                bot = [y for y, k in slots[j + 1] if k[0] not in ids and k[1] not in ids]
                if not top or not bot:
                    continue
                y0, y1 = bs[i]["y"], bs[j]["y"] + bs[j]["h"]
                cl, cr = cover(vl, ids, y0, y1), cover(vr, ids, y0, y1)
                sides = 2 + (cl >= BF_COVER) + (cr >= BF_COVER)
                if sides >= 3:
                    out.append({"col": c, "i": i, "j": j, "ids": [b["id"] for b in bs[i:j + 1]],
                                "y0": y0, "y1": y1, "top": max(top), "bottom": min(bot),
                                "left": round(cl, 2), "right": round(cr, 2), "sides": sides})
    return out


def largest_runs(runs):
    """Drop every run that lies inside another run of the list (same column)."""
    keep = []
    for r in sorted(runs, key=lambda r: (r["col"], -(r["j"] - r["i"]), r["i"])):
        if not any(k["col"] == r["col"] and k["i"] <= r["i"] and r["j"] <= k["j"] for k in keep):
            keep.append(r)
    return sorted(keep, key=lambda r: (r["col"], r["i"]))


def quality3(Q, graph, L, boxes, parts, E, H, Vs, dense, cw, X):
    name = L.get("name")
    col = {p["id"]: p["col"] for p in graph["parts"]}
    main = [b for b in boxes.values() if b["col"] <= 4]
    top0 = min([b["y"] for b in main] or [0.0])

    # ---- block frames
    runs = block_frames(boxes, H, Vs, cw, X)
    big = largest_runs(runs)
    big4 = largest_runs([r for r in runs if r["sides"] == 4])
    def rec(r):
        return [r["col"], r["ids"][0], r["ids"][-1], len(r["ids"]), r["top"], r["bottom"],
                r["left"], r["right"], r["sides"], round(r["y0"] - r["top"], 1), round(r["bottom"] - r["y1"], 1)]
    tight = largest_runs([r for r in runs if r["y0"] - r["top"] <= BF_NEAR + 0.01 and r["bottom"] - r["y1"] <= BF_NEAR + 0.01])
    Q["block_frame"] = len(big)
    Q["block_frame4"] = len(big4)
    Q["block_frame_tight"] = len(tight)
    Q["block_frame_cards"] = len(set(i for r in big for i in r["ids"]))
    Q["block_frame_runs"] = [rec(r) for r in big][:8]
    Q["block_frame4_runs"] = [rec(r) for r in big4][:8]
    Q["_bf"] = big + [dict(r, inner=True) for r in big4 if r not in big]

    # ---- close parallels: vertical (rails, bundles) and horizontal (bars)
    st, raw = close_parallels(Vs, "v", RAIL6_D, PAR_MIN)
    Q["rails6_len"] = round(sum(s[3] - s[2] for s in st), 1)
    Q["rails6_raw_len"] = round(raw, 1)
    bmax, blen, at = bundles(st)
    Q["bundle_max"] = bmax
    Q["bundle_len"] = round(blen, 1)
    Q["bundle_at"] = at
    sh, rawh = close_parallels(H, "h", HBAR_D, PAR_MIN)
    Q["hbar_len"] = round(sum(s[3] - s[2] for s in sh), 1)
    hmax, hlen, hat = bundles(sh)
    Q["hbar_max"] = hmax
    Q["hbar_at"] = hat
    Q["_par"] = (st, sh)

    # ---- detours
    det = []
    for e in E:
        pts = e["pts"]
        travel = sum(abs(b[1] - a[1]) for a, b in zip(pts, pts[1:]))
        ex = travel - abs(pts[-1][1] - pts[0][1])
        if ex > DETOUR_MIN:
            det.append((ex, e["k"]))
    det.sort(reverse=True)
    Q["detour_lines"] = len(det)
    Q["detour_len"] = round(sum(d for d, _ in det), 1)
    Q["detour_worst"] = [[k[0], k[1], round(d, 1)] for d, k in det[:3]]
    Q["_det"] = set(k for _, k in det)

    # ---- roots: columns 2-3, no caller, at least one callee in a later column (not the band)
    g = FULL.get(name) or graph
    gcol = {p["id"]: p["col"] for p in g["parts"]}
    called = set(e["to"] for e in g["edges"] if e["from"] != e["to"])
    line = {}
    for e in E:
        line.setdefault(e["k"], e)
    rn = rnl = 0
    rrise = 0.0
    rids = []
    for pid, c in col.items():
        if c not in (2, 3) or pid in called or gcol.get(pid) != c or pid not in boxes:
            continue
        outs = [e["to"] for e in graph["edges"] if e["from"] == pid and c < col.get(e["to"], 9) <= 4 and e["to"] in boxes]
        if not outs:
            continue
        rn += 1
        first = min(outs, key=lambda t: (boxes[t]["y"], col[t], part_index(t)))
        e = line.get((pid, first))
        if e is None:
            continue
        travel = sum(abs(b[1] - a[1]) for a, b in zip(e["pts"], e["pts"][1:]))
        if travel > STRAIGHT_TOL:
            rnl += 1
            rrise += travel
            rids.append(pid)
    Q["roots_n"] = rn
    Q["roots_not_level"] = rnl
    Q["roots_rise"] = round(rrise, 1)
    Q["roots_not_level_ids"] = rids[:8]

    # ---- the cap: the bottom of columns 0-4 against the tallest packed column
    group_mode = L.get("group", "rows")
    packed, bottom, low = 0.0, 0.0, None
    for c in range(5):
        bs = sorted([b for b in main if b["col"] == c], key=lambda b: b["y"])
        if not bs:
            continue
        packed = max(packed, packed_height(bs, parts, dense, group_mode))
        bt = max(b["y"] + b["h"] for b in bs) - top0
        if bt > bottom:
            bottom, low = bt, c
    raw_ex = bottom - packed
    Q["cap_packed"] = round(packed, 1)
    Q["cap_bottom"] = round(bottom, 1)
    Q["cap_low_col"] = low
    Q["cap_excess_raw"] = round(raw_ex, 1)
    Q["cap_excess_pt"] = round(raw_ex, 1) if raw_ex > CAP_ALLOW else 0.0
    Q["cap_excess_boards"] = 1 if raw_ex > CAP_ALLOW else 0


# ---------------------------------------------------------------- SVG
COLS = ["#d9d4f2", "#cfe5f7", "#d4f0dc", "#f7ecc9", "#f7d9cf", "#e6e6e6"]
STROKE = ["#6a5fb0", "#3d7fb5", "#3b8f56", "#b08a1f", "#b5583d", "#888888"]


def esc(s):
    return str(s).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def rounded_path(pts, r=5.0):
    pts = [tuple(p) for p in pts]
    clean = [pts[0]]
    for p in pts[1:]:
        if seg_len(clean[-1], p) > 1e-6:
            clean.append(p)
    pts = clean
    if len(pts) < 2:
        return ""
    d = ["M%.2f,%.2f" % pts[0]]
    for i in range(1, len(pts) - 1):
        a, p, b = pts[i - 1], pts[i], pts[i + 1]
        l1, l2 = seg_len(a, p), seg_len(p, b)
        rr = min(r, l1 / 2, l2 / 2)
        u1 = ((p[0] - a[0]) / l1, (p[1] - a[1]) / l1)
        u2 = ((b[0] - p[0]) / l2, (b[1] - p[1]) / l2)
        if abs(u1[0] * u2[1] - u1[1] * u2[0]) < 1e-6:
            d.append("L%.2f,%.2f" % p)
            continue
        s = (p[0] - u1[0] * rr, p[1] - u1[1] * rr)
        e = (p[0] + u2[0] * rr, p[1] + u2[1] * rr)
        sweep = 1 if (u1[0] * u2[1] - u1[1] * u2[0]) > 0 else 0
        d.append("L%.2f,%.2f A%.2f,%.2f 0 0 %d %.2f,%.2f" % (s[0], s[1], rr, rr, sweep, e[0], e[1]))
    d.append("L%.2f,%.2f" % pts[-1])
    return " ".join(d)


def arrowhead(pts):
    q = pts[-1]
    for k in range(len(pts) - 2, -1, -1):
        p = pts[k]
        if seg_len(p, q) > 1e-6:
            break
    else:
        return ""
    Lr = seg_len(p, q)
    ux, uy = (q[0] - p[0]) / Lr, (q[1] - p[1]) / Lr
    a = (q[0] - 6 * ux + 3 * uy, q[1] - 6 * uy - 3 * ux)
    b = (q[0] - 6 * ux - 3 * uy, q[1] - 6 * uy + 3 * ux)
    return "M%.2f,%.2f L%.2f,%.2f L%.2f,%.2f Z" % (q[0], q[1], a[0], a[1], b[0], b[1])


def write_svg(path, L, res, bad):
    bad_boxes, bad_edges, bad_labels, enclosed, marks = bad
    W = L.get("width", 1100)
    cw, cg, X = geometry(L)
    H = res["quality"]["height_total"] + 60
    o = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 -40 %d %d" '
         'font-family="Helvetica" font-size="10">' % (W, H + 40, W, H + 40),
         '<rect x="0" y="-40" width="%d" height="%d" fill="white"/>' % (W, H + 40)]
    for i in range(5):
        o.append('<rect x="%g" y="-40" width="%g" height="%g" fill="%s" opacity="0.18"/>' % (X[i], cw, H + 40, COLS[i]))
    o.append('<line x1="0" y1="%g" x2="%d" y2="%g" stroke="#999" stroke-dasharray="6 4"/>' % (SCREEN_H, W, SCREEN_H))
    o.append('<text x="4" y="%g" fill="#999">900 pt</text>' % (SCREEN_H - 3))
    q = res["quality"]
    o.append('<text x="4" y="-24" font-size="12">%s  valid=%s (%d)  h=%g  ladder+%d  enclosed=%d  cross=%d  up=%d</text>' %
             (esc(res["name"]), res["valid"], res["validity_total"], q["height_total"], q["ladder_extra"],
              q["enclosed"], q["crossings"], q["edges_up"]))
    o.append('<text x="4" y="-10" font-size="12">block_frame=%d (4 sides %d)  rails6=%g  bundle=%d/%g  hbar=%g  '
             'detour=%d/%g  roots_not_level=%d  cap_excess=%g</text>' %
             (q["block_frame"], q["block_frame4"], q["rails6_len"], q["bundle_max"], q["bundle_len"], q["hbar_len"],
              q["detour_lines"], q["detour_len"], q["roots_not_level"], q["cap_excess_raw"]))
    band = L.get("band")
    if band:
        o.append('<rect x="8" y="%g" width="%d" height="%g" fill="#f2f2f2" stroke="#bbb" stroke-dasharray="4 3" rx="14"/>' %
                 (band["y"], W - 16, band["h"]))
        o.append('<rect x="%g" y="%g" width="%g" height="%g" fill="#e4e4e4" stroke="#ccc"/>' %
                 (TITLE_X0, band["y"] + TITLE_Y0, TITLE_W, TITLE_Y1 - TITLE_Y0))
        o.append('<text x="%g" y="%g" fill="#777" font-weight="bold">アプリ全体: …</text>' % (TITLE_X0 + 2, band["y"] + 24))
    for b in L.get("boxes", []):
        c = min(5, max(0, b["col"]))
        red = b["id"] in bad_boxes
        if b["id"] in enclosed:
            o.append('<rect x="%g" y="%g" width="%g" height="%g" rx="10" fill="none" stroke="orange" stroke-width="4"/>' %
                     (b["x"] - 2, b["y"] - 2, b["w"] + 4, b["h"] + 4))
        o.append('<rect x="%g" y="%g" width="%g" height="%g" rx="8" fill="%s" stroke="%s" stroke-width="%g"/>' %
                 (b["x"], b["y"], b["w"], b["h"], COLS[c], "red" if red else STROKE[c], 3 if red else 1))
        if b["h"] > 40:
            up = 56 if b["h"] >= 106 else 44
            o.append('<line x1="%g" y1="%g" x2="%g" y2="%g" stroke="%s" opacity="0.5"/>' %
                     (b["x"], b["y"] + up, b["x"] + b["w"], b["y"] + up, STROKE[c]))
        o.append('<text x="%g" y="%g">%s</text>' % (b["x"] + 6, b["y"] + 14, esc(b["id"])))
    for e in L.get("edges", []):
        k = (e["from"], e["to"])
        pts = [tuple(map(float, p)) for p in e.get("points", [])]
        if len(pts) < 2:
            continue
        red = k in bad_edges
        colr = "red" if red else ("#8a2be2" if k in marks["det"] else "#555")
        o.append('<path d="%s" fill="none" stroke="%s" stroke-width="%g" opacity="0.85"/>' %
                 (rounded_path(pts), colr, 2.2 if red else (1.6 if k in marks["det"] else 1)))
        ah = arrowhead(pts)
        if ah:
            o.append('<path d="%s" fill="%s"/>' % (ah, colr))
    for i, lb in enumerate(L.get("labels", []) or []):
        red = i in bad_labels
        o.append('<rect x="%g" y="%g" width="%g" height="%g" fill="#fff" stroke="%s" stroke-width="%g"/>' %
                 (lb["x"], lb["y"], lb["w"], lb["h"], "red" if red else "#888", 2 if red else 1))
        o.append('<text x="%g" y="%g" fill="#555">%s</text>' % (lb["x"] + 3, lb["y"] + 12,
                                                              esc(lb.get("text") or ("→" + str(label_target(lb))))))
    # marks: close parallels (red wash between the two tracks), block frames (magenta dashes)
    for (a, b, lo, hi) in marks["par"][0]:
        o.append('<rect x="%g" y="%g" width="%g" height="%g" fill="red" opacity="0.28"/>' % (a, lo, b - a, hi - lo))
    for (a, b, lo, hi) in marks["par"][1]:
        o.append('<rect x="%g" y="%g" width="%g" height="%g" fill="#ff7700" opacity="0.32"/>' % (lo, a, hi - lo, b - a))
    for r in marks["bf"]:
        xa, xb = X[r["col"]] - 5, X[r["col"]] + cw + 5
        o.append('<rect x="%g" y="%g" width="%g" height="%g" fill="none" stroke="#e000c0" stroke-width="%g" '
                 'stroke-dasharray="7 4"/>' % (xa, r["top"], xb - xa, r["bottom"] - r["top"], 1.5 if r.get("inner") else 3))
        o.append('<text x="%g" y="%g" fill="#e000c0" font-weight="bold">block frame %d sides (L %.2f R %.2f)</text>' %
                 (xa + 60, r["top"] + (9 if r.get("inner") else -2), r["sides"], r["left"], r["right"]))
    o.append("</svg>")
    with open(path, "w") as f:
        f.write("\n".join(o))


# ---------------------------------------------------------------- driver
LOWER_BETTER = ["height_total", "height_cols", "holes_sum", "holes_excess_over_24", "top_slack_sum",
                "crossings", "touches_foreign", "shared_track_foreign_len", "edge_len_total",
                "edge_len_max", "edges_up", "edge_rise_max", "callee_offset_mean", "callee_offset_max",
                "bends_mean", "bends_max", "labels_missing",
                # later items
                "ladder_extra", "ladder_pairs", "ladder_max", "enclosed", "enclosed4", "rails_v_len", "rails_h_len",
                "ring_len", "shared_len", "shared_fanout_len", "up_lines", "up_rise_total", "up_rise_max",
                "uturn_lines", "bends_total", "bends_per_line", "bends_line_max", "crossing_points",
                "holes_line_n", "holes_line_pt", "holes_empty_n", "holes_empty_pt", "lineonly_holes", "lineonly_pt",
                "callee_above", "fan_above", "off_page", "width_bad", "gaps_under_14", "dense_vs_code",
                # later items
                "block_frame", "block_frame4", "block_frame_tight", "block_frame_cards", "rails6_len",
                "rails6_raw_len", "bundle_max", "bundle_len", "hbar_len", "hbar_max", "detour_lines", "detour_len",
                "roots_not_level", "roots_rise", "cap_excess_pt", "cap_excess_boards", "cap_excess_raw"]
HIGHER_BETTER = ["first_screen_card_area", "first_screen_cards_cols", "first_screen_cards_all", "first_screen_n",
                 "fs_c24"]
HEADLINE = ["ladder_extra", "ladder_pairs", "enclosed", "enclosed4", "rails_v_len", "ring_len", "shared_len",
            "up_lines", "up_rise_total", "uturn_lines", "bends_total", "bends_per_line", "crossings", "crossing_points",
            "holes_line_n", "holes_line_pt", "holes_empty_n", "holes_empty_pt", "top_slack_sum", "height_cols",
            "height_total", "first_screen_n", "cards_cols_n", "fs_c24", "c24", "rails_h_len", "shared_fanout_len",
            "callee_above", "fan_above", "off_page", "gaps_under_14", "dense_vs_code", "self_or_left"]
HEADLINE3 = ["block_frame", "block_frame4", "block_frame_tight", "block_frame_cards", "rails6_len", "rails6_raw_len", "bundle_max",
             "bundle_len", "hbar_len", "hbar_max", "detour_lines", "detour_len", "roots_not_level", "roots_rise",
             "roots_n", "cap_excess_pt", "cap_excess_boards"]


def run(graphs, layouts, svg_dir=None, quiet=False, pretty=False, out=sys.stdout, records=None):
    G = {g["name"]: g for g in graphs}
    results = []
    seen = {}
    for L in layouts:
        res, bad = check_layout(G.get(L.get("name")), L)
        results.append(res)
        if not quiet and not pretty:
            out.write(json.dumps(res, ensure_ascii=False) + "\n")
        if svg_dir:
            os.makedirs(svg_dir, exist_ok=True)
            safe = "".join(ch if ch.isalnum() or ch in "-_." else "_" for ch in str(res["name"]))
            seen[safe] = seen.get(safe, 0) + 1
            if seen[safe] > 1:
                safe += "-%d" % seen[safe]
            write_svg(os.path.join(svg_dir, safe + ".svg"), L, res, bad)
    n = len(results)
    T = {"layouts": n, "valid": sum(r["valid"] for r in results),
         "validity_total": sum(r["validity_total"] for r in results),
         "validity_by_kind": {}, "col1_order_ok": sum(1 for r in results if r["quality"]["col1_order_ok"])}
    for r in results:
        for k, v in r["validity"].items():
            if v:
                T["validity_by_kind"][k] = T["validity_by_kind"].get(k, 0) + v
    for m in sorted(set(LOWER_BETTER + HIGHER_BETTER + HEADLINE + HEADLINE3)):
        vals = [r["quality"][m] for r in results if m in r["quality"]]
        if vals:
            s = sorted(vals)
            T[m] = {"sum": round(sum(vals), 2), "mean": round(sum(vals) / n, 3),
                    "median": s[n // 2], "max": s[-1], "min": s[0]}
    T["boards_with_ladder"] = sum(1 for r in results if r["quality"]["ladder_extra"] > 0)
    T["boards_with_enclosed"] = sum(1 for r in results if r["quality"]["enclosed"] > 0)
    T["boards_with_block_frame"] = sum(1 for r in results if r["quality"]["block_frame"] > 0)
    T["boards_with_bundle3"] = sum(1 for r in results if r["quality"]["bundle_max"] >= 3)
    T["boards_over_cap"] = [r["name"] for r in results if r["quality"]["cap_excess_boards"]]
    worst = {"validity_total": [[r["name"], r["validity_total"]] for r in
                                sorted(results, key=lambda r: -r["validity_total"])[:5] if r["validity_total"]]}
    for m in LOWER_BETTER:
        worst[m] = [[r["name"], r["quality"][m]] for r in sorted(results, key=lambda r: -r["quality"][m])[:5]]
    for m in HIGHER_BETTER:
        worst[m] = [[r["name"], r["quality"][m]] for r in sorted(results, key=lambda r: r["quality"][m])[:5]]
    worst["col1_order_ok"] = [r["name"] for r in results if not r["quality"]["col1_order_ok"]][:5]
    lw = []
    for r in results:
        for c, j, k in r["quality"]["ladder_worst"]:
            lw.append((k, r["name"], c, j))
    lw.sort(reverse=True)
    worst["ladder_worst_nets"] = [[nm, c, j, k] for k, nm, c, j in lw[:5]]
    vd = {}
    for r in results:
        for k, v in r["validity_detail"].items():
            if len(vd.setdefault(k, [])) < 5:
                vd[k].append([r["name"], v[0]])
    worst["validity_examples"] = vd
    if not quiet:
        out.write("TOTALS " + json.dumps(T, ensure_ascii=False) + "\n")
        out.write("WORST5 " + json.dumps(worst, ensure_ascii=False) + "\n")
    if records:
        with open(records, "w") as f:
            for r in results:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
            f.write("TOTALS " + json.dumps(T, ensure_ascii=False) + "\n")
            f.write("WORST5 " + json.dumps(worst, ensure_ascii=False) + "\n")
    if pretty:
        write_pretty(T, worst, out)
    return results, T, worst


def write_pretty(T, worst, out):
    out.write("\n== %d layouts, valid %d, VALIDITY total %d\n" % (T["layouts"], T["valid"], T["validity_total"]))
    for k in VKINDS:
        n = T["validity_by_kind"].get(k, 0)
        if n:
            out.write("   %-22s %6d   e.g. %s\n" % (k, n, json.dumps(worst["validity_examples"].get(k, [])[:3], ensure_ascii=False)))
    out.write("== QUALITY (sum over layouts | max | worst five)\n")
    for m in HEADLINE + HEADLINE3:
        if m not in T:
            continue
        w = worst.get(m, [])
        out.write("   %-20s sum %10s  max %8s  worst %s\n" % (m, T[m]["sum"], T[m]["max"],
                                                            ", ".join("%s %s" % (a, b) for a, b in w[:5])))
    out.write("   boards with a ladder %d, with an enclosed card %d\n" % (T["boards_with_ladder"], T["boards_with_enclosed"]))
    out.write("   worst ladder nets (board, callee, column, heights): %s\n" % json.dumps(worst["ladder_worst_nets"]))
    out.write("   boards with a block frame %d, with a bundle of 3+ tracks %d, over the cap %d: %s\n" % (
        T["boards_with_block_frame"], T["boards_with_bundle3"], len(T["boards_over_cap"]),
        " ".join(T["boards_over_cap"][:40])))


def toggle(closed, opened, pretty=False, out=sys.stdout, graphs=None):
    O = {L["name"]: L for L in opened}
    moved = []
    boards = 0
    only = 0
    entry, band_x, band_split = [], [], []
    both_lines = levels = 0
    for C in closed:
        P = O.get(C["name"])
        if P is None:
            continue
        boards += 1
        ob = {b["id"]: b for b in P["boxes"]}
        cb = {b["id"]: b for b in C["boxes"]}
        only += len(set(cb) ^ set(ob))
        dys = set()
        for bid, b in cb.items():
            a = ob.get(bid)
            if a is None:
                continue
            d = max(abs(a[k] - b[k]) for k in ("x", "y", "w", "h"))
            if d > 0.5:
                moved.append((d, C["name"], bid, [b["x"], b["y"], b["w"], b["h"]], [a["x"], a["y"], a["w"], a["h"]],
                              b["col"]))
            if b["col"] == 5:
                if abs(a["x"] - b["x"]) > 0.5:
                    band_x.append((C["name"], bid))
                dys.add(round(a["y"] - b["y"], 1))
        if len(dys) > 1:
            band_split.append(C["name"])
        # lines drawn in both states: the level at which each enters its callee (columns 0-4)
        eo = {}
        for e in P["edges"]:
            eo.setdefault((e["from"], e["to"]), []).append(e["points"])
        seen = {}
        for e in C["edges"]:
            kk = (e["from"], e["to"])
            i = seen.get(kk, 0)
            seen[kk] = i + 1
            tb = cb.get(kk[1])
            if kk not in eo or i >= len(eo[kk]) or tb is None or tb["col"] == 5:
                continue
            both_lines += 1
            if abs(e["points"][-1][1] - eo[kk][i][-1][1]) > 0.01:
                entry.append((C["name"], kk[0], kk[1], e["points"][-1][1], eo[kk][i][-1][1]))
            elif [p[1] for p in e["points"]] != [p[1] for p in eo[kk][i]]:
                levels += 1
    moved.sort(key=lambda m: -m[0])
    nb = len(set(m[1] for m in moved))
    res = {"toggle_moved": len(moved), "boards_with_moves": nb, "boards_compared": boards,
           "cards_in_one_state_only": only,
           "worst5": [{"board": m[1], "card": m[2], "closed_xywh": m[3], "open_xywh": m[4], "delta": round(m[0], 1)}
                      for m in moved[:5]],
           "moved_cols_0_4": sum(1 for m in moved if m[5] <= 4),
           "moved_col_2_4": sum(1 for m in moved if 2 <= m[5] <= 4),
           "moved_band": sum(1 for m in moved if m[5] == 5),
           "boards_moved_cols_0_4": len(set(m[1] for m in moved if m[5] != 5)),
           "lines_in_both_states": both_lines,
           "entry_level_changed": len(entry),
           "entry_level_examples": [list(x) for x in entry[:5]],
           "other_level_changed": levels,
           "band_x_moved": len(band_x), "band_x_examples": [list(x) for x in band_x[:5]],
           "boards_band_not_one_block": band_split[:8]}
    if graphs is not None:
        Gm = {g["name"]: g for g in graphs}
        reached = []
        for m in moved:
            g = Gm.get(m[1])
            if g and 2 <= m[5] <= 4 and any(e["to"] == m[2] for e in g["edges"]):
                reached.append(m)
        res["moved_col_2_4_with_caller"] = len(reached)
        res["boards_moved_with_caller"] = len(set(m[1] for m in reached))
        res["worst5_with_caller"] = [{"board": m[1], "card": m[2], "closed_y": m[3][1], "open_y": m[4][1]} for m in reached[:5]]
    out.write("TOGGLE " + json.dumps(res, ensure_ascii=False) + "\n")
    if pretty:
        out.write("\n== TOGGLE: %d cards move in %d of %d boards (VALIDITY must be 0)\n" % (len(moved), nb, boards))
        out.write("   columns 0-4: %d cards in %d boards (columns 2-4: %d); band: %d cards\n" % (
            res["moved_cols_0_4"], res["boards_moved_cols_0_4"], res["moved_col_2_4"], res["moved_band"]))
        out.write("   lines drawn in both states: %d; entering their callee at another level: %d %s; "
                  "another level elsewhere on the line: %d\n" % (res["lines_in_both_states"], res["entry_level_changed"],
                                                               res["entry_level_examples"][:2], res["other_level_changed"]))
        out.write("   band cards whose x changes: %d %s; boards whose band does not move as one block: %s\n" % (
            res["band_x_moved"], res["band_x_examples"][:2], res["boards_band_not_one_block"]))
        if "moved_col_2_4_with_caller" in res:
            out.write("   columns 2-4 with a caller in the closed graph: %d cards in %d boards, e.g. %s\n" % (
                res["moved_col_2_4_with_caller"], res["boards_moved_with_caller"],
                ", ".join("%s %s %s->%s" % (w["board"], w["card"], w["closed_y"], w["open_y"]) for w in res["worst5_with_caller"])))
        for m in moved[:5]:
            out.write("   %s %s closed %s -> open %s (%.1f pt)\n" % (m[1], m[2], m[3], m[4], m[0]))
    return res


# ---------------------------------------------------------------- self-test
def self_test(svg_dir=None):
    SIZES_DEFAULT["titleW"] = 150.0      # the boards of this self-test were drawn for a title 150 wide
    W = 1100
    cw, cg, X = geometry({"width": W})
    ok_all = True
    report = {}
    parts = [
        {"id": "c0_0", "col": 0, "kind": "screen", "rows": 4, "tag": "-", "verify": "tests.screen"},
        {"id": "c1_0", "col": 1, "kind": "method", "rows": 2, "tag": "-", "verify": "tests.branch"},
        {"id": "c1_1", "col": 1, "kind": "method", "rows": 2, "tag": "-", "verify": "tests.branch"},
        {"id": "c1_2", "col": 1, "kind": "method", "rows": 2, "tag": "-", "verify": "tests.branch"},
        {"id": "c2_0", "col": 2, "kind": "useCase", "rows": 2, "tag": "-", "verify": "tests.unit"},
        {"id": "c2_1", "col": 2, "kind": "useCase", "rows": 30, "tag": "-", "verify": "tests.unit"},
        {"id": "c3_0", "col": 3, "kind": "repository", "rows": 2, "tag": "-", "verify": "tests.unit"},
        {"id": "c4_0", "col": 4, "kind": "api", "rows": 2, "tag": "-", "verify": "tests.response"},
        {"id": "c4_1", "col": 4, "kind": "api", "rows": 2, "tag": "-", "verify": "tests.response"},
        {"id": "c5_0", "col": 5, "kind": "appWide", "rows": 1, "tag": "-", "verify": "tests.appUnit"}]
    edges = [("c0_0", "c1_0"), ("c0_0", "c1_1"), ("c0_0", "c1_2"), ("c1_0", "c2_0"), ("c1_1", "c2_1"),
             ("c1_0", "c3_0"), ("c1_1", "c3_0"), ("c1_2", "c3_0"), ("c3_0", "c4_0"), ("c3_0", "c4_1"),
             ("c4_0", "c5_0"), ("c4_1", "c5_0")]
    graph = {"name": "t", "parts": parts,
             "edges": [{"from": a, "to": b, "inferred": False, "label": "L" if b == "c5_0" else ""} for a, b in edges]}
    P = {p["id"]: p for p in parts}
    h = {pid: required_h(P[pid], False, cw) for pid in P}
    report["heights"] = {"rows2": h["c2_0"], "rows30": h["c2_1"],
                         "dense rows30": required_h(P["c2_1"], True, cw), "dense rows2": required_h(P["c2_0"], True, cw)}
    # per = floor((197-20+3)/13) = 13 -> rows 30 = 3 lines: normal 56 + 71 = 127, dense 44 + 52 = 96
    ok = h["c2_0"] == 106 and h["c2_1"] == 127 and required_h(P["c2_1"], True, cw) == 96 \
        and required_h(P["c2_0"], True, cw) == 70
    report["heights_ok"] = ok
    ok_all &= ok

    def bx(pid, y):
        c = P[pid]["col"]
        return {"id": pid, "col": c, "x": X[c] if c <= 4 else X[4], "y": y, "w": cw, "h": h[pid]}
    B = {"c0_0": bx("c0_0", 0), "c1_0": bx("c1_0", 0), "c1_1": bx("c1_1", 120), "c1_2": bx("c1_2", 240),
         "c2_0": bx("c2_0", 0), "c2_1": bx("c2_1", 120), "c3_0": bx("c3_0", 0), "c4_0": bx("c4_0", 0),
         "c4_1": bx("c4_1", 120)}
    band = {"y": 400.0, "h": 36 + 106 + 18}
    B["c5_0"] = {"id": "c5_0", "col": 5, "x": X[4], "y": band["y"] + 36, "w": cw, "h": h["c5_0"]}

    def mid(b, side):
        return [b["x"] + (b["w"] if side == "r" else 0), b["y"] + b["h"] / 2]

    def hv(a, b, xm=None):
        p, q = mid(B[a], "r"), mid(B[b], "l")
        xm = (p[0] + q[0]) / 2 if xm is None else xm
        return [p, [xm, p[1]], [xm, q[1]], q]
    g12 = X[2] - 7      # trunk in gutter 1-2
    g23 = X[3] - 7      # gutter 2-3

    def ladder_route(a, y):
        p = mid(B[a], "r")
        return [p, [X[2] - 8, p[1]], [X[2] - 8, y], [X[2] + cw + 8, y], [X[2] + cw + 8, 53.0], [X[3], 53.0]]
    # trunk version: all three skip lines gather in gutter 1-2 and cross column 2 once at y 113 (between c2_0, c2_1)
    def trunk_route(a):
        p = mid(B[a], "r")
        return [p, [X[1] + cw + 9.5, p[1]], [X[1] + cw + 9.5, 113.0], [g23, 113.0], [g23, 53.0], [X[3], 53.0]]
    xc = X[4] + cw + 8
    def down(a):
        p = mid(B[a], "r")
        return [p, [xc, p[1]], [xc, band["y"] + 30], [X[4] + 24, band["y"] + 30], [X[4] + 24, B["c5_0"]["y"]]]
    def mk_edges(skip):
        es = [{"from": "c0_0", "to": t, "points": [mid(B["c0_0"], "r"), [X[1] - 10, 53.0], [X[1] - 10, mid(B[t], "l")[1]], mid(B[t], "l")]}
              for t in ("c1_0", "c1_1", "c1_2")]
        es[0]["points"] = [mid(B["c0_0"], "r"), mid(B["c1_0"], "l")]
        es[1]["points"] = [mid(B["c0_0"], "r"), [X[1] - 10, 53.0], [X[1] - 10, mid(B["c1_1"], "l")[1]], mid(B["c1_1"], "l")]
        es[2]["points"] = [mid(B["c0_0"], "r"), [X[1] - 10, 53.0], [X[1] - 10, mid(B["c1_2"], "l")[1]], mid(B["c1_2"], "l")]
        es += [{"from": "c1_0", "to": "c2_0", "points": hv("c1_0", "c2_0")},
               {"from": "c1_1", "to": "c2_1", "points": hv("c1_1", "c2_1")},
               {"from": "c3_0", "to": "c4_0", "points": hv("c3_0", "c4_0")},
               {"from": "c3_0", "to": "c4_1", "points": hv("c3_0", "c4_1")},
               {"from": "c4_0", "to": "c5_0", "points": down("c4_0")},
               {"from": "c4_1", "to": "c5_0", "points": down("c4_1")}]
        for a in ("c1_0", "c1_1", "c1_2"):
            es.append({"from": a, "to": "c3_0", "points": skip(a)})
        return es
    lab = {"target": "c5_0", "x": 200.0, "y": band["y"] + 14, "w": 62.0, "h": 14.0}
    good = {"name": "t", "width": W, "dense": False, "boxes": list(B.values()),
            "edges": mk_edges(trunk_route), "band": band, "labels": [lab], "notes": "self-test valid (trunk)"}
    buf = io.StringIO()
    res, T, _ = run([graph], [good], svg_dir=svg_dir, out=buf)
    r = res[0]
    ok = r["valid"] and r["quality"]["ladder_extra"] == 0
    report["valid_layout"] = {"valid": r["valid"], "detail": r["validity_detail"], "ladder_extra": r["quality"]["ladder_extra"],
                              "enclosed": r["quality"]["enclosed"]}
    ok_all &= ok
    # the ladder: each skip line crosses column 2 at its own height (113 above c2_1, then below c2_1 at 250, 262)
    bad = json.loads(json.dumps(good))
    bad["name"] = "t"
    ys = {"c1_0": 113.0, "c1_1": 255.0, "c1_2": 263.0}
    bad["edges"] = mk_edges(lambda a: ladder_route(a, ys[a]))
    res, T, _ = run([graph], [bad], out=io.StringIO())
    r = res[0]
    report["ladder_layout"] = {"valid": r["valid"], "ladder_extra": r["quality"]["ladder_extra"],
                               "ladder_worst": r["quality"]["ladder_worst"], "enclosed": r["quality"]["enclosed_ids"],
                               "rails_h_len": r["quality"]["rails_h_len"]}
    ok = r["valid"] and r["quality"]["ladder_extra"] == 2 and r["quality"]["ladder_worst"][0][:2] == ["c3_0", 2] \
        and "c2_1" in r["quality"]["enclosed_ids"]
    ok_all &= ok
    report["ladder_ok"] = ok

    # validity failures one by one
    def variant(fn):
        L2 = json.loads(json.dumps(good))
        g2 = json.loads(json.dumps(graph))
        fn(L2, g2)
        res, T, _ = run([g2], [L2], out=io.StringIO())
        return res[0]["validity"], res[0]
    cases = {}

    def dup_label(L2, g2):
        L2["labels"].append({"target": "c5_0", "x": 300.0, "y": band["y"] + 60 - 60 + 14, "w": 62.0, "h": 14.0})
    cases["label_count (two labels for one band card)"] = (dup_label, "label_count")

    def no_label(L2, g2):
        L2["labels"] = []
    cases["label_count (missing)"] = (no_label, "label_count")

    def old_per_api(L2, g2):
        L2["labels"] = [{"edge": ["c4_0", "c5_0"], "x": 300.0, "y": band["y"] + 14, "w": 62.0, "h": 14.0},
                        {"edge": ["c4_1", "c5_0"], "x": 400.0, "y": band["y"] + 14, "w": 62.0, "h": 14.0}]
    cases["label_count (one label per API)"] = (old_per_api, "label_count")

    def label_title(L2, g2):
        L2["labels"][0]["x"] = 60.0
    cases["over_band_title (label)"] = (label_title, "over_band_title")

    def line_title(L2, g2):
        for e in L2["edges"]:
            if e["from"] == "c4_0":
                e["points"] = [mid(B["c4_0"], "r"), [xc, mid(B["c4_0"], "r")[1]], [xc, band["y"] + 20],
                               [X[4] + 24 - 900 + 900, band["y"] + 20]]
                e["points"] = [mid(B["c4_0"], "r"), [xc, mid(B["c4_0"], "r")[1]], [xc, band["y"] + 20],
                               [10.0, band["y"] + 20], [10.0, band["y"] + 30], [X[4] + 24, band["y"] + 30],
                               [X[4] + 24, B["c5_0"]["y"]]]
    cases["over_band_title (line)"] = (line_title, "over_band_title")

    def self_loop(L2, g2):
        g2["edges"].append({"from": "c2_0", "to": "c2_0", "label": ""})
        L2["edges"].append({"from": "c2_0", "to": "c2_0", "points": [[X[2] + 30, 0.0], [X[2] + 30, 106.0]]})
    cases["edge_inside_own (self call drawn through its card)"] = (self_loop, "edge_inside_own")

    def diag(L2, g2):
        for e in L2["edges"]:
            if e["from"] == "c1_0" and e["to"] == "c2_0":
                e["points"] = [mid(B["c1_0"], "r"), mid(B["c2_0"], "l")]
                e["points"][1] = [e["points"][1][0], e["points"][1][1] + 10]
    cases["diagonal_segment"] = (diag, "diagonal_segment")

    def squash(L2, g2):
        for b in L2["boxes"]:
            if b["id"] == "c2_1":
                b["h"] = 106.0
    cases["card_height (30 squares squashed to 106)"] = (squash, "card_height")

    def dense_70(L2, g2):
        L2["dense"] = True
        for b in L2["boxes"]:
            b["h"] = 70.0
    cases["card_height (dense 70 for 30 squares)"] = (dense_70, "card_height")
    for nm, (fn, key) in cases.items():
        v, rr = variant(fn)
        hit = v.get(key, 0) >= 1
        cases[nm] = {"expected": key, "count": v.get(key, 0), "pass": hit}
        ok_all &= hit
    report["validity_cases"] = cases

    # enclosed: lines on 3 sides of c2_0 that are not its own
    # simpler: direct geometry check through a synthetic layout
    gx = {"name": "f", "parts": [
        {"id": "c1_0", "col": 1, "rows": 0, "tag": "-", "verify": "tests.branch"},
        {"id": "c2_0", "col": 2, "rows": 0, "tag": "-", "verify": "tests.unit"},
        {"id": "c3_0", "col": 3, "rows": 0, "tag": "-", "verify": "tests.unit"}],
        "edges": [{"from": "c1_0", "to": "c3_0", "label": ""}]}
    b1 = {"id": "c1_0", "col": 1, "x": X[1], "y": 200.0, "w": cw, "h": 106.0}
    b2 = {"id": "c2_0", "col": 2, "x": X[2], "y": 100.0, "w": cw, "h": 106.0}
    b3 = {"id": "c3_0", "col": 3, "x": X[3], "y": 300.0, "w": cw, "h": 106.0}
    pth = [[X[1] + cw, 253.0], [X[2] - 8, 253.0], [X[2] - 8, 92.0], [X[2] + cw + 8, 92.0], [X[2] + cw + 8, 214.0],
           [X[3] - 10, 214.0], [X[3] - 10, 353.0], [X[3], 353.0]]
    Lf = {"name": "f", "width": W, "dense": False, "boxes": [b1, b2, b3],
          "edges": [{"from": "c1_0", "to": "c3_0", "points": pth}], "band": None, "labels": []}
    res, T, _ = run([gx], [Lf], out=io.StringIO())
    r = res[0]
    ok = r["valid"] and r["quality"]["enclosed_ids"] == ["c2_0"] and r["quality"]["uturn_lines"] == 1 \
        and r["quality"]["bends_total"] == 6 and r["quality"]["ring_len"] == 0
    report["enclosed_case"] = {"valid": r["valid"], "detail": r["validity_detail"], "enclosed": r["quality"]["enclosed_ids"],
                               "uturn": r["quality"]["uturn_lines"], "bends": r["quality"]["bends_total"],
                               "ring": r["quality"]["ring_len"], "pass": ok}
    ok_all &= ok
    # ring + rails: two unrelated verticals 3 pt apart and 3 pt from a card
    gr = {"name": "r", "parts": [
        {"id": "c1_0", "col": 1, "rows": 0, "tag": "-", "verify": "tests.branch"},
        {"id": "c1_1", "col": 1, "rows": 0, "tag": "-", "verify": "tests.branch"},
        {"id": "c2_0", "col": 2, "rows": 0, "tag": "-", "verify": "tests.unit"},
        {"id": "c2_1", "col": 2, "rows": 0, "tag": "-", "verify": "tests.unit"},
        {"id": "c2_2", "col": 2, "rows": 0, "tag": "-", "verify": "tests.unit"}],
        "edges": [{"from": "c1_0", "to": "c2_1", "label": ""}, {"from": "c1_1", "to": "c2_2", "label": ""}]}
    bs = [{"id": "c1_0", "col": 1, "x": X[1], "y": 0.0, "w": cw, "h": 106.0},
          {"id": "c1_1", "col": 1, "x": X[1], "y": 120.0, "w": cw, "h": 106.0},
          {"id": "c2_0", "col": 2, "x": X[2], "y": 0.0, "w": cw, "h": 106.0},
          {"id": "c2_1", "col": 2, "x": X[2], "y": 300.0, "w": cw, "h": 106.0},
          {"id": "c2_2", "col": 2, "x": X[2], "y": 420.0, "w": cw, "h": 106.0}]
    xa, xb = X[2] - 3, X[2] - 6
    Lr = {"name": "r", "width": W, "dense": False, "boxes": bs, "band": None, "labels": [],
          "edges": [{"from": "c1_0", "to": "c2_1", "points": [[X[1] + cw, 53.0], [xa, 53.0], [xa, 353.0], [X[2], 353.0]]},
                    {"from": "c1_1", "to": "c2_2", "points": [[X[1] + cw, 173.0], [xb, 173.0], [xb, 473.0], [X[2], 473.0]]}]}
    res, T, _ = run([gr], [Lr], out=io.StringIO())
    r = res[0]
    # rails: overlap 173..353 = 180; ring: line a at 3 pt from c2_0 over 53..106 = 53 (+ entry stub 3 pt near c2_0? no)
    # line b at 6 pt: outside 5.5 -> 0; line a near c2_2 (420..473): 53; line a in rings of c2_0 and c2_2 only
    ok = abs(r["quality"]["rails_v_len"] - 180) < 0.6 and r["quality"]["ring_len"] > 0 and r["valid"]
    report["rails_ring_case"] = {"rails_v_len": r["quality"]["rails_v_len"], "ring_len": r["quality"]["ring_len"],
                                 "valid": r["valid"], "pass": ok}
    ok_all &= ok
    # holes split
    gh = {"name": "h", "parts": [{"id": "c2_%d" % i, "col": 2, "rows": 0, "tag": "-", "verify": "x"} for i in range(3)] +
          [{"id": "c1_0", "col": 1, "rows": 0, "tag": "-", "verify": "x"}, {"id": "c3_0", "col": 3, "rows": 0, "tag": "-", "verify": "x"}],
          "edges": [{"from": "c1_0", "to": "c3_0", "label": ""}]}
    bh = [{"id": "c2_0", "col": 2, "x": X[2], "y": 0.0, "w": cw, "h": 106.0},
          {"id": "c2_1", "col": 2, "x": X[2], "y": 200.0, "w": cw, "h": 106.0},
          {"id": "c2_2", "col": 2, "x": X[2], "y": 400.0, "w": cw, "h": 106.0},
          {"id": "c1_0", "col": 1, "x": X[1], "y": 100.0, "w": cw, "h": 106.0},
          {"id": "c3_0", "col": 3, "x": X[3], "y": 100.0, "w": cw, "h": 106.0}]
    Lh = {"name": "h", "width": W, "dense": False, "boxes": bh, "band": None, "labels": [],
          "edges": [{"from": "c1_0", "to": "c3_0", "points": [[X[1] + cw, 153.0], [X[3], 153.0]]}]}
    res, T, _ = run([gh], [Lh], out=io.StringIO())
    q = res[0]["quality"]
    ok = q["holes_line_n"] == 1 and q["holes_empty_n"] == 1 and q["holes_line_pt"] == 94 and q["ladder_extra"] == 0
    report["holes_case"] = {"line": [q["holes_line_n"], q["holes_line_pt"]], "empty": [q["holes_empty_n"], q["holes_empty_pt"]],
                            "pass": ok}
    ok_all &= ok
    # toggle
    c = json.loads(json.dumps(good))
    o2 = json.loads(json.dumps(good))
    for b in o2["boxes"]:
        if b["id"] == "c3_0":
            b["y"] += 24
    tr = toggle([c], [o2], out=io.StringIO())
    tr0 = toggle([c], [json.loads(json.dumps(good))], out=io.StringIO())
    ok = tr["toggle_moved"] == 1 and tr0["toggle_moved"] == 0
    report["toggle_case"] = {"moved": tr["toggle_moved"], "same": tr0["toggle_moved"], "pass": ok}
    ok_all &= ok
    # toggle: a line that enters its callee at another level once the group is open; a band card that changes its x
    o3 = json.loads(json.dumps(good))
    for e in o3["edges"]:
        if (e["from"], e["to"]) == ("c1_1", "c2_1"):
            e["points"] = [e["points"][0], [e["points"][1][0], e["points"][0][1]],
                           [e["points"][1][0], e["points"][-1][1] + 20], [e["points"][-1][0], e["points"][-1][1] + 20]]
    o4 = json.loads(json.dumps(good))
    for b in o4["boxes"]:
        if b["id"] == "c5_0":
            b["x"] = X[3]
    t3 = toggle([c], [o3], out=io.StringIO())
    t4 = toggle([c], [o4], out=io.StringIO())
    ok = (t3["entry_level_changed"] == 1 and tr0["entry_level_changed"] == 0 and tr0["lines_in_both_states"] == 10
          and t4["band_x_moved"] == 1 and tr0["band_x_moved"] == 0 and tr["moved_cols_0_4"] == 1)
    report["toggle_entry_case"] = {"entry changed": t3["entry_level_changed"], "same": tr0["entry_level_changed"],
                                   "lines in both": tr0["lines_in_both_states"], "band x": t4["band_x_moved"], "pass": ok}
    ok_all &= ok

    # ================= the package: sizes as inputs, the group box of an open layout, rows 6 apart
    def group_case(row_gap, with_box=True, box_dy=0.0, sizes=None, hpair=None):
        gp = [{"id": "c0_0", "col": 0, "rows": 0, "tag": "-", "verify": "tests.screen"},
              {"id": "c1_0", "col": 1, "rows": 0, "tag": "-", "verify": "tests.branch"},
              {"id": "c1_1", "col": 1, "rows": 0, "tag": "-", "verify": "unmeasured"},
              {"id": "c1_2", "col": 1, "rows": 0, "tag": "-", "verify": "noBranch"},
              {"id": "c1_3", "col": 1, "rows": 0, "tag": "-", "verify": "unmeasured"}]
        gg = {"name": "grp", "parts": gp, "edges": []}
        sz = dict(SIZES_DEFAULT)
        if sizes:
            gg["group"] = sizes
            sz.update(sizes)
        hh = 106.0
        if hpair:
            gp[1]["h"] = hpair
            hh = float(hpair[0])
        gy = hh + 14
        bxs = [{"id": "c0_0", "col": 0, "x": X[0], "y": 0.0, "w": cw, "h": 106.0},
               {"id": "c1_0", "col": 1, "x": X[1], "y": 0.0, "w": cw, "h": hh}]
        if with_box:
            bxs.append({"id": "c1_rest", "col": 1, "x": X[1], "y": gy + box_dy, "w": cw, "h": sz["box"][0]})
        yy = gy + sz["box"][0] + sz["rowTop"]
        for rid in ("c1_1", "c1_2", "c1_3"):
            bxs.append({"id": rid, "col": 1, "x": X[1], "y": yy, "w": cw, "h": sz["rowH"]})
            yy += sz["rowH"] + row_gap
        Lg = {"name": "grp", "width": W, "dense": False, "boxes": bxs, "edges": [], "band": None, "labels": []}
        res, T, _ = run([gg], [Lg], out=io.StringIO())
        set_sizes(None)
        return res[0]["validity"], res[0]["quality"]["cap_packed"]
    v6, p6 = group_case(6.0)
    v5, _ = group_case(5.0)
    vnb, _ = group_case(6.0, with_box=False)
    vsh, _ = group_case(6.0, box_dy=3.0)
    vsz, psz = group_case(4.0, sizes={"box": [40.0, 30.0], "rowH": 28.0, "rowGap": 4.0, "rowTop": 8.0}, hpair=[120.0, 84.0])
    ok = (sum(v6.values()) == 0 and p6 == 106 + 14 + 34 + 6 + 3 * 26 + 2 * 6
          and v5["column_too_close"] == 2 and sum(v5.values()) == 2
          and vnb["group_box"] == 1 and vsh["group_box"] == 1
          and sum(vsz.values()) == 0 and psz == 120 + 14 + 40 + 8 + 3 * 28 + 2 * 4)
    report["package"] = {"rows 6 apart": sum(v6.values()), "rows 5 apart": v5["column_too_close"],
                         "open layout without the group box": vnb["group_box"], "group box 3 too low": vsh["group_box"],
                         "sizes given by the graph": [sum(vsz.values()), psz], "pass": ok}
    ok_all &= ok

    # ================= close lines and framed cards =================
    r3 = {}

    def mini(name, cards, lines, full=None):
        """cards: {id: y} (106 high, column from the id), lines: [(from, to, points)] -> the board's quality"""
        g = {"name": name, "parts": [{"id": i, "col": int(i[1]), "rows": 0, "tag": "-", "verify": "x"} for i in cards],
             "edges": [{"from": a, "to": b, "label": ""} for a, b, _ in lines]}
        Lm = {"name": name, "width": W, "dense": False, "band": None, "labels": [],
              "boxes": [{"id": i, "col": int(i[1]), "x": X[int(i[1])], "y": float(y), "w": cw, "h": 106.0}
                        for i, y in cards.items()],
              "edges": [{"from": a, "to": b, "points": pts} for a, b, pts in lines]}
        FULL.clear()
        if full is not None:
            FULL[name] = {"name": name, "parts": g["parts"], "edges": [{"from": a, "to": b} for a, b in full]}
        res, T, _ = run([g], [Lm], out=io.StringIO())
        FULL.clear()
        return res[0]["quality"], res[0]["valid"], (g, Lm)
    R1, L2, R2, L3 = X[1] + cw, X[2], X[2] + cw, X[3]
    # -- block frame: c2_0 + c2_1 between a passage at 92 and one at 334, trunks on both sides
    bf_cards = {"c1_0": 0, "c1_1": 120, "c1_2": 400, "c2_0": 100, "c2_1": 220, "c2_2": 400, "c3_0": 0, "c3_1": 300}
    # (side trunks 13 pt and more from the cards: the one-card 'enclosed', 12 pt, sees nothing here)
    lineA = ("c1_2", "c3_0", [[R1, 453.0], [L2 - 13, 453.0], [L2 - 13, 92.0], [L3 - 10, 92.0], [L3 - 10, 53.0], [L3, 53.0]])
    lineB = ("c1_0", "c3_1", [[R1, 53.0], [L2 - 17, 53.0], [L2 - 17, 334.0], [L3 - 3, 334.0], [L3 - 3, 353.0], [L3, 353.0]])
    lineC = ("c2_2", "c3_0", [[R2, 453.0], [R2 + 13, 453.0], [R2 + 13, 53.0], [L3, 53.0]])
    lineD = ("c1_1", "c3_1", [[R1, 173.0], [L2 - 17, 173.0], [L2 - 17, 213.0], [L3 - 3, 213.0], [L3 - 3, 353.0], [L3, 353.0]])
    q4, v4, keep_bf = mini("bf4", bf_cards, [lineA, lineB, lineC])
    q3, v3, _ = mini("bf3", bf_cards, [lineA, lineB])
    q0, v0, _ = mini("bf0", bf_cards, [lineA, lineC])                     # no passage below: not boxed
    qs, vs, _ = mini("bfsub", bf_cards, [lineA, lineB, lineC, lineD])     # a passage between the two cards as well
    ok = (v4 and q4["block_frame"] == 1 and q4["block_frame4"] == 1 and q4["block_frame_runs"][0][1:4] == ["c2_0", "c2_1", 2]
          and q3["block_frame"] == 1 and q3["block_frame4"] == 0 and q0["block_frame"] == 0 and q0["block_frame4"] == 0
          and qs["block_frame"] == 1 and qs["block_frame_runs"][0][3] == 2 and q4["enclosed"] == 0)
    r3["block_frame"] = {"4 sides": [q4["block_frame"], q4["block_frame4"], q4["block_frame_runs"]],
                         "3 sides": [q3["block_frame"], q3["block_frame4"]], "one passage only": [q0["block_frame"], q0["block_frame4"]],
                         "three passages, largest run once": [qs["block_frame"], qs["block_frame_runs"]],
                         "one-card enclosed on the 4-sided block": q4["enclosed"], "pass": ok}
    ok_all &= ok

    # -- close parallels: three unrelated trunks one track pitch apart
    def trunks(pitch, n=3):
        cards = {"c1_0": 0, "c1_1": 120, "c1_2": 240, "c2_1": 500, "c2_2": 620, "c2_3": 740}
        ls = []
        for i in range(n):
            x, ya, yb = L2 - 4 - pitch * i, 53.0 + 120 * i, 553.0 + 120 * i
            ls.append(("c1_%d" % i, "c2_%d" % (i + 1), [[R1, ya], [x, ya], [x, yb], [L2, yb]]))
        return mini("par", cards, ls)
    qa, va, keep_par = trunks(4.5)
    qb, vb, _ = trunks(7.0)
    qc, vc, _ = trunks(4.5, 2)
    ok = (va and qa["rails_v_len"] == 0 and qa["rails6_len"] == 760 and qa["bundle_max"] == 3 and qa["bundle_len"] == 260
          and qb["rails6_len"] == 0 and qb["bundle_max"] == 0 and qb["bundle_len"] == 0
          and qc["rails6_len"] == 380 and qc["bundle_max"] == 2 and qc["bundle_len"] == 0)
    r3["rails6_bundle"] = {"3 trunks 4.5 apart": [qa["rails_v_len"], qa["rails6_len"], qa["bundle_max"], qa["bundle_len"]],
                           "3 trunks 7 apart": [qb["rails6_len"], qb["bundle_max"], qb["bundle_len"]],
                           "2 trunks 4.5 apart": [qc["rails6_len"], qc["bundle_max"], qc["bundle_len"]], "pass": ok}
    ok_all &= ok

    # -- horizontal bars: two unrelated passages across the empty column 2
    def bars(d):
        cards = {"c1_0": 0, "c1_1": 120, "c3_0": 147, "c3_1": 267}
        return mini("bar", cards, [
            ("c1_0", "c3_0", [[R1, 53.0], [L2 - 8, 53.0], [L2 - 8, 200.0], [L3, 200.0]]),
            ("c1_1", "c3_1", [[R1, 173.0], [L2 - 14, 173.0], [L2 - 14, 200.0 + d], [L3 - 6, 200.0 + d], [L3 - 6, 320.0], [L3, 320.0]])])
    qa, va, keep_bar = bars(6.0)
    qb, vb, _ = bars(9.0)
    ok = va and abs(qa["hbar_len"] - (L3 - 6 - (L2 - 8))) < 0.01 and qa["rails6_len"] == 0 and qb["hbar_len"] == 0
    r3["hbar"] = {"6 apart": qa["hbar_len"], "9 apart": qb["hbar_len"], "verticals overlap 27 pt only": qa["rails6_len"], "pass": ok}
    ok_all &= ok

    # -- detour: up 103, down 203 to end 100 lower (excess 206); a plain step down is none
    det_cards = {"c1_0": 200, "c3_0": 300}
    qa, va, keep_det = mini("det", det_cards, [("c1_0", "c3_0", [[R1, 253.0], [L2 - 8, 253.0], [L2 - 8, 150.0], [L3 - 8, 150.0],
                                                                 [L3 - 8, 353.0], [L3, 353.0]])])
    qb, vb, _ = mini("det0", det_cards, [("c1_0", "c3_0", [[R1, 253.0], [L3 - 8, 253.0], [L3 - 8, 353.0], [L3, 353.0]])])
    ok = va and vb and qa["detour_lines"] == 1 and qa["detour_len"] == 206 and qb["detour_lines"] == 0 and qb["detour_len"] == 0
    r3["detour"] = {"up then down": [qa["detour_lines"], qa["detour_len"]], "one step": [qb["detour_lines"], qb["detour_len"]], "pass": ok}
    ok_all &= ok

    # -- roots: a UseCase nobody calls, level / not level with the first thing it calls
    def root(y3, full=None):
        pts = [[R2, 53.0], [L3, 53.0]] if y3 == 0 else [[R2, 53.0], [L3 - 8, 53.0], [L3 - 8, y3 + 53.0], [L3, y3 + 53.0]]
        return mini("root", {"c1_0": 0, "c2_0": 0, "c3_0": y3}, [("c2_0", "c3_0", pts)], full)
    qa, va, keep_root = root(100)
    qb, vb, _ = root(0)
    qc, vc, _ = root(100, full=[("c1_0", "c2_0"), ("c2_0", "c3_0")])      # the open graph says a group method calls it
    ok = (va and vb and [qa["roots_n"], qa["roots_not_level"], qa["roots_rise"]] == [1, 1, 100]
          and [qb["roots_n"], qb["roots_not_level"], qb["roots_rise"]] == [1, 0, 0] and qc["roots_n"] == 0 and qc["roots_not_level"] == 0)
    r3["roots"] = {"100 lower": [qa["roots_n"], qa["roots_not_level"], qa["roots_rise"]],
                   "level": [qb["roots_n"], qb["roots_not_level"], qb["roots_rise"]],
                   "has a caller in --full": [qc["roots_n"], qc["roots_not_level"]], "pass": ok}
    ok_all &= ok

    # -- the cap: the tallest packed column is 346 (three cards); a gap in column 2 ends it at 506 / 376
    def cap(y):
        return mini("cap", {"c1_0": 0, "c1_1": 120, "c1_2": 240, "c2_0": 0, "c2_1": y}, [])
    qa, va, _ = cap(400)
    qb, vb, _ = cap(270)
    rows_parts = {"m0": {"col": 1, "verify": "tests.branch"}, "m1": {"col": 1, "verify": "tests.branch"},
                  "r0": {"col": 1, "verify": "unmeasured"}, "r1": {"col": 1, "verify": "noBranch"}, "r2": {"col": 1, "verify": "unmeasured"}}
    ph = packed_height([{"id": "m0", "h": 106.0}, {"id": "m1", "h": 106.0}, {"id": "r0", "h": 26.0}, {"id": "r1", "h": 26.0},
                        {"id": "r2", "h": 26.0}], rows_parts, False, "rows")
    ok = (qa["cap_packed"] == 346 and qa["cap_excess_pt"] == 160 and qa["cap_excess_boards"] == 1 and qa["cap_low_col"] == 2
          and qb["cap_excess_pt"] == 0 and qb["cap_excess_boards"] == 0 and qb["cap_excess_raw"] == 30 and ph == 370)
    r3["cap"] = {"160 over": [qa["cap_packed"], qa["cap_bottom"], qa["cap_excess_pt"], qa["cap_excess_boards"]],
                 "30 over (inside the 40 pt allowance)": [qb["cap_excess_raw"], qb["cap_excess_pt"], qb["cap_excess_boards"]],
                 "open column: 2 methods + caption + 3 rows": ph, "pass": ok}
    ok_all &= ok
    report["round3"] = r3

    def mkp(pts):
        pts = [tuple(map(float, p)) for p in pts]
        cum = [0.0]
        for i in range(len(pts) - 1):
            cum.append(cum[-1] + seg_len(pts[i], pts[i + 1]))
        return {"pts": pts, "cum": cum}
    unit = {
        "X crossing": classify_touch(mkp([[0, 0], [100, 100]]), mkp([[0, 100], [100, 0]]), (50, 50)) == "cross",
        "trunk branch": classify_touch(mkp([[0, 50], [40, 50], [40, 0], [100, 0]]),
                                       mkp([[0, 50], [40, 50], [40, 100], [100, 100]]), (40, 50)) != "cross",
        "T touch": classify_touch(mkp([[0, 50], [100, 50]]), mkp([[50, 0], [50, 50]]), (50, 50)) == "touch",
        "rounded path has arcs": rounded_path([[0, 0], [20, 0], [20, 20]]).count("A5.00,5.00") == 1,
        "min width G20 R0 = 632": min_width(20, 0) == 632,
    }
    report["unit"] = unit
    ok_all &= all(unit.values())
    sys.stdout.write(json.dumps(report, ensure_ascii=False, indent=1) + "\n")
    sys.stdout.write("SELF-TEST %s\n" % ("PASS" if ok_all else "FAIL"))
    if svg_dir:
        os.makedirs(svg_dir, exist_ok=True)
        run([graph], [bad], svg_dir=os.path.join(svg_dir, "ladder"), out=io.StringIO())
        run([gx], [Lf], svg_dir=os.path.join(svg_dir, "enclosed"), out=io.StringIO())
        for nm, (g3, l3) in (("block_frame", keep_bf), ("rails6", keep_par), ("hbar", keep_bar), ("detour", keep_det),
                             ("roots", keep_root)):
            run([g3], [l3], svg_dir=os.path.join(svg_dir, nm), out=io.StringIO())
    return 0 if ok_all else 1


def main(argv):
    svg = records = None
    quiet = pretty = False
    tog = False
    args = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--svg":
            svg = argv[i + 1]
            i += 2
            continue
        if a == "--graphs":
            GRAPHS.append(argv[i + 1])
            i += 2
            continue
        if a == "--records":
            records = argv[i + 1]
            i += 2
            continue
        if a == "--full":
            with open(argv[i + 1]) as f:
                FULL.update({g["name"]: g for g in json.load(f)})
            i += 2
            continue
        if a in ("--gutter", "--right", "--mark-inset"):
            CFG[a[2:].replace("-", "_")] = int(argv[i + 1])
            i += 2
            continue
        if a == "--quiet":
            quiet = True
        elif a == "--pretty":
            pretty = True
        elif a == "--toggle":
            tog = True
        else:
            args.append(a)
        i += 1
    if args and args[0] == "--self-test":
        return self_test(svg)
    if len(args) != 2:
        sys.stderr.write(__doc__)
        return 2
    with open(args[0]) as f:
        A = json.load(f)
    with open(args[1]) as f:
        B = json.load(f)
    if tog:
        r = toggle(A, B, pretty=pretty, graphs=json.load(open(GRAPHS[0])) if GRAPHS else None)
        return 0 if (r["moved_cols_0_4"] == 0 and r["entry_level_changed"] == 0 and r["band_x_moved"] == 0) else 1
    res, T, _ = run(A, B, svg_dir=svg, quiet=quiet, pretty=pretty, records=records)
    return 0 if T["validity_total"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
