#!/usr/bin/env python3
"""Python's round(x, n) and the helper the viewer uses in its place.

    python3 round_check.py --verify [COUNT]     py_round below against the built-in round on COUNT values
                                                (default 600000); exit 0 when every result has the same bits
    python3 round_check.py --write <table>      writes the table of cases (round_table.txt)
    python3 round_check.py --check <table>      checks a table against the built-in round and against py_round,
                                                counts its rows for n = 0, 1 and 2 and the rows on which the
                                                naive formula below gives another result, and tells whether the
                                                file is the one --write writes

The reference (layout_ref.py) rounds with Python's round(x, n), n = 0, 1 or 2.  That function rounds the EXACT
binary value of x to n decimals, a value exactly half-way going to the even neighbour, and returns the double
nearest to that decimal: round(0.15, 1) = 0.1 (0.15 is stored a little under), round(0.25, 1) = 0.2,
round(2.5) = 2, round(2.675, 2) = 2.67.  "floor(x * 10^n + 0.5) / 10^n" gives other results for such values, and
one differing digit moves a line by 0.01 or picks another track.

py_round is the helper written so that it can be copied line by line (Swift: x.addingProduct / fma, rounded(.down)):

    p   = 1, 10 or 100                              (n = 0, 1, 2)
    a   = |x|                                       the rule is the same on both sides of 0
    y   = a * p                                     the rounded product
    err = fma(a, p, -y)                             what the product lost: exactly a * p - y
    f   = floor(y);  d = y - f                      d is exact because y >= 0
    m   = f        when d < 0.5
          f + 1    when d > 0.5
          f + 1    when d == 0.5 and err > 0
          f        when d == 0.5 and err < 0
          the even one of f, f + 1   when d == 0.5 and err == 0
    result = m / p with the sign of x  (n = 1, 2: a zero keeps the sign of x, as in Python; n = 0: + 0)

(The helper works on |x| because floor(y) of a negative y makes d inexact near -0.5.  The table has such a case:
round(-0.049999999999999996, 1) is -0.0.)
Below 2^52 / p the helper is Python's round.  From 2^52 / p on it returns x unchanged: that is Python's result for
n = 0 and for every whole number, but for n = 1, 2 Python still rounds a fraction there (the doubles are 1/16 or
1/128 apart).  The placement has no number near that, and the table has none of those values.

THE TABLE: one case per line, "<x> <n> <round(x, n)>", the two numbers as the 16 hexadecimal digits of their IEEE 754
bits (big-endian), so that no decimal parsing stands between the table and the helper.  Lines starting with # are
comments.  The viewer reads it in its hook (VERIFYROUND=<table>) and answers "VROUND ok <count>".
The rows are made by table_cases (a fixed seed: the same rows every time), the same kinds for each n = 0, 1, 2:
  ties            x * 10^n is exactly k + 0.5 in binary (0.5, 2.5; 0.25, 0.75; 0.125, 0.375): the even neighbour
  decimal halves  the double nearest (k + 0.5) / 10^n that is not exactly it (0.15, 0.285, 2.675), those stored
                  under the half and those stored over it (n = 1, 2; for n = 0 every half is exact)
  one step away   the doubles next below and next above a half of either kind
  ordinary        a fraction clearly under and clearly over a half
  zero, negative  0, -0 (a zero keeps the sign of x for n = 1, 2), the smallest numbers, values that round to a
                  zero, and the negatives of the kinds above
  large           the last doubles under 2^52 / 10^n, with and without a half in the product; whole numbers from
                  that limit on, up to the largest double (a helper without its limit would multiply past it)
  as the rule     numbers of the forms the placement rounds: multiples of 0.25 and those plus a small offset
                  (tops, centres, levels, the tolerances), track positions a + (i + 1) * (w / (k + 1)) and
                  x0 + i * (x1 - x0) / (k - 1), sums of x / 150 and x * (1 - d / 14) / 50 and whole numbers (the
                  badness), sums with a mean s / k (the cost), a length / 10 (the zone)
"floor(x * 10^n + 0.5) / 10^n" gives another result on rows of the table for each n; --check counts them.
Python 3.9 or later.  math.fma exists from Python 3.13; before that the same value is computed with exact
fractions (slower, the same bits).  Standard library only."""
import math
import random
import struct
import sys

LIMIT = 4503599627370496.0        # 2^52


