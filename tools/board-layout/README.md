# tools/board-layout

The reference placement of the 構成図 (docs/verify/11-board-wide-view.md, section 5g) and the tools that hold the
viewer's Swift placement to it. Python standard library only; nothing here opens a window or uses the network.
Python 3.9 or later runs everything except `coverage_ref.py`, which needs 3.14.

| File | What it is |
|---|---|
| `layout_ref.py` | The rule, as code. Normative: where section 5g and this file can be read differently, this file is the rule. With no switch in the environment (below) it gives the decided placement. Its `--help` text states the rule step by step and names what is *not* part of the rule (kept only for comparison; a port does not carry it). |
| `fixtures/boards.json` | 162 synthetic boards (the whole model of each). One board per line. |
| `fixtures/boards_closed.json` | The closed form of the 33 boards that have a group (for `check3.py`, which reads a graph and a layout). For the other boards the closed form is the board itself. |
| `fixtures/screens/fanout.spec.json`, `fixtures/screens/sparse.spec.json` | The specs of the two screens `fanout` and `sparse`, made for the test of the placement inside the viewer. Nothing in this folder reads them; `tools/verify-fixture.py` does, for its cases of the same names (below). |
| `digests.txt` | sha256 of the reference's layout for every fixture x state (closed, open) x page width (652, 1100, 1330, 1400): 1296 digests. No expected layout is committed; this file is what pins the reference. |
| `check_board_layout.py` | The check. `--app <binary>` compares the viewer with the reference; `--self` runs the same check with the reference standing in for the viewer and proves the check can fail; `--validity` runs `check3.py` on the reference's layouts; `--from-dump <file>` checks inputs and layouts a scenario printed. The function `from_dump` is `--from-dump` for a test that loads this file as a module. |
| `compare.py` | Compares two layouts (rules in its docstring). Reads its two arguments only. Exit 0 / 1, and 2 for a file it cannot read. |
| `check3.py` | The designer's checker of a layout against its graph (validity must be 0), and `--toggle` for the two states of one board. `--self-test` must print `SELF-TEST PASS`. |
| `round_check.py`, `round_table.txt` | Python's `round(x, n)` and the helper the viewer uses in its place; the table of cases the viewer's hook is run on, and the generator that writes it. |
| `coverage_ref.py`, `coverage_known.txt` | Which branch sides of the reference the fixtures reach, and what each unreached side is. Needs Python 3.14. |

The numbers 162, 33 and 1296 are checked: `--self` fails when the fixture files or `digests.txt` have other counts.

## The sizes are inputs

The rule places rectangles; it measures nothing. Every size comes in with the placement input (format and
preconditions in `layout_ref.py --help`): each card's height as `[normal, dense]` for the column width in effect,
the group box (two heights), its rows (height, distance, distance under the box), the width of every label, the
width of the band title. All heights are multiples of 0.5. The stand-in formulas `card_h` and `label_w` and the
stand-in sizes of the group are used only when a fixture gives no size; some fixtures (`p-size-*`, `p-tall-card`,
`p-tall-dense`, `p-half-heights*`, `p-cap-*`) give sizes the formulas would never produce.

## Commands

```
python3 tools/board-layout/check_board_layout.py --app <the viewer's binary>
python3 tools/board-layout/check_board_layout.py --app <the viewer's binary> --time    # alone, on a quiet machine
python3 tools/board-layout/check_board_layout.py --from-dump <output of the scenario VBOARD> --expect register:closed,home:closed,home:open,register#related:vm:onSubmit:closed,home#related:screen:closed,home#related:vm:onAppear:open,home#related:vm:onAppear:closed
python3 tools/board-layout/check_board_layout.py --self --jobs 10
python3 tools/board-layout/check_board_layout.py --validity --jobs 10
python3 tools/board-layout/check3.py --self-test
python3 tools/board-layout/round_check.py --verify             # the helper against Python's round
python3 tools/board-layout/round_check.py --check tools/board-layout/round_table.txt
python3 tools/board-layout/coverage_ref.py                     # Python 3.14
```

`--app` is the check of a change to the Swift placement. The other commands are for a change to this folder.
`--self`, `--validity`, `--write-digests` and `coverage_ref.py` place every input with the reference and take a
minute or more each; `--jobs N` (default 4) is the number of processes the first three use.

