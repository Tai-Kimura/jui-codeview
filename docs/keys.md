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

`g g`・`space p` のように空白で区切ったものは、その順に続けて押すキーです。効く所が global・review・board で、「押している間」でない操作にだけ書けます。

| 名前 | 効く所 | classic の既定 | fps の既定 | vim の既定 | 注 |
|---|---|---|---|---|---|
| `dialog.cancel` | dialog | `escape` | `escape` | `escape` |  |
| `dialog.press` | dialog | `return` | `return` | `return` |  |
| `dialog.primary` | dialog | `cmd+return` | `cmd+return` | `cmd+return` |  |
| `dialog.next` | dialog | `right`, `tab` | `right`, `tab` | `right`, `tab` |  |
| `dialog.prev` | dialog | `left`, `shift+tab` | `left`, `shift+tab` | `left`, `shift+tab` |  |
| `dialog.down` | dialog | `down`, `j` | `down`, `j`, `s` | `down`, `j` |  |
| `dialog.up` | dialog | `up`, `k` | `up`, `k`, `w` | `up`, `k` |  |
| `dialog.pageDown` | dialog | `space`, `pagedown` | `space`, `pagedown` | `space`, `pagedown`, `ctrl+d` |  |
| `dialog.pageUp` | dialog | `pageup` | `pageup` | `pageup`, `ctrl+u` |  |
| `dialog.top` | dialog | `home` | `home` | `home` |  |
| `dialog.bottom` | dialog | `end` | `end` | `end` |  |
| `dialog.copy` | dialog | `y`, `cmd+c` | `y`, `cmd+c` | `y`, `cmd+c` |  |
| `dialog.pickTarget` | dialog | `s` | `p` | `s` |  |
| `dialog.toggleCheck` | dialog | `c` | `c` | `c` |  |
| `overlay.close` | overlay | `escape`, `q`, `p` | `escape`, `q`, `p` | `escape`, `q` |  |
| `overlay.up` | overlay | `up`, `k` | `w`, `up`, `k`, `ctrl+w` | `up`, `k`, `ctrl+p` |  |
| `overlay.down` | overlay | `down`, `j` | `s`, `down`, `j`, `ctrl+s` | `down`, `j`, `ctrl+n` |  |
| `overlay.pick` | overlay | `return` | `return`, `e` | `return` |  |
| `overlay.nextProject` | overlay | `}` | `}`, `cmd+shift+d` | `}` |  |
| `overlay.prevProject` | overlay | `{` | `{`, `cmd+shift+a` | `{` |  |
| `overlay.closeLegend` | overlay | `l` | `l` | `l` |  |
| `overlay.slot1` | overlay | — | `1` | `1` |  |
| `overlay.slot2` | overlay | — | `2` | `2` |  |
| `overlay.slot3` | overlay | — | `3` | `3` |  |
| `overlay.slot4` | overlay | — | `4` | `4` |  |
| `overlay.slot5` | overlay | — | `5` | `5` |  |
| `overlay.slot6` | overlay | — | `6` | `6` |  |
| `overlay.slot7` | overlay | — | `7` | `7` |  |
| `overlay.slot8` | overlay | — | `8` | `8` |  |
| `overlay.slot9` | overlay | — | `9` | `9` |  |
| `overlay.slot10` | overlay | — | `0` | `0` |  |
| `overlay.assign1` | overlay | — | `opt+1` | `opt+1` |  |
| `overlay.assign2` | overlay | — | `opt+2` | `opt+2` |  |
| `overlay.assign3` | overlay | — | `opt+3` | `opt+3` |  |
| `overlay.assign4` | overlay | — | `opt+4` | `opt+4` |  |
| `overlay.assign5` | overlay | — | `opt+5` | `opt+5` |  |
| `overlay.assign6` | overlay | — | `opt+6` | `opt+6` |  |
| `overlay.assign7` | overlay | — | `opt+7` | `opt+7` |  |
| `overlay.assign8` | overlay | — | `opt+8` | `opt+8` |  |
| `overlay.assign9` | overlay | — | `opt+9` | `opt+9` |  |
| `overlay.assign10` | overlay | — | `opt+0` | `opt+0` |  |
| `review.approve` | review | `a` | `opt+a` | `space a` |  |
| `review.sendBack` | review | `d` | `opt+d` | `space d` |  |
| `review.hold` | review | `u` | `opt+s` | `space u` |  |
| `canvas.pageUp` | canvas | `pageup` | `pageup` | `pageup` |  |
| `canvas.pageDown` | canvas | `pagedown` | `pagedown` | `pagedown` |  |
| `app.quit` | global | `q`, `cmd+q` | `cmd+q` | `cmd+q` |  |
| `app.help` | global | `?` | `?` | `?` |  |
| `project.switcher` | global | `p`, `cmd+shift+p` | `p`, `cmd+shift+p` | `space p`, `cmd+shift+p` |  |
| `project.next` | global | `}` | `cmd+shift+d`, `}` | `] p` |  |
| `project.prev` | global | `{` | `cmd+shift+a`, `{` | `[ p` |  |
| `app.next` | global | — | `cmd+shift+s` | `] a` |  |
| `app.prev` | global | — | `cmd+shift+w` | `[ a` |  |
| `mode.tree` | global | `t` | `z`, `Z` | `t` |  |
| `mode.screens` | global | `s` | `x`, `X` | `s` |  |
| `mode.changes` | global | `c` | `c` | `c` |  |
| `focus.next` | global | `tab` | `tab` | `tab`, `ctrl+w w`, `ctrl+w ctrl+w` |  |
| `focus.prev` | global | `shift+tab` | `shift+tab` | `shift+tab`, `ctrl+w W` |  |
| `cursor.up` | global | `up`, `k` | `w`, `up`, `k` | `up`, `k` |  |
| `cursor.down` | global | `down`, `j` | `s`, `down`, `j` | `down`, `j` |  |
| `cursor.left` | global | `left` | `a`, `left` | `h`, `left` |  |
| `cursor.right` | global | `right` | `d`, `right` | `l`, `right` |  |
| `item.open` | global | `return` | `e`, `E`, `return` | `return` |  |
| `item.fold` | global | `space` | `shift+space` | `z a` |  |
| `fold.open` | global | — | — | `z o` |  |
| `fold.close` | global | — | — | `z c` |  |
| `attention.next` | global | — | `space` | `] d` |  |
| `page.top` | global | `home` | `home` | `g g`, `home` |  |
| `page.bottom` | global | `end` | `end` | `G`, `end` |  |
| `page.halfDown` | global | — | — | `ctrl+d` |  |
| `page.halfUp` | global | — | — | `ctrl+u` |  |
| `line.start` | global | `0` | `^` | `0`, `^` |  |
| `line.end` | global | `$` | `$` | `$` |  |
| `noise.toggle` | global | `z` | `h` | `z i` |  |
| `file.quickOpen` | global | `o`, `ctrl+p`, `cmd+p` | `o`, `ctrl+p`, `cmd+p` | `o`, `ctrl+p`, `cmd+p` |  |
| `chain.slot1` | global | `1`, `cmd+1` | `cmd+1` | `cmd+1` |  |
| `chain.slot2` | global | `2`, `cmd+2` | `cmd+2` | `cmd+2` |  |
| `chain.slot3` | global | `3`, `cmd+3` | `cmd+3` | `cmd+3` |  |
| `chain.slot4` | global | `4`, `cmd+4` | `cmd+4` | `cmd+4` |  |
| `chain.slot5` | global | `5`, `cmd+5` | `cmd+5` | `cmd+5` |  |
| `chain.slot6` | global | `6`, `cmd+6` | `cmd+6` | `cmd+6` |  |
| `chain.slot7` | global | `7`, `cmd+7` | `cmd+7` | `cmd+7` |  |
| `chain.slot8` | global | `8`, `cmd+8` | `cmd+8` | `cmd+8` |  |
| `chain.slot9` | global | `9`, `cmd+9` | `cmd+9` | `cmd+9` |  |
| `jump.binding` | global | `b` | `b` | `b`, `g d` |  |
| `jump.test` | global | `T` | `B` | `T` |  |
| `history.back` | global | `[`, `cmd+[` | `[`, `cmd+[`, `mouse5` | `ctrl+o`, `cmd+[`, `mouse5` |  |
| `history.forward` | global | `]`, `cmd+]` | `]`, `cmd+]` | `ctrl+i`, `cmd+]` |  |
| `find.open` | global | `/`, `cmd+f` | `/`, `cmd+f` | `/`, `cmd+f` |  |
| `find.next` | global | `n`, `cmd+g` | `n`, `cmd+g` | `n`, `cmd+g` |  |
| `find.prev` | global | `N`, `cmd+shift+g` | `N`, `cmd+shift+g` | `N`, `cmd+shift+g` |  |
| `find.project` | global | `F`, `cmd+shift+f` | `cmd+shift+f` | `F`, `cmd+shift+f` |  |
| `goto.line` | global | `:`, `cmd+l` | `:`, `cmd+l` | `:`, `cmd+l` |  |
| `change.next` | global | `.` | `.` | `] c`, `.` |  |
| `change.prev` | global | `,` | `,` | `[ c`, `,` |  |
| `editor.open` | global | `e`, `cmd+opt+e` | `opt+e`, `cmd+opt+e` | `e`, `cmd+opt+e` |  |
| `location.copy` | global | `y`, `cmd+opt+c` | `y`, `cmd+opt+c` | `y`, `cmd+opt+c` |  |
| `spec.toggleView` | global | `m` | `m` | `m` |  |
| `diff.toggleView` | global | `v` | `v` | `v` |  |
| `peek.open` | global | `w` | `i` | `w` |  |
| `tab.close` | global | `x` | `cmd+w`, `opt+x` | `x` |  |
| `tab.closeOrWindow` | global | `cmd+w` | — | `cmd+w` |  |
| `column.rail` | global | `r` | `r` | `r` |  |
| `column.nav` | global | `R` | `R` | `R` |  |
| `column.both` | global | `Z` | `opt+r` | `Z` |  |
| `screen.next` | global | `J`, `shift+down` | `J` | `J`, `shift+down` |  |
| `screen.prev` | global | `K`, `shift+up` | `K` | `K`, `shift+up` |  |
| `file.next` | global | — | `S`, `shift+down` | `] f` |  |
| `file.prev` | global | — | `W`, `shift+up` | `[ f` |  |
| `tab.next` | global | — | `D`, `shift+right`, `ctrl+tab` | `g t`, `ctrl+tab` |  |
| `tab.prev` | global | — | `A`, `shift+left`, `ctrl+shift+tab` | `g T`, `ctrl+shift+tab` |  |
| `tab.reopen` | global | — | `cmd+shift+t` | `cmd+shift+t` |  |
| `board.toggle` | global | `g` | `g` | `space b` |  |
| `legend.open` | global | `l` | `l` | `space l` |  |
| `board.changedOnly` | global | `f` | `F` | `f` |  |
| `board.relatedOnly` | global | `i` | `f` | `i` |  |
| `tag.next` | global | `>` | `>` | `>` |  |
| `tag.prev` | global | `<` | `<` | `<` |  |
| `board.scrollStart` | global | `H` | `H` | `H` |  |
| `board.scrollEnd` | global | `L` | `L` | `L` |  |
| `board.zoomIn` | global | `cmd+plus`, `cmd+=` | `cmd+plus`, `cmd+=` | `cmd+plus`, `cmd+=` |  |
| `board.zoomOut` | global | `cmd+-` | `cmd+-` | `cmd+-` |  |
| `board.zoomReset` | global | `cmd+0` | `cmd+0` | `cmd+0` |  |
| `board.zoomFit` | global | `cmd+opt+0` | `cmd+opt+0` | `cmd+opt+0` |  |
| `board.map` | global | — | `shift+m` | `space m` |  |
| `board.deselect` | board | `escape` | `escape` | `escape` |  |
| `chat.toggle` | global | `C` | `C` | `C` |  |
| `chat.send` | chat | `return` | `cmd+return` | `return` |  |
| `chat.newline` | chat | `shift+return` | `shift+return` | `shift+return` |  |
| `chat.focus` | global | — | — | `space c` |  |
| `chat.leave` | chat | `escape` | `escape` | `escape` |  |
| `chat.edit.cut` | chat | `cmd+x` | `cmd+x` | `cmd+x` |  |
| `chat.edit.copy` | chat | `cmd+c` | `cmd+c` | `cmd+c` |  |
| `chat.edit.paste` | chat | `cmd+v` | `cmd+v` | `cmd+v` |  |
| `chat.edit.selectAll` | chat | `cmd+a` | `cmd+a` | `cmd+a` |  |
| `chat.edit.undo` | chat | `cmd+z` | `cmd+z` | `cmd+z` |  |
| `chat.edit.redo` | chat | `cmd+shift+z` | `cmd+shift+z` | `cmd+shift+z` |  |
| `chat.attachImage` | chat | — | — | — |  |
| `chat.addPlace` | global | — | `shift+y`, `mouse3` | `shift+y`, `mouse3` |  |
| `chat.sendLeave` | chat | — | `return` | — |  |
| `chat.sendFromPage` | global | — | `cmd+return` | `cmd+return` |  |
| `session.slot1` | global | — | `1` | `space 1` |  |
| `session.slot2` | global | — | `2` | `space 2` |  |
| `session.slot3` | global | — | `3` | `space 3` |  |
| `session.slot4` | global | — | `4` | `space 4` |  |
| `session.slot5` | global | — | `5` | `space 5` |  |
| `session.slot6` | global | — | `6` | `space 6` |  |
| `session.slot7` | global | — | `7` | `space 7` |  |
| `session.slot8` | global | — | `8` | `space 8` |  |
| `session.slot9` | global | — | `9` | `space 9` |  |
| `session.slot10` | global | — | `0` | `space 0` |  |
| `session.assign1` | global | — | `opt+1` | `opt+1` |  |
| `session.assign2` | global | — | `opt+2` | `opt+2` |  |
| `session.assign3` | global | — | `opt+3` | `opt+3` |  |
| `session.assign4` | global | — | `opt+4` | `opt+4` |  |
| `session.assign5` | global | — | `opt+5` | `opt+5` |  |
| `session.assign6` | global | — | `opt+6` | `opt+6` |  |
| `session.assign7` | global | — | `opt+7` | `opt+7` |  |
| `session.assign8` | global | — | `opt+8` | `opt+8` |  |
| `session.assign9` | global | — | `opt+9` | `opt+9` |  |
| `session.assign10` | global | — | `opt+0` | `opt+0` |  |
| `session.previous` | global | — | `q` | `space tab` |  |
| `session.nextWaiting` | global | — | `shift+q` | `space w` |  |
| `session.list` | global | — | — | `space s` |  |
| `session.follow` | global | — | `shift+o` | `space f` |  |
| `feed.toggle` | global | — | — | — |  |
| `chat.talk` | global | — | `t`, `T`, `mouse4` | `M`, `mouse4` | 押している間 |
| `session.board` | global | — | `tab` | `tab` | 押している間 |
| `board.freeLook` | board | — | `opt` | `opt` | 押している間 |
| `chat.wheel` | global | — | `V` | `V` | 押している間 |
| `pointer.jump` | pointer | `cmd+click` | `cmd+click` | `cmd+click` |  |
| `pointer.zoom` | pointer | `cmd+wheel` | `cmd+wheel` | `cmd+wheel` |  |
| `pointer.panel` | pointer | `rightclick` | `rightclick` | `rightclick` |  |
