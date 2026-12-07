#!/usr/bin/env python3
"""Reference placement of the 構成図 (the board of one screen): cards packed column by column, ONE corridor per
column for the lines that skip it, orthogonal lines on tracks.  This file is the normative statement of the rule
of docs/verify/11-board-wide-view.md 5g: where that text and this code could be read differently, the code is the
rule.  With none of its switches set (NOT PART OF THE RULE, below) it gives the decided placement; the viewer's
placement must give the same boxes, the same line points and the same checkpoints for every input
(tools/board-layout/check_board_layout.py compares them).

    python3 layout_ref.py <boards.json> <out layouts.json> [--width W] [--state open|closed] [--stats FILE]
    python3 layout_ref.py --input <placement input.json>            one layout as JSON on stdout; exit 2 with
                                                                    'PRECONDITION ...' on stderr for a bad input
    python3 layout_ref.py --make-input <boards.json> <name> <W> <open|closed> <out.json>
    (any other argument list prints this text and exits 2)

GRAPH FILE: a JSON list of {"name", "parts": [...], "edges": [...], optional "group", "titleW"}.
  part  {"id", "col": 0 screen | 1 ViewModel method | 2 UseCase, helper | 3 Repository | 4 API | 5 band (アプリ全体),
         "rows": number of marks (read only by card_h), "verify", optional "h": [normal, dense]}.
         A part of column 1 with verify "unmeasured" or "noBranch" is a ROW of the group 契約のないメソッド.
         kind, declared and tag are not read.  MODEL ORDER = the index in "parts"; it is the only tie-break.
  edge  {"from", "to", optional "label" (read on lines into the band), optional "labelW"}.  inferred is not read.
  sizes "h" on a part, "labelW" on a line, "group": {"box": [normal, dense], "rowH", "rowGap", "rowTop"} and
        "titleW" on the graph are taken as given.  What a graph does not give: card_h (from rows and the column
        width), label_w (6.6 per ASCII character, 11.5 per other, 3.3 per space, + 8), box 34 / 26, rows 26 high,
        6 apart, 6 under the box, title 264 wide.  THESE SIZES ARE INPUTS, NOT PART OF THE RULE.
PLACEMENT INPUT (--input; what the viewer's placement function takes; every size written out):
  {"v": 1, "name", "page": W (integer), "open": bool, "group": {"box": [n, d], "rowH", "rowGap", "rowTop"},
   "titleW", "parts": [{"id", "col", "rest": bool, "h": [normal, dense] (none on a rest part)}],
   "edges": [{"from", "to", and on a labelled line into the band "label", "labelW"}]}
  PRECONDITIONS (input_problems; anything else is refused with PRECONDITION, exit 2):
    the input is an object; "v" is the integer 1; "page" an integer 1 .. 100000; "open" true or false;
    "parts" and "edges" are lists of objects; "name", when given, is a string;
    every number is a finite number (never true / false);  "titleW" 0 .. 100000;
    "group": "box" two numbers and "rowH" 4 .. 100000, "rowGap" and "rowTop" 0 .. 100000, multiples of 0.5;
    a part: "id" a string that is not empty, is not "c1_rest", does not start with "bus:" (both are names the
      placement makes itself) and is no other part's id; "col" an integer 0 .. 5; "rest", when given, true or
      false, and true only in column 1; a part that is not rest has "h": two numbers 4 .. 100000, multiples of 0.5
      (the viewer rounds what it measures up to that, so that every top and level is exact); at most one part in
      column 0;
    a line: "from" and "to" name two different parts; no line twice with the same from and the same to (inside
      one of the columns 1-3, a -> b and b -> a are two lines and may both stand); it goes from column 0 to column
      1, from columns 1-3 to the same column or to a column further right up to column 4, or from column 4 into the
      band (none into the band from columns 1-3, none out of the band, none backwards, none inside column 4, none
      from the screen past column 1); "label", when given, is a string, and a label that is not empty stands only
      on a line into the band and comes with "labelW" 0 .. 100000.  An empty label is no label.
LAYOUT (one per graph, or the one of --input):
  {"name", "page": W, "width": max(W, minimum width), "dense",
   "geom": {"colW", "gap", "X": [x of columns 0-4], "boardW": 32 + 5 colW + 4 gap + R},
   "boxes": [{"id", "col", "x", "y", "w", "h"}]   columns 0-4 in model order, then the band cards in band order.
            The group box has the id "c1_rest" (column 1), closed AND open; its rows are boxes only when open.
   "edges": [{"from", "to", "points": [[x, y], ...]}]   one per line of the view, in the order of the input;
            every piece horizontal or vertical; points rounded to 2 decimals.
   "band": {"y", "h"} or null,  "labels": [{"target", "text", "x", "y", "w", "h"}],
   "bottom": the lowest y of any box, line point or the band,
   "check": {"cost", "corridor_gap", "corridor_lines", "free_lines", "Hlim", "layout", "second_pass",
             "dense_by_height", "tracks"}   checkpoints: the result of the search (P5) and the tracks per gutter,
   "notes" (free text), "group_room" (closed with a group; for pictures only)}.  y 0 = the top of the columns.

THE RULE (one placement serves both states: the closed view is the open view without the group's rows and their
lines.  Every number is in pt.  h = height, centre = top + h/2.)
  G   GEOMETRY for page width W.  R = 2 when a part of column 4 calls a part of column 5, else 0.
      G = min(44, max(24, floor((W - 552 - R) / 4)));  We = max(W, 552 + 4G + R);
      colW = max(104, min(220, floor((We - 32 - 4G - R) / 5)));
      gap = min(52, max(G, floor((We - 32 - 5 colW - R) / 4)));  column i starts at X[i] = 16 + i (colW + gap).
      (W 652: 104 / 25, with R 24.  W 1100: 178 / 44.  W 1330: 220 / 49.  W 1340 + R and wider: 220 / 52.)
  P0  DENSE = the largest number of cards in one column 0-4 is above 8 (the group counts as ONE card of column 1),
      or: not dense, and the closed board placed with the normal heights ends below 1800 (hc_closed: the lowest
      bottom among the phase-1 cards of columns 0-4 and the closed column 1; phase-2 cards and lines are not
      counted).  Then the whole placement is done again with the dense heights (check.dense_by_height = 1).
      Dense changes the heights only (a card's "h"[1], the group box's second height).  Card gap 14 in both.
  P1  COLUMN 0: the screen at y 0 (more parts: 14 apart).  COLUMN 1: the contract methods (not rows) in model
      order from y 0, 14 apart; the group box 14 under the last of them (at 0 when there is none); its rows start
      rowTop under the box, rowH high, rowGap apart.  col1_closed = the bottom of the group box (of the last
      method without a group).
  P2  THE CAP.  Hlim = max(packed(column 2), packed(3), packed(4), packed(0), col1_closed) with packed = the
      heights of ALL cards of the column + 14 between them (0 for none).
  Words.  fwd = the distinct lines (a, b) with col a < col b <= 4, in input order; callers[b], outs[a] in that
      order; same_callers[b] = the callers of b in its own column.  contract = all parts reached over fwd from the
      contract methods; rest_only = parts of columns 2-4 reached from rows and not in contract.  PHASE 1 = every
      part that is neither a row nor in rest_only; the others are phase 2.  lineless = a card of columns 2-4 with
      no fwd line in or out and no same-column line (lines into the band do not count).
      NET = all lines into one callee.  A net crosses every column between its callers and its callee ONCE.  In
      column j, a net with exactly one line through the column joins the BUS of that line's caller (key bus:a);
      the other nets keep their own key (the callee).  "line" below = one key in one column.  Per key: members
      (callees), mk = the smallest model index of the members, ideal / low = the highest / lowest level at which
      its callers arrive (phase-1 callers only when it has any).
      lvl(c, b, j) = the level at which the line c -> b arrives at column j: the centre of c when c is in column
      j-1 or later, else the level PL[b, j-1] at which the net of b crosses column j-1.
      inner span of a card = [top + 16, bottom - 16]; of a card lower than 33: its centre only.
  P3  ONE COLUMN j (2, 3, 4 in this order; column 4 has no lines through it).
      a  ORDER (column_plan).  conn: every phase-1 card with a placed phase-1 caller, sorted by the key
         (highest arrival, the list of all its phase-1 arrivals ascending, the list of its arrivals from callers
         that are not phase 1 ascending, model index); lists compare item by item, a shorter list that is a prefix
         first.  arrive = the highest arrival; its kind is ADJ when that caller stands in column j-1 or the line
         crosses column j-1 below the column at its own level (PK free), else COR.
         A phase-1 card without such a caller but with a phase-1 callee is a ROOT: est = the smallest lvl its
         callees get from their other placed phase-1 callers left of column j; with an est it joins conn with the
         key (est, (est), (), model index) and kind ADJ; without, it is a late root.
         Every other phase-1 card is free.  seq = conn in order.  Then the late roots, then the free cards, each
         in model order: a card with same-column callers already in seq goes right after the LOWEST of them (this
         is tried first, for late roots too); else a late root goes right after the HIGHEST card of seq that
         shares a phase-1 callee with it; else the card is a FILLER.  seq grows while this runs.  Fillers in model
         order.  Phase-2 cards (seq2): by (their highest arrival from any placed caller, 0 when none; model index).
      b  WANTED TOP of a card that has an arrival: arrive - (h - 16) for COR, arrive - h/2 for ADJ; never above
         the place the cards above leave (t0).  Other cards: t0.
      c  THE CORRIDOR is one SLOT gi of the column: 0 .. len(seq)-1 = above that card of seq; len(seq) + k =
         above card k of the tail (the fillers left over, then seq2); len(seq) + len(tail) = below everything.
         K lines need: between cards max(14, 12.5 + 8(K-1) + 12.5); above the first card 16 + 8(K-1) + 12.5.
         The gap OPENS: lo = the card above + 12.5 (16 at the top of the column), hi = the card above (0 at the
         top) + 72 - 12.5, at least lo + 8(K-1); the card below starts no higher than the last level + 12.5.
         corridor_levels(lo, hi): FIRST PASS order: keys with low > lo + 0.01 first, then by ideal, then mk.
         SECOND PASS (a hint exists): by (the hint's order value, mk), a key without a hint by its ideal.
         Line q (0-based, of K): lo_q = lo + 8q, at least 8 under the line before; hi_q = hi - 8(K-1-q);
         target t = the hint's level, else ideal; level = max(lo_q, t) when t <= hi_q + 0.01, else lo_q; then
         at most max(hi_q, lo_q).
      e  FORWARD PASS (column_run), top down through seq: t0 = the bottom of the card above + its need (14, or the
         corridor as in c; 0 or the corridor at the top); t = wanted top; FILLERS go in, in model order, while
         t0 + h(filler) + 14 <= room + 0.01, with room = t (second layout of P5, for a card 33 or higher that has
         an arrival and t > t0 + 0.01: room = max(t, arrive - 16)); a filler in the corridor's slot stands under
         the lines.  Then the card at max(t, t0).  Then the tail, each card at t0.  A slot beyond the last: no
         result.
      g  THE CAP (column_run).  PH = all needs + all heights.  PH > Hlim + 40 + 0.01 with a corridor above a card:
         no result (column_fit's first run skips this test).  limit = max(Hlim, PH).  Second pass only: when the
         opening beyond the need, soft, is in (0, 12] and PH + soft <= Hlim + 40 + 0.01, the gap keeps soft
         (need + soft).  BACKWARD PASS, bottom up: the last card ends at the limit at most; each card above ends
         at least its lower neighbour's need above that neighbour's top.
         Then the levels once more with corridor_levels on the final gap: (16, top of the first card - 12.5) in
         slot 0; (bottom of the last card + 12.5, no limit) below everything; (6, no limit) in a column without
         cards; else (bottom of the card above + 12.5, top of the card below - 12.5).
         LAST STEP: when the card under the gap starts more than 12.5 + 0.01 below the last level, the column is
         run again with the gap opening no further than that level (hi capped), until it does not.
      f  LINES BELOW THE COLUMN (column_fit; only when the corridor lies above a card).  With bottom = the bottom
         of the column after a first run, a key goes below when (1) ideal >= bottom + 30 - 0.01, or (2) third
         layout of P5 only: max(0, bottom + 30 - max(ideal, low)) < d, d = ideal - (c + 72) when ideal > c + 72,
         c - max(ideal, low) when max(ideal, low) < c, else 0, with c = the corridor's highest level.
         (3) OVERFLOW: over = PH - 8 (number that go below) - (Hlim + 40); when over > 0.01 only the first
         m - ceil(over / 8 - 1e-6) + 1 of the m other keys stay (in the order ideal, mk), and one fewer each time
         the run still has no result.  The column is run again without the keys that go below; they lie, in the
         order (ideal, mk), at max(ideal, new bottom + 30, the one before + 8); a key that lies at its ideal
         (within 0.01) is FREE (kind ADJ for its callees, see a).
  P5  THE SEARCH.  Three layouts: plain; hole filling (e); the second rule of f.  In each, for every slot g2 of
      column 2 (only 'below everything' when no line crosses it): evaluate = column 2 in g2, then every slot g3
      of column 3, each followed by column 4 and the cost; the smallest (round(cost, 1), g2, g3) is kept.  When a
      corridor exists: hints = for every key of columns 2 and 3 the smallest (order, level) over its members,
      with (centre of the callee, the corridor level clamped into the callee's inner span), or (next level, next
      level) for a member whose net also crosses the next column; the same g2 and g3 are evaluated again with
      the hints and the result is kept when its rounded cost <= the first + 0.05 (check.second_pass).
      Across slots the smaller (rounded cost, g2, g3) wins; a board of the second or third layout replaces a
      best board of the plain layout only when its rounded cost is lower by more than 0.05.
      cost = ink + detours + 1 x empty + 12 x crossings + 6 x bends + 40 x bars + 60 x dips, where the lines are
      taken as R6 enters them (board_lines), once for view 1 (lines whose caller is not a row) and once for
      view 2 (all lines):
        detours    per line, e = its vertical travel beyond |end - start|: 4 e, + 100 when e > 0.5
        bends      1 per vertical run longer than 0.01
        ink        the vertical extent of every trunk: per gutter, a piece that is not a straight line between
                   neighbours belongs to its callee side when that side receives >= 2 sources and at least as many
                   as its source sends, else to its source side (the group's one trunk of R1 is NOT known here)
        crossings  per gutter and pair of trunks whose extents overlap: the smaller count of the two orders
        bars       per column 2, 3: levels (rounded to 0.1) closer than 13 - 0.01 to the level above
        dips       per column 2, 3 with a lineless card: levels at or under the highest bottom of such a card
                   (- 0.01) and more than 0.01 below the level at which the line leaves
      empty (once): per column 2-4, bottom - packed height; + the top of its first card unless a line crosses
                   the column above it; for columns 3, 4 + the mean of (top - packed place) over its cards.
  R   ROUTING (render; per state).  Lines are horizontal and vertical only and run in the gutters, in a column's
      corridor, below a column and in the band head.
      R6 ENTRY (entry_lines, callee_entries, shared_entry), per callee in model order.  One line per caller in
         the column before (arrival = its centre; when that caller has exactly one line out in this view it may
         leave anywhere in its inner span); one line per distinct arrival level (rounded to 0.01) of the callers
         further left.  Lines of rows only are settled after the others.
         a  a span line whose span overlaps the callee's inner span is one horizontal at the point of the overlap
            nearest its centre; a fixed line whose arrival lies within 0.01 of the inner span enters there.
         b  the others join a level in use: arrival above the highest -> the highest, else the lowest.
         c  no level in use: one shared level = the callee's centre clamped into the arrivals and the inner span
            (apart: the end of the span nearest the arrivals); then, when lines crossed a column, of [that, lb,
            hb] the one with the least turning back (rounded to 0.1), then the nearest; then, when an arrival is
            within (0.01, 10) of it, of [it, each arrival - 10, each arrival + 10 inside the span] the one with
            the fewest such arrivals, then the nearest.
         In c the levels a ROW had before the last crossing are not counted for a line it shares with a
         contract caller: the line enters at the same level closed and open.
      B  THE BAND.  top = the bottom of the lowest box of columns 0-4 in view + 24, or, when lower, the lowest
         level at which a line in view crosses a column (in a corridor or below the column, P3 f) + 14.  ORDER
         (from the lines into the band): the called cards by their first caller (centre, then model index, of the
         callers in column 4), then model index; then the uncalled in model order.  The callers are cards of
         column 4, the same closed and open, so the order is the same in both states.  Card k stands in row
         k // 5, column 4 - k % 5.  One channel at X[4] + colW + 6 for the lines.
         One lane 12 under the band top, or 31 when a lane would pass over the title (x 20 - 4 .. 20 + titleW + 4).
         head = max(36, lane + 10 with a line, lane + 4 + labels + 10 with a label).  Later rows: 14 apart, or
         6 + 3 (targets in the row - 1) + (4 + labels + 10, or 10); their lanes 6 + 3q under the row above; the
         drop runs at X[s] - gap/2 (6 for column 0) + 2 min(index % 5, 3) - 3.  band = {top, last row top + its
         height + 18}.  LABELS: one per band card and distinct text, 18 high, at entry x + 6, width
         min(labelW, max(40, colW - 36)).
      R7 SAME-COLUMN lines: a bracket in the gutter right of the column, leaving and entering the right edges 20
         in from the near ends of the two cards (34 for the upward line of a mutual pair; h/2 - 2 at most).
         Column 4 -> band: right edge, 12 above the bottom -> the channel -> the lane -> X[s] + 24 -> the card's
         top (a card of a later band row: the lane -> the drop -> the row's lane -> X[s] + 24 -> the top).
      R1 TRUNKS per gutter (build_nets): a straight line is no trunk; a piece belongs to its callee side
         (callee, corridor line or band card) when that side receives >= 2 sources and at least as many as the
         source sends, else to its source; in the open view all pieces that start at rows form ONE trunk.
      R2 TRACKS (route_tracks, track_xs): only trunks 0.5 or longer.  n0 = the most trunks past one height (a
         trunk counts to 24 under its end); n = n0 .. min(n0 + 2, max(n0, floor(w / 6 + 1e-6) - 1)); tracks at
         left + i w / (n + 1), or, when that pitch is under 6 and n > 1, the outer ones 6 from the cards.
      R4 per n: 8 orders (variant % 4: by (top, bottom), longest, shortest, most pins; then the trunks' fixed
         rank) x 2 (side-by-side term on, off).  Variants 0-3: a trunk named after a corridor line prefers the
         LEFT like source trunks, variants 4-7: the right like the other callee-side trunks.  Greedy: each trunk
         takes the free track (24 apart end to end) with the smallest (zone, round(badness, 2), preference
         rank).  Then up to 6 rounds of single moves, pair trades and whole-track swaps (n <= 12), each on a
         strict decrease of (zone, round(badness, 2)).  Drawn: of the arrangements with at most TRK_XTOL
         (100000) crossing pairs more than the fewest found, the smallest (zone, round(badness, 2), n,
         variant, 0 with the term / 1 without).
      R3 BADNESS: zone = round(length inside avoid zones / 10) (half to even); + length beside foreign cards
         within 10 of the track / 150; + 4 per line that crossed a column and turns within 14 of the next column
         at the height (2 inside) of a card it does not go to; + per pair of trunks: crossing pairs (net_cross;
         + 20 per horizontal lying on another's, within 0.6) + side-by-side length (> 40) x (1 - d / 14) / 50
         for tracks d < 14 apart.
      R5 FRAMES (frame_loop, frames): a card with foreign lines within D on 3 or more sides, more than half of
         each.  D = 12: of its LEFT and RIGHT sides, only those that are covered so get an avoid zone in the
         gutter beside them (D + 0.5 wide, the card's height; top and bottom never); track again; 4 more rounds
         at most, and no further round when no new zone came.  Then,
         when none is left at 12 but some at 16: the same at 16, kept only with fewer frames at 16, none at 12
         and no more crossings (cross_pairs); else the zones are put back and the gutters tracked again.
      PATHS (build_paths, simplify): right edge of the caller at its leave level, then per gutter (track, level
      in), (track, level out), then the left edge of the callee; rounded to 2 decimals; equal neighbours and
      collinear middle points dropped.
ROUNDING AND TIES.  round() here is Python's: the exact binary value, ties to even (round(0.15, 1) = 0.1,
round(2.5) = 2).  It decides: the cost key (evaluate), the levels of bars and dips in the cost, track scores,
pin levels, entry levels, the label's x, the points.  Sorts never rely on stability (every key ends in a model
index or a rank); min() takes the first of equals.  Tolerances are part of the rule and are copied with their
strictness.  The text of an id decides nothing: ids are compared for equality only, every order is by model
index (net_rank gives a trunk its fixed rank from the kind of its key and the model indices in it).

NOT PART OF THE RULE (kept for comparison; a port does not carry them; each stands at the value named):
  options  --late none|pitch (level), --band reserve (follow), --settle (off: the settle step, D4),
           --anchor median (first), --no-limit, --no-passage, --no-roots, --group inline (rows),
           --gutter G (44), --baseline (the row layout before 5g), --full FILE (closed graph files)
  switches (environment) OPEN_WIDE (0: no third pass, D3), GUTTER_AUTO (1), CLOSED_LINK (0), GROUP_BOX_OPEN (1),
           TIE_PH2, TIE_LEX, RISERS_FIRST, BUS, FILL_SLIDE, FREE_VAR, FREE_CROSS, OVERFLOW, GAP_CLOSE, GROUP_BUS
           (1: on, part of the rule as it stands), TAIL_PH2_FIRST, FILL_UNDER, BELOW_LIFT, COR_TOP_PEN, FREE_NEAR
           (0: off), SETTLE_MODE, SETTLE_GAIN, OPEN_GAIN (unused by the rule), and the numbers PASS_TOP,
           PASS_BOT, DETOUR_TOL, ENTER_OPEN, COST_*, TRK_EXTRA, TRK_D0, TRK_SWAP_MAX, TRK_XTOL, RAIL_PT, FRAME_D,
           FRAME_WIDE, FRAME_ROUNDS (their defaults are the rule), DEBUG and DBG2 (they print only).
           A switch that is present in the environment is REFUSED by --input, by check_board_layout.py and by
           coverage_ref.py (exit 2, '... CANNOT ATTEMPT: <NAME> is set ...'): the decided rule has none set.
           SWITCHES lists them; switches_set() names those present.
  code     settle(), baseline(), bez(), the third pass in the search, the 'reserve' branch of the band, the lines
           across column 1, lines from columns 1-3 into the band (a trunk in the gutter right of the caller
           down to the lane), lines out of the band, backward lines, a line from a part to itself, brackets
           left of column 4: the preconditions rule their inputs out.
NOT DONE (known, and left so on purpose): six or more trunks side by side in one gutter lie about 6 apart (a
comb); corridor lines lie exactly 8 apart; opening the group can move a trunk to another track (levels stay).
Python 3 standard library only.  Deterministic.  Selection, hover, filter and zoom are never read.
"""
import json
import math
import sys