`--app` starts nothing unless the file it is given contains the name `VERIFYLAYOUT_REPEAT` (a build without the
hook would open its window). It then asks once for the rounding table (20 s), places every input twice in two
processes (30 s each; the two answers must be the same bytes), and stops at the first run without an answer. A
build that cannot be asked ends in `BOARD LAYOUT CANNOT ATTEMPT` and exit 2, never in a pass. A full pass prints
`BOARD LAYOUT CHECK OK 1296`.

## No switch in the environment

`layout_ref.py` keeps switches that are not part of the rule as environment variables (its `--help`, NOT PART OF
THE RULE; `layout_ref.SWITCHES` lists the names, plain words such as `DEBUG` or `BUS`). The decided rule is the
file with none of them set. `layout_ref.py --input`, `check_board_layout.py` (every mode) and `coverage_ref.py`
refuse to run while one is present and name it: unset it and run again. The function `from_dump` places nothing
then and returns the name as a failure.

## The viewer's hook

`VERIFYLAYOUT=<placement input.json>` beside the other windowless hooks: one input file in; on stdout
`VLAYOUT layout <json>`, `VLAYOUT ms <ms> [<ms> ...]` (`VERIFYLAYOUT_REPEAT=<n>`, 1 to 100, places n times), then
`VLAYOUT ok` and exit 0; or `VLAYOUT FAILED <why>` and exit 1 for an unreadable file or an input outside the
preconditions. It measures no text, opens no window, reads nothing else, writes nothing.
`VERIFYROUND=<round_table.txt>` runs the rounding helper on the table: `VROUND ok <count>` and exit 0, or
`VROUND FAILED <k>/<count>` and exit 1.

## The dump of the scenario, and `from_dump`

The scenario `VBOARD` of the viewer's own test prints three lines with every board it dumps:
`VLAYOUT input <the placement input>`, `VLAYOUT names <an object: part id -> the name the other lines of the dump
show>` and `VLAYOUT layout <the layout>`. The ids are the ids of the viewer's model (`screen`, `vm:onLoad`,
`repo:...`, `api:GET:/...`, `app:...`); the text of an id decides nothing in the rule. `--from-dump` places every
input with the reference and compares the layout printed beside it, wants equal inputs to have given the same
bytes, runs `check3.py` on the dumped layouts and, with `--expect`, wants exactly the boards and states named. It
reads the input and the layout lines only: a `VLAYOUT names` line is skipped unread, like every other line.

`tools/run-verify.py` does not run this script as a process (it checks its own source for the places that start
one): it loads the file as a module from its path and calls the function.

```python
import importlib.util
import sys
sys.dont_write_bytecode = True      # before loading: else Python writes this file's own bytecode into the folder
spec = importlib.util.spec_from_file_location("board_layout_check", "tools/board-layout/check_board_layout.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
failures = mod.from_dump(path, "register:closed,home:closed,home:open,register#related:vm:onSubmit:closed,home#related:screen:closed,home#related:vm:onAppear:open,home#related:vm:onAppear:closed")     # [] when the dump passes
```

`from_dump(path, expect=None, out=sys.stdout)`: `expect` is `None`, the text of `--expect` or a list of
`(name, state)` pairs; `out` takes the summary lines (`dumped layouts: ...`, then the result of `check3.py` for
each page width and state); its default is `sys.stdout` as it was when the file was loaded, and `out=None` prints
nothing. It returns the list of failures, starts no process and writes no file. A file it cannot read is a
failure, not an exception. Loading the file runs nothing: it defines the functions, puts this folder first on
`sys.path` when it is not there yet, loads `compare.py` and `layout_ref.py` (`check3.py` when the function first
has a layout for it) and turns the writing of bytecode off (`sys.dont_write_bytecode`, for the whole process).
Python writes the bytecode of the file itself while it loads it, before its first line runs, unless the caller has
turned that off already: `tools/run-verify.py` sets `sys.dont_write_bytecode = True` before `exec_module`, as above,
so that no `__pycache__` appears in this folder.
`--self` loads the file this way, calls the function on a dump with `VLAYOUT names` lines, and fails if a process
was started.

## The two test screens