def fma(a, b, c):
    """a * b + c with ONE rounding (Swift: c.addingProduct(a, b))"""
    if hasattr(math, "fma"):
        return math.fma(a, b, c)
    from fractions import Fraction
    return float(Fraction(a) * Fraction(b) + Fraction(c))      # exact, then rounded once to the nearest double


def py_round(x, n):
    if x != x or x in (math.inf, -math.inf):
        return x
    p = (1.0, 10.0, 100.0)[n]
    if abs(x) >= LIMIT / p:
        return x
    a = abs(x)
    y = a * p
    err = fma(a, p, -y)
    f = math.floor(y) * 1.0
    d = y - f
    if d < 0.5:
        m = f
    elif d > 0.5:
        m = f + 1.0
    elif err > 0.0:
        m = f + 1.0
    elif err < 0.0:
        m = f
    else:
        m = f if math.fmod(f, 2.0) == 0.0 else f + 1.0
    r = math.copysign(m / p, x)
    if n == 0:
        r = r + 0.0                 # -0.0 becomes 0.0: Python's round(x) is an integer
    return r


def builtin(x, n):
    return float(round(x)) if n == 0 else round(x, n)


def bits(x):
    return struct.pack(">d", x).hex()


def unbits(s):
    return struct.unpack(">d", bytes.fromhex(s))[0]