import os

SWITCHES = {}        # name -> default: the environment switches (NOT PART OF THE RULE; the decided rule has none set)


def _env(name, default):
    SWITCHES[name] = default
    return os.environ.get(name, default)


def switches_set():
    """the switches that are present in the environment, sorted (the decided rule is the reference with none)"""
    return sorted(n for n in SWITCHES if n in os.environ)


TIE_PH2 = _env('TIE_PH2', '1') == '1'        # order ties look at the lines that are not phase 1 (P3 a)
FILL_SLIDE = _env('FILL_SLIDE', '1') == '1'  # the search also tries the board with hole filling (P5)
SLIDE_GAIN = 0.05      # hole filling wins only when the cost is lower by more than this
OVP = 20     # a horizontal that would lie on another trunk's horizontal weighs as this many crossing pairs
BUS = _env('BUS', '1') == '1'
SCREEN_H = 900.0
GAP = 14.0
PASS_TOP = float(_env('PASS_TOP', '12.5'))   # corridor line to the card above it.  Only 0.5 more than check3's 'enclosed' distance (12): R5's second step looks 16 pt around a card so that this line IS a side
PASS_STEP = 8.0          # corridor lines this far apart (no bar of close parallels)
COR_TOP0 = 16.0          # first corridor line when the corridor lies above the first card of a column
COR_FREE0 = 6.0
CAP_ALLOW = 40.0         # the fixed needs of one column may pass the cap by this much at most
COST_DETOUR = 4.0        # per point of detour, per view
COST_DETOUR_LINE = 100.0 # per line that detours by more than DETOUR_TOL, per view
DETOUR_TOL = float(_env('DETOUR_TOL', '0.5'))
ENTER_OPEN = float(_env('ENTER_OPEN', '12'))   # a corridor gap may stay this much wider than its need, cap or not, to let a line enter straight
TIE_LEX = _env('TIE_LEX', '1') == '1'
RISERS_FIRST = _env('RISERS_FIRST', '1') == '1'
OVERFLOW = _env('OVERFLOW', '1') == '1'
FREE_CROSS = _env('FREE_CROSS', '1') == '1'
FREE_CLEAR = 30.0         # a line crosses a column outside the corridor only this far below the column's last card
OPEN_MAX = 72.0          # the corridor gap opens this far at most to let a line leave its caller straight
DEBUG = _env('DEBUG', '0') == '1'
DBG2 = bool(_env('DBG2', ''))
TAIL_PH2_FIRST = _env('TAIL_PH2_FIRST', '0') == '1'
FILL_UNDER = _env('FILL_UNDER', '0') == '1'
COST_DIP = float(_env('COST_DIP', '60'))     # per line across a column that dips under a card without lines, per view
BELOW_LIFT = _env('BELOW_LIFT', '0') == '1'
SETTLE_MODE = _env('SETTLE_MODE', 'costfan')     # cost: P4 moves a card only when the board gets cheaper
SETTLE_GAIN = float(_env('SETTLE_GAIN', '0.05'))
GAP_CLOSE = _env('GAP_CLOSE', '1') == '1'    # a corridor gap never stays wider than its lines use (P3g)
COST_EMPTY = 1.0
COST_BEND = float(_env('COST_BEND', '6'))     # per vertical run of a line (two corners), per view
FREE_NEAR = float(_env('FREE_NEAR', '0'))
FREE_VAR = float(_env('FREE_VAR', '1'))
OPEN_WIDE = float(_env('OPEN_WIDE', '0'))    # D3: 0 = the corridor opens to OPEN_MAX at most (no third pass)
OPEN_GAIN = float(_env('OPEN_GAIN', '0.05'))   # a line crosses under the column when that way is shorter than the way to the corridor by this much
COST_MASS = float(_env('COST_MASS', '1'))
COST_TOP = float(_env('COST_TOP', '1'))     # per pt the first card of columns 2-4 starts below the top
COST_BAR = float(_env('COST_BAR', '40'))     # per line across a column that lies closer than BAR_D to the line above it, per view
BAR_D = 13.0
COST_CROSS = float(_env('COST_CROSS', '12'))   # per crossing pair no track order can avoid, per view
COR_TOP_PEN = float(_env('COR_TOP_PEN', '0'))
PASS_BOT = float(_env('PASS_BOT', '12.5'))   # corridor line to the card below it (its tag reaches 8 pt up)
BAND_CLEAR = 24.0
BAND_HEAD = 36.0
BAND_ROWGAP = 14.0
BAND_FOOT = 18.0
CARD_INNER = 16.0      # lines enter and leave a card this far from its top and bottom (the corner radius is 12)
TRK_L = 6.0             # no track nearer than this to a card
TRK_PITCH = 6.0         # a gutter is "comfortable" while its tracks are this far apart or more
TRK_SEP = 24.0          # two trunks on one track keep this much height between them
TRK_EXTRA = int(_env('TRK_EXTRA', '2'))           # tracks tried beyond the number a gutter needs
TRK_D0 = float(_env('TRK_D0', '14'))            # two trunks closer than this that run side by side cost (R3)
TRK_ROUNDS = 6
TRK_SWAP_MAX = int(_env('TRK_SWAP_MAX', '12'))   # gutters with more tracks than this skip the whole-track swaps
TRK_XTOL = float(_env('TRK_XTOL', '100000'))   # an arrangement may have this many crossing pairs more than the fewest found
RAIL_MIN = 40.0         # ... when they run together longer than this
RAIL_PT = float(_env('RAIL_PT', '50'))           # this much of two trunks on top of each other (distance 0) weighs as one crossing pair
HUG_D = 10.0            # a trunk this near a card that is not its own
HUG_PT = 150.0          # this much of it weighs as one crossing pair
AIM_D = 14.0            # a line that crossed a column and turns this near before a card it does not go to
AIM_PEN = 4.0           # ... weighs as this many crossing pairs
# sizes that are INPUTS of the placement (the app's numbers); a graph or a placement input may give its own
GROUP_SIZES = {"box": [34.0, 26.0], "rowH": 26.0, "rowGap": 6.0, "rowTop": 6.0}   # group box normal / dense, its opened rows
TITLE_W = 264.0          # width of the band title; the title occupies x TITLE_X0 .. TITLE_X0 + width
CLOSED_LINK = _env('CLOSED_LINK', '0') == '1'    # the closed view has no line to the group box
GUTTER_AUTO = _env('GUTTER_AUTO', '1') == '1'    # the minimum gutter gives way on a narrow page (G)
MARK_INSET = 20
TITLE_X0 = 20.0         # the band title starts here (its width is an input: TITLE_W when none is given)
LANE_TOP = 12.0
LANE_UNDER = 31.0
LANE_STEP = 3.0
LBL_H = 18.0
LBL_GAP = 4.0
TAG_CLEAR = 10.0
ENTRY_IN = 24.0
BR_IN = (20.0, 34.0)
FRAME_D = float(_env('FRAME_D', '12'))          # a line this close beside a card counts as one side of a frame (check3's 'enclosed' distance)
FRAME_WIDE = float(_env('FRAME_WIDE', '16'))    # ... and of a loose frame, taken apart only when that costs no crossing (R5)
RADIUS = 5.0           # corners are drawn with this radius (clamped to half the shorter neighbour)
GROUP_BOX_OPEN = _env('GROUP_BOX_OPEN', '1') == '1'   # the open output carries the group box too (LAYOUT, "boxes")
GROUP_BUS = _env('GROUP_BUS', '1') == '1'
FRAME_ROUNDS = int(_env('FRAME_ROUNDS', '4'))