`fixtures/screens/fanout.spec.json` and `sparse.spec.json` are specs only (no layout, no implementation, no
record). `tools/verify-fixture.py` has the cases `fanout` and `sparse`: each is the case `none` with the one spec
copied to `docs/screens/json/<case>.spec.json` of the throwaway repository, and `VERIFY.spec` of its
`scenarios.json` set to that path. The scenario `VBOARD` is run on each, and the two dumps go through `from_dump`
with `fanout:closed` and `sparse:closed`. `fanout` is one method, one repository and five APIs behind it;
`sparse` is six methods of which two call a use case and one calls an API directly, past columns 2 and 3. The
fixtures `p-fanout` and `p-sparse` are boards near these in shape and size, not the same boards: the boards of
the two screens come out of the viewer's model and reach this folder only as a dump.

## When the rule changes on purpose

1. Change `layout_ref.py` (and section 5g).
2. `check3.py --self-test`, `check_board_layout.py --validity`: validity 0 for every fixture, state and width,
   with no exception; no card of columns 0-4 moves, no line changes its entry level and no band card changes its
   x between the two states.
3. `check_board_layout.py --write-digests`: it prints how many digests are new, gone and CHANGED and names the
   changed ones; say in the commit which rule changed them. It also prints the eight boards the reference takes
   longest on (processor time, each with its slowest state and width): keep `TIMED` in `check_board_layout.py`
   and section 5g.11 true to the first six of that list. `--self` must pass.
4. `coverage_ref.py`: a side that is reached no longer, or a new one that nothing reaches, fails until a fixture
   reaches it or `coverage_known.txt` says what it is.

A new or changed fixture goes through steps 2 to 4 as well: its digests are new, and no other may be CHANGED. A
fixture with a group also needs its closed form in `fixtures/boards_closed.json`, and the counts in
`check_board_layout.py` (`N_BOARDS`, `N_WITH_GROUP`) and in this file follow.

## What the fixtures cover

Every pair of columns a line may join (`p-pairs`); two boards near the two test screens (`p-fanout`, `p-sparse`);
sizes given by the caller (`p-size-cards`, `p-size-labels`, `p-size-group`); a card 960 high and a board that is
dense by its height (`p-tall-card`, `p-tall-dense`); every height on x.5 (`p-half-heights`,
`p-half-heights-dense`); a column exactly 40, 40.5 and 48 over the cap (`p-cap-at-40`, `p-cap-over-40`,
`p-cap-over-48`: all lines stay; one goes below; one goes below and the column is then exactly at the cap); each
of the three candidates of the search winning (the second in `p-fill-hole`); ten called band cards
(`p-band-ten`); a card without a caller that shares its callees with a row of the group (`p-root-row-callee`);
lines that skip column 3 and none that skips column 2 (`p-skip-col3-only`); a board with nothing (`p-empty`).

Five more boards of this kind:

| Fixture | What it exercises |
|---|---|
| `p-tall-first-under-lines` | The first card of column 2 is far taller than every other card and its caller stands low in column 1; the lines of two methods above it cross column 2 over it (the corridor is the slot above the first card). The last card of the column ends at the column's limit and the cards above are pushed up from there, so the tall card stands above the place its caller asks for. |
| `p-tall-every-card` | Every card has so many marks that its height at page width 652 is another than at 1100, and for some cards another again at 1330. The two lines that cross column 2 pass below its one card. The band holds cards of different heights and two labels. |
| `p-level-chain`, `p-level-chain-one-card-taller` | A chain method, use case, repository, API in which every card stands level with its caller, below the top of its column. The second board is the first with more marks on the method above the chain's caller: that card is taller at the two narrower page widths only, and there the whole chain and the band stand lower. |
| `p-band-one-card-all-apis` | Exactly eight cards in column 1 (the most a column holds before the board is dense), and a band of seven cards of which only the last of the model is called, by all five APIs: it stands first, with the one label, and the band has two rows. |

The `q-*` boards each tell one plausible wrong port from the reference (a strict comparison turned loose, a
tie-break dropped, a clamp left out). The other boards were written while the rule was decided, each to put one
part of it under load; its name says which. No board holds a line outside the preconditions (`--self` checks
every input).

Every fixture is synthetic, written for this folder; none has both the parts per column and the lines of a real
screen. (`p-empty` has no part and no line, which is all a board without parts can be.)

`coverage_ref.py` on this set prints how many branch sides of the rule are reached and, for those that are not,
their classes: switches (the operand names a switch or an option, or the function is not part of the rule), sides
behind a switch that is off, compiler guards, sides that only an input outside the preconditions takes, guards (by
reading, not proved) and open sides. `coverage_known.txt` has one line for every side behind a switch that is
off, outside the preconditions, guard or open; a side that is not reached and not written down fails the run, and
so does a line for a side that is reached. The open sides are listed by the tool; they are where a port could
differ without a fixture noticing.