def cases(count, seed=20261204):
    """count values: the half-way cases with their neighbours first, then values of the sizes a layout has"""
    rnd = random.Random(seed)
    out = []
    for n in (0, 1, 2):
        p = 10 ** n
        for k in list(range(-60, 400)) + [rnd.randrange(400, 2000000) for _ in range(max(40, count // 60))]:
            h = (k + 0.5) / p               # the double nearest a half-way value
            for v in (h, math.nextafter(h, math.inf), math.nextafter(h, -math.inf), k / p, -h):
                out.append((v, n))
    while len(out) < count:
        n = rnd.choice((0, 1, 1, 2, 2, 2))
        kind = rnd.random()
        if kind < 0.35:                     # a number with a few decimals, as sums of sizes give
            v = rnd.randrange(-200000, 9000000) / rnd.choice((2, 4, 5, 8, 10, 20, 40, 100, 200, 1000))
        elif kind < 0.6:                    # a quotient, as track positions and means are
            v = rnd.uniform(0, 3000) / rnd.choice((2, 3, 5, 6, 7, 9, 11, 13))
        elif kind < 0.85:
            v = rnd.uniform(-100, 12000)
        else:
            v = rnd.uniform(-1e7, 1e7)
        out.append((v, n))
    return out[:count]


def verify(count):
    bad = 0
    half = 0
    for v, n in cases(count):
        a, b = py_round(v, n), builtin(v, n)
        y = v * (1.0, 10.0, 100.0)[n]
        if y - math.floor(y) == 0.5:
            half += 1
        if bits(a) != bits(b):
            bad += 1
            if bad <= 10:
                sys.stdout.write("DIFFERENT round(%r, %d): helper %r, Python %r\n" % (v, n, a, b))
    sys.stdout.write("%d values (%d with the product exactly on a half), %d different\n" % (count, half, bad))
    return 0 if bad == 0 else 1


FIXED = [(0.15, 1), (0.25, 1), (0.35, 1), (0.45, 1), (2.5, 0), (3.5, 0), (-2.5, 0), (0.5, 0), (1.5, 0), (-0.5, 0),
         (2.675, 2), (1.005, 2), (0.125, 2), (0.375, 2), (1.115, 2), (8.345, 2), (2.0000000000000004, 0),
         (0.0, 2), (-0.0, 1), (-0.04, 1), (1e-9, 2), (106.0, 1), (12.5, 0), (13.5, 0), (-12.5, 1),
         (1234.565, 2), (1234.575, 2), (5026.05, 1), (5026.15, 1), (0.285, 2), (39.995, 2), (1e8 + 0.5, 0),
         (-0.049999999999999996, 1), (-0.49999999999999994, 0), (-0.2, 0), (-0.004999999999999999, 2)]
TABLE_SEED = 20261204
MIN_ROWS = 300            # --check refuses a table with fewer rows than this for one of n = 0, 1, 2
MAX_DOUBLE = 1.7976931348623157e308


def half_side(v, n):
    """where v * 10^n lies, exactly: 0 on a half (k + 0.5), -1 under the nearest half, 1 over it"""
    from fractions import Fraction
    y = Fraction(v) * 10 ** n
    d = y - math.floor(y) - Fraction(1, 2)
    return 0 if d == 0 else (-1 if d < 0 else 1)


def naive(x, n):
    """the formula a port must NOT use (it is here to count the rows that tell it from Python's round)"""
    p = (1.0, 10.0, 100.0)[n]
    return math.floor(x * p + 0.5) / p


def table_cases():
    """the cases of round_table.txt, [(x, n)]: the named ones, then for each n = 0, 1, 2 the kinds the docstring of
    this file lists.  Only random.Random(TABLE_SEED).random() and .randrange() draw: the same rows on every run."""
    rnd = random.Random(TABLE_SEED)
    rows = list(FIXED)
    for n in (0, 1, 2):
        p = (1.0, 10.0, 100.0)[n]
        unit = (0.5, 0.25, 0.125)[n]                  # an odd multiple of this is a tie for n decimals
        out = []
        # ---- ties: x * 10^n is exactly k + 0.5
        ties = [(2 * j + 1) * unit for j in range(56)] + [(2 * rnd.randrange(56, 4000000) + 1) * unit for _ in range(28)]
        out += ties
        # ---- decimal halves that are not exact in binary, stored under and stored over the half
        under, over = [], []
        for k in list(range(160)) + [rnd.randrange(160, 3000000) for _ in range(400)]:
            h = (k + 0.5) / p
            side = half_side(h, n)
            if side < 0 and len(under) < 56:
                under.append(h)
            elif side > 0 and len(over) < 56:
                over.append(h)
        out += under + over
        # ---- one step under and over a half
        steps = []
        for h in ties[:28] + ties[56:66] + under[:16] + over[:16]:
            steps += [math.nextafter(h, -math.inf), math.nextafter(h, math.inf)]
        out += steps
        # ---- a fraction clearly under and clearly over a half
        plain = []
        for i in range(48):
            k = rnd.randrange(0, 300000)
            f = 0.02 + 0.46 * rnd.random()
            plain.append((k + (f if i % 2 == 0 else 1.0 - f)) / p)
        out += plain
        # ---- zeros, the smallest numbers, values that round to a zero
        small = [0.0, -0.0, 1e-9, -1e-9, 5e-324, -5e-324, 0.4 / p, -0.4 / p, 0.5 / p, -0.5 / p, 0.6 / p, -0.6 / p,
                 math.nextafter(0.5 / p, 0.0), -math.nextafter(0.5 / p, 0.0),
                 math.nextafter(0.5 / p, 1.0), -math.nextafter(0.5 / p, 1.0), 1.0 / p, -1.0 / p, 1.5 / p, -1.5 / p]
        out += small
        # ---- negatives of the kinds above
        out += [-v for v in ties[:30] + ties[56:68] + under[:22] + over[:22] + steps[:32] + plain[:16]]
        # ---- large: the last doubles under 2^52 / 10^n, products with a half there, whole numbers from the limit on
        lim = LIMIT / p
        big = []
        x = lim
        for _ in range(10):
            x = math.nextafter(x, 0.0)
            big.append(x)
        big += [(LIMIT - j - 0.5) / p for j in range(1, 9)] + [(LIMIT / 2.0 + j + 0.5) / p for j in range(6)]
        big += [(2.0 ** e + 0.5) / p for e in (30, 36, 40, 44, 48)] + [(2.0 ** e - 0.5) / p for e in (31, 37, 41, 45, 49)]
        whole = [float(math.ceil(lim)), float(math.ceil(lim)) + 1.0, float(math.ceil(lim)) + 7.0, LIMIT, LIMIT + 1.0,
                 2.0 * LIMIT, 2.0 * LIMIT + 2.0, 1e15, 1e16, 1e17, 1e22, 1e100, 1e300, MAX_DOUBLE]
        big += whole + [-v for v in big[:6] + whole[:4] + whole[-2:]]
        out += big
        # ---- as the rule rounds
        rule = []
        offs = (0.0, 0.01, -0.01, 0.005, -0.005, 0.05, -0.05, 1e-9, -1e-9, 0.125)
        for i in range(50):                                         # tops, centres, levels: multiples of 0.25
            rule.append(rnd.randrange(0, 40000) * 0.25 + offs[i % len(offs)])
        for i in range(48):                                         # track positions
            a = rnd.randrange(200, 5600) * 0.5
            w = rnd.randrange(24, 161) * 0.25
            k = rnd.randrange(1, 13)
            j = rnd.randrange(0, k)
            if i % 4 == 3 and k > 1:
                rule.append(a + 6.0 + j * (w - 12.0) / (k - 1))      # the outer tracks 6 from the cards
            else:
                rule.append(a + (j + 1) * (w / (k + 1)))
        for i in range(60):                                         # the badness of a track arrangement
            c = 0.0
            for _ in range(rnd.randrange(0, 4)):
                c += rnd.randrange(1, 4000) * 0.25 / 150.0
            for _ in range(rnd.randrange(0, 3)):
                d = rnd.randrange(24, 161) * 0.25 / (rnd.randrange(1, 13) + 1)
                if d < 14.0:
                    c += (40.0 + rnd.randrange(1, 2000) * 0.25) * (1.0 - d / 14.0) / 50.0
            rule.append(c + (rnd.randrange(0, 30) if i % 3 else 0))
        for i in range(20):                                         # one length beside a card: a decimal half
            k = rnd.randrange(0, 400)
            rule.append(((1.5 * k + 0.75) if n == 2 else (15.0 * k + 7.5) if n == 1 else (150.0 * k + 75.0)) / 150.0)
        for i in range(40):                                         # the cost: sums with a mean
            rule.append(rnd.randrange(0, 24000) * 0.25 + rnd.randrange(0, 4000) * 0.5 / rnd.randrange(1, 13))
        for i in range(32):                                         # the zone: a length / 10
            rule.append((10 * rnd.randrange(0, 60) + 5 + (0.0, 0.0, 0.25, -0.25)[i % 4]) / 10.0 if i < 20
                        else rnd.randrange(0, 4000) * 0.25 / 10.0)
        out += rule
        rows += [(v, n) for v in out]
    seen, uniq = set(), []
    for v, n in rows:
        key = (bits(v), n)
        if key not in seen:
            seen.add(key)
            uniq.append((v, n))
    return uniq


def table_lines():
    return ["# Python's round(x, n): <x bits> <n> <result bits> (IEEE 754 double, 16 hexadecimal digits, big-endian)",
            "# written by: python3 tools/board-layout/round_check.py --write tools/board-layout/round_table.txt"] + \
           ["%s %d %s" % (bits(v), n, bits(builtin(v, n))) for v, n in table_cases()]


def write(path):
    lines = table_lines()
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    sys.stdout.write("%d cases written\n" % (len(lines) - 2))
    return 0


def read_table(path):
    rows = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            a, n, b = line.split()
            rows.append((unbits(a), int(n), unbits(b)))
    return rows


def check(path, fn=builtin):
    rows = read_table(path)
    bad = [(v, n, r) for v, n, r in rows if bits(fn(v, n)) != bits(r)]
    for v, n, r in bad[:10]:
        sys.stdout.write("DIFFERENT round(%r, %d): table %r, now %r\n" % (v, n, r, fn(v, n)))
    sys.stdout.write("%d cases, %d different\n" % (len(rows), len(bad)))
    return 0 if not bad else 1


def check_rows(path):
    """the rows per n, the rows that tell the naive formula from Python's round, and whether the file is the one
    --write writes"""
    rows = read_table(path)
    per = [sum(1 for _, n, _ in rows if n == k) for k in (0, 1, 2)]
    other = [sum(1 for v, n, r in rows if n == k and abs(v) < LIMIT / 100.0 and bits(naive(v, n) + 0.0) != bits(r + 0.0))
             for k in (0, 1, 2)]
    with open(path, encoding="utf-8") as f:
        same = f.read() == "\n".join(table_lines()) + "\n"
    sys.stdout.write("rows for n = 0, 1, 2: %d, %d, %d (at least %d each); rows on which floor(x * 10^n + 0.5) / 10^n "
                     "gives another result: %d, %d, %d; the file is %s\n"
                     % (tuple(per) + (MIN_ROWS,) + tuple(other) + ("the one --write writes" if same else
                                                                 "NOT the one --write writes",)))
    return 0 if min(per) >= MIN_ROWS and min(other) > 0 and same else 1


def main(argv):
    if len(argv) >= 1 and argv[0] == "--verify":
        return verify(int(argv[1]) if len(argv) > 1 else 600000)
    if len(argv) == 2 and argv[0] == "--write":
        return write(argv[1])
    if len(argv) == 2 and argv[0] == "--check":
        a = check(argv[1])
        b = check(argv[1], py_round)
        c = check_rows(argv[1])
        return a or b or c
    sys.stdout.write(__doc__ + "\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
