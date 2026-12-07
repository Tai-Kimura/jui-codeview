# keys.json に書ける操作の名前

`Sources/Keys.swift` の `KeyMap.table` から `python3 tools/keys-doc.py` で作った一覧です（手で直さないでください）。
keys.json の `bindings` に、この名前ごとにキーの一覧を書きます（README の「キーの設定」）。それぞれの操作が何をするかは、アプリの中で `?` を押すと出る一覧にあります。

「効く所」は、そのキーを探す場面です。

- global: ページ・左の一覧・右の列（入力欄の外）。下の review・board が先に探されます
- review: 変更のレビューのページにフォーカスがある時
- board: 構成図のページにフォーカスがある時
- canvas: spec の表示・構成図の描く面の、ページ送り
- dialog: 確認の窓（送信・マージ・リンクを開くなど）
- overlay: 重なって出る一覧（`?` のキー一覧、プロジェクト・セッションの一覧、凡例など）
- chat: チャットの欄の入力欄と、その中の読むだけの箱
- pointer: クリック・右クリック・ホイールの形（マウスのボタン mouse3〜8 は、ほかの効く所のキーと一緒に書きます）

| 名前 | 効く所 | classic の既定 | fps の既定 | 注 |
|---|---|---|---|---|
| `dialog.cancel` | dialog | `escape` | `escape` |  |
| `dialog.press` | dialog | `return` | `return` |  |
| `dialog.primary` | dialog | `cmd+return` | `cmd+return` |  |
| `dialog.next` | dialog | `right`, `tab` | `right`, `tab` |  |
| `dialog.prev` | dialog | `left`, `shift+tab` | `left`, `shift+tab` |  |
| `dialog.down` | dialog | `down`, `j` | `down`, `j`, `s` |  |
| `dialog.up` | dialog | `up`, `k` | `up`, `k`, `w` |  |
| `dialog.pageDown` | dialog | `space`, `pagedown` | `space`, `pagedown` |  |
| `dialog.pageUp` | dialog | `pageup` | `pageup` |  |
| `dialog.top` | dialog | `home` | `home` |  |
| `dialog.bottom` | dialog | `end` | `end` |  |
| `dialog.copy` | dialog | `y`, `cmd+c` | `y`, `cmd+c` |  |
| `dialog.pickTarget` | dialog | `s` | `p` |  |
| `dialog.toggleCheck` | dialog | `c` | `c` |  |
| `overlay.close` | overlay | `escape`, `q`, `p` | `escape`, `q`, `p` |  |
| `overlay.up` | overlay | `up`, `k` | `w`, `up`, `k`, `ctrl+w` |  |
| `overlay.down` | overlay | `down`, `j` | `s`, `down`, `j`, `ctrl+s` |  |
| `overlay.pick` | overlay | `return` | `return`, `e` |  |
| `overlay.nextProject` | overlay | `}` | `}`, `cmd+shift+d` |  |
| `overlay.prevProject` | overlay | `{` | `{`, `cmd+shift+a` |  |
| `overlay.closeLegend` | overlay | `l` | `l` |  |
| `overlay.slot1` | overlay | — | `1` |  |
| `overlay.slot2` | overlay | — | `2` |  |
| `overlay.slot3` | overlay | — | `3` |  |
| `overlay.slot4` | overlay | — | `4` |  |
| `overlay.slot5` | overlay | — | `5` |  |
| `overlay.slot6` | overlay | — | `6` |  |
| `overlay.slot7` | overlay | — | `7` |  |
| `overlay.slot8` | overlay | — | `8` |  |
| `overlay.slot9` | overlay | — | `9` |  |
| `overlay.slot10` | overlay | — | `0` |  |
| `overlay.assign1` | overlay | — | `opt+1` |  |
| `overlay.assign2` | overlay | — | `opt+2` |  |
| `overlay.assign3` | overlay | — | `opt+3` |  |
| `overlay.assign4` | overlay | — | `opt+4` |  |
| `overlay.assign5` | overlay | — | `opt+5` |  |
| `overlay.assign6` | overlay | — | `opt+6` |  |
| `overlay.assign7` | overlay | — | `opt+7` |  |
| `overlay.assign8` | overlay | — | `opt+8` |  |
| `overlay.assign9` | overlay | — | `opt+9` |  |
| `overlay.assign10` | overlay | — | `opt+0` |  |
| `review.approve` | review | `a` | `opt+a` |  |
| `review.sendBack` | review | `d` | `opt+d` |  |
| `review.hold` | review | `u` | `opt+s` |  |
| `canvas.pageUp` | canvas | `pageup` | `pageup` |  |
| `canvas.pageDown` | canvas | `pagedown` | `pagedown` |  |
| `app.quit` | global | `q`, `cmd+q` | `cmd+q` |  |
| `app.help` | global | `?` | `?` |  |
| `project.switcher` | global | `p`, `cmd+shift+p` | `p`, `cmd+shift+p` |  |
| `project.next` | global | `}` | `cmd+shift+d`, `}` |  |
| `project.prev` | global | `{` | `cmd+shift+a`, `{` |  |
| `app.next` | global | — | `cmd+shift+s` |  |
| `app.prev` | global | — | `cmd+shift+w` |  |
| `mode.tree` | global | `t` | `z`, `Z` |  |
| `mode.screens` | global | `s` | `x`, `X` |  |
| `mode.changes` | global | `c` | `c` |  |
| `focus.next` | global | `tab` | `tab` |  |
| `focus.prev` | global | `shift+tab` | `shift+tab` |  |
| `cursor.up` | global | `up`, `k` | `w`, `up`, `k` |  |
| `cursor.down` | global | `down`, `j` | `s`, `down`, `j` |  |
| `cursor.left` | global | `left` | `a`, `left` |  |
| `cursor.right` | global | `right` | `d`, `right` |  |
| `item.open` | global | `return` | `e`, `E`, `return` |  |
| `item.fold` | global | `space` | `shift+space` |  |
| `attention.next` | global | — | `space` |  |
| `page.top` | global | `home` | `home` |  |
| `page.bottom` | global | `end` | `end` |  |
| `line.start` | global | `0` | `^` |  |
| `line.end` | global | `$` | `$` |  |
| `noise.toggle` | global | `z` | `h` |  |
| `file.quickOpen` | global | `o`, `ctrl+p`, `cmd+p` | `o`, `ctrl+p`, `cmd+p` |  |
| `chain.slot1` | global | `1`, `cmd+1` | `cmd+1` |  |
| `chain.slot2` | global | `2`, `cmd+2` | `cmd+2` |  |
| `chain.slot3` | global | `3`, `cmd+3` | `cmd+3` |  |
| `chain.slot4` | global | `4`, `cmd+4` | `cmd+4` |  |
| `chain.slot5` | global | `5`, `cmd+5` | `cmd+5` |  |
| `chain.slot6` | global | `6`, `cmd+6` | `cmd+6` |  |
| `chain.slot7` | global | `7`, `cmd+7` | `cmd+7` |  |
| `chain.slot8` | global | `8`, `cmd+8` | `cmd+8` |  |
| `chain.slot9` | global | `9`, `cmd+9` | `cmd+9` |  |
| `jump.binding` | global | `b` | `b` |  |
| `jump.test` | global | `T` | `B` |  |
| `history.back` | global | `[`, `cmd+[` | `[`, `cmd+[`, `mouse5` |  |
| `history.forward` | global | `]`, `cmd+]` | `]`, `cmd+]` |  |
| `find.open` | global | `/`, `cmd+f` | `/`, `cmd+f` |  |
| `find.next` | global | `n`, `cmd+g` | `n`, `cmd+g` |  |
| `find.prev` | global | `N`, `cmd+shift+g` | `N`, `cmd+shift+g` |  |
| `find.project` | global | `F`, `cmd+shift+f` | `cmd+shift+f` |  |
| `goto.line` | global | `:`, `cmd+l` | `:`, `cmd+l` |  |
| `change.next` | global | `.` | `.` |  |
| `change.prev` | global | `,` | `,` |  |
| `editor.open` | global | `e`, `cmd+opt+e` | `opt+e`, `cmd+opt+e` |  |
| `location.copy` | global | `y`, `cmd+opt+c` | `y`, `cmd+opt+c` |  |
| `spec.toggleView` | global | `m` | `m` |  |
| `diff.toggleView` | global | `v` | `v` |  |
| `peek.open` | global | `w` | `i` |  |
| `tab.close` | global | `x` | `cmd+w`, `opt+x` |  |
| `tab.closeOrWindow` | global | `cmd+w` | — |  |
| `column.rail` | global | `r` | `r` |  |
| `column.nav` | global | `R` | `R` |  |
| `column.both` | global | `Z` | `opt+r` |  |
| `screen.next` | global | `J`, `shift+down` | `J` |  |
| `screen.prev` | global | `K`, `shift+up` | `K` |  |
| `file.next` | global | — | `S`, `shift+down` |  |
| `file.prev` | global | — | `W`, `shift+up` |  |
| `tab.next` | global | — | `D`, `shift+right`, `ctrl+tab` |  |
| `tab.prev` | global | — | `A`, `shift+left`, `ctrl+shift+tab` |  |
| `tab.reopen` | global | — | `cmd+shift+t` |  |
| `board.toggle` | global | `g` | `g` |  |
| `legend.open` | global | `l` | `l` |  |
| `board.changedOnly` | global | `f` | `F` |  |
| `board.relatedOnly` | global | `i` | `f` |  |
| `tag.next` | global | `>` | `>` |  |
| `tag.prev` | global | `<` | `<` |  |
| `board.scrollStart` | global | `H` | `H` |  |
| `board.scrollEnd` | global | `L` | `L` |  |
| `board.zoomIn` | global | `cmd+plus`, `cmd+=` | `cmd+plus`, `cmd+=` |  |
| `board.zoomOut` | global | `cmd+-` | `cmd+-` |  |
| `board.zoomReset` | global | `cmd+0` | `cmd+0` |  |
| `board.zoomFit` | global | `cmd+opt+0` | `cmd+opt+0` |  |
| `board.map` | global | — | `shift+m` |  |
| `board.deselect` | board | `escape` | `escape` |  |
| `chat.toggle` | global | `C` | `C` |  |
| `chat.send` | chat | `return` | `cmd+return` |  |
| `chat.newline` | chat | `shift+return` | `shift+return` |  |
| `chat.focus` | global | — | — |  |
| `chat.leave` | chat | `escape` | `escape` |  |
| `chat.edit.cut` | chat | `cmd+x` | `cmd+x` |  |
| `chat.edit.copy` | chat | `cmd+c` | `cmd+c` |  |
| `chat.edit.paste` | chat | `cmd+v` | `cmd+v` |  |
| `chat.edit.selectAll` | chat | `cmd+a` | `cmd+a` |  |
| `chat.edit.undo` | chat | `cmd+z` | `cmd+z` |  |
| `chat.edit.redo` | chat | `cmd+shift+z` | `cmd+shift+z` |  |
| `chat.attachImage` | chat | — | — |  |
| `chat.addPlace` | global | — | `shift+y`, `mouse3` |  |
| `chat.sendLeave` | chat | — | `return` |  |
| `chat.sendFromPage` | global | — | `cmd+return` |  |
| `session.slot1` | global | — | `1` |  |
| `session.slot2` | global | — | `2` |  |
| `session.slot3` | global | — | `3` |  |
| `session.slot4` | global | — | `4` |  |
| `session.slot5` | global | — | `5` |  |
| `session.slot6` | global | — | `6` |  |
| `session.slot7` | global | — | `7` |  |
| `session.slot8` | global | — | `8` |  |
| `session.slot9` | global | — | `9` |  |
| `session.slot10` | global | — | `0` |  |
| `session.assign1` | global | — | `opt+1` |  |
| `session.assign2` | global | — | `opt+2` |  |
| `session.assign3` | global | — | `opt+3` |  |
| `session.assign4` | global | — | `opt+4` |  |
| `session.assign5` | global | — | `opt+5` |  |
| `session.assign6` | global | — | `opt+6` |  |
| `session.assign7` | global | — | `opt+7` |  |
| `session.assign8` | global | — | `opt+8` |  |
| `session.assign9` | global | — | `opt+9` |  |
| `session.assign10` | global | — | `opt+0` |  |
| `session.previous` | global | — | `q` |  |
| `session.nextWaiting` | global | — | `shift+q` |  |
| `session.follow` | global | — | `shift+o` |  |
| `feed.toggle` | global | — | — |  |
| `chat.talk` | global | — | `t`, `T`, `mouse4` | 押している間 |
| `session.board` | global | — | `tab` | 押している間 |
| `board.freeLook` | board | — | `opt` | 押している間 |
| `chat.wheel` | global | — | `V` | 押している間 |
| `pointer.jump` | pointer | `cmd+click` | `cmd+click` |  |
| `pointer.zoom` | pointer | `cmd+wheel` | `cmd+wheel` |  |
| `pointer.panel` | pointer | `rightclick` | `rightclick` |  |
