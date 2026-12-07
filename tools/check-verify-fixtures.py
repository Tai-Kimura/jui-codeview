#!/usr/bin/env python3
"""Check that the viewer's vendored fixture trees are byte-identical to their sources.

usage:
  python3 tools/check-verify-fixtures.py <jsonui-test-runner checkout>
      tools/fixtures/verify-record (VENDOR.md excluded) against
      <checkout>/specs/vectors/verify-record
  python3 tools/check-verify-fixtures.py --app <jsonui-cli checkout>
      tools/fixtures/verify-app against
      <checkout>/test_tools/tests/fixtures/verify-app
  python3 tools/check-verify-fixtures.py --cases <jsonui-cli checkout>
      tools/fixtures/actions/{review,chat}_send_cases.json against the files of the
      same names in <checkout>/jui_tools/tests/fixtures/viz (by name: both folders
      hold other files too)

Both directions, byte for byte: a file on one side only is a difference too.
Exit 0 with "OK: <n> file(s) byte-identical"; exit 1 with one line per
difference; exit 2 with "CANNOT ATTEMPT: ..." when the checkout or a
directory is missing. Standard library only.
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent

# (flag, local directory, directory inside the other checkout, names left out)
MODES = {
    None: ("tools/fixtures/verify-record", "specs/vectors/verify-record", {"VENDOR.md"}),
    "--app": ("tools/fixtures/verify-app", "test_tools/tests/fixtures/verify-app", set()),
    "--cases": ("tools/fixtures/actions", "jui_tools/tests/fixtures/viz", {"review_send_cases.json", "chat_send_cases.json"}),
}
# modes that compare only the named files (the third item lists them) instead of leaving them out
BY_NAME = {"--cases"}


def files(root: Path, skip: set) -> set:
    return {p.relative_to(root).as_posix() for p in root.rglob("*")
            if p.is_file() and p.relative_to(root).as_posix() not in skip}


def main(argv: list) -> int:
    args = argv[1:]
    flag = None
    if args and args[0].startswith("--"):
        flag = args.pop(0)
    if flag not in MODES or len(args) != 1:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    local_rel, other_rel, skip = MODES[flag]
    checkout = Path(args[0])
    local, other = HERE / local_rel, checkout / other_rel
    if not checkout.is_dir():
        print(f"CANNOT ATTEMPT: {checkout} is not a directory")
        return 2
    for d in (local, other):
        if not d.is_dir():
            print(f"CANNOT ATTEMPT: {d} is not there")
            return 2
    if flag in BY_NAME:
        mine = {n for n in skip if (local / n).is_file()}
        theirs = {n for n in skip if (other / n).is_file()}
    else:
        mine, theirs = files(local, skip), files(other, skip)
    diffs, same = [], 0
    names = (mine | theirs | skip) if flag in BY_NAME else (mine | theirs)
    for rel in sorted(names, key=lambda s: s.encode("utf-8")):
        if rel not in mine and rel not in theirs:
            diffs.append(f"{rel}: in neither")
        elif rel not in mine:
            diffs.append(f"{rel}: only in {other_rel}")
        elif rel not in theirs:
            diffs.append(f"{rel}: only in {local_rel}")
        elif (local / rel).read_bytes() != (other / rel).read_bytes():
            diffs.append(f"{rel}: not byte-identical")
        else:
            same += 1
    if diffs:
        for d in diffs:
            print(d)
        return 1
    print(f"OK: {same} file(s) byte-identical")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