Reaching a branch side does not pin it: a comparison can be reached from both sides and still be wrong by its
tolerance without any fixture noticing. What pins a rule is a fixture whose layout changes when the rule is
changed. The `q-*` boards and `p-cap-over-48` were found that way, one wrong port at a time; there is no tool in
this folder that repeats the search.

## What no fixture pins

Copies of the reference with one change each (a plausible mistake of a port: a comparison turned at its limit, a
tie-break dropped, a clamp left out, a sum in another order) were placed on every input when these fixtures were
written. The tool that did so is not in this folder. In the places below the changed copy gave every layout of
the reference, so a port that differs from the reference there passes `--app`. They are ported by reading the
code, and whoever reviews the port reads them again.

| Where | What may differ unnoticed |
|---|---|
| `shared_entry` (R6 c) | the order of the candidates `[e0, lb, hb]`; "arrival - 10, then arrival + 10" for each arrival in turn |
| `callee_entries` (R6 b) | a line that joins a level in use takes the top one when it arrives above it, else the bottom one ("the nearest" passes) |
| `place` (words) | a card whose only line goes into the band is a card without lines |
| `place` (P5, the comparison of candidates) | a board of layout 2 or 3 replaces one of layout 1 only when its cost is lower by more than 0.05 (any gain passes, and so does asking the same gain of layout 3 against layout 2); across slots the whole key (cost, slot of column 2, slot of column 3) is compared |
| `corridor_keys` | `mk` is the smallest model index of the members, not the first member's |
| `gap_above` (P3 c) | `hi` is at least `lo + 8 * (K - 1)` |
| `column_fit` (P3 f) | the `+ 1` in the number of lines kept at the first try |
| `corridor_levels` (second pass) | the order by the first item of the hint |
| `column_run` | `soft <= 12` at exactly 12; `PH + soft <= Hlim + 40 + 0.01` at the limit; a card exactly 33 high in the second candidate (the card may sit lower from 33 on); the tolerance 0.01 of the loop that closes the corridor |
| `column_run` (P3 c, a column without cards) | `lo` = 6 (`COR_FREE0`) in the first-pass order of the corridor lines (16 passes) |
| `cost` | `v - u < 13 - 0.01` and `v > top_f - 0.01` at their limits |
| `pair_cost` | `d < 14` at exactly 14 (the term is 0 there) |
| `net_cross`, `trunk_load` | the margin 0.5 at exactly 0.5 |
| `render` | `lx[1] > TITLE_X0 - 4` at the limit; the 16 step of R5 taken without the test "no frame at 12" |
| `route_tracks` | the arrangements are first kept within `TRK_XTOL` (100000) crossing pairs of the fewest found, then the least badness is taken; only a gutter with hundreds of cards on both trunks reaches the limit |
| `NET_KINDS` | the rank 2 of the kind word `b` (1 passes) |
| `trunk_alone` (R3) | the zone length as `round(length / 10)` (half up or unrounded passes); the order of its two sums |
| `build_nets` | aims are counted only for lines longer than 0.5 |
| `frame_loop` (R5) | only the covered sides of a framed card become zones (both sides passes); four rounds (two or three pass) |
| the constant `ENTER_OPEN` | 12 (11.5 passes) |

Some changes that pass are not mistakes a fixture could show: every sort fed its input in reverse and `min`
taking the last of equal keys (no tie is left to the order of the input), and two other orders of the same
arithmetic in `track_xs` (the same numbers on every fixture; section 5g.7 still asks for the reference's order).

## Inputs outside the preconditions

A line with a missing end, from a part to itself, twice with the same from and to, backwards, out of the band,
into the band from columns 1-3, inside column 4, from the screen past column 1; a second card in column 0; the id
`c1_rest` or an id that starts with `bus:`; a row outside column 1; a height that is no multiple of 0.5, under 4
or over 100000; `true` or `false` where a number is expected; a part or a line that is no object. The reference
refuses them (`PRECONDITION` on stderr, exit 2) and never raises on any JSON; the viewer's hook must refuse them
too, and `check_board_layout.py --app` tries them one by one, with a file that is no JSON and a file that does
not exist (it prints how many). No fixture holds one.
