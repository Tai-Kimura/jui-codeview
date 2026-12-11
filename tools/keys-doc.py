#!/usr/bin/env python3
"""Writes docs/keys.md (the action names keys.json takes, with their default keys) from Sources/Keys.swift's
KeyMap.table and Sources/KeyLayouts.swift (emacs's and wordstar's keys where they are not classic's), so that README
does not depend on docs/verify for the list.

    python3 tools/keys-doc.py          writes docs/keys.md
    python3 tools/keys-doc.py --check  ends 1 when docs/keys.md is not what the table gives
"""
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
SRC = HERE / "Sources" / "Keys.swift"
LAYOUTS = HERE / "Sources" / "KeyLayouts.swift"
OUT = HERE / "docs" / "keys.md"


def read_list(text: str, i: int) -> tuple[list[str], int]:
    """a Swift array of string literals starting at text[i] ("["), read string by string (a "]" inside one does not
    end it); its strings and the index after its closing bracket"""
    assert text[i] == "[", text[i:i + 20]
    out, i = [], i + 1
    while text[i] != "]":
        if text[i] == '"':
            j = i + 1
            buf = ""
            while text[j] != '"':
                if text[j] == "\\":
                    buf += text[j + 1]
                    j += 2
                    continue
                buf += text[j]
                j += 1
            out.append(buf)
            i = j + 1
        else:
            i += 1
    return out, i + 1


def strip_comment(line: str) -> str:
    """the line before a // that is not inside a string literal"""
    inside = False
    i = 0
    while i < len(line):
        c = line[i]
        if inside and c == "\\":
            i += 2
            continue
        if c == '"':
            inside = not inside
        elif not inside and line.startswith("//", i):
            return line[:i]
        i += 1
    return line


def read_layout(text: str, name: str) -> dict[str, list[str]]:
    """a layout of KeyLayouts.swift: each action of its literal with its keys"""
    body = text[text.index(f"static let {name}: [KeyAction: [String]] = ["):]
    body = "\n".join(strip_comment(x) for x in body[:body.index("\n    ]\n")].split("\n"))
    out: dict[str, list[str]] = {}
    for m in re.finditer(r"\.(\w+): (?=\[)", body):
        assert m.group(1) not in out, m.group(1)
        out[m.group(1)] = read_list(body, m.end())[0]
    return out


def main() -> int:
    text = SRC.read_text()
    enum = text[text.index("enum KeyAction"):]
    enum = enum[:enum.index("\n}\n")]
    raw = dict(re.findall(r"(\w+)\s*=\s*\"([^\"]+)\"", enum))
    table = text[text.index("static let table: [KeyDef] = ["):]
    table = table[:table.index("\n    ]\n")]
    layouts = {p: read_layout(LAYOUTS.read_text(), p) for p in ("emacs", "wordstar")}
    rows = []
    for m in re.finditer(r"KeyDef\(\.(\w+), \.(\w+), ", table):
        name, scope = m.groups()
        defaults, i = read_list(table, m.end())
        end = table.find("\n", i) if "\n" in table[i:] else len(table)
        rest = strip_comment(table[i:end])
        own = {}
        for p in ("fps", "vim"):
            f = rest.find(p + ": [")
            own[p] = read_list(rest, f + len(p + ": "))[0] if f >= 0 else defaults
        for p, d in layouts.items():
            own[p] = d.pop(name, defaults)
        flags = [w for w in ("reserved", "hold") if re.search(rf"\b{w}: true", rest)]
        keys = lambda ks: ", ".join(f"`{k}`" for k in ks) or "—"   # noqa: E731
        rows.append((raw[name], scope, keys(defaults), *(keys(own[p]) for p in ("fps", "vim", "emacs", "wordstar")),
                     "押している間" if "hold" in flags else ("予約（まだ動かない）" if "reserved" in flags else "")))
    body = ["# keys.json に書ける操作の名前", "",
            "`Sources/Keys.swift` の `KeyMap.table` と `Sources/KeyLayouts.swift` から `python3 tools/keys-doc.py` で作った一覧です（手で直さないでください）。",
            "keys.json の `bindings` に、この名前ごとにキーの一覧を書きます（README の「キーの設定」）。それぞれの操作が何をするかは、アプリの中で `?` を押すと出る一覧にあります。",
            "", "「効く所」は、そのキーを探す場面です。",
            "", "- global: ページ・左の一覧・右の列（入力欄の外）。下の review・board が先に探されます",
            "- review: 変更のレビューのページにフォーカスがある時",
            "- board: 構成図のページにフォーカスがある時",
            "- canvas: spec の表示・構成図の描く面の、ページ送り",
            "- dialog: 確認の窓（送信・マージ・リンクを開くなど）",
            "- overlay: 重なって出る一覧（`?` のキー一覧、プロジェクト・セッションの一覧、凡例など）",
            "- chat: チャットの欄の入力欄と、その中の読むだけの箱",
            "- waiting: 途中の物がある間（続けて押すキーの次を待っている・話している・よく使う文を選んでいる）",
            "- pointer: クリック・右クリック・ホイールの形（マウスのボタン mouse3〜8 は、ほかの効く所のキーと一緒に書きます）",
            "", "`g g`・`space p` のように空白で区切ったものは、その順に続けて押すキーです。効く所が global・review・board で、「押している間」でない操作にだけ書けます。",
            "", "| 名前 | 効く所 | classic の既定 | fps の既定 | vim の既定 | emacs の既定 | wordstar の既定 | 注 |",
            "|---|---|---|---|---|---|---|---|"]
    # every action once: the names made are the enum's raw values, and each KeyDef( is a row
    assert {r[0] for r in rows} == set(raw.values()), set(raw.values()) ^ {r[0] for r in rows}
    assert len(rows) == table.count("KeyDef(") == len({r[0] for r in rows}), (len(rows), table.count("KeyDef("))
    assert not any(layouts.values()), f"a layout's keys of no action of the table: {layouts}"
    body += [f"| `{r[0]}` | " + " | ".join(r[1:]) + " |" for r in rows]
    out = "\n".join(body) + "\n"
    if "--check" in sys.argv[1:]:
        ok = OUT.exists() and OUT.read_text() == out
        print("KEYS DOC OK" if ok else "KEYS DOC STALE: run python3 tools/keys-doc.py")
        return 0 if ok else 1
    OUT.write_text(out)
    print(f"{OUT.relative_to(HERE)}: {len(rows)} actions")
    return 0


if __name__ == "__main__":
    sys.exit(main())