def geom(W, G, R):
    Wmin = 32 + 5 * 104 + 4 * G + R
    We = max(W, Wmin)
    colW = max(104, min(220, (We - 32 - 4 * G - R) // 5))
    gap = min(52, max(G, (We - 32 - 5 * colW - R) // 4))
    X = [16 + i * (colW + gap) for i in range(5)]
    return We, colW, gap, X


def gutter_min(W, G, R):
    """G: the minimum gutter is 44 only when the page is wide enough for it, and never under 24"""
    if not GUTTER_AUTO:
        return G
    return min(G, max(24, (W - 32 - 5 * 104 - R) // 4))


def rail_of(g):
    """R = 2 when an API (column 4) calls into the band (column 5): the room of the one channel"""
    col = {p["id"]: p["col"] for p in g["parts"]}
    return 2 if any(col.get(e["from"]) == 4 and col.get(e["to"]) == 5 for e in g["edges"]) else 0


def is_rest(p):
    return p["col"] == 1 and p.get("verify") in ("unmeasured", "noBranch")


def sizes_of(g):
    """the sizes a graph gives (keys 'group' and 'titleW'), else the defaults"""
    s = dict(GROUP_SIZES)
    s.update(g.get("group") or {})
    return {"gh": (float(s["box"][0]), float(s["box"][1])), "row_h": float(s["rowH"]), "row_gap": float(s["rowGap"]),
            "row_top": float(s["rowTop"]), "title_w": float(g["titleW"] if g.get("titleW") is not None else TITLE_W)}


def part_h(p, dense, colW):
    """a card's height: the explicit pair 'h' = [normal, dense] when the part carries one, else card_h"""
    h = p.get("h")
    if h is not None:
        return float(h[1] if dense else h[0])
    return card_h(p, dense, colW)


def card_h(p, dense, colW):
    if p.get("verify") == "group":
        return 26.0 if dense else 34.0
    n = min(int(p.get("rows", 0) or 0), 400)
    per = max(1, (colW - MARK_INSET + 3) // 13)
    k = (n + per - 1) // per if n > 0 else 0
    if dense:
        return 44.0 + max(26.0, 13.0 + 13.0 * k)
    return 56.0 + max(50.0, 32.0 + 13.0 * k)


def label_w(text):
    """width of a label at 11 pt: ASCII 6.6, other 11.5, plus 8 padding (the same rule for every text)"""
    if not text:
        return 0.0
    w = 0.0
    for ch in text:
        w += 3.3 if ch == " " else (6.6 if ch.isascii() else 11.5)
    return round(w + 8, 1)


class Opts:
    def __init__(self):
        self.W = 1100
        self.G = 44
        self.group = "rows"
        self.state = "open"
        self.anchor = "first"
        self.settle = False          # D4
        self.late = "level"          # D1
        self.limit = True
        self.passage = True
        self.roots = True
        self.band = "follow"


def closed_of(g):
    """the closed view: the group's methods removed with their lines, one 'c1_rest' box after column 1 (no line
    goes to that box)."""
    rest = {p["id"] for p in g["parts"] if is_rest(p)}
    parts = [p for p in g["parts"] if p["id"] not in rest]
    if rest:
        k = max([i for i, p in enumerate(parts) if p["col"] <= 1] + [-1]) + 1
        parts.insert(k, {"id": "c1_rest", "col": 1, "kind": "method", "rows": 0, "declared": True, "tag": "-",
                         "verify": "group"})
    edges = [e for e in g["edges"] if e["from"] not in rest and e["to"] not in rest]
    out = {"name": g["name"], "parts": parts, "edges": edges}
    for k in ("group", "titleW"):
        if k in g:
            out[k] = g[k]
    if rest and CLOSED_LINK:
        for s in [p["id"] for p in parts if p["col"] == 0]:
            edges.append({"from": s, "to": "c1_rest", "inferred": True, "label": ""})
    return out


def shared_entry(top, h, atts, skips):
    """R6c: the one height at which the lines that cannot enter straight enter a callee.  atts: the sorted levels
    they arrive at; skips: (level before the last crossing, level of the last crossing) of every line that comes
    across a column.  Inside the span of the arrivals, as near the card's centre as it gets; when a line that
    crossed a column would turn back there, the point of the inner span where the lines turn back least; and no jog
    shorter than two corner radii."""
    cen = top + h / 2
    if h < 2 * CARD_INNER + 1:
        lb = hb = cen
    else:
        lb, hb = top + CARD_INNER, top + h - CARD_INNER
    amin, amax = atts[0], atts[-1]
    lo, hi = max(amin, lb), min(amax, hb)
    if lo <= hi:
        e0 = min(max(cen, lo), hi)
    else:
        near = amin if amin > hb else amax
        e0 = min(max(near, lb), hb)
    if skips:
        def exc(e):
            return sum(abs(p_ - t_) + abs(t_ - e) - abs(p_ - e) for p_, t_ in skips)
        cands = [e0, lb, hb]
        e0 = min(cands, key=lambda c: (round(exc(c), 1), abs(c - e0)))
    # no jog shorter than two corner radii: move the entry away from an arrival that is nearer than that
    def tiny(c):
        return sum(1 for v in atts if 0.01 < abs(v - c) < 2 * RADIUS)
    if tiny(e0):
        cands = [e0] + [c for v in atts for c in (v - 2 * RADIUS, v + 2 * RADIUS) if lb - 0.01 <= c <= hb + 0.01]
        e0 = min(cands, key=lambda c: (tiny(c), abs(c - e0)))
    return e0


def callee_entries(top, h, lines):
    """R6: where every line into one callee leaves (lines from the column before) and enters.
    lines: [{"k": key, "arr": the level the line arrives at in the last gutter, "span": (lo, hi) = the inner span
    of a caller beside the callee that has only this one line (it may leave anywhere in it), else None,
    "prevs": for a line that crossed the column before: the levels it had before that crossing, "row": True for
    a line of the opened group's rows}.  Returns {key: (leaves at, enters at, straight)}.
    a  a line whose arrival lies in the callee's inner span enters there, straight;
    b  the others join the nearest straight line: those arriving above the callee the highest one, those arriving
       below it the lowest one;
    c  when no line is straight they share one entry (shared_entry).
    The lines that are drawn in both views are settled first; the rows of the opened group then enter straight or
    join what is there, so that opening the group changes no line of the closed view."""
    cen = top + h / 2
    if h < 2 * CARD_INNER + 1:
        lb = hb = cen
    else:
        lb, hb = top + CARD_INNER, top + h - CARD_INNER
    out = {}
    levels = []                    # entry levels in use
    for grp in (False, True):
        ls = [ln for ln in lines if bool(ln.get("row")) == grp]
        if not ls:
            continue
        rest = []
        for ln in ls:
            a = ln["arr"]
            v = None
            if ln.get("span") is not None:
                lo, hi = max(ln["span"][0], lb), min(ln["span"][1], hb)
                if lo <= hi + 1e-9:
                    v = min(max(a, lo), hi)
            elif lb - 0.01 <= a <= hb + 0.01:
                v = min(max(a, lb), hb)
            if v is None:
                rest.append(ln)
            else:
                out[ln["k"]] = (v if ln.get("span") is not None else a, v, True)
                levels.append(v)
        if not rest:
            continue
        if levels:
            top_l, bot_l = min(levels), max(levels)
            for ln in rest:
                e = top_l if ln["arr"] < top_l else bot_l
                out[ln["k"]] = (ln["arr"], e, False)
        else:
            atts = sorted(set(round(ln["arr"], 2) for ln in rest))
            skips = [(p_, ln["arr"]) for ln in rest for p_ in (ln.get("prevs") or [])]
            e = shared_entry(top, h, atts, skips)
            for ln in rest:
                out[ln["k"]] = (ln["arr"], e, abs(ln["arr"] - e) < 0.01)
            levels.append(e)
    return out


def entry_lines(b, cs, cb, colf, centre, inner, plev, nout, rows):
    """the lines into callee b for callee_entries: one per caller in the column before, one per level at which the
    callers further left arrive (all lines of a net cross a column together, so normally one).
    A far line that a contract caller and a group row share is a closed-view line; the rows' earlier levels are
    left out of its 'prevs', so that the level at which it enters is the same closed and open."""
    lines = []
    far = {}
    for c in cs:
        if colf[c] == cb - 1:
            lines.append({"k": ("a", c), "arr": centre(c), "span": inner(c) if nout.get(c, 0) == 1 else None,
                          "row": c in rows})
        else:
            arr = round(plev(c, b, cb - 1), 2)
            prev = centre(c) if colf[c] == cb - 2 else plev(c, b, cb - 2)
            f = far.setdefault(arr, {"k": ("f", arr), "arr": arr, "span": None, "prevs": [], "row": True, "cs": [],
                                     "rprevs": []})
            f["cs"].append(c)
            if c in rows:
                f["rprevs"].append(prev)
            else:
                f["row"] = False
                f["prevs"].append(prev)
    for arr in sorted(far):
        f = far[arr]
        if f["row"]:
            f["prevs"] = f["rprevs"]       # a line of rows only: all of them
        del f["rprevs"]
        lines.append(f)
    return lines


# ====================================================================================================== placement
class Plan:
    pass


def plan_board(g, o):
    """positions of every part of the OPEN graph (phase 1 + phase 2) and every net passage."""
    parts = g["parts"]
    col = {p["id"]: p["col"] for p in parts}
    R = rail_of(g)                                # the one band channel
    geo = geom(o.W, gutter_min(o.W, o.G, R), R)
    counts = []
    rows_mode = o.group == "rows"
    for c in range(5):
        ps = [p for p in parts if p["col"] == c]
        if c == 1 and rows_mode:
            n = sum(1 for p in ps if not is_rest(p)) + (1 if any(is_rest(p) for p in ps) else 0)
        else:
            n = len(ps)
        counts.append(n)
    dense = max(counts + [0]) > 8
    P = place(g, o, dense, geo)
    if not dense and P.hc_closed > 2 * SCREEN_H:
        P = place(g, o, True, geo)
        P.S["dense_by_height"] = 1
    P.R = R
    return P


def place(g, o, dense, geo):
    We, colW, gap, X = geo
    parts = g["parts"]
    edges = g["edges"]
    model = {p["id"]: k for k, p in enumerate(parts)}
    col = {p["id"]: p["col"] for p in parts}
    rows_mode = o.group == "rows"
    rest_ids = {p["id"] for p in parts if is_rest(p)} if rows_mode else set()
    sz = sizes_of(g)
    H = {p["id"]: (sz["row_h"] if p["id"] in rest_ids else part_h(p, dense, colW)) for p in parts}
    GH = sz["gh"][1 if dense else 0]
    S = {"dense": int(dense)}

    def bump(k, v=1):
        S[k] = S.get(k, 0) + v

    fwd = []
    for e in edges:
        a, b = e["from"], e["to"]
        if a in col and b in col and col[a] < col[b] <= 4 and (a, b) not in fwd:
            fwd.append((a, b))
    callers, outs, same_callers = {}, {}, {}
    for a, b in fwd:
        callers.setdefault(b, []).append(a)
        outs.setdefault(a, []).append(b)
    for e in edges:
        a, b = e["from"], e["to"]
        if a in col and b in col and col[a] == col[b] and a != b and col[a] <= 4:
            same_callers.setdefault(b, []).append(a)

    def reach(start):
        seen = set(start)
        st = list(start)
        while st:
            a = st.pop()
            for b in outs.get(a, []):
                if b not in seen:
                    seen.add(b)
                    st.append(b)
        return seen
    contract = reach([p["id"] for p in parts if p["col"] == 1 and p["id"] not in rest_ids])
    grp = reach(list(rest_ids)) if rest_ids else set()
    rest_only = {p for p in grp if 2 <= col[p] <= 4 and p not in contract}

    def ph1(pid):
        return pid not in rest_ids and pid not in rest_only
    lineless = {p["id"] for p in parts if 2 <= p["col"] <= 4 and p["id"] not in callers and p["id"] not in outs
                and p["id"] not in same_callers and not any(p["id"] in v for v in same_callers.values())}

    # ------------------------------------------------------------------ P1: columns 0 and 1
    y0 = {}
    order = {}
    cur = 0.0
    order[0] = [p["id"] for p in parts if p["col"] == 0]
    for pid in order[0]:
        y0[pid] = cur
        cur += H[pid] + GAP
    c1 = [p["id"] for p in parts if p["col"] == 1]
    c1c = [q for q in c1 if q not in rest_ids]
    c1r = [q for q in c1 if q in rest_ids]
    cur = 0.0
    for pid in c1c:
        y0[pid] = cur
        cur += H[pid] + GAP
    cbot = max([y0[q] + H[q] for q in c1c] or [0.0])
    group_y = None
    if c1r:
        group_y = cbot + GAP if c1c else 0.0
        cur = group_y + GH + sz["row_top"]
        for pid in c1r:
            y0[pid] = cur
            cur += sz["row_h"] + sz["row_gap"]
        col1_closed = group_y + GH
    else:
        col1_closed = cbot
    order[1] = c1c + c1r

    def packed(ids):
        return sum(H[i] for i in ids) + GAP * max(0, len(ids) - 1) if ids else 0.0

    # ------------------------------------------------------------------ P2: the cap
    colids = {c: [p["id"] for p in parts if p["col"] == c] for c in (2, 3, 4)}
    Hlim = max([packed(colids[c]) for c in (2, 3, 4)] + [packed(order[0]), col1_closed])
    S["Hlim0"] = Hlim

    def lvl(y, PL, c, b, j):
        """level at which the line c->b arrives at column j (its net's corridor level in column j-1 for a skip line)"""
        if col[c] >= j - 1:
            return y[c] + H[c] / 2
        return PL.get((b, j - 1), y[c] + H[c] / 2)

    # lines through column j: (caller, callee, phase)
    through = {j: [(a, b, 1 if (ph1(a) and ph1(b)) else 2) for a, b in fwd if col[a] < j < col[b]] for j in (1, 2, 3)}

    def corridor_keys(j, y, PL):
        """the nets that cross column j, as corridor lines: key -> {members, phase, ideal, mk}.
        A BUS: nets whose only line through column j comes from one caller share one line."""
        n_all = {}
        for a, b, ph in through[j]:
            n_all[b] = n_all.get(b, 0) + 1
        keys = {}
        for a, b, ph in through[j]:
            if a not in y:
                continue
            key = ("bus:%s" % a) if (BUS and n_all[b] == 1) else b
            k = keys.setdefault(key, {"members": [], "phase": 2, "ideal1": None, "ideal2": None, "mk": 1e9,
                                      "low1": None, "low2": None})
            if b not in k["members"]:
                k["members"].append(b)
            k["mk"] = min(k["mk"], model[b])
            v = lvl(y, PL, a, b, j)
            if ph == 1:
                k["phase"] = 1
                k["ideal1"] = v if k["ideal1"] is None else min(k["ideal1"], v)
                k["low1"] = v if k["low1"] is None else max(k["low1"], v)
            k["ideal2"] = v if k["ideal2"] is None else min(k["ideal2"], v)
            k["low2"] = v if k["low2"] is None else max(k["low2"], v)
        for k in keys.values():
            k["ideal"] = k["ideal1"] if k["ideal1"] is not None else k["ideal2"]
            k["low"] = k["low1"] if k["low1"] is not None else k["low2"]
        return keys

    SL = {"on": False, "near": False, "open": OPEN_MAX}       # hole filling on or off for the board being laid out (set by the search, P5)

    def column_plan(j, y, PL, PK=None):
        """the order of column j (P3 a-c) and its corridor lines; no positions yet"""
        ids1 = [pid for pid in colids[j] if ph1(pid)]
        ids2 = [pid for pid in colids[j] if not ph1(pid)]
        conn, late_roots, free = [], [], []
        arrive, akind, afirst = {}, {}, {}
        for pid in ids1:
            cs = [c for c in callers.get(pid, []) if ph1(c) and c in y]
            if cs:
                arr = sorted((lvl(y, PL, c, pid, j), model[c], c) for c in cs)
                lv = [a_[0] for a_ in arr]
                sel = (len(lv) - 1) // 2 if o.anchor == "median" else 0
                arrive[pid] = lv[sel]
                akind[pid] = "adj" if (col[arr[sel][2]] == j - 1 or (PK or {}).get(("free", pid, j - 1))) else "cor"
                afirst[pid] = arr[0][2]
                tie = tuple(lv) if TIE_LEX else (sum(lv) / len(lv),)
                # then the arrivals of the lines that are not phase 1 (from the cards reached only through the
                # group and from the group's rows), from the top; a card without such lines comes first
                tie2 = tuple(sorted(lvl(y, PL, c, pid, j) for c in callers.get(pid, [])
                                    if not ph1(c) and c in y)) if TIE_PH2 else ()
                conn.append(((lv[sel], tie, tie2, model[pid]), pid))
            elif o.roots and [b for b in outs.get(pid, []) if ph1(b)]:
                est = root_est(pid, j, outs, callers, ph1, col, y, lambda c, b, jj: lvl(y, PL, c, b, jj))
                if est is not None:
                    arrive[pid] = est
                    akind[pid] = "adj"
                    conn.append(((est, (est,), (), model[pid]), pid))
                else:
                    late_roots.append(pid)
            else:
                free.append(pid)
        conn.sort()
        seq = [pid for _, pid in conn]
        fillers = []
        for pid in late_roots + free:
            sc = [c for c in same_callers.get(pid, []) if c in seq]
            if not sc and pid in late_roots:
                # a root that shares a callee with a card of this column sits right under the highest such card
                sc = [c for b in outs.get(pid, []) if ph1(b) for c in callers.get(b, [])
                      if c != pid and c in seq]
                if sc:
                    k = min(seq.index(c) for c in sc)
                    seq.insert(k + 1, pid)
                    continue
            if sc:
                k = max(seq.index(c) for c in sc)
                seq.insert(k + 1, pid)
            else:
                fillers.append(pid)
        fillers.sort(key=lambda q: model[q])
        # phase 2 (cards reached only through the group): below everything, by their highest arrival
        keyed = []
        for pid in ids2:
            cs = [c for c in callers.get(pid, []) if c in y]
            lv = sorted(lvl(y, PL, c, pid, j) for c in cs) or [0.0]
            keyed.append((lv[0], model[pid], pid))
        keyed.sort()
        seq2 = [pid for _, _, pid in keyed]

        def want(pid, t0):
            if pid not in arrive or o.late == "none":
                return t0
            h = H[pid]
            if akind[pid] == "cor":
                anc = arrive[pid] - (h - CARD_INNER)      # a corridor line: just low enough to take it straight
            else:
                anc = arrive[pid] - h / 2                 # a caller beside it: centre on centre
            if o.late == "pitch" and anc - t0 <= h + GAP:
                anc = t0
            return max(t0, anc)

        keys = corridor_keys(j, y, PL) if (j <= 3 and o.passage) else {}
        return {"seq": seq, "fill": fillers, "seq2": seq2, "want": want, "keys": keys, "afirst": afirst,
                "arrive": arrive}

    def corridor_levels(keys, hint, lo, hi):
        """the lines of one corridor, PASS_STEP apart, from lo down, hi at most.  First pass: in the order of their
        highest callers, each at that caller's level when the gap reaches it (the line leaves the caller straight).
        Second pass (hint = where the callees ended up): in the order of the callees, each at the nearest level of
        its callee's inner span when the gap reaches it (the line enters straight).  A level out of reach is not
        approached: the line stays packed under the one before."""
        K = len(keys)
        if hint:
            ks = sorted(keys, key=lambda kk: (hint[kk][0] if kk in hint else keys[kk]["ideal"], keys[kk]["mk"]))
        elif RISERS_FIRST:
            # lines that have a caller below the corridor first: their callees must not sit lower than the corridor
            ks = sorted(keys, key=lambda kk: (0 if keys[kk]["low"] > lo + 0.01 else 1, keys[kk]["ideal"], keys[kk]["mk"]))
        else:
            ks = sorted(keys, key=lambda kk: (keys[kk]["ideal"], keys[kk]["mk"]))
        out = []
        prev = None
        for q, kk in enumerate(ks):
            lo_q = lo + PASS_STEP * q if prev is None else max(lo + PASS_STEP * q, prev + PASS_STEP)
            hi_q = hi - PASS_STEP * (K - 1 - q)
            t = hint[kk][1] if (hint and kk in hint) else keys[kk]["ideal"]
            v = max(lo_q, t) if t <= hi_q + 0.01 else lo_q
            v = min(v, max(hi_q, lo_q))
            out.append(v)
            prev = v
        return ks, out

    def column_fit(CP, gi, hint=None):
        """the column with its corridor in slot gi, and the lines that do not go through the corridor:
        (a) a line whose own level (its highest caller's) lies FREE_CLEAR or more below the last card of the column
            crosses there, straight;
        (b) when the corridor with every line left would break the cap, it keeps the lines of the highest callers,
            as many as the cap allows, and the others cross below the column: FREE_CLEAR under its last card or
            lower, PASS_STEP apart, in the order of their callers, each at its own level when that is lower."""
        keys = CP["keys"]
        if not keys:
            return column_run(CP, gi, hint)
        res = column_run(CP, gi, hint, None, True)
        if res is None:
            return None
        tops, lv, PH, F, g = res[:5]
        n = len(F)
        if not F or g >= n:
            return res
        order = sorted(keys, key=lambda kk: (keys[kk]["ideal"], keys[kk]["mk"]))
        bottom = max(t + H[q] for t, q in zip(tops, F))
        cor0 = min(lv[kk] for kk in keys) if lv else 0.0
        below0 = bottom + FREE_CLEAR

        def goes_below(kk):
            hi_k, low_k = keys[kk]["ideal"], max(keys[kk]["ideal"], keys[kk]["low"])
            if hi_k >= below0 - 0.01:
                return True                       # (a) its own level is under the column: straight
            if not SL.get("near"):
                return False
            d_below = max(0.0, below0 - low_k)
            d_cor = hi_k - (cor0 + SL["open"]) if hi_k > cor0 + SL["open"] else (cor0 - low_k if low_k < cor0 else 0.0)
            return d_below + FREE_NEAR < d_cor    # (a') the way under the column is the shorter one by FREE_NEAR
        out = [kk for kk in order if FREE_CROSS and goes_below(kk)]
        rest = [kk for kk in order if kk not in out]
        m = len(rest)
        if not out and PH <= Hlim + CAP_ALLOW + 0.01:
            return res
        if not OVERFLOW:
            if PH - PASS_STEP * len(out) > Hlim + CAP_ALLOW + 0.01 and len(rest) > 0 and not out:
                return None
        else:
            over = PH - PASS_STEP * len(out) - (Hlim + CAP_ALLOW)
            if over > 0.01:
                m = max(0, min(m, m - int(math.ceil(over / PASS_STEP - 1e-6)) + 1))
        res2 = None
        while True:
            drop = out + rest[m:]
            res2 = column_run(CP, gi, hint, dict((kk, 0.0) for kk in drop))
            if res2 is not None or m == 0 or not OVERFLOW:
                break
            m -= 1
        if res2 is None:
            return None
        tops2, lv2, PH2, F2, g2_ = res2[:5]
        b2 = max(t + H[q] for t, q in zip(tops2, F2))
        below = {}
        prev = None
        for kk in sorted(drop, key=lambda kk: (keys[kk]["ideal"], keys[kk]["mk"])):
            v = max(keys[kk]["ideal"], b2 + FREE_CLEAR)
            if BELOW_LIFT and v > Hlim - CARD_INNER + 0.01:
                # no card can take a line straight lower than 16 above the cap: the line comes up to that level
                # (never nearer the last card than a corridor line, never above its caller's level)
                v = max(keys[kk]["ideal"], b2 + PASS_TOP, min(v, Hlim - CARD_INNER))
            if prev is not None:
                v = max(v, prev + PASS_STEP)
            below[kk] = abs(v - keys[kk]["ideal"]) < 0.01      # True: straight from its caller
            lv2[kk] = v
            prev = v
        return tops2, lv2, PH2, F2, g2_, below, len(drop)

    def column_run(CP, gi, hint=None, free=None, nocap=False, hi_cap=None):
        """positions of column j with its corridor in slot gi.  Slots: 0..len(seq) = the hole above connected card gi
        (len(seq): right under the last connected card); beyond that, above each card of the tail (the cards without
        lines that found no hole, then the phase-2 cards) and at last below everything.
        Cards without lines go, in model order, into the first hole that takes them whole: between the place a
        connected card must leave free (the card above it + 14, or the corridor's lines + PASS_BOT) and the place
        it wants.  Returns None when the slot does not exist or the fixed needs alone would break the cap."""
        seq, want = CP["seq"], CP["want"]
        free_arg = free
        free = free or {}
        keys = {kk: v for kk, v in CP["keys"].items() if kk not in free}
        K = len(keys)
        fl = list(CP["fill"])
        F, tops, needs = [], [], []
        st = {"pb": None, "soft": 0.0, "g": None}

        def put(pid, t, need):
            F.append(pid)
            tops.append(t)
            needs.append(need)
            st["pb"] = t + H[pid]

        def gap_above(cor):
            pb = st["pb"]
            if pb is None:
                need = (COR_TOP0 + PASS_STEP * (K - 1) + PASS_BOT) if cor else 0.0
                t0 = need
            else:
                need = max(GAP, PASS_TOP + PASS_STEP * (K - 1) + PASS_BOT) if cor else GAP
                t0 = pb + need
            if cor:
                st["g"] = len(F)
                if o.late != "none":
                    # the corridor gap opens (to OPEN_MAX at most) so that its lines reach the level they aim at
                    base = 0.0 if pb is None else pb
                    lo = COR_TOP0 if pb is None else pb + PASS_TOP
                    hi = base + SL["open"] - PASS_BOT
                    if hi_cap is not None:
                        hi = min(hi, hi_cap)      # P3g: the gap opens only as far as its lines came to lie
                    hi = max(lo + PASS_STEP * (K - 1), hi)
                    ks, wl = corridor_levels(keys, hint, lo, hi)
                    if DEBUG and DBG2:
                        sys.stderr.write("   gap_above slot %s K %d lo %.1f hi %.1f levels %s ideals %s hint %s\n" % (
                            len(F), K, lo, hi, wl, [keys[k_]["ideal"] for k_ in ks], bool(hint)))
                    if hint and wl[-1] + PASS_BOT > t0:
                        st["soft"] = wl[-1] + PASS_BOT - t0
                    t0 = max(t0, wl[-1] + PASS_BOT)
            return need, t0

        for i, pid in enumerate(seq):
            need, t0 = gap_above(K > 0 and i == gi)
            t = want(pid, t0)
            room = t
            if SL["on"] and t > t0 + 0.01 and pid in CP["arrive"] and o.late != "none" and H[pid] >= 2 * CARD_INNER + 1:
                # hole filling: the card may sit lower as long as its line still enters 12 pt or more below its top
                room = max(t, CP["arrive"][pid] - CARD_INNER)
            while fl and t0 + H[fl[0]] + GAP <= room + 0.01:
                put(fl.pop(0), t0, need)
                need = GAP
                t0 = st["pb"] + GAP
            put(pid, max(t, t0), need)
        tail = (CP["seq2"] + fl) if TAIL_PH2_FIRST else (fl + CP["seq2"])
        if K > 0 and gi > len(seq) + len(tail):
            return None
        if FILL_UNDER and K > 0 and fl and gi > len(seq):
            return None       # P3c: the corridor never lies under a card without lines that was left for the tail
        for k, pid in enumerate(tail):
            need, t0 = gap_above(K > 0 and gi == len(seq) + k)
            put(pid, t0, need)
        n = len(F)
        g = st["g"] if st["g"] is not None else n
        soft = st["soft"]
        PH = sum(needs) + sum(H[q] for q in F)
        if o.limit and n:
            if PH > Hlim + CAP_ALLOW + 0.01 and K > 0 and g < n and not nocap:
                return None
            limit = max(Hlim, PH)
            if 0 < soft <= ENTER_OPEN and PH + soft <= Hlim + CAP_ALLOW + 0.01 and g < n:
                # second pass: the corridor gap stays ENTER_OPEN wider at most, so that a line enters its callee
                # straight, even on a column that is at the cap (the column stays within CAP_ALLOW of it)
                needs[g] += soft
                PH += soft
                limit = max(Hlim, PH)
            up = limit - H[F[-1]]
            for i in range(n - 1, -1, -1):
                tops[i] = min(tops[i], up)
                if i > 0:
                    up = tops[i] - needs[i] - H[F[i - 1]]
        lv = {}
        if K:
            if n == 0:
                lo, hi = COR_FREE0, 1e9
            elif g == 0:
                lo, hi = COR_TOP0, tops[0] - PASS_BOT
            elif g >= n:
                lo, hi = tops[-1] + H[F[-1]] + PASS_TOP, 1e9
            else:
                lo, hi = tops[g - 1] + H[F[g - 1]] + PASS_TOP, tops[g] - PASS_BOT
            ks, wl = corridor_levels(keys, hint, lo, hi)
            if GAP_CLOSE and 0 <= g < n and o.late != "none" and tops[g] - PASS_BOT > wl[-1] + 0.01 \
                    and (hi_cap is None or wl[-1] < hi_cap - 0.01):
                # P3g, last step: the cap closed the gap so far that a line no longer reaches the level it was
                # opened for (the line then lies packed at the top of the gap).  The gap closes to what its lines
                # use: the column is laid out again with the gap opening no further than its lowest line.
                return column_run(CP, gi, hint, free_arg, nocap, wl[-1])
            for kk, v in zip(ks, wl):
                lv[kk] = v
        for kk, v in free.items():
            lv[kk] = v
        return tops, lv, PH, F, g, {}, len(free)

    def apply_col(j, CP, res, y, PL, PK, PP):
        tops, lv, PH, F, g, free, nbelow = res
        for pid, t in zip(F, tops):
            y[pid] = t
        for kk, v in lv.items():
            for b in CP["keys"][kk]["members"]:
                PL[(b, j)] = v
                PK[(b, j)] = kk
                PP[(b, j)] = CP["keys"][kk]["phase"]
                if kk in free:
                    PK[("below", b, j)] = True
                    if free[kk]:
                        PK[("free", b, j)] = True
        out = dict(CP)
        out["F"] = F
        out["g"] = g
        out["nfree"] = nbelow
        out["ncor"] = len(CP["keys"]) - nbelow
        return out

    def inner(y, pid):
        h = H[pid]
        if h < 2 * CARD_INNER + 1:
            return y[pid] + h / 2, y[pid] + h / 2
        return y[pid] + CARD_INNER, y[pid] + h - CARD_INNER

    def board_lines(y, PL, PK):
        """every forward line out of columns 1-3 as R6 and the passages draw it: (a, b, levels, straight) with
        levels = where it leaves, its level across each column between, where it enters"""
        ins, nout = {}, {}
        for a, b in fwd:
            if a not in y or b not in y or col[a] < 1:
                continue
            ins.setdefault(b, []).append(a)
            nout[a] = nout.get(a, 0) + 1
        cen = lambda c: y[c] + H[c] / 2
        out = []
        for b, cs in ins.items():
            cb = col[b]
            lines = entry_lines(b, cs, cb, col, cen, lambda c: inner(y, c),
                                lambda c, b_, j: PL.get((b_, j), cen(c)), nout, rest_ids)
            res = callee_entries(y[b], H[b], lines)
            for ln in lines:
                ex, en, st = res[ln["k"]]
                for a in ([ln["k"][1]] if ln["k"][0] == "a" else ln["cs"]):
                    Ls = [ex if ln["k"][0] == "a" else cen(a)]
                    for j in range(col[a] + 1, cb):
                        Ls.append(PL.get((b, j), cen(a)))
                    Ls.append(en)
                    out.append((a, b, Ls, st))
        return out

    def cost(y, PL, PK, PP):
        """what a board costs (P5): the ink of the vertical runs (one trunk per callee or per caller, as rule R1
        draws them), the detours and bends of its lines and the crossings no track order can avoid, once for the
        closed view (everything but the group's rows) and once for the open view (all lines); the bars of lines
        across a column; the empty height of columns 2-4"""
        BL = board_lines(y, PL, PK)
        items = {1: [], 2: []}          # view -> [(gutter, src, dst, yin, yout, straight)]
        ex = {1: 0.0, 2: 0.0}
        bends = {1: 0, 2: 0}
        for a, b, Ls, st in BL:
            e_ = sum(abs(q - p) for p, q in zip(Ls, Ls[1:])) - abs(Ls[-1] - Ls[0])
            nb = sum(1 for p, q in zip(Ls, Ls[1:]) if abs(q - p) > 0.01)
            if DEBUG and e_ > DETOUR_TOL:
                S.setdefault("_det", []).append((a, b, [round(v) for v in Ls]))
            for view in ((2,) if a in rest_ids else (1, 2)):
                ex[view] += COST_DETOUR * e_ + (COST_DETOUR_LINE if e_ > DETOUR_TOL else 0.0)
                bends[view] += nb
                cb = col[b]
                for q, k in enumerate(range(col[a], cb)):
                    src = ("s", a) if k == col[a] else ("q", PK.get((b, k), b), k)
                    dst = ("c", b) if k == cb - 1 else ("q", PK.get((b, k + 1), b), k + 1)
                    items[view].append((k, src, dst, Ls[q], Ls[q + 1], st and k == cb - 1 and k == col[a]))
        ink = 0.0
        for view in (1, 2):
            oc, ic = {}, {}
            for k, src, dst, yi, yo, st in items[view]:
                if st:
                    continue
                oc.setdefault((k, src), set()).add(dst)
                ic.setdefault((k, dst), set()).add(src)
            sp = {}
            for k, src, dst, yi, yo, st in items[view]:
                if st:
                    continue
                n_in = len(ic[(k, dst)])
                key = (k, dst) if (n_in >= 2 and n_in >= len(oc[(k, src)])) else (k, src)
                lo, hi = min(yi, yo), max(yi, yo)
                s_ = sp.get(key)
                sp[key] = (lo, hi) if s_ is None else (min(s_[0], lo), max(s_[1], hi))
            ink += sum(hi - lo for lo, hi in sp.values())
        empty = 0.0
        for c in (2, 3, 4):
            if colids[c]:
                empty += max(y[q] + H[q] for q in colids[c]) - packed(colids[c])
                t0 = min(y[q] for q in colids[c])
                if not any(c_ == c and b_ in y and v < t0 for (b_, c_), v in PL.items()):
                    empty += COST_TOP * t0          # the top of the column is empty and no line uses it
                if COST_MASS > 0 and c >= 3:
                    # how far the cards of a callee column hang below their packed places, on average
                    ids = sorted(colids[c], key=lambda q: y[q])
                    acc, p_ = 0.0, 0.0
                    for q in ids:
                        acc += y[q] - p_
                        p_ += H[q] + GAP
                    empty += COST_MASS * acc / len(ids)
        # crossings no track order can avoid: for every two trunks of one gutter, the lower count of the two orders
        xs_ = 0
        if COST_CROSS > 0:
            for view in (1, 2):
                per = {}
                for k, src, dst, yi, yo, st in items[view]:
                    per.setdefault(k, []).append({"src": src, "dst": dst, "yin": yi, "yout": yo, "end": "fwd", "st": st})
                for k in sorted(per):
                    its = per[k]
                    oc, ic = {}, {}
                    for it in its:
                        if it["st"]:
                            continue
                        oc.setdefault(it["src"], set()).add(it["dst"])
                        ic.setdefault(it["dst"], set()).add(it["src"])
                    nets, _ = build_nets(its, oc, ic)
                    ks = list(nets)
                    for i_, a in enumerate(ks):
                        A = nets[a]
                        for b in ks[i_ + 1:]:
                            B = nets[b]
                            if A["lo"] < B["hi"] and B["lo"] < A["hi"]:
                                xs_ += min(net_cross(A, 0.0, B, 1.0), net_cross(B, 0.0, A, 1.0))
        # bars: lines across one column closer than BAR_D to the next one (each view: the lines drawn in it)
        bar = 0
        for view in (1, 2):
            for j in (2, 3):
                lv = set()
                for a, b, Ls, st in BL:
                    if col[a] < j < col[b] and (view == 2 or a not in rest_ids):
                        lv.add(round(Ls[j - col[a]], 1))
                lv = sorted(lv)
                bar += sum(1 for u, v in zip(lv, lv[1:]) if v - u < BAR_D - 0.01)
        # dips: a line across column 2 or 3 that lies under a card without lines and lower than its highest caller
        # (it comes down only to get round a card it has nothing to do with)
        dip = 0
        if COST_DIP > 0:
            for view in (1, 2):
                for j in (2, 3):
                    fl_bot = [y[q] + H[q] for q in colids[j] if q in lineless]
                    if not fl_bot:
                        continue
                    top_f = min(fl_bot)
                    seen_ = {}
                    for a, b, Ls, st in BL:
                        if col[a] < j < col[b] and (view == 2 or a not in rest_ids):
                            v = Ls[j - col[a]]
                            k_ = round(v, 1)
                            seen_[k_] = min(seen_.get(k_, 1e9), Ls[0])
                    dip += sum(1 for v, a0 in seen_.items() if v > top_f - 0.01 and v > a0 + 0.01)
        if DEBUG:
            S["_cost"] = "dip %d " % dip + str(S.pop("_det", [])[:4]) + " y3 " + str([(q, round(y[q])) for q in colids[3]][:4]) + " y2 " + str([(q, round(y[q])) for q in colids[2]][:4]) + " ink %.0f detour %.0f/%.0f bends %d/%d empty %.0f cross %d bar %d" % (
                ink, ex[1], ex[2], bends[1], bends[2], empty, xs_, bar)
        return (ink + ex[1] + ex[2] + COST_EMPTY * empty + COST_CROSS * xs_ + COST_BEND * (bends[1] + bends[2])
                + COST_BAR * bar + COST_DIP * dip)

    def settle(y, PL, plans, PK, PP):
        """P4: a card whose own fan is not level with it moves down to the fan's first card (columns 3 then 2)
        when the board gets cheaper by it (the cost of P5: the lines it shortens against the room it opens)"""
        moved = []
        c_now = None
        for j in (3, 2):
            CP = plans.get(j)
            if CP is None:
                continue
            seqj = sorted([q for q in CP["F"] if ph1(q)], key=lambda q: (y[q], model[q]))
            allj = sorted(CP["F"], key=lambda q: (y[q], model[q]))
            lines = sorted(set((v, bool(PK.get(("below", b, c)))) for (b, c), v in PL.items() if c == j))
            own = {}
            nxt = plans.get(j + 1)
            if nxt is None:
                continue
            for b, f in nxt["afirst"].items():
                if col[f] == j:
                    own.setdefault(f, []).append(b)
            bot = max([y[q] + H[q] for q in allj] or [0.0])
            for i in range(len(seqj) - 1, -1, -1):
                r = seqj[i]
                fan = own.get(r)
                if not fan:
                    continue
                indeg = len([c for c in callers.get(r, []) if ph1(c)])
                if SETTLE_MODE != "cost" and len(fan) < max(1, indeg) + (1 if SETTLE_MODE == "strict" else 0):
                    continue
                if SETTLE_MODE == "costfan" and len(fan) < max(1, indeg):
                    continue
                ft = min(y[b] for b in fan)
                if abs(ft - y[r]) < 1:
                    continue
                h = H[r]
                ia = allj.index(r)
                lo = 0.0 if ia == 0 else y[allj[ia - 1]] + H[allj[ia - 1]] + GAP
                hi = (max(bot, Hlim) - h) if ia == len(allj) - 1 else y[allj[ia + 1]] - GAP - h
                for v, bel in lines:
                    if v < y[r]:
                        lo = max(lo, v + PASS_BOT)
                    elif v > y[r] + h:
                        hi = min(hi, v - (FREE_CLEAR if bel else PASS_TOP) - h)
                ny = min(max(ft, lo), hi)
                if ny < lo - 0.01 or abs(ny - y[r]) < 1:
                    continue
                if SETTLE_MODE in ("cost", "costfan"):
                    if c_now is None:
                        c_now = cost(y, PL, PK, PP)
                    old = y[r]
                    y[r] = ny
                    c_new = cost(y, PL, PK, PP)
                    if c_new < c_now - SETTLE_GAIN:
                        c_now = c_new
                        moved.append(r)
                    else:
                        y[r] = old
                    continue
                y[r] = ny
                moved.append(r)
        return moved

    # ------------------------------------------------------------------ P3: the search over the corridors
    def candidates(CP):
        n = len(CP["seq"]) + len(CP["fill"]) + len(CP["seq2"])
        if not CP["keys"]:
            return [n]
        return list(range(n + 1))

    def finish(y, PL, PK, PP, plans, hints=None):
        """columns 3 (given its corridor), 4, the settle pass and the cost"""
        CP4 = column_plan(4, y, PL, PK)
        r4 = column_run(CP4, len(CP4["seq"]))
        plans[4] = apply_col(4, CP4, r4, y, PL, PK, PP)
        mv = settle(y, PL, plans, PK, PP) if o.settle else []
        return cost(y, PL, PK, PP), mv

    def evaluate(g2, g3, hints):
        """one whole board for the corridor gaps g2 (column 2) and g3 (column 3; None = search it)"""
        y = dict(y0)
        PL, PK, PP = {}, {}, {}
        plans = {}
        CP1 = {"keys": corridor_keys(1, y, PL) if o.passage else {}}
        if CP1["keys"]:
            # a line across column 1 (the model cannot make one): below the column
            lo = max([y[q] + H[q] for q in order[1]] or [0.0]) + PASS_TOP
            for q, kk in enumerate(sorted(CP1["keys"], key=lambda kk: (CP1["keys"][kk]["ideal"], CP1["keys"][kk]["mk"]))):
                for b in CP1["keys"][kk]["members"]:
                    PL[(b, 1)] = lo + PASS_STEP * q
                    PK[(b, 1)] = kk
                    PP[(b, 1)] = CP1["keys"][kk]["phase"]
        CP2 = column_plan(2, y, PL, PK)
        r2 = column_fit(CP2, g2, (hints or {}).get(2))
        if r2 is None:
            return None
        plans[2] = apply_col(2, CP2, r2, y, PL, PK, PP)
        CP3 = column_plan(3, y, PL, PK)
        best = None
        for g3_ in (candidates(CP3) if g3 is None else [g3]):
            r3 = column_fit(CP3, g3_, (hints or {}).get(3))
            if r3 is None:
                continue
            y3, PL3, PK3, PP3 = dict(y), dict(PL), dict(PK), dict(PP)
            pl3 = dict(plans)
            pl3[3] = apply_col(3, CP3, r3, y3, PL3, PK3, PP3)
            c, mv = finish(y3, PL3, PK3, PP3, pl3)
            pen = (COR_TOP_PEN if (r2[4] == 0 and len(CP2["keys"]) > r2[6] and r2[3]) else 0.0) + \
                  (COR_TOP_PEN if (r3[4] == 0 and len(CP3["keys"]) > r3[6] and r3[3]) else 0.0)
            key = (round(c + pen, 1), g2, g3_)
            if best is None or key < best[0]:
                best = (key, y3, PL3, PK3, PP3, pl3, mv, g3_)
        return best

    def targets(y, PL, plans):
        """where each corridor line is headed: key -> (order, level).  Order = its callee's centre (its next corridor
        level for a line that crosses the next column too); level = the point of the callee's inner span nearest
        the level the line has now."""
        out = {}
        for j in (2, 3):
            CP = plans.get(j)
            if not CP or not CP["keys"]:
                continue
            t = {}
            for kk, k in CP["keys"].items():
                vals = []
                for b in k["members"]:
                    if b not in y or (b, j) not in PL:
                        continue
                    if col[b] > j + 1 and (b, j + 1) in PL:
                        vals.append((PL[(b, j + 1)], PL[(b, j + 1)]))
                    else:
                        lb, hb = inner(y, b)
                        vals.append((y[b] + H[b] / 2, min(max(PL[(b, j)], lb), hb)))
                if vals:
                    t[kk] = min(vals)
            out[j] = t
        return out

    best = None
    best_layout = 0
    for sl, near in (((False, False), (True, False), (False, True)) if FILL_SLIDE else ((False, False),)):
        if near and FREE_VAR <= 0:
            continue
        SL["on"] = sl
        SL["near"] = near
        CPa = column_plan(2, dict(y0), {})
        for g2 in candidates(CPa):
            r = evaluate(g2, None, None)
            if r is None:
                continue
            tag = 0
            c1_ = S.get("_cost")
            # second pass, for every slot: the corridor lines ordered by where their callees ended up; kept when no worse
            if r[5][2]["keys"] or r[5][3]["keys"]:
                hints = targets(r[1], r[2], r[5])
                r2 = evaluate(g2, r[7], hints)
                if r2 is not None and r2[0][0] <= r[0][0] + 0.05:
                    r = r2
                    tag = 1
                if OPEN_WIDE > OPEN_MAX:
                    # third pass: the same with a corridor that may open as far as the callees' levels need
                    SL["open"] = OPEN_WIDE
                    r3 = evaluate(g2, r[7], hints)
                    SL["open"] = OPEN_MAX
                    if r3 is not None and r3[0][0] < r[0][0] - OPEN_GAIN:
                        r = r3
                        tag = 2
            if DEBUG:
                sys.stderr.write("%s g2=%s -> %s pass2 %s [last: %s]\n" % (g["name"], g2, (r[0], r[7]), tag, S.get("_cost") if tag else c1_))
            # the board with hole filling wins only when it costs less than the best board without it
            if best is None or (r[0][0] < best[0][0] - SLIDE_GAIN if (sl or near) and not best[10] else r[0] < best[0]):
                best = r + (g2, tag, sl or near)
                best_layout = 2 if near else (1 if sl else 0)
    S["layout"] = best_layout
    S["second_pass"] = int(best[9] == 1)
    if best[9]:
        bump("corridor_reordered")
    if best[10]:
        bump("holes_filled")
    best = best[:9]
    key, y, pass_level, pass_key, pass_phase, plans, mv, g3, g2 = best
    S["cost"] = key[0]
    S["corridor_gap"] = [plans[2]["g"] if plans[2]["keys"] else None, plans[3]["g"] if plans[3]["keys"] else None]
    S["corridor_lines"] = [plans[2]["ncor"], plans[3]["ncor"]]
    S["free_lines"] = [plans[2]["nfree"], plans[3]["nfree"]]
    if mv:
        S["settled"] = len(mv)
        S["settled_ids"] = mv
    for j in (2, 3, 4):
        order[j] = sorted(plans[j]["F"], key=lambda q: (y[q], model[q]))
    hc_closed = max([y[q] + H[q] for q in y if ph1(q)] + [col1_closed])

    P = Plan()
    P.g, P.o, P.dense, P.geo = g, o, dense, geo
    P.y, P.H, P.col, P.model = y, H, col, model
    P.order = order
    P.pass_level, P.pass_phase, P.pass_key = pass_level, pass_phase, pass_key
    P.rest_ids, P.rest_only, P.contract = rest_ids, rest_only, contract
    P.group_y, P.GH = group_y, GH
    P.sz = sz
    P.hc_closed = hc_closed
    P.S = S
    return P


def root_est(r, j, outs, callers, ph1, col, y, lvl, same_col=None, cen=None):
    """highest arrival the root's callees get from their other callers (left of column j, or in column same_col)"""
    vals = []
    for b in outs.get(r, []):
        if not ph1(b):
            continue
        for c in callers.get(b, []):
            if c == r or not ph1(c) or c not in y:
                continue
            if same_col is None:
                if col[c] < j:
                    vals.append(lvl(c, b, j))
            elif col[c] == same_col:
                vals.append(cen(c))
    return min(vals) if vals else None


# ====================================================================================================== rendering
def render(P, state):
    g, o = P.g, P.o
    We, colW, gap, X = P.geo
    y, H, col, model = P.y, P.H, P.col, P.model
    S = dict(P.S)
    closed = state == "closed" and bool(P.rest_ids)
    rest_ids = P.rest_ids
    if closed:
        vg = closed_of(g)
    else:
        vg = g
    parts = vg["parts"]
    edges = vg["edges"]
    vcol = {p["id"]: p["col"] for p in parts}
    vH = {}
    vy = {}
    for p in parts:
        pid = p["id"]
        if pid == "c1_rest" and closed:
            vH[pid] = P.GH
            vy[pid] = P.group_y
        elif pid in H:
            vH[pid] = H[pid]
            vy[pid] = y.get(pid, 0.0)
        else:
            vH[pid] = part_h(p, P.dense, colW)
            vy[pid] = y.get(pid, 0.0)
    boxes = []
    for p in parts:
        if p["col"] <= 4:
            boxes.append({"id": p["id"], "col": p["col"], "x": X[p["col"]], "y": round(vy[p["id"]], 2), "w": colW,
                          "h": vH[p["id"]]})
    Rb = {b["id"]: b for b in boxes}

    def centre(pid):
        return vy[pid] + vH[pid] / 2

    def inner(pid):
        h = vH[pid]
        if h < 2 * CARD_INNER + 1:
            return vy[pid] + h / 2, vy[pid] + h / 2
        return vy[pid] + CARD_INNER, vy[pid] + h - CARD_INNER

    seen = set()
    E = []
    for e in edges:
        a, b = e["from"], e["to"]
        if a not in vcol or b not in vcol:
            continue
        E.append(e)
    fwd = []
    for e in E:
        a, b = e["from"], e["to"]
        if vcol[a] < vcol[b] <= 4 and (a, b) not in seen:
            seen.add((a, b))
            fwd.append((a, b))
    pl = P.pass_level
    pk = P.pass_key

    def plev(a, b, j):
        return pl.get((b, j), centre(a))

    # ------------------------------------------------------------- entry heights and straight lines
    outs_v, ins_v = {}, {}
    for a, b in fwd:
        outs_v.setdefault(a, []).append(b)
        ins_v.setdefault(b, []).append(a)
    nout_v = {a: len(v) for a, v in outs_v.items()}
    exit_y, entry_y, straight = {}, {}, set()
    for b in sorted(ins_v, key=lambda q: model.get(q, 0)):
        cs = ins_v[b]
        cb = vcol[b]
        lines = entry_lines(b, cs, cb, vcol, centre, inner, plev, nout_v, rest_ids)
        res = callee_entries(vy[b], vH[b], lines)
        for ln in lines:
            ex, en, st = res[ln["k"]]
            for a in ([ln["k"][1]] if ln["k"][0] == "a" else ln["cs"]):
                if ln["k"][0] == "a":
                    exit_y[(a, b)] = ex
                    if st:
                        straight.add((a, b))
                entry_y[(a, b)] = en

    # ------------------------------------------------------------- band
    bparts = [p["id"] for p in parts if p["col"] == 5]
    lowest = max([bx["y"] + bx["h"] for bx in boxes] or [0.0])
    floor_y = lowest + BAND_CLEAR if boxes else 0.0
    for a, b in fwd:
        for j in range(vcol[a] + 1, vcol[b]):
            if (b, j) in pl:
                floor_y = max(floor_y, pl[(b, j)] + 14)
    if closed and o.band == "reserve":
        # the band never moves: the closed board keeps the room of the opened group
        fo = max([y[q] + H[q] for q in y if col[q] <= 4] or [0.0]) + BAND_CLEAR
        for (b, j), v in pl.items():
            fo = max(fo, v + 14)
        floor_y = max(floor_y, fo)
    band = None
    targets = []
    tindex = {}
    slot = {}
    lane_y, rowlane_y, lbl_rects = {}, {}, []
    gx_of = {}
    xc = {}
    band_in = [e for e in E if vcol[e["to"]] == 5 and vcol[e["from"]] <= 4]
    if bparts:
        band_y = floor_y
        # the ORDER of the band cards comes from the lines into the band.  Under the preconditions their callers
        # are cards of column 4, which are the same closed and open, so the order is the same in both states
        first_call = {}
        for e in band_in:
            a, b = e["from"], e["to"]
            k_ = (-vcol[a], centre(a), model.get(a, 0))
            if b not in first_call or k_ < first_call[b]:
                first_call[b] = k_
        targets = sorted(first_call, key=lambda b: (first_call[b], model.get(b, 0)))
        tindex = {b: i for i, b in enumerate(targets)}
        border = targets + [b for b in bparts if b not in first_call]
        for k, pid in enumerate(border):
            slot[pid] = (k // 5, 4 - k % 5)
        texts = {}
        text_w = {}                        # (band card, text) -> width: the first line's 'labelW', else label_w
        for e in band_in:
            if e.get("label"):
                lst = texts.setdefault(e["to"], [])
                if e["label"] not in lst:
                    lst.append(e["label"])
                    text_w[(e["to"], e["label"])] = (float(e["labelW"]) if e.get("labelW") is not None
                                                     else label_w(e["label"]))
        lw_max = max(40.0, colW - ENTRY_IN - 12)
        lbl_lines = {}
        for b, ts in texts.items():
            lbl_lines[b] = [(t, 1, min(text_w[(b, t)], lw_max)) for t in ts]   # one line; longer text ends in '…'
        nrows = (len(border) + 4) // 5
        rowH = [0.0] * nrows
        for pid in border:
            r = slot[pid][0]
            rowH[r] = max(rowH[r], vH[pid])
        # lanes in the head: one per target; under the title when a lane or descent would pass over it
        NL = len(targets)
        api_t = [b for b in targets if any(vcol[e["from"]] == 4 and e["to"] == b for e in band_in)]
        for i, b in enumerate(api_t):
            xc[b] = X[4] + colW + TRK_L               # ONE channel for every band target (a bus)
        lane_x = {}
        for b in targets:
            r, s = slot[b]
            ex = X[s] + ENTRY_IN
            xs = [ex]
            if r > 0:
                gx = X[s] - (gap / 2 if s > 0 else 6) + 2 * min(tindex[b] % 5, 3) - 3
                gx_of[b] = gx
                xs.append(gx)
            for e in band_in:
                if e["to"] == b:
                    ca = vcol[e["from"]]
                    xs.append(xc[b] if ca == 4 else X[ca] + colW + TRK_L)
            lane_x[b] = (min(xs), max(xs))
        under = any(lx[0] < TITLE_X0 + P.sz["title_w"] + 4 and lx[1] > TITLE_X0 - 4 for lx in lane_x.values())
        L0 = LANE_UNDER if under else LANE_TOP
        for i, b in enumerate(targets):
            lane_y[b] = L0                          # ONE lane: drops branch off it (relative to the band top)
        last_lane = L0
        # row 0: labels below every lane, 10 above the cards
        r0_lbl = max([sum(18.0 * n for _, n, _ in lbl_lines[b]) for b in lbl_lines if slot[b][0] == 0] or [0.0])
        head = BAND_HEAD
        if NL:
            head = max(head, last_lane + 10.0)
        if r0_lbl:
            head = max(head, last_lane + LBL_GAP + r0_lbl + TAG_CLEAR)
        rowT = [head]
        gapA = [head]
        for r in range(1, nrows):
            tr = [b for b in targets if slot[b][0] == r]
            ga = BAND_ROWGAP
            if tr:
                ll = max([sum(18.0 * n for _, n, _ in lbl_lines.get(b, [])) for b in tr] + [0.0])
                ga = max(ga, 6 + LANE_STEP * (len(tr) - 1) + (LBL_GAP + ll + TAG_CLEAR if ll else 10.0))
                for q, b in enumerate(tr):
                    rowlane_y[b] = rowT[-1] + rowH[r - 1] + 6 + LANE_STEP * q
            gapA.append(ga)
            rowT.append(rowT[-1] + rowH[r - 1] + ga)
        for pid in border:
            r, s = slot[pid]
            bx = {"id": pid, "col": 5, "x": X[s], "y": band_y + rowT[r], "w": colW, "h": vH[pid]}
            boxes.append(bx)
            Rb[pid] = bx
        band = {"y": band_y, "h": rowT[-1] + rowH[-1] + BAND_FOOT}
        for b in lane_y:
            lane_y[b] += band_y
        for b in rowlane_y:
            rowlane_y[b] += band_y
        lbl_top0 = band_y + last_lane + LBL_GAP
        for b, ls in lbl_lines.items():
            r, s = slot[b]
            ex = X[s] + ENTRY_IN
            yy = lbl_top0 if r == 0 else rowlane_y[b] - LANE_STEP * 0 + 0.0
            if r > 0:
                yy = band_y + rowT[r] - gapA[r] + 6 + LANE_STEP * (len([t for t in targets if slot[t][0] == r]) - 1) + LBL_GAP
            for t, n, w in ls:
                lbl_rects.append({"target": b, "text": t, "x": round(ex + 6, 1), "y": round(yy, 2), "w": w,
                                  "h": LBL_H * n})
                yy += LBL_H * n
        S["band_head"] = head
        S["lanes_under_title"] = int(under)

    def entry_path(b, hy, x_from=None):
        bx = Rb[b]
        r, s = slot[b]
        ex = bx["x"] + ENTRY_IN
        if r == 0:
            return [[ex, hy], [ex, bx["y"]]]
        gx = gx_of[b]
        ry = rowlane_y[b]
        return [[gx, hy], [gx, ry], [ex, ry], [ex, bx["y"]]]

    # ------------------------------------------------------------- gutter items
    gut = {k: [] for k in range(0, 5)}
    routes = []
    pairs = set((e["from"], e["to"]) for e in E)
    for ei, e in enumerate(E):
        a, b = e["from"], e["to"]
        ca, cb = vcol[a], vcol[b]
        if ca == 5:
            routes.append(("bandout",))
            continue
        if cb == 5:
            if ca == 4:
                routes.append(("api", b))
                continue
            gut[ca].append({"e": ei, "yin": centre(a), "yout": lane_y[b], "src": ("s", a), "dst": ("b", b),
                            "end": "band", "a": a})
            routes.append(("band", ca, b))
            continue
        if ca == cb:
            ra, rb = Rb[a], Rb[b]
            if a == b:
                y1 = ra["y"] + min(BR_IN[0], ra["h"] / 3)
                y2 = ra["y"] + min(BR_IN[1] + 6, ra["h"] * 2 / 3)
                ya, yb = y1, y2
            else:
                down = rb["y"] > ra["y"]
                mutual = (b, a) in pairs
                inner_first = down          # the downward line of a mutual pair is the inner bracket
                off = BR_IN[0] if (not mutual or inner_first) else BR_IN[1]
                off = min(off, ra["h"] / 2 - 2, rb["h"] / 2 - 2)
                ya = ra["y"] + ra["h"] - off if down else ra["y"] + off
                yb = rb["y"] + off if down else rb["y"] + rb["h"] - off
            if ca == 4:
                gut[3].append({"e": ei, "yin": ya, "yout": yb, "src": ("br", a, b), "dst": ("br", a, b),
                               "end": "backL", "a": a, "b": b})
                routes.append(("sameL", 3, ya, yb))
            else:
                gut[ca].append({"e": ei, "yin": ya, "yout": yb, "src": ("br", a, b), "dst": ("br", a, b),
                                "end": "back", "a": a, "b": b})
                routes.append(("same", ca, ya, yb))
            continue
        if ca > cb:
            k = ca - 1
            gut[k].append({"e": ei, "yin": centre(a), "yout": centre(b), "src": ("lf", a, b), "dst": ("lf", a, b),
                           "end": "left", "a": a, "b": b})
            routes.append(("left", k))
            continue
        ys = [exit_y.get((a, b), centre(a))]
        for j in range(ca + 1, cb):
            ys.append(plev(a, b, j))
        ys.append(entry_y.get((a, b), centre(b)))
        for q, k in enumerate(range(ca, cb)):
            src = ("s", a) if k == ca else ("q", pk.get((b, k), b), k)
            if k == ca and GROUP_BUS and not closed and a in rest_ids:
                src = ("grp",)            # the open group's rows leave into ONE bus in the gutter right of column 1
            dst = ("c", b) if k == cb - 1 else ("q", pk.get((b, k + 1), b), k + 1)
            gut[k].append({"e": ei, "yin": ys[q], "yout": ys[q + 1], "src": src, "dst": dst, "end": "fwd",
                           "a": a, "b": b, "st": (a, b) in straight})
        routes.append(("fwd", ca, cb, ys))

    avoid = {k: [] for k in range(0, 5)}     # gutter -> [(x0, x1, y0, y1)]: keep trunks off these card sides

    def frame_loop(D):
        """R5 at distance D: track, look for frames, keep the trunks off their sides, track again"""
        for _round in range(FRAME_ROUNDS + 1):
            track_x = route_tracks(gut, avoid, X, colW, gap, We, Rb, S, model)
            out_edges = build_paths(E, routes, gut, track_x, X, colW, vcol, centre, Rb, lane_y, xc, entry_path)
            enc = frames(out_edges, Rb, D)
            if not enc or _round == FRAME_ROUNDS:
                break
            grew = False
            for bid, sides in enc:
                bx = Rb[bid]
                c = bx["col"]
                for side in sides:
                    if side == "l" and 1 <= c <= 5 and c - 1 in gut:
                        k = c - 1 if c <= 4 else None
                        z = (bx["x"] - D - 0.5, bx["x"], bx["y"], bx["y"] + bx["h"])
                    elif side == "r" and c <= 4:
                        k = c
                        z = (bx["x"] + bx["w"], bx["x"] + bx["w"] + D + 0.5, bx["y"], bx["y"] + bx["h"])
                    else:
                        continue
                    if k is not None and k in avoid and z not in avoid[k]:
                        avoid[k].append(z)
                        grew = True
            if not grew:
                break
        return out_edges, enc, _round

    out_edges, enc, _round = frame_loop(FRAME_D)
    S["frames_left"] = len(enc)
    S["frame_rounds"] = _round
    S["frames_wide"] = 0
    if FRAME_WIDE > FRAME_D + 0.01 and not enc:
        wide = frames(out_edges, Rb, FRAME_WIDE)
        if wide:
            # R5, second step: the looser frames (lines within FRAME_WIDE) are taken apart too, but only when
            # that costs no crossing pair and brings no tight frame back
            keep = {k: list(v) for k, v in avoid.items()}
            x0_ = cross_pairs(out_edges)
            out2, enc2, r2 = frame_loop(FRAME_WIDE)
            if len(enc2) < len(wide) and not frames(out2, Rb, FRAME_D) and cross_pairs(out2) <= x0_:
                out_edges = out2
                S["frame_rounds"] = _round + r2
                S["frames_wide"] = len(enc2)
            else:
                for k in avoid:
                    avoid[k] = keep[k]
                track_x = route_tracks(gut, avoid, X, colW, gap, We, Rb, S, model)
                out_edges = build_paths(E, routes, gut, track_x, X, colW, vcol, centre, Rb, lane_y, xc, entry_path)
                S["frames_wide"] = len(wide)
    return finish(E, routes, out_edges, Rb, lane_y, xc, entry_path, boxes, band, lbl_rects, targets, vg, We,
                  colW, gap, X, P, o, closed, state, S)


def track_xs(gl, gr, n):
    """R2: the n tracks of one gutter, spread evenly: the same distance between two tracks and from the outer tracks
    to the cards; when that distance would fall under TRK_L the outer tracks stay TRK_L from the cards and the
    others share the room between them"""
    w = gr - gl
    if n <= 0:
        return []
    p = w / (n + 1.0)
    if n == 1 or p >= TRK_L - 1e-9 or w <= 2 * TRK_L + 0.5:
        return [gl + (i + 1) * p for i in range(n)]
    x0, x1 = gl + TRK_L, gr - TRK_L
    return [x0 + i * (x1 - x0) / (n - 1) for i in range(n)]


def tracks_needed(nets, ks):
    """the most trunks that run past one height, counting two trunks that are less than TRK_SEP apart end to end"""
    ev = []
    for kk in ks:
        ev.append((nets[kk]["lo"], 1))
        ev.append((nets[kk]["hi"] + TRK_SEP, -1))
    ev.sort(key=lambda t: (t[0], t[1]))
    cur = best = 0
    for _, d in ev:
        cur += d
        best = max(best, cur)
    return best


NET_KINDS = {"t": 0, "s": 1, "q": 2, "grp": 3, "br": 4, "lf": 5, "st": 6, "c": 0, "b": 2}


def net_rank(kk, model):
    """a fixed order for trunks that tie: by the kind of the key, then by the model order of the cards it is named
    after.  The KIND WORD is the first item of a key (and the second of a key that starts with "t"); every other
    string is a card's id (rank (1, model index)) or a corridor line's name "bus:<id>" (rank (2, model index)); a
    number ranks as (3, number); a key inside a key ranks as (3, its own rank).  The text of an id is never
    compared."""
    out = []
    for i, x in enumerate(kk):
        if isinstance(x, tuple):
            out.append((3, net_rank(x, model)))
        elif isinstance(x, str):
            if i == 0 or (i == 1 and kk[0] == "t"):
                out.append((0, NET_KINDS[x]))
            elif x.startswith("bus:"):
                out.append((2, model.get(x[4:], 0)))
            else:
                out.append((1, model.get(x, 0)))
        else:
            out.append((3, x))
    return tuple(out)


def route_tracks(gut, avoid, X, colW, gap, We, Rb, S, model):
    track_x = {}
    S["tracks_shared"] = 0
    S["tracks_max"] = 0
    S["tracks_min_pitch"] = None
    S["tracks"] = [0, 0, 0, 0, 0]          # tracks drawn per gutter (0: no trunk there)
    for k in sorted(gut):
        items = gut[k]
        if not items:
            continue
        gl = X[k] + colW
        gr = X[k + 1] if k < 4 else We - 8
        oc, ic = {}, {}
        for it in items:
            if it.get("st"):
                continue
            oc.setdefault(it["src"], set()).add(it["dst"])
            ic.setdefault(it["dst"], set()).add(it["src"])
        nets, keys = build_nets(items, oc, ic)
        for it, key in zip(items, keys):
            it["net"] = key
        rank = {kk: net_rank(kk, model) for kk in nets}
        ks = sorted((kk for kk in nets if nets[kk]["hi"] - nets[kk]["lo"] >= 0.5), key=lambda kk: rank[kk])
        mid = (gl + gr) / 2
        for kk in nets:
            track_x[(k, kk)] = mid                 # a straight run has no vertical: the value is never drawn
        if not ks:
            continue
        lcards = [(Rb[q]["y"], Rb[q]["y"] + Rb[q]["h"], q) for q in Rb if Rb[q]["col"] == k]
        rcards = [(Rb[q]["y"], Rb[q]["y"] + Rb[q]["h"], q) for q in Rb if Rb[q]["col"] == k + 1] if k < 4 else []
        zones = avoid.get(k, [])
        over = {a: [b for b in ks if b != a and nets[a]["lo"] < nets[b]["hi"] and nets[b]["lo"] < nets[a]["hi"]]
                for a in ks}
        tab = {}
        for a in ks:
            for b in over[a]:
                tab[(a, b)] = net_cross(nets[a], 0.0, nets[b], 1.0)      # a left of b
        n0 = tracks_needed(nets, ks)
        nmax = max(n0, int((gr - gl) / TRK_PITCH + 1e-6) - 1)
        best = None
        cands = []
        for n in range(n0, min(n0 + TRK_EXTRA, nmax) + 1):
            xs = track_xs(gl, gr, n)
            alone = {}
            for a in ks:
                alone[a] = [trunk_alone(nets[a], x, gl, gr, lcards, rcards, zones) for x in xs]
            for variant in range(8):
                pmode = 1 - variant // 4
                v4 = variant % 4
                if v4 == 0:
                    seq_n = sorted(ks, key=lambda kk: (nets[kk]["lo"], nets[kk]["hi"], rank[kk]))
                elif v4 == 1:
                    seq_n = sorted(ks, key=lambda kk: (-(nets[kk]["hi"] - nets[kk]["lo"]), nets[kk]["lo"], rank[kk]))
                elif v4 == 2:
                    seq_n = sorted(ks, key=lambda kk: (nets[kk]["hi"] - nets[kk]["lo"], nets[kk]["lo"], rank[kk]))
                else:
                    seq_n = sorted(ks, key=lambda kk: (-len(nets[kk]["l"]) - len(nets[kk]["r"]), nets[kk]["lo"], rank[kk]))
                for near in (True, False):
                    # near False: the greedy pass counts crossings only (another start for the same search)
                    res = assign_tracks(nets, seq_n, xs, pmode, over, tab, alone, near)
                    if res is None:
                        continue                  # this order found no free track for a trunk (the first order always does)
                    res = improve_tracks(nets, ks, res, xs, over, tab, alone)
                    zl, cost = tracks_cost(nets, ks, res, xs, over, tab, alone)
                    score = (zl, round(cost, 2), n, variant, 0 if near else 1)
                    nx = sum(tab[(a, b)] if res[a] < res[b] else tab[(b, a)]
                             for a in ks for b in over[a] if rank[a] < rank[b])
                    cands.append((nx, score, res, xs))
        if cands:
            # of the arrangements within TRK_XTOL crossing pairs of the fewest found, the one with the least badness
            xmin = min(c[0] for c in cands)
            best = min((c for c in cands if c[0] <= xmin + TRK_XTOL), key=lambda c: c[1])[1:]
        if best is None:
            # cannot happen (the order by top end always finds a free track); keep the trunks apart anyway
            xs = track_xs(gl, gr, len(ks))
            best = ((0, 0.0, len(ks), 0, 0), {kk: i for i, kk in enumerate(ks)}, xs)
            S["tracks_shared"] += 1
        (zl, cost, n, variant, _), res, xs = best
        S["tracks"][k] = n
        S["tracks_max"] = max(S["tracks_max"], n)
        if n > 1:
            pt = round(xs[1] - xs[0], 2)
            S["tracks_min_pitch"] = pt if S["tracks_min_pitch"] is None else min(S["tracks_min_pitch"], pt)
        S["cross_est"] = S.get("cross_est", 0) + cost
        for key, t in res.items():
            track_x[(k, key)] = xs[t]
        if DEBUG:
            sys.stderr.write("  gutter %d: %d tracks (needs %d) cost %.1f\n" % (k, n, n0, cost))
            for key in sorted(res, key=lambda kk: (res[kk], nets[kk]["lo"])):
                nn = nets[key]
                sys.stderr.write("    x %.1f  %7.1f..%7.1f  lines %2d  %s\n" % (
                    xs[res[key]] - gl, nn["lo"], nn["hi"], len(nn["segs"]), key))
    return track_x


def close_run(A, B):
    """length two trunks run side by side, when it is long enough to read as a pair (more than RAIL_MIN)"""
    v = min(A["hi"], B["hi"]) - max(A["lo"], B["lo"])
    return v if v > RAIL_MIN else 0.0


def trunk_alone(A, x, gl, gr, lcards, rcards, zones):
    """what a trunk costs on track x whatever the others do: (length in avoid zones / 10,
    length within HUG_D of a card that is not one of its own / HUG_PT + AIM_PEN per line that crossed a column and
    turns less than AIM_D before a card it does not go to)"""
    av = 0.0
    for zx0, zx1, zy0, zy1 in zones:
        if zx0 <= x <= zx1:
            av += max(0.0, min(A["hi"], zy1) - max(A["lo"], zy0))
    c = 0.0
    for near, cards in ((x - gl < HUG_D, lcards), (gr - x < HUG_D, rcards)):
        if near:
            hg = 0.0
            for a, b, q in cards:
                if q not in A["own"]:
                    hg += max(0.0, min(A["hi"], b) - max(A["lo"], a))
            c += hg / HUG_PT
    if gr - x < AIM_D:
        for yv, callee in A["aims"]:
            for a, b, q in rcards:
                if q != callee and a + 2 < yv < b - 2:
                    c += AIM_PEN
    return (int(round(av / 10.0)), c)


def pair_cost(A, ta, B, tb, xs, tab, a, b, near=True):
    """two trunks on tracks ta != tb: crossing pairs + the length they run side by side, weighted by how near"""
    c = tab[(a, b)] if ta < tb else tab[(b, a)]
    d = abs(xs[ta] - xs[tb])
    if near and d < TRK_D0:
        c += close_run(A, B) * (1.0 - d / TRK_D0) / RAIL_PT
    return c


def tracks_cost(nets, ks, res, xs, over, tab, alone, near=True):
    """(length inside avoid zones / 10, badness) of a whole gutter"""
    zl, c = 0, 0.0
    for i, a in enumerate(ks):
        z, c1 = alone[a][res[a]]
        zl += z
        c += c1
        for b in over[a]:
            if (a, b) in tab and ks.index(b) > i:
                c += pair_cost(nets[a], res[a], nets[b], res[b], xs, tab, a, b, near)
    return zl, c


def track_free(nets, res, a, t, skip=None):
    A = nets[a]
    for b, tb in res.items():
        if b == a or b == skip or tb != t:
            continue
        B = nets[b]
        if min(A["hi"], B["hi"]) - max(A["lo"], B["lo"]) + TRK_SEP > 1e-9:
            return False
    return True


def assign_tracks(nets, seq_n, xs, pmode, over, tab, alone, near=True):
    """R4, greedy pass: each trunk, in the given order, takes the free track with the least length in avoid zones,
    then the least badness against the trunks placed so far, then its preferred side (caller trunks the left,
    callee trunks the right; pmode 1: the callee trunk of a line that crossed a column the left too).
    Returns {trunk: track index}, or None when a trunk finds no free track."""
    res = {}
    for key in seq_n:
        prefs = list(range(len(xs)))
        if key[0] == "t" and not (pmode == 1 and key[1] == "q"):
            prefs.reverse()
        bestc = None
        for rank_, t in enumerate(prefs):
            if not track_free(nets, res, key, t):
                continue
            z, c = alone[key][t]
            for b in over[key]:
                if b in res:
                    c += pair_cost(nets[key], t, nets[b], res[b], xs, tab, key, b, near)
            cand = (z, round(c, 2), rank_, t)
            if bestc is None or cand < bestc:
                bestc = cand
        if bestc is None:
            return None
        res[key] = bestc[3]
    return res


def improve_tracks(nets, ks, res, xs, over, tab, alone):
    """R4, after the greedy pass: move one trunk to another free track, or let two trunks trade tracks, whenever
    that lowers (length in avoid zones, badness); until nothing improves (TRK_ROUNDS rounds at most)."""
    res = dict(res)

    def local(a, t, skip=None, tskip=None):
        z, c = alone[a][t]
        for b in over[a]:
            tb = tskip if b == skip else res[b]
            if tb == t:
                c += 1e6          # two trunks side by side on one track: never
            else:
                c += pair_cost(nets[a], t, nets[b], tb, xs, tab, a, b)
        return (z, round(c, 2))

    for _ in range(TRK_ROUNDS):
        changed = False
        for a in ks:
            bt, bc = None, local(a, res[a])
            for t in range(len(xs)):
                if t == res[a] or not track_free(nets, res, a, t):
                    continue
                c = local(a, t)
                if c < bc:
                    bt, bc = t, c
            if bt is not None:
                res[a] = bt
                changed = True
        for i, a in enumerate(ks):
            for b in over[a]:
                if ks.index(b) <= i or res[a] == res[b]:
                    continue
                ta, tb = res[a], res[b]
                if not track_free(nets, res, a, tb, skip=b) or not track_free(nets, res, b, ta, skip=a):
                    continue
                c0a, c0b = local(a, ta), local(b, tb)
                c1a, c1b = local(a, tb, b, ta), local(b, ta, a, tb)
                # the pair's own term is in both locals: it is the same before and after except for the order
                if (c1a[0] + c1b[0], round(c1a[1] + c1b[1], 2)) < (c0a[0] + c0b[0], round(c0a[1] + c0b[1], 2)):
                    res[a], res[b] = tb, ta
                    changed = True
        # two whole tracks trade places (always possible: the trunks of one track stay together)
        if len(xs) <= TRK_SWAP_MAX:
            cur = tracks_cost(nets, ks, res, xs, over, tab, alone)
            cur = (cur[0], round(cur[1], 2))
            for i in range(len(xs)):
                for j in range(i + 1, len(xs)):
                    trial = {a: (j if t == i else i if t == j else t) for a, t in res.items()}
                    if all(t not in (i, j) for t in res.values()):
                        continue
                    c = tracks_cost(nets, ks, trial, xs, over, tab, alone)
                    c = (c[0], round(c[1], 2))
                    if c < cur:
                        res, cur = trial, c
                        changed = True
        if not changed:
            break
    return res


def build_paths(E, routes, gut, track_x, X, colW, vcol, centre, Rb, lane_y, xc, entry_path):
    gi_of = {}
    for k, items in gut.items():
        for it in items:
            gi_of.setdefault(it["e"], {})[k] = it
    out_edges = [None] * len(E)
    for ei, e in enumerate(E):
        a, b = e["from"], e["to"]
        r = routes[ei]
        if r[0] == "api":
            # 4->5: every API into ONE channel in the right margin (a bus), down to the one lane in the band head
            pa = Rb[a]
            yy = pa["y"] + pa["h"] - 12
            hy = lane_y[b]
            pts = [[pa["x"] + pa["w"], yy], [xc[b], yy], [xc[b], hy]] + entry_path(b, hy)
        elif r[0] == "band":
            _, c, bt = r
            tx = track_x[(c, gi_of[ei][c]["net"])]
            hy = lane_y[bt]
            pts = [[X[c] + colW, centre(a)], [tx, centre(a)], [tx, hy]] + entry_path(bt, hy)
        elif r[0] == "same":
            _, c, ya, yb = r
            tx = track_x[(c, gi_of[ei][c]["net"])]
            xr = X[c] + colW
            pts = [[xr, ya], [tx, ya], [tx, yb], [xr, yb]]
        elif r[0] == "sameL":
            _, c, ya, yb = r
            tx = track_x[(c, gi_of[ei][c]["net"])]
            xl = X[4]
            pts = [[xl, ya], [tx, ya], [tx, yb], [xl, yb]]
        elif r[0] == "left":
            _, k = r
            tx = track_x[(k, gi_of[ei][k]["net"])]
            pts = [[X[vcol[a]], centre(a)], [tx, centre(a)], [tx, centre(b)], [X[vcol[b]] + colW, centre(b)]]
        elif r[0] == "fwd":
            _, ca, cb, ys = r
            pts = [[X[ca] + colW, ys[0]]]
            for q, k in enumerate(range(ca, cb)):
                tx = track_x[(k, gi_of[ei][k]["net"])]
                pts.append([tx, ys[q]])
                pts.append([tx, ys[q + 1]])
            pts.append([X[cb], ys[-1]])
        else:     # a line out of the band (the model cannot make one): up from the band card's top
            pa, pb = Rb[a], Rb[b]
            pts = [[pa["x"] + 12, pa["y"]], [pa["x"] + 12, pb["y"] + pb["h"] / 2],
                   [pb["x"] + pb["w"], pb["y"] + pb["h"] / 2]]
        out_edges[ei] = {"from": a, "to": b, "points": simplify(pts)}
    return out_edges


def cross_pairs(out_edges):
    """pairs (horizontal piece of one line, vertical piece of another line) that cross properly"""
    Hs, Vs = [], []
    for i, e in enumerate(out_edges):
        if e is None:
            continue
        pts = e["points"]
        for p, q in zip(pts, pts[1:]):
            if abs(p[1] - q[1]) < 0.01 and abs(p[0] - q[0]) > 0.01:
                Hs.append((p[1], min(p[0], q[0]), max(p[0], q[0]), i))
            elif abs(p[0] - q[0]) < 0.01 and abs(p[1] - q[1]) > 0.01:
                Vs.append((p[0], min(p[1], q[1]), max(p[1], q[1]), i))
    n = 0
    for yh, xa, xb, i in Hs:
        for xv, ya, yb, j in Vs:
            if i != j and xa + 0.01 < xv < xb - 0.01 and ya + 0.01 < yh < yb - 0.01:
                n += 1
    return n


def frames(out_edges, Rb, D=None):
    """cards that foreign lines run beside (within D, default FRAME_D) on 3 or more sides, more than half of each
    side; at 12 the same test as the checker's 'enclosed'.  Returns [(card, sides)]."""
    FRAME_D = globals()["FRAME_D"] if D is None else D
    segs = []
    for e in out_edges:
        if e is None:
            continue
        pts = e["points"]
        for p, q in zip(pts, pts[1:]):
            if abs(p[1] - q[1]) < 0.01 and abs(p[0] - q[0]) > 0.01:
                segs.append(((e["from"], e["to"]), "h", p, q))
            elif abs(p[0] - q[0]) < 0.01 and abs(p[1] - q[1]) > 0.01:
                segs.append(((e["from"], e["to"]), "v", p, q))
    out = []
    for bid, bx in Rb.items():
        x0, y0, x1, y1 = bx["x"], bx["y"], bx["x"] + bx["w"], bx["y"] + bx["h"]
        sides = {"t": [], "b": [], "l": [], "r": []}
        for ends, o, p, q in segs:
            if bid in ends:
                continue
            if o == "h":
                yv = p[1]
                lo, hi = max(min(p[0], q[0]), x0), min(max(p[0], q[0]), x1)
                if hi <= lo:
                    continue
                if -0.01 <= y0 - yv <= FRAME_D:
                    sides["t"].append((lo, hi))
                if -0.01 <= yv - y1 <= FRAME_D:
                    sides["b"].append((lo, hi))
            else:
                xv = p[0]
                lo, hi = max(min(p[1], q[1]), y0), min(max(p[1], q[1]), y1)
                if hi <= lo:
                    continue
                if -0.01 <= x0 - xv <= FRAME_D:
                    sides["l"].append((lo, hi))
                if -0.01 <= xv - x1 <= FRAME_D:
                    sides["r"].append((lo, hi))
        cov = []
        for s, iv in sides.items():
            full = (x1 - x0) if s in "tb" else (y1 - y0)
            if full > 0 and ulen(iv) > 0.5 * full:
                cov.append(s)
        if len(cov) >= 3:
            out.append((bid, cov))
    return out


def ulen(iv):
    t = 0.0
    cur = None
    for a, b in sorted(iv):
        if cur is None or a > cur[1]:
            if cur:
                t += cur[1] - cur[0]
            cur = [a, b]
        else:
            cur[1] = max(cur[1], b)
    if cur:
        t += cur[1] - cur[0]
    return t


def finish(E, routes, out_edges, Rb, lane_y, xc, entry_path, boxes, band, lbl_rects, targets, vg, We, colW, gap, X,
           P, o, closed, state, S):
    S["labels"] = len(lbl_rects)
    S["band_targets"] = len(targets)
    if not closed and P.group_y is not None and o.group == "rows" and GROUP_BOX_OPEN:
        # the group box keeps its rectangle when the group is open (the header above the first row).  It is
        # added to the output only: no step above treats it as a card.
        k = max([i for i, b in enumerate(boxes) if b["col"] <= 1 and b["id"] not in P.rest_ids] + [-1]) + 1
        boxes = boxes[:k] + [{"id": "c1_rest", "col": 1, "x": X[1], "y": round(P.group_y, 2), "w": colW,
                              "h": P.GH}] + boxes[k:]
    edges_out = [x for x in out_edges if x is not None]
    bottom = max([b["y"] + b["h"] for b in boxes] + [pt[1] for e in edges_out for pt in e["points"]]
                 + ([band["y"] + band["h"]] if band else []) + [0.0])
    L = {"name": vg["name"], "width": We, "page": o.W, "dense": P.dense,
         "geom": {"colW": colW, "gap": gap, "X": X, "boardW": 32 + 5 * colW + 4 * gap + P.R}, "group": o.group,
         "boxes": boxes, "edges": edges_out, "band": band, "labels": lbl_rects, "bottom": bottom,
         "check": checkpoints(S),
         "notes": "layout_ref (state=%s, R=%s, band=%s)" % ("closed" if (closed or state == "closed") else state, P.R, o.band)}
    if closed and P.group_y is not None:
        # for the picture only: the room the opened group will take in column 1 (reserved when band=reserve)
        ob = max([P.y[q] + P.H[q] for q in P.rest_ids] or [P.group_y + P.GH])
        L["group_room"] = {"x": X[1], "y": round(P.group_y + P.GH, 2), "w": colW,
                           "h": round(ob - P.group_y - P.GH, 2), "n": len(P.rest_ids), "reserved": o.band == "reserve"}
    return L, S


def checkpoints(S):
    """what a port must reproduce besides the picture: the result of the search and the tracks per gutter"""
    return {"cost": S.get("cost"), "corridor_gap": S.get("corridor_gap"), "corridor_lines": S.get("corridor_lines"),
            "free_lines": S.get("free_lines"), "Hlim": S.get("Hlim0"), "layout": S.get("layout"),
            "second_pass": S.get("second_pass"), "dense_by_height": int(S.get("dense_by_height", 0)),
            "tracks": S.get("tracks")}


def build_nets(items, oc, ic):
    """R1: the trunks of one gutter.  l / r: heights of the horizontals to the left / right card edge (L / R: the
    same with the number of lines on each); segs: the stretch of the trunk every line runs along; own: the cards
    its lines start and end at; aims: (level, callee) of every line that crossed the column before and turns here.
    A straight line (R6a) is no part of a trunk and is not counted in oc / ic."""
    nets, keys = {}, []
    for it in items:
        d = it["dst"]
        if it.get("st"):
            key = ("st", it["a"], it["b"]) if "a" in it else ("st", it["src"], d)
        else:
            tgt = d[0] in ("c", "q", "b") and len(ic[d]) >= 2 and len(ic[d]) >= len(oc[it["src"]])
            key = ("t",) + d if tgt else it["src"]
            if it["src"] == ("grp",):
                key = ("grp",)
        keys.append(key)
        lo, hi = min(it["yin"], it["yout"]), max(it["yin"], it["yout"])
        n = nets.setdefault(key, {"lo": lo, "hi": hi, "l": set(), "r": set(), "L": {}, "R": {}, "segs": [],
                                  "own": set(), "aims": []})
        n["lo"], n["hi"] = min(n["lo"], lo), max(n["hi"], hi)
        n["segs"].append((lo, hi))
        for q in (it.get("a"), it.get("b")):
            if q is not None:
                n["own"].add(q)
        if it["end"] == "fwd" and it["src"][0] == "q" and hi - lo > 0.5:
            n["aims"].append((it["yin"], it.get("b") if d[0] == "c" else None))
        yi, yo = round(it["yin"], 1), round(it["yout"], 1)
        if it["end"] == "backL":
            pins = (("r", yi), ("r", yo))
        elif it["end"] == "left":
            pins = (("r", yi), ("l", yo))
        elif it["end"] == "back":
            pins = (("l", yi), ("l", yo))
        elif it["end"] == "fwd":
            pins = (("l", yi), ("r", yo))
        else:
            pins = (("l", yi),)
        for side, yv in pins:
            n[side].add(yv)
            n[side.upper()][yv] = n[side.upper()].get(yv, 0) + 1
    return nets, keys


def trunk_load(N, yv):
    """lines of trunk N that run past height yv"""
    return sum(1 for lo, hi in N["segs"] if lo + 0.5 < yv < hi - 0.5)


def net_cross(A, xa, B, xb):
    """crossing PAIRS of lines between two trunks: every horizontal of the left trunk to the right edge that passes
    the right trunk (lines on it x lines running past on the trunk), and the same for the right trunk's horizontals
    from the left edge.  A horizontal that runs on along the other trunk's own horizontal counts OVP more."""
    if xa > xb:
        A, xa, B, xb = B, xb, A, xa
    c = 0
    for yv, w in A["R"].items():
        if B["lo"] + 0.5 < yv < B["hi"] - 0.5:
            c += w * max(1, trunk_load(B, yv))
    for yv, w in B["L"].items():
        if A["lo"] + 0.5 < yv < A["hi"] - 0.5:
            c += w * max(1, trunk_load(A, yv))
    # B's line from the left runs on along A's own horizontal at the same height: they would lie on top of each other
    for yv in B["l"]:
        if any(abs(yv - u) < 0.6 for u in A["r"]):
            c += OVP
    return c


def simplify(pts):
    out = []
    for p in pts:
        p = [round(p[0], 2), round(p[1], 2)]
        if out and abs(out[-1][0] - p[0]) < 1e-6 and abs(out[-1][1] - p[1]) < 1e-6:
            continue
        out.append(p)
    k = 1
    while k < len(out) - 1:
        a, b, c = out[k - 1], out[k], out[k + 1]
        if (abs(a[0] - b[0]) < 1e-6 and abs(b[0] - c[0]) < 1e-6) or (abs(a[1] - b[1]) < 1e-6 and abs(b[1] - c[1]) < 1e-6):
            if (b[0] - a[0]) * (c[0] - b[0]) >= 0 and (b[1] - a[1]) * (c[1] - b[1]) >= 0:
                out.pop(k)
                continue
        k += 1
    if len(out) == 1:
        out.append([out[0][0] + 0.01, out[0][1]])
    return out


# ------------------------------------------------------------------ baseline: today's rows
def bez(p0, c1, c2, p1, n=24):
    out = []
    for i in range(n + 1):
        t = i / n
        u = 1 - t
        out.append([round(u ** 3 * p0[0] + 3 * u * u * t * c1[0] + 3 * u * t * t * c2[0] + t ** 3 * p1[0], 2),
                    round(u ** 3 * p0[1] + 3 * u * u * t * c1[1] + 3 * u * t * t * c2[1] + t ** 3 * p1[1], 2)])
    return out


def baseline(g, o):
    We, colW, gap, X = geom(o.W, 20, 0)
    W = We
    parts, edges = g["parts"], g["edges"]
    if not parts:
        return {"name": g["name"], "width": W, "dense": False, "boxes": [], "edges": [], "band": None,
                "labels": [], "notes": "baseline empty"}
    byid = {p["id"]: p for p in parts}
    per = [0] * 5
    rest = False
    for p in parts:
        if p["col"] < 5:
            if is_rest(p) or p.get("verify") == "group":
                rest = True
            else:
                per[p["col"]] += 1
    if rest:
        per[1] += 1
    dense = max(per) > 8
    lane = 34.0 if dense else 48.0
    H = {p["id"]: card_h(p, dense, colW) for p in parts}
    rect = {}
    cy = [0.0] * 5
    vms = [p for p in parts if p["col"] == 1]
    lone = len(vms)
    rowOf = {p["id"]: i for i, p in enumerate(vms)}
    for c in (2, 3, 4):
        for p in parts:
            if p["col"] != c:
                continue
            cs = [rowOf[e["from"]] for e in edges if e["to"] == p["id"] and 1 <= byid[e["from"]]["col"] < c
                  and e["from"] in rowOf]
            rowOf[p["id"]] = min(cs) if cs else lone

    def placeRow(b, rowTop, lowest):
        low = lowest
        for c in (2, 3, 4):
            ps = [(i, p) for i, p in enumerate(parts) if p["col"] == c and rowOf.get(p["id"]) == b]
            keyed = []
            for i, p in ps:
                ks = [rect[e["from"]][1] + rect[e["from"]][3] / 2 for e in edges
                      if e["to"] == p["id"] and byid[e["from"]]["col"] < c and e["from"] in rect]
                keyed.append((min(ks) if ks else 1e18, i, p))
            keyed.sort(key=lambda k: (k[0], k[1]))
            for _, _, p in keyed:
                h = H[p["id"]]
                yy = max(cy[c], rowTop)
                rect[p["id"]] = (X[c], yy, colW, h)
                cy[c] = yy + h + lane
                low = max(low, yy + h)
        return low
    top = 0.0
    for i, p in enumerate(vms):
        h = H[p["id"]]
        rect[p["id"]] = (X[1], top, colW, h)
        top = placeRow(i, top, top + h) + lane
    placeRow(lone, top, top)
    for s in [p for p in parts if p["col"] == 0]:
        h = H[s["id"]]
        f = [rect[p["id"]][1] + rect[p["id"]][3] / 2 for p in vms[:3]]
        yy = 0.0 if not f else max(0.0, sum(f) / len(f) - h / 2)
        rect[s["id"]] = (X[0], yy, colW, h)
    bottom = max([r[1] + r[3] for r in rect.values()] or [0.0])
    band = [p for p in parts if p["col"] == 5]
    bandR = None
    if band:
        inc = [p for p in band if any(e["to"] == p["id"] for e in edges)]
        bo = inc + [p for p in band if p not in inc]
        bt = bottom + 54
        rt = bt + 36
        rowH = []
        for k, p in enumerate(bo):
            r = k // 5
            if len(rowH) <= r:
                rowH.append(0.0)
            rowH[r] = max(rowH[r], H[p["id"]])
        rowY = []
        for h in rowH:
            rowY.append(rt)
            rt += h + lane
        for k, p in enumerate(bo):
            rect[p["id"]] = (X[4 - k % 5], rowY[k // 5], colW, H[p["id"]])
        bandR = {"y": bt, "h": 36 + sum(rowH) + max(0, len(rowH) - 1) * lane + 18}
    boxes = [{"id": p["id"], "col": p["col"], "x": rect[p["id"]][0], "y": rect[p["id"]][1], "w": colW,
              "h": rect[p["id"]][3]} for p in parts]
    out, labels = [], []
    tx = (X[0] + colW + X[1]) / 2
    for e in edges:
        a, b = e["from"], e["to"]
        ra, rb = rect[a], rect[b]
        ca, cb = byid[a]["col"], byid[b]["col"]
        if cb == 5:
            p0 = (ra[0] + ra[2] / 2, ra[1] + ra[3])
            p1 = (rb[0] + rb[2] / 2, rb[1])
            d = max(24, (p1[1] - p0[1]) * 0.5)
            out.append({"from": a, "to": b, "points": bez(p0, (p0[0], p0[1] + d), (p1[0], p1[1] - d), p1)})
            w = label_w(e.get("label") or "")
            if w:
                labels.append({"edge": [a, b], "x": round(p0[0] - 8 - w, 1), "y": round((p0[1] + p1[1]) / 2 - 8, 1),
                               "w": w, "h": 18})
            continue
        if ca == 0:
            sy = ra[1] + ra[3] / 2
            my = rb[1] + rb[3] / 2
            out.append({"from": a, "to": b, "points": simplify([[ra[0] + ra[2], sy], [tx, sy], [tx, my], [X[1], my]])})
            continue
        if abs(ra[0] - rb[0]) < 1:
            p0 = (ra[0] + 10, ra[1] + ra[3])
        else:
            p0 = (ra[0] + ra[2], ra[1] + ra[3] / 2)
        p1 = (rb[0], rb[1] + rb[3] / 2)
        dx = max(24, (p1[0] - p0[0]) * 0.5)
        out.append({"from": a, "to": b, "points": bez(p0, (p0[0] + dx, p0[1]), (p1[0] - dx, p1[1]), p1)})
    return {"name": g["name"], "width": W, "dense": dense, "boxes": boxes, "edges": out, "band": bandR,
            "labels": labels, "geom": {"colW": colW, "gap": gap, "X": X}, "notes": "baseline: today's rows"}


def layout_one(g, o, full=None):
    parts = g["parts"]
    if not parts:
        We, colW, gap, X = geom(o.W, gutter_min(o.W, o.G, 0), 0)
        return {"name": g["name"], "width": We, "page": o.W, "dense": False,
                "geom": {"colW": colW, "gap": gap, "X": X, "boardW": 32 + 5 * colW + 4 * gap}, "group": o.group,
                "boxes": [], "edges": [], "band": None, "labels": [], "bottom": 0.0, "check": checkpoints({}),
                "notes": "empty board"}, {}
    is_closed_file = any(p.get("verify") == "group" for p in parts)
    if is_closed_file and full is not None and g["name"] in full:
        P = plan_board(full[g["name"]], o)
        return render(P, "closed")
    P = plan_board(g, o)
    return render(P, o.state)


# ====================================================================================== the placement input
ALLOWED_NOTE = "from column 0: to column 1; from columns 1-3: the same column or a column further right, up to " \
               "column 4; from column 4: the band"
NUM_MAX = 100000.0       # no size and no page beyond this: every sum of the rule stays an exact binary number
H_MIN = 4.0              # no card, box or row lower than this (a bracket leaves h/2 - 2 in from a card's end)


def edge_allowed(ca, cb):
    """the lines the placement is defined for: what the app's model can produce (0->1, 1->2, 1->3, 1->4, 2->2,
    2->3, 2->4, 3->4, 4->5) and the other lines inside one of the columns 1-3 or to the right up to column 4"""
    if ca == 0:
        return cb == 1
    if 1 <= ca <= 3:
        return ca <= cb <= 4
    if ca == 4:
        return cb == 5
    return False


def _num(v, lo, hi):
    """a finite number (not true / false) within lo .. hi"""
    return (isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v) and lo <= v <= hi)


def _half(v):
    return v * 2 == math.floor(v * 2)


def input_problems(inp):
    """the preconditions of the placement: [] when the input meets them, else one sentence per problem.  Never
    raises, whatever JSON value it is given."""
    out = []
    if not isinstance(inp, dict):
        return ["the input is not an object"]
    if type(inp.get("v")) is not int or inp["v"] != 1:
        out.append("v is not the integer 1")
    if type(inp.get("page")) is not int or not 1 <= inp["page"] <= NUM_MAX:
        out.append("page is not an integer 1-%d" % NUM_MAX)
    if not isinstance(inp.get("open"), bool):
        out.append("open is not true or false")
    if "name" in inp and not isinstance(inp["name"], str):
        out.append("name is not a string")
    gs = inp.get("group")
    if not (isinstance(gs, dict) and isinstance(gs.get("box"), list) and len(gs["box"]) == 2
            and all(_num(v, H_MIN, NUM_MAX) for v in gs["box"]) and _num(gs.get("rowH"), H_MIN, NUM_MAX)
            and _num(gs.get("rowGap"), 0, NUM_MAX) and _num(gs.get("rowTop"), 0, NUM_MAX)):
        out.append("group sizes missing or out of range (box, rowH 4-%d; rowGap, rowTop 0-%d)" % (NUM_MAX, NUM_MAX))
    elif not all(_half(v) for v in list(gs["box"]) + [gs["rowH"], gs["rowGap"], gs["rowTop"]]):
        out.append("group sizes are not multiples of 0.5")
    if not _num(inp.get("titleW"), 0, NUM_MAX):
        out.append("titleW missing or not a number 0-%d" % NUM_MAX)
    parts, edges = inp.get("parts"), inp.get("edges")
    if not isinstance(parts, list) or not all(isinstance(p, dict) for p in parts):
        out.append("parts is not a list of objects")
        parts = []
    if not isinstance(edges, list) or not all(isinstance(e, dict) for e in edges):
        out.append("edges is not a list of objects")
        edges = []
    col = {}
    for p in parts:
        pid = p.get("id")
        if not isinstance(pid, str) or pid == "":
            out.append("a part without an id")
            continue
        if pid in col:
            out.append("part id twice: %s" % pid)
            continue
        if pid == "c1_rest":
            out.append("part id c1_rest is reserved for the group box")
        if pid.startswith("bus:"):
            out.append("part id %s: the prefix bus: is reserved for the corridor lines" % pid)
        c = p.get("col")
        if type(c) is not int or not 0 <= c <= 5:
            out.append("part %s: col is not an integer 0-5" % pid)
            continue
        col[pid] = c
        rest = p.get("rest", False)
        if not isinstance(rest, bool):
            out.append("part %s: rest is not true or false" % pid)
            continue
        if rest:
            if c != 1:
                out.append("part %s: rest outside column 1" % pid)
        else:
            h = p.get("h")
            if not (isinstance(h, list) and len(h) == 2 and all(_num(v, H_MIN, NUM_MAX) for v in h)):
                out.append("part %s: h is not [normal, dense] with numbers 4-%d" % (pid, NUM_MAX))
            elif not all(_half(v) for v in h):
                out.append("part %s: h is not a multiple of 0.5" % pid)
    if sum(1 for c in col.values() if c == 0) > 1:
        out.append("more than one part in column 0")
    seen = set()
    for e in edges:
        a, b = e.get("from"), e.get("to")
        if not isinstance(a, str) or not isinstance(b, str) or a not in col or b not in col:
            out.append("line with an end that is no part: %s -> %s" % (a, b))
            continue
        if a == b:
            out.append("line from a part to itself: %s" % a)
            continue
        if (a, b) in seen:
            out.append("line twice: %s -> %s" % (a, b))
        seen.add((a, b))
        if not edge_allowed(col[a], col[b]):
            out.append("line from column %d to column %d: %s -> %s" % (col[a], col[b], a, b))
        lab = e.get("label")
        if lab is not None and not isinstance(lab, str):
            out.append("label is not a string: %s -> %s" % (a, b))
        elif lab:
            if col[b] != 5:
                out.append("label on a line that does not go into the band: %s -> %s" % (a, b))
            if not _num(e.get("labelW"), 0, NUM_MAX):
                out.append("label without labelW 0-%d: %s -> %s" % (NUM_MAX, a, b))
    return out


def make_input(g, W, state):
    """the placement input for graph g at page width W: the geometry first (the heights depend on the column
    width), then every size written out.  A part's 'h', a line's 'labelW', the graph's 'group' and 'titleW' are
    taken as given; what the graph does not give comes from card_h, label_w and the defaults."""
    We, colW, gap, X = geom(W, gutter_min(W, 44, rail_of(g)), rail_of(g))
    sz = dict(GROUP_SIZES)
    sz.update(g.get("group") or {})
    col = {p["id"]: p["col"] for p in g["parts"]}
    parts = []
    for p in g["parts"]:
        d = {"id": p["id"], "col": p["col"], "rest": is_rest(p)}
        if not d["rest"]:
            d["h"] = [part_h(p, False, colW), part_h(p, True, colW)]
        parts.append(d)
    edges = []
    for e in g["edges"]:
        d = {"from": e["from"], "to": e["to"]}
        if e.get("label") and col.get(e["to"]) == 5:
            d["label"] = e["label"]
            d["labelW"] = float(e["labelW"]) if e.get("labelW") is not None else label_w(e["label"])
        edges.append(d)
    return {"v": 1, "name": g["name"], "page": W, "open": state == "open",
            "group": {"box": [float(sz["box"][0]), float(sz["box"][1])], "rowH": float(sz["rowH"]),
                      "rowGap": float(sz["rowGap"]), "rowTop": float(sz["rowTop"])},
            "titleW": float(g["titleW"] if g.get("titleW") is not None else TITLE_W),
            "parts": parts, "edges": edges}


def graph_of_input(inp):
    """the graph form of a placement input (every size explicit)"""
    parts = []
    for p in inp["parts"]:
        d = {"id": p["id"], "col": p["col"], "kind": "-", "rows": 0, "declared": True, "tag": "-",
             "verify": "unmeasured" if p.get("rest") else "-"}
        if not p.get("rest"):
            d["h"] = p["h"]
        parts.append(d)
    edges = []
    for e in inp["edges"]:
        d = {"from": e["from"], "to": e["to"], "inferred": False, "label": e.get("label") or ""}
        if e.get("label"):
            d["labelW"] = e["labelW"]
        edges.append(d)
    return {"name": inp.get("name", ""), "parts": parts, "edges": edges, "group": inp["group"],
            "titleW": inp["titleW"]}


def layout_input(inp):
    """the layout of one placement input (the decided rule; no option applies).  Raises ValueError when the input
    does not meet the preconditions.  The caller answers for the environment: see switches_set()."""
    bad = input_problems(inp)
    if bad:
        raise ValueError("; ".join(bad[:5]))
    o = Opts()
    o.W = inp["page"]
    o.state = "open" if inp["open"] else "closed"
    L, _ = layout_one(graph_of_input(inp), o)
    return L


CANON_KEYS = ("name", "page", "width", "dense", "geom", "boxes", "edges", "band", "labels", "bottom", "check")


def canonical(L):
    """the text a digest is taken of: the compared keys, sorted, no spaces"""
    return json.dumps({k: L.get(k) for k in CANON_KEYS}, sort_keys=True, ensure_ascii=False, separators=(",", ":"))


def main(argv):
    if len(argv) == 2 and argv[0] == "--input":
        if switches_set():
            sys.stderr.write("LAYOUT REF CANNOT ATTEMPT: %s is set in the environment; the decided rule has no "
                             "switch set (unset it)\n" % ", ".join(switches_set()))
            return 2
        try:
            with open(argv[1], encoding="utf-8") as f:
                inp = json.load(f)
        except (OSError, ValueError) as ex:
            sys.stderr.write("PRECONDITION the input is not a JSON file: %s\n" % ex)
            return 2
        try:
            L = layout_input(inp)
        except ValueError as ex:
            sys.stderr.write("PRECONDITION %s\n" % ex)
            return 2
        sys.stdout.write(json.dumps(L, ensure_ascii=False) + "\n")
        return 0
    if len(argv) == 6 and argv[0] == "--make-input":
        with open(argv[1], encoding="utf-8") as f:
            graphs = json.load(f)
        name, W, state = argv[2], argv[3], argv[4]
        for g in graphs:
            if g["name"] == name:
                with open(argv[5], "w", encoding="utf-8") as f:
                    json.dump(make_input(g, int(W), state), f, ensure_ascii=False)
                return 0
        sys.stderr.write("no graph named %s\n" % name)
        return 2
    o = Opts()
    base = False
    stats = None
    full = None
    args = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--baseline":
            base = True
        elif a == "--width":
            o.W = int(argv[i + 1]); i += 1
        elif a == "--gutter":
            o.G = int(argv[i + 1]); i += 1
        elif a == "--group":
            o.group = argv[i + 1]; i += 1
        elif a == "--state":
            o.state = argv[i + 1]; i += 1
        elif a == "--full":
            with open(argv[i + 1]) as f:
                full = {g["name"]: g for g in json.load(f)}
            i += 1
        elif a == "--anchor":
            o.anchor = argv[i + 1]; i += 1
        elif a == "--late":
            o.late = argv[i + 1]; i += 1
        elif a == "--no-limit":
            o.limit = False
        elif a == "--no-passage":
            o.passage = False
        elif a == "--no-settle":
            o.settle = False
        elif a == "--settle":
            o.settle = True
        elif a == "--band":
            o.band = argv[i + 1]; i += 1
        elif a == "--no-roots":
            o.roots = False
        elif a == "--stats":
            stats = argv[i + 1]; i += 1
        else:
            args.append(a)
        i += 1
    if len(args) != 2:
        sys.stderr.write(__doc__)
        return 2
    with open(args[0]) as f:
        graphs = json.load(f)
    outs, st = [], {}
    for g in graphs:
        if base:
            L, S = baseline(g, o), {}
        else:
            L, S = layout_one(g, o, full)
        outs.append(L)
        st[g["name"]] = S
    with open(args[1], "w") as f:
        json.dump(outs, f)
    if stats:
        with open(stats, "w") as f:
            json.dump(st, f, indent=1)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
