import AppKit
import UniformTypeIdentifiers

// The chat panel (design 12): the screen words, what is selected and the text sent. The panel itself is in
// ChatPanel.swift, its scenario steps in ChatScenario.swift.

// MARK: - words

/// The chat's screen words (12 1.5). Chat words, never "指示".
enum ChatText {
    static let title = "チャット"
    static let close = "閉じる"                     // the band's button; the panel's: KeyHints.chatClose (12 1.4)
    static let convo = "やりとり"
    static func convo(_ name: String) -> String { "やりとり（\(name)）" }
    /// 12 0.5: when chat.send has no key (KeyHints.chatEmpty: with its key, 12 1.5)
    static let empty = "まだ何も送っていない。右の欄に書いて「送る」を押す。よく使う文は押すとすぐ送る。"
    static func mine(_ name: String) -> String { "あなた → \(name)" }
    static let cannedPrefix = "よく使う文: "
    static let spokenPrefix = "話した文: "          // I7
    static func attached(_ s: String) -> String { "添えた情報: \(s)" }
    static func replyHead(_ name: String) -> String { "\(name) の返事" }
    // 12 4.9 (J1): a link in a reply
    static let linkAsk = "このリンクを開きますか？"
    static let linkDiffers = "表示の文と行き先が違います"
    static let linkTo = "行き先"
    static let linkOpen = "開く"
    static let linkCancel = "やめる"
    static let linkNoAsk = "次回から確かめずに開く"
    static let menuOpenLink = "リンクを開く"
    static let menuCopyLink = "リンクをコピー"
    static let menuCopy = "コピー"
    static let menuAskFirst = "リンクを開く前に確かめる"
    /// 12 4.8 (J1): an image in a reply, never loaded
    static func mdImage(_ alt: String) -> String { alt.isEmpty ? "[画像]" : "[画像: \(alt)]" }
    static let replying = "（書いている途中）"
    static let replyCut = "（長いので 4,000 文字で切った。続きは viz のページで見る）"
    static let replyTail = "（記録が一度に 4 MB を超えて増えたので、前の部分は読まずに飛ばした。飛ばした部分は viz のページで見る）"
    static let replyNext = "（この後に別の指示が届いたので、ここまでを返事として出す）"
    static let replyNone = "（返事の文は無かった）"
    static func waiting(_ question: Bool) -> String { "相手は\(question ? "回答待ち" : "許可待ち")。答えは viz のページで" }
    static let targetLabel = "送り先"
    static let targetNone = "（送り先を選ぶ）"
    static let groupA = "このプロジェクト"
    static let afterCopy = "（コピーの後に始まった）"
    static let newSession = "＋ 新しいセッション…"
    static func newSession(_ why: String) -> String { "＋ 新しいセッション…（\(why)）" }
    static let nsHome = "このプロジェクトのフォルダはホームか、それより上のフォルダなので、新しいセッションのコマンドは出さない"
    static let nsHomeItem = "ホームか、それより上のフォルダでは出さない"      // the list's item (the band says nsHome)
    static let nsUnsure = "フォルダを確かめられない"
    static let nsUnknown = "viz がこのフォルダを知らない"
    static let noAttach = "添える場所なし"
    static let showMessage = "送る内容を見る"
    static let hideMessage = "送る内容を隠す"
    static let messageHead = "送る内容（viz が 1 行目を足して届ける）"
    static let placeholder = "ここに書く"            // KeyHints.chatHint adds the keys (12 1.5)
    static let send = "送る"
    static let busyNote = "⚠ 相手は作業中。届くのは今の作業の後"
    static func waitNote(_ question: Bool) -> String { "⚠ 相手は\(question ? "回答待ち" : "許可待ち")。先に viz のページで答える" }
    static func hiddenNote(_ n: Int) -> String { "表示できない名前が \(n) か所ある（ファイルと行で指している）" }
    static let secretNote = "秘密らしい名前のファイルなので、ファイルの行を添えない"
    static let outsideNote = "リポジトリの外のファイルなので、ファイルの行を添えない"
    static let badNameNote = "ファイルのパスに使えない文字があるので、ファイルの行を添えない"
    static let changedNote = "選んでいる場所が変わったので、添える情報を新しくした。確かめてからもう一度送る"
    /// 12 2.1 (decision 7, (3)): no checkout holds the change's after tree, so the open checkout is attached
    static let openCheckoutNote = "変更の後のファイルがあるチェックアウトが無いので、開いているチェックアウトの場所を添えた（行の番号が合わないことがある）"
    /// 12 2.1: the repository's folder does not pass safeAbsPath (drop=badroot)
    static let badRootNote = "リポジトリのフォルダのパスに使えない文字があるので、場所を添えない"
    /// 12 2.1, 1: the tab shown was made for another project (its document's projectId)
    static let otherTabNote = "別のプロジェクトのタブなので、ファイルの場所を添えない"
    /// 12 2.1: a change's checkout holds its own repository only (a file of the top repository or of another submodule)
    static let changeOutsideNote = "変更のリポジトリの外のファイルなので、ファイルの行を添えない"
    static let hiddenName = "（表示できない名前）"
    static func cannedHead(_ x: String?) -> String {
        x.map { "よく使う文（\($0) を選択中）· 押すとすぐ送る" } ?? "よく使う文（選択なし）· 押すとすぐ送る"
    }
    /// The first line viz adds (12 0.2), shown at the top of the message box
    static func vizHead(_ id: String) -> String { "Prompt from the user, sent from CodeView's chat by the user's action (id: \(id))." }

    /// A target's reason it cannot take a prompt (12 1.5, the target line)
    static func reason(_ code: String) -> String {
        switch code {
        case "session-ended": return "終了している"
        case "no-relay": return "viz から受け取る設定になっていない"
        case "old-plugin": return "jui-viz のプラグインが古く、受け取れない"
        case "launch": return "チャンネルを指定して起動していないので、届かない"
        case "daemon-offline": return "viz とつながっていない"
        default: return code
        }
    }

    /// Why a send is refused (12 1.5, the bottom line; the order is 4.1's)
    static func refusal(_ code: String, chars: Int = 0, cap: Int = 0, bytes: Int = 0, target: String = "") -> String {
        switch code {
        case "empty": return "本文が空なので送れない"
        case "control": return "使えない文字がある（制御文字）"
        case "tag": return "使えない文字列がある（<channel）"
        case "too-long": return "長すぎて送れない（\(grouped(chars)) 文字。上限 \(grouped(cap)) 文字）"
        case "too-large": return "送る文が大きすぎる（\(grouped(bytes)) バイト。上限 128,000 バイト）"
        case "context-changed": return changedNote
        case "no-actions": return "--no-actions で起動したので、送らない"
        case "no-viz": return "--no-viz で起動したので、送らない"
        case "outside-sandbox": return "シナリオの実行中で、偽の受け口を指していないので、送らない"
        case "no-target": return "送り先を選んでいない"
        case "cannot": return cannot(target)
        case "posting": return "送っている途中。結果が出てから送る"
        case "band": return "新しいセッションのコマンドを出している間は送らない。コマンドを閉じるか、チャットの欄を高くしてから送る"
        case "same-pending": return "同じ文を送ったが、届いたかどうかまだ分からない。結果が出てから送り直す"
        default: return code
        }
    }

    // J2: the images added to the input
    static let imageButton = "画像"
    static let imageRemove = "外す"                 // the × of an image's tile (its tooltip and VoiceOver's title)
    static let pastedImage = "貼り付けた画像"        // an image pasted as data has no name of its own
    static let imagesMany = "画像は 1 回に 10 枚までです"
    static let imageLarge = "20 MB を超える画像は添えられません"
    static func imageUnreadable(_ name: String) -> String { "画像として読めません（\(name)）" }
    static let imagesOldViz = "この viz では画像を送れません。jsonui-cli を新しくしてください"
    static let imagesPosting = "送っている間は画像を足せません"      // J2b 1
    static let imagesMissing = "viz が画像を持っていない。もう一度送る"      // J2c: 404 no such attachment (J2e: plain, as the state lines)
    /// "画像 2 枚: a.png（1.3 MB）、貼り付けた画像（200 KB）" (one's own bubble, the message box, the row's short form)
    static func images(_ list: [ChatImage]) -> String {
        "画像 \(list.count) 枚: " + list.map { "\($0.shown)（\(chatSizeText($0.size))）" }.joined(separator: "、")
    }

    static let ended = "送り先のセッションが終了している。送り先を選び直す"
    static let unknown = "届いたかどうか分からない。相手の記録で確かめています…"
    static func cannot(_ code: String) -> String { "この送り先には送れない（\(reason(code))）。送り先を選び直す" }
    static let backToInput = "文は入力欄に戻した"

    // 12 3.3: the new session's band
    static let nsAsking = "コマンドを viz に作ってもらっています…"
    static func nsHead(_ project: String) -> String { "新しいセッションを始めるコマンド（\(project)）" }
    static let nsHelp = "端末に貼って実行すると、このプロジェクトのフォルダで新しいセッションが始まる。CodeView も viz も、何も起動しない。"
    static let copy = "コピー"
    static let copied = "コピーしました"
    static let nsNoProject = "viz がこのプロジェクトを知らない（404）。viz のページで確かめる"
    static func nsWhy(_ why: String) -> String { "viz がコマンドを作れなかった（\(why)）" }
    static let nsOldViz = "この viz はコマンドを作れない。viz を更新する"
    static func nsFailed(_ n: Int, _ line: String) -> String { "viz がコマンドを作れなかった（\(n): \(line)）" }
    static let nsBadCommand = "viz から届いたコマンドに使えない文字が入っているので、出さない"
    static let nsOtherRoot = "viz が返したフォルダがこのプロジェクトのフォルダと違うので、コマンドは出さない"
    /// 4.3's words, but the new session is picked again (not sent)
    static func nsUnreachable(_ port: Int) -> String { "viz につながらない（ポート \(port)）。viz を起動してから、もう一度選ぶ" }
    static let nsMissing = "viz が動いていない（server.json を読めない）。viz を起動してから、もう一度選ぶ"

    /// 12 4.4: the line under one's own bubble (nil: none, or 4.3's words)
    static func stateLine(_ state: String, after: Int = 0) -> String? {
        switch state {
        case "posting": return "送っています…"
        case "sent": return "送りました。届いたかを確かめています…"
        case "arrived": return "届きました。返事を待っています…"
        case "replying": return "返事を書いています…"
        case "missing": return "\(after) 秒たっても相手の記録に現れない。届いていないかもしれない。viz のページで確かめる"
        case "unconfirmed": return "届いたかを確かめられなかった（相手の記録を読めない）。viz のページで確かめる"
        case "codex": return "この相手（Codex）の返事は、ここでは読めない。viz のページで見る"
        case "ended": return "相手のセッションが終了した"
        case "give-up": return "30 分たっても返事が終わらないので、読むのをやめた。続きは viz のページで見る"
        case "stopped": return "読むのをやめた。続きは viz のページで見る"
        default: return nil
        }
    }

    /// 12 2.3: the sentence every canned line is sent with (the requester: only questions that leave the files as they are)
    static let cannedTail = "ファイルは変えずに、答えだけ返して。"
    static func cannedBody(_ line: String) -> String { line + "。" + cannedTail }

    /// 12 2.3: the canned lines by what is selected (this wording; nothing that asks to change, remove or land files)
    static func canned(_ k: ChatCannedKind) -> [String] {
        switch k {
        case .method: return ["この部品の分岐を説明して", "spec と実装のずれを探して", "足りないテストのケースを挙げて",
                              "テストが効いていない分岐があれば、その理由を調べて", "この部品の変更に問題がないか確かめて"]
        case .useCase, .helper, .repository, .appWide:
            return ["この部品の役割を説明して", "この部品を呼んでいる所を挙げて", "単体テストの足りない所を挙げて", "この部品の変更に問題がないか確かめて"]
        case .api: return ["この API のレスポンスごとの扱いを確かめて", "モックのレスポンスが spec と合っているか確かめて", "エラーのときの画面の動きを説明して"]
        case .screen: return ["この画面の流れを説明して", "画面テストの足りないケースを挙げて", "spec の分岐の抜けを探して"]
        case .boardNone: return ["この画面の構成を説明して", "未計測の分岐をまとめて", "対処が必要な所を優先順に並べて"]
        case .specItem: return ["この項目が何を決めているか説明して", "この項目と実装が合っているか確かめて", "この項目のテストが足りているか確かめて"]
        case .code: return ["この範囲のコードが何をしているか説明して", "この範囲にバグがないか確かめて。見つけたら直し方を提案して",
                            "この範囲を変えたら、どこに影響するか調べて"]
        case .none: return ["いまの作業の進み具合を教えて", "このリポジトリの未コミットの変更を説明して", "次にやることを提案して"]
        }
    }
}

// MARK: - what is selected (12 2.1, 2.2)

enum ChatCannedKind: String, CaseIterable { case method, useCase, helper, repository, appWide, api, screen, boardNone, specItem, code, none }

/// One file line of the attached place: a == 0 for no line range
struct ChatFile: Equatable { var rel: String; var a = 0; var b = 0; var platform: String? = nil }

struct ChatContext: Equatable {
    var kind = "none"                 // the CHAT ctx line's word: code, part, specItem, boardNone, none
    var root: String?                 // nil: nothing is attached
    var files: [ChatFile] = []
    var partName: String?
    var partKind: String?             // VText.kindWords
    var screen: String?
    var itemTitle: String?
    var itemKind: String?
    var hidden = 0
    var drop = "-"                    // the last file line left out: secret, outside, badname; badroot: nothing attached
    var notices: [String] = []
    var canned = ChatCannedKind.none
    var subject: String?              // the canned column's {x}: the part, the file and its lines, or the spec item
    var followChip: String?           // 03 15.7 (I13) 4: the chip's words while following (no place attached)

    /// The attached block (2.2); "" when nothing is attached
    var block: String {
        guard let root else { return "" }
        var l = ["CodeView で選んでいる場所:", "- リポジトリ: \(root)"]
        let multi = Set(files.compactMap { $0.platform }).count >= 2
        for f in files {
            var s = "- ファイル: \(f.rel)"
            if f.a > 0 { s += f.b > f.a ? " の \(f.a)〜\(f.b) 行目" : " の \(f.a) 行目" }
            if multi, let p = f.platform { s += "（\(vPlatformName(p))）" }
            l.append(s)
        }
        if let n = partName { l.append("- 部品: \(n)（\(partKind ?? "")）") }
        if let s = screen { l.append("- 画面: \(s)") }
        if let t = itemTitle { l.append("- spec の項目: \(t)（\(itemKind ?? "")）") }
        return l.joined(separator: "\n")
    }

    /// The chip's words (1.3), e.g. "onSubmit · RegisterViewModel.ts 26〜53 行"
    var summary: String {
        if let f = followChip { return f }
        guard let root else { return ChatText.noAttach }
        var parts: [String] = []
        if let n = partName { parts.append(n) } else if let t = itemTitle { parts.append(t) }
        if let f = files.first { parts.append(chatFileWords(f)) }
        if parts.isEmpty { parts.append((root as NSString).lastPathComponent) }
        return parts.joined(separator: " · ")
    }
}

/// "RegisterViewModel.ts 26〜53 行", "RegisterViewModel.ts 5 行" or the file's name alone
func chatFileWords(_ f: ChatFile) -> String {
    let name = (f.rel as NSString).lastPathComponent
    if f.a == 0 { return name }
    return f.b > f.a ? "\(name) \(f.a)〜\(f.b) 行" : "\(name) \(f.a) 行"
}

/// 12 2.4: the shown context and the one made at the send attach the same
func chatSameContext(shown: ChatContext, now: ChatContext) -> Bool { shown.block == now.block }

/// 12 2.4: CR and CRLF to LF, trailing lines of only blanks dropped; nothing else changes
func chatNormalize(_ s: String) -> String {
    var lines = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
    while let l = lines.last, l.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
    return lines.joined(separator: "\n")
}

/// 12 2.2: the text sent (viz adds its first line). J2: with images and a body of blanks only, the place alone (no
/// blank line before it), or "" when nothing is attached
func chatMessage(_ body: String, _ x: ChatContext, images: Bool = false) -> String {
    let b = chatNormalize(body), k = x.block
    if images && b.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return k }
    return k.isEmpty ? b : b + "\n\n" + k
}

private let chatControlRE = try! NSRegularExpression(pattern: "[\\x{00}-\\x{08}\\x{0b}-\\x{1f}\\x{7f}-\\x{9f}]")
private let chatTagRE = try! NSRegularExpression(pattern: "</?channel\\b", options: [.caseInsensitive])
private func chatHas(_ re: NSRegularExpression, _ s: String) -> Bool {
    re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
}

/// 12 2.4: the text's checks in 4.1's order (empty, control, tag, too-long, too-large); nil when the text may go.
/// sessionId nil: the target is not chosen yet, a UUID's length is counted. J2: with images, an empty body may go, and
/// the body is counted with as many ids as there are images
func chatTextRefusal(body: String, ctx: ChatContext, id: String, sessionId: String?, images: Int = 0) -> (code: String, chars: Int, cap: Int, bytes: Int)? {
    let b = chatNormalize(body)
    if images == 0 && b.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return ("empty", 0, 0, 0) }
    let text = chatMessage(body, ctx, images: images > 0)
    if chatHas(chatControlRE, text) { return ("control", 0, 0, 0) }
    if chatHas(chatTagRE, text) { return ("tag", 0, 0, 0) }
    if let t = chatTooLong(body: body, ctx: ctx) { return ("too-long", t.chars, t.cap, 0) }
    let ids = Array(repeating: String(repeating: "0", count: 16), count: images)
    let bytes = vSendBody(id: id, sessionId: sessionId ?? String(repeating: "0", count: 36), text: text, source: VRoute.chat.source, attachments: ids)?.count ?? Int.max
    if bytes > VAct.maxBody { return ("too-large", 0, 0, bytes) }
    return nil
}

/// 12 2.4: over the cap: the text sent (body and block) has more than VAct.maxChars scalars; chars is the body's
/// count, cap the body's share (the block's taken off). Also chat.addPlace's own check (12 12.3), which must not be
/// passed by an input that a tag or a control character refuses first
func chatTooLong(body: String, ctx: ChatContext) -> (chars: Int, cap: Int)? {
    guard chatMessage(body, ctx).unicodeScalars.count > VAct.maxChars else { return nil }
    let k = ctx.block
    let cap = k.isEmpty ? VAct.maxChars : VAct.maxChars - k.unicodeScalars.count - 2
    return (chatNormalize(body).unicodeScalars.count, cap)
}

/// 12 2.1 (decision 7): the checkout attached for a change: (1) vEditDir's, (2) the change's own checkout when its HEAD
/// is the change's tip; nil: (3) the open checkout with the notice
func chatChangeRoot(_ ch: VChange, top: String) -> String? {
    if let d = vEditDir(ch, top: top) { return d }
    if let co = ch.checkout, co.head == ch.tip { return co.path }
    return nil
}

/// 12 2.1: the real path of abs, or of its nearest existing ancestor with the rest put back (a file not there yet)
func chatRealPath(_ abs: String) -> String? {
    var head = abs, rest: [String] = []
    while true {
        if let r = realPath(head) { return ([r] + rest.reversed()).joined(separator: "/") }
        let parent = (head as NSString).deletingLastPathComponent
        guard parent != head, !parent.isEmpty else { return nil }
        rest.append((head as NSString).lastPathComponent)
        head = parent
    }
}

/// 12 2.1: spec items that get a "- spec の項目:" line
let chatItemKinds: Set<String> = ["method", "var", "event", "state", "usecase", "repo", "screen", "component", "prop", "slot", "target", "case", "API"]

func chatCannedKind(_ k: VPart.Kind) -> ChatCannedKind {
    switch k {
    case .method: return .method
    case .useCase: return .useCase
    case .helper: return .helper
    case .repository: return .repository
    case .appWide: return .appWide
    case .api: return .api
    case .screen: return .screen
    }
}

/// 12 2.1: a part's or an item's name as the checks let it through ("POST /members" as a verb and a path)
func chatNameOK(_ s: String) -> Bool {
    if safeKey(s) { return true }
    let w = s.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
    return w.count == 2 && safeVerb(w[0]) && safeApiPath(w[1])
}

/// 12 12 (I9b): what a mouse's button bound to chat.addPlace points at, in place of the page's selection: a part or an
/// item of a board or a part's page (as the selection's kinds), an item of a spec or an OpenAPI page, file lines of a
/// file or a diff page, a file's row of the left list
enum ChatPoint { case sel(MainController.VSelKind), item(Int), lines(Int, Int), file(String) }

/// 12 2.1 (I9b): the place gathered, before the checks: the context so far, its file lines, the root they are under, the
/// change's repository when the root is a change's checkout ("" the top one), whether the open checkout stands for a
/// change's after tree (3), whether the tab is another project's (1)
struct ChatGathered {
    var x = ChatContext()
    var files: [ChatFile] = []
    var root: String
    var changeRepo: String?
    var openNote = false
    var otherTab = false
}

extension MainController {
    /// 12 2.1: what the person is looking at. Main thread; real paths and stat only (no git, no file content). I9b: pt,
    /// what a mouse's button points at, in place of the page's selection (the same checks). forPlace: chat.addPlace's
    /// (I9: the place, while following too); else the place attached at the send, none while following (03 15.7 (I13)
    /// 4: the repository's line only, as 6)
    func chatContext(_ pt: ChatPoint? = nil, forPlace: Bool = false) -> ChatContext {
        guard let g = chatGather(pt, forPlace: forPlace) else { return ChatContext() }
        return chatChecked(g)
    }

    /// 12 2.1 (I9b): the place gathered from the page, before the checks: its selection, or what pt points at
    func chatGather(_ pt: ChatPoint?, forPlace: Bool = false) -> ChatGathered? {
        guard let p = current else { return nil }
        let followOn = following != nil && !forPlace
        var g = ChatGathered(root: p.top)
        func change(_ ch: VChange?) {
            guard let ch else { g.openNote = true; return }
            if let dir = chatChangeRoot(ch, top: p.top) { g.root = dir; g.changeRepo = ch.repo } else { g.openNote = true }
        }
        // 1: a tab made for another project (it stays open after the project is changed): nothing of it is attached
        g.otherTab = code.current.flatMap { $0.projectId }.map { $0 != p.id } ?? false
        func part(_ vp: VPart) {
            g.x.kind = "part"
            g.x.partName = vp.name
            g.x.partKind = VText.kindWords[vKindKey(vp.kind)] ?? ""
            g.x.canned = chatCannedKind(vp.kind)
            g.x.subject = vp.name
        }
        if g.otherTab {
            // 1: the repository's line only (as 6), with its notice
        } else if followOn {
            // I13 4: following: as 6, the repository's line only (the page changes by itself)
            g.x.followChip = KeyHints.followChip
        } else if case .file(let rel)? = pt {
            // I9b: a file's row of the left list: its path, checked under the project's top. When the block a send
            // attaches is under another root (a change's checkout), refused with outside's notice, so the path added
            // and the block's repository line agree
            if chatGather(nil)?.root != p.top {
                g.x.drop = "outside"; g.x.notices.append(ChatText.outsideNote)
            } else {
                let f = ChatFile(rel: rel)
                g.files.append(f); g.x.kind = "code"; g.x.canned = .code; g.x.subject = chatFileWords(f)
            }
        } else if let (d, _, vp) = vPage {
            // 2: a board or a part's page (with a change's tags: that change's checkout, as 4)
            g.x.screen = d.vScreen
            if let ch = d.vChange as? VChange { change(ch) }
            let sel: VSelKind
            if case .sel(let k)? = pt { sel = k } else { sel = verifySelection() }
            switch sel {
            case .part(let q), .caller(let q), .head(let q):
                part(q)
                for pl in vPlatforms { if let i = q.impl[pl] { g.files.append(ChatFile(rel: i.rel, a: i.startLine, b: i.endLine, platform: pl)) } }
                if g.files.isEmpty, let l = q.places.first { g.files.append(ChatFile(rel: l.rel, a: l.line, b: l.line)) }
            case .row(let q, let r):
                part(q)
                g.files.append(r.specLine > 0 ? ChatFile(rel: r.specRel, a: r.specLine, b: r.specLine) : ChatFile(rel: r.specRel))
            case .code(let rel, let line):
                if let q = vp.partOf(d) { part(q) }
                g.x.kind = "code"; g.x.canned = .code
                let f = line > 0 ? ChatFile(rel: rel, a: line, b: line) : ChatFile(rel: rel)
                g.files.append(f); g.x.subject = chatFileWords(f)
            case .group, .fold, .none:
                g.x.kind = "boardNone"; g.x.canned = .boardNone
                g.files.append(ChatFile(rel: d.rel))
            }
        } else if let d = code.current, case .review = d.view {
            // 4: a change's review
            if let r = reviewOn { change(r.change) }
            if let loc = reviewLocation() {
                let f = loc.line > 0 ? ChatFile(rel: loc.rel, a: loc.line, b: loc.line) : ChatFile(rel: loc.rel)
                g.files.append(f); g.x.kind = "code"; g.x.canned = .code; g.x.subject = chatFileWords(f)
            }
        } else if let d = code.current, let v = d.visual {
            // 3: a spec or an OpenAPI page: the selected item (I9b: the one pointed at)
            let at: Int?
            if case .item(let i)? = pt { at = i } else { at = v.sel }
            if let s = at, v.items.indices.contains(s) {
                let it = v.items[s]
                g.x.kind = "specItem"; g.x.canned = .specItem
                let f = it.line > 0 ? ChatFile(rel: d.rel, a: it.line, b: it.line) : ChatFile(rel: d.rel)
                g.files.append(f)
                if chatItemKinds.contains(it.kind) { g.x.itemTitle = it.title; g.x.itemKind = it.kind; g.x.subject = it.title }
                else { g.x.subject = chatFileWords(f) }
            } else {
                g.files.append(ChatFile(rel: d.rel))
            }
        } else if let d = code.current, !d.rel.isEmpty, !d.noPath, !d.text.isEmpty || !d.fileLine.isEmpty {
            // 5: a file or a diff (an untracked file's tab too); a heading's document (the first tab at launch) is 6
            if let id = d.changeId { change(p.changes.first { $0.id == id }) }     // the change looked up at the send, not the tab's
            let (a, b): (Int, Int)
            if case .lines(let x0, let x1)? = pt { (a, b) = (x0, x1) } else { (a, b) = chatSelectedLines(d) }   // I9b: the lines pointed at
            let f = ChatFile(rel: d.rel, a: a, b: b)
            g.files.append(f)
            g.x.kind = "code"; g.x.canned = .code; g.x.subject = chatFileWords(f)
        }
        // 6: nothing open, or a heading's document (messageDoc with noPath): the repository's line only
        return g
    }

    /// 12 2.1: the checks (05 5.2's functions) over what was gathered; the one place both of chat.addPlace's ways (the
    /// selection, a button's point; I9b) and the attached place go through
    func chatChecked(_ g: ChatGathered) -> ChatContext {
        guard let p = current else { return ChatContext() }
        var x = g.x
        let root = g.root
        guard safeAbsPath(root) else {                 // 8: nothing is attached, and no notice of 6
            x.notices.append(ChatText.badRootNote); x.drop = "badroot"
            x.partName = nil; x.partKind = nil; x.screen = nil; x.itemTitle = nil; x.itemKind = nil; x.subject = nil
            x.canned = .none
            return x
        }
        x.root = root
        if g.otherTab { x.notices.append(ChatText.otherTabNote) }
        if g.openNote { x.notices.append(ChatText.openCheckoutNote) }
        let realRoot = realPath(root) ?? root
        func note(_ s: String) { if !x.notices.contains(s) { x.notices.append(s) } }
        // 7: a change's checkout holds its own repository only: a file of another one (the top repository's for a
        // submodule's change, a submodule's for the top one's) is not attached; the change's submodule prefix comes off
        func inChange(_ rel: String) -> String? {
            guard let cr = g.changeRepo else { return rel }
            let owner = p.submodules.filter { rel.hasPrefix($0 + "/") }.max(by: { $0.count < $1.count }) ?? ""
            guard owner == cr else { return nil }
            return cr.isEmpty ? rel : String(rel.dropFirst(cr.count + 1))
        }
        for f0 in g.files {
            guard let rel = inChange(f0.rel) else { x.drop = "outside"; note(ChatText.changeOutsideNote); continue }
            var f = f0; f.rel = rel
            if !safePath(f.rel) { x.drop = "badname"; note(ChatText.badNameNote); continue }
            if isSecretPath(f.rel) { x.drop = "secret"; note(ChatText.secretNote); continue }
            guard let r = chatRealPath(root + "/" + f.rel), r.hasPrefix(realRoot + "/") else { x.drop = "outside"; note(ChatText.outsideNote); continue }
            if isSecretPath(String(r.dropFirst(realRoot.count + 1))) { x.drop = "secret"; note(ChatText.secretNote); continue }   // 9: a link to a secret
            x.files.append(f)
        }
        func checked(_ s: String?, _ ok: (String) -> Bool) -> String? {
            guard let s else { return nil }
            if ok(s) { return s }
            x.hidden += 1
            return ChatText.hiddenName
        }
        let subjectWasName = x.subject != nil && (x.subject == x.partName || x.subject == x.itemTitle)
        x.partName = checked(x.partName, chatNameOK)
        x.screen = checked(x.screen, safeKey)
        x.itemTitle = checked(x.itemTitle, chatNameOK)
        if subjectWasName { x.subject = x.partName ?? x.itemTitle }
        if x.hidden > 0 { x.notices.append(ChatText.hiddenNote(x.hidden)) }
        if x.files.isEmpty && x.partName == nil && x.itemTitle == nil { x.canned = .none; x.subject = nil }
        return x
    }

    /// 12 2.1, 5: the file lines of the selection (display lines with fileLine 0 are not counted); the caret's line
    /// without one; (0, 0) when no line counts
    func chatSelectedLines(_ d: CodeDoc) -> (Int, Int) {
        guard !d.fileLine.isEmpty, code.current === d else { return (0, 0) }
        let r = code.text.selectedRange()
        let l0 = d.lineIndex(forOffset: r.location)
        let l1 = r.length > 0 ? d.lineIndex(forOffset: NSMaxRange(r) - 1) : l0
        var a = 0, b = 0
        for i in l0...max(l0, l1) where i >= 0 && i < d.fileLine.count {
            let f = Int(d.fileLine[i])
            if f > 0 { a = a == 0 ? f : min(a, f); b = max(b, f) }
        }
        return (a, b)
    }
}

extension VPostWords {
    /// 12 4.3
    static let chat = VPostWords(
        endpoint: { "この viz（\($0)）はチャットを受け付けない。viz を更新する" },
        endpointCode: "old-viz",
        ended: { ChatText.ended },
        queue: "相手が、前に送られた文をまだ受け取っていない。少し待ってからもう一度送る",
        unknown: ChatText.unknown,
        undeliveredKnown: { "viz が相手に渡せなかった（\(ChatText.reason($0))）" },
        undeliveredOther: { "viz が相手に渡せなかった（\($0)）" },
        rejected: { "viz が受け付けなかった（\($0): \($1)）" },
        tooLarge: { "送る文が大きすぎる（\(grouped($0)) 文字）" },
        tooLargeCode: "too-large",
        serverError: { "viz がエラーを返した（\($0): \($1)）。届いたかどうか分からない。相手の記録で確かめています…" },
        gate: { code, _ in ChatText.refusal(code) },
        cannot: { ChatText.cannot($0) },
        badText: "使えない文字がある",
        noAnswer: "viz から返事がない。届いたかどうか分からない。相手の記録で確かめています…")
}

// MARK: - a new session's command (12 3.3, 3.4)

/// 12 3.3, 1 (pure): why no new session is offered for this folder (nil: it may be). The home folder and a folder
/// over it (/ too: the home is under it) are refused; a folder whose real path cannot be had is refused too (the safe side).
func chatNewSessionRefusal(root: String, home: String) -> String? {
    guard let r = realPath(root), let h = realPath(home) else { return ChatText.nsUnsure }
    let over = r.hasSuffix("/") ? r : r + "/"
    return r == h || h.hasPrefix(over) ? ChatText.nsHome : nil
}

/// 12 3.3, 2: a command from viz is shown only when every character is printable ASCII (0x20-0x7E): no line breaks,
/// no control characters, nothing that looks like another character. It is shown and copied as it came.
func chatCommandPrintable(_ s: String) -> Bool {
    s.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value <= 0x7E }
}

/// 12 3.3, 4: the chat's only copy. A scenario touches no pasteboard: the line says what would be copied.
/// a scenario's own pasteboard (12 4.10: a named one, never the general one); nil: none
var chatTestPasteboard: NSPasteboard?

/// 12 8.2 (J2i): the scenario's own pasteboard put away (releaseGlobally, as pasteFrom's): at the end of the steps,
/// before a new one is made, and when the app ends before its steps do
func chatTestPasteboardRelease() {
    guard let pb = chatTestPasteboard else { return }
    pb.releaseGlobally(); chatTestPasteboard = nil
    say("CHAT named pasteboard released")
}

func chatCopy(_ what: String, _ s: String) {
    if let pb = chatTestPasteboard {
        pb.clearContents(); pb.setString(s, forType: .string)
        say("CHAT pasteboard \(what) named=\(jsonString(pb.string(forType: .string) ?? ""))"); return
    }
    if scenarioRunning { say("CHAT pasteboard \(what) '\(s)'"); return }
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(s, forType: .string)
}

/// 12 3.3, 2: codeview-MMdd-HHmm, the local time
func chatSessionName(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)    // the time zone: the local one
    f.dateFormat = "MMdd-HHmm"
    return "codeview-" + f.string(from: d)
}

struct ChatCallResult { var state = "failed", code = "", text = "", command: String? = nil }

/// 12 3.3, 2: viz's answer to the call command. `projectRoot`: viz's root of the project asked for (taken when asked;
/// not the checkout's top: a project whose jui.config.json is in a folder of the repository has that folder)
func chatCallDecide(_ r: HTTPReply, port: Int, home: String, projectRoot: String) -> ChatCallResult {
    var o = ChatCallResult()
    if r.fail == .gate { o.code = actionGate.reason; o.text = ChatText.refusal(actionGate.reason); return o }   // not sent
    if r.fail == .path { o.code = "bad-path"; o.text = vBadPath("/api/call-command"); return o }
    if r.fail != .none { o.code = "viz-unreachable"; o.text = ChatText.nsUnreachable(port); return o }
    let line = r.line
    let j = try? JSONSerialization.jsonObject(with: Data(r.body)) as? [String: Any]
    switch r.status {
    case 200:
        guard let j, j["ok"] as? Bool == true, let cmd = j["command"] as? String, let root = j["root"] as? String else {
            o.code = "200"; o.text = ChatText.nsFailed(200, chatClean(line)); return o
        }
        if let why = chatNewSessionRefusal(root: root, home: home) {
            o.state = "refused"; o.code = why == ChatText.nsHome ? "home" : "unsure"; o.text = why; return o
        }
        // the heading names the project asked for: the command goes to its folder only. A folder that cannot be made
        // real is unsure; only two real folders that differ are another folder
        guard let rr = realPath(root), let tt = realPath(projectRoot) else {
            o.state = "refused"; o.code = "unsure"; o.text = ChatText.nsUnsure; return o
        }
        guard rr == tt else { o.state = "refused"; o.code = "other-root"; o.text = ChatText.nsOtherRoot; return o }
        guard chatCommandPrintable(cmd), cmd.contains(where: { $0 != " " }) else {      // nothing but spaces: nothing to copy
            o.code = "bad-command"; o.text = ChatText.nsBadCommand; return o
        }
        o.state = "shown"; o.code = "ok"; o.command = cmd
    case 404 where line == "no such project": o.code = "no-project"; o.text = ChatText.nsNoProject
    case 400 where j?["ok"] as? Bool == false && j?["why"] is String:
        let why = String(String.UnicodeScalarView(chatClean(j?["why"] as? String ?? "").replacingOccurrences(of: "\n", with: " ").unicodeScalars.prefix(200)))
        o.code = "why"; o.text = ChatText.nsWhy(why)
    case 404 where line == "404: Not Found": o.code = "old-viz"; o.text = ChatText.nsOldViz
    case 405 where line != "POST only": o.code = "old-viz"; o.text = ChatText.nsOldViz
    default: o.code = "\(r.status)"; o.text = ChatText.nsFailed(r.status, chatClean(line))
    }
    return o
}

/// 12 3.3, 2 (off the main thread): POST /api/call-command; a 401 reads the token again once
func chatCallCommand(projectId: String, name: String, home: String, projectRoot: String) -> ChatCallResult {
    guard case .ok(var sv) = Viz.readServer() else {
        return ChatCallResult(state: "failed", code: "viz-missing", text: ChatText.nsMissing)
    }
    guard let body = try? JSONSerialization.data(withJSONObject: ["projectId": projectId, "name": name, "role": ""],
                                                 options: [.sortedKeys, .withoutEscapingSlashes]) else { return ChatCallResult() }
    func once(_ n: Int) -> (HTTPReply, ChatCallResult) {
        let r = vizPost(sv, path: "/api/call-command", body: body)
        let o = chatCallDecide(r, port: sv.port, home: home, projectRoot: projectRoot)
        actionNote("CHAT newsession try=\(n) status=\(r.fail == .none ? r.status : 0) code=\(o.code)")
        return (r, o)
    }
    let (r1, o1) = once(1)
    if r1.fail == .none && r1.status == 401, case .ok(let n) = Viz.readServer(), n.port != sv.port || n.token != sv.token {
        sv = n
        return once(2).1
    }
    return o1
}

// MARK: - targets (12 3.1, 3.2)

/// 12 4.6: what a reply, a title or a name shows: no control characters (but tab and LF), no direction marks
func chatClean(_ s: String) -> String {
    String(String.UnicodeScalarView(s.unicodeScalars.filter { u in
        let v = u.value
        if v == 9 || v == 10 { return true }
        if v <= 0x1F || (v >= 0x7F && v <= 0x9F) { return false }
        if v == 0x200E || v == 0x200F || v == 0x061C || (0x202A...0x202E).contains(v) || (0x2066...0x2069).contains(v) { return false }
        return true
    }))
}

struct ChatTargetRow {
    let session: VizSession
    let group: String                 // "A" (this project and its worktrees) or "B"
    let project: String               // group B: its project's name; group A: ""
    let enabled: Bool                 // takesPrompt
    var mark: String                  // "", "worktree:<folder>", "after-copy", or both joined by ","
    var name: String { chatClean(session.displayName) }
    /// 12 1.5: the line of the list
    var line: String {
        guard enabled else { return "\(name) — \(ChatText.reason(session.cannotCode ?? "session-ended"))" }
        var s = "\(name)（\(session.stateWord)）"
        for m in mark.split(separator: ",") {
            if m.hasPrefix("worktree:") { s += " · " + m.dropFirst("worktree:".count) }
            if m == "after-copy" { s += " " + ChatText.afterCopy }
        }
        return s
    }
}

struct ChatTargets {
    var a: [ChatTargetRow] = []
    var b: [ChatTargetRow] = []
    var all: [ChatTargetRow] { a + b }
}

/// 12 3.1 (pure): the candidates from a snapshot. checkouts: the real paths of the project's checkouts, each with whether
/// it is the open one O (I13w: a session whose folder's longest checkout is not O is a worktree's, marked);
/// remembered: kept as a gray row when it cannot take a prompt (ended, another project's, or gone from the snapshot:
/// then a session-ended row named rememberedName, where rememberedRow, its row last seen, was: under its project's
/// heading in group B, else in A); endedHere: it was chosen by a number while ended or gone (I5d 2): ended or gone, its
/// gray row is in group A wherever it was seen; seenAtCopy: the sessions seen when the command was copied (nil: no copy).
func chatTargets(viz: Viz, projectId: String, top: String, checkouts: [(path: String, open: Bool)], remembered: String?, rememberedName: String?,
                 rememberedRow: ChatTargetRow?, endedHere: Bool = false, seenAtCopy: Set<String>?) -> ChatTargets {
    let factory = Set(viz.projects.filter { $0.factory }.map { $0.id })
    let order = Dictionary(viz.projects.map { ($0.id, ($0.order, $0.name)) }, uniquingKeysWith: { a, _ in a })
    let realTop = realPath(top) ?? top
    func rank(_ s: VizSession) -> Int { !s.takesPrompt ? 2 : (s.status == "idle" ? 0 : 1) }
    var a: [(Int, Int, ChatTargetRow)] = [], b: [(Int, Int, Int, ChatTargetRow)] = []
    for (i, s) in viz.sessions.enumerated() {
        guard vIsUUID(s.id), !factory.contains(s.projectId) else { continue }
        if s.status == "ended" && s.id != remembered { continue }
        let cwd = s.cwd.isEmpty || s.cwd == "?" ? nil : (realPath(Viz.expand(s.cwd)) ?? Viz.expand(s.cwd))
        let underTop = cwd.map { vUnder($0, realTop) } ?? false
        let wt = cwd.flatMap { vCheckoutHolding($0, checkouts) }.flatMap { $0.open ? nil : $0.path }      // I13w (2 節 1)
        if endedHere, s.id == remembered, s.status == "ended" {
            a.append((2, Int.max, ChatTargetRow(session: s, group: "A", project: "", enabled: false, mark: "")))
        } else if s.projectId == projectId || underTop || wt != nil {
            var mark = ""
            if let w = wt { let n = (w as NSString).lastPathComponent; mark = "worktree:" + (safePath(n) ? n : ChatText.hiddenName) }
            if let seen = seenAtCopy, !seen.contains(s.id) { mark = mark.isEmpty ? "after-copy" : mark + ",after-copy" }
            a.append((rank(s), i, ChatTargetRow(session: s, group: "A", project: "", enabled: s.takesPrompt, mark: mark)))
        } else if s.takesPrompt || s.id == remembered {
            let o = order[s.projectId] ?? (Int.max, "")
            b.append((o.0, rank(s), i, ChatTargetRow(session: s, group: "B", project: o.1, enabled: s.takesPrompt, mark: "")))
        }
    }
    if let r = remembered, vIsUUID(r), !viz.sessions.contains(where: { $0.id == r }) {
        if !endedHere, let w = rememberedRow, w.group == "B" {
            let pid = w.session.projectId, o = order[pid]
            let gone = VizSession(id: r, projectId: pid, status: "ended", title: rememberedName ?? "", label: "")
            b.append((o?.0 ?? Int.max, 2, Int.max, ChatTargetRow(session: gone, group: "B", project: o?.1 ?? w.project, enabled: false, mark: "")))
        } else {
            let gone = VizSession(id: r, projectId: projectId, status: "ended", title: rememberedName ?? "", label: "")
            a.append((2, Int.max, ChatTargetRow(session: gone, group: "A", project: "", enabled: false, mark: "")))
        }
    }
    var t = ChatTargets()
    t.a = a.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { $0.2 }
    t.b = b.sorted { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }.map { $0.3 }
    return t
}

/// 12 3.2: the remembered target; with none, the only one of group A that takes a prompt; else none
func chatDefaultTarget(_ t: ChatTargets, remembered: String?) -> String? {
    if let r = remembered { return r }
    let ok = t.a.filter { $0.enabled }
    return ok.count == 1 ? ok[0].session.id : nil
}

// MARK: - images (J2: request J 2; memory only, never written to a file)

/// One image added to the input: its bytes until the send is decided, then the name, the size and the thumbnail only
struct ChatImage {
    static let perSend = 10                         // viz's PER_PROMPT_MAX
    static let fileMax = 20 * 1024 * 1024           // viz's FILE_MAX (bytes)
    let name: String          // the file's name, cleaned; "" for one pasted as data (viz names it)
    let media: String         // image/png, image/jpeg, image/gif or image/webp
    var data: Data
    let size: Int
    let sha: String           // the bytes' sha256 (same-pending)
    let thumb: NSImage        // drawn small once: the full picture is not kept for it
    var shown: String { name.isEmpty ? ChatText.pastedImage : name }
    /// J2b 2: the name sent in X-Jui-Viz-Name. viz takes the kind from the name's extension (and keeps a file whose
    /// first bytes do not match it as .bin), so an extension that is not the bytes' kind is changed to theirs
    /// (photo.png holding a JPEG goes as photo.jpg; a .jpe as .jpg). The row and the bubble show `name` as it is
    var sendName: String {
        guard !name.isEmpty else { return "" }
        let ns = name as NSString
        if chatImageMedia[ns.pathExtension.lowercased()] == media { return name }
        return (ns.pathExtension.isEmpty ? name : ns.deletingPathExtension) + "." + (chatMediaExt[media] ?? "bin")
    }
}

/// The four kinds' extensions (viz's _MEDIA_BY_IMAGE_EXT): a name whose extension is its bytes' kind is sent as it is
let chatImageMedia = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp"]
/// The extension a kind is sent with when the name's is not its own (viz's _MEDIA_EXT)
let chatMediaExt = ["image/png": "png", "image/jpeg": "jpg", "image/gif": "gif", "image/webp": "webp"]
/// J2b 3: the four kinds the open panel offers (.png, .jpeg, .gif, .webP); a pasted file URL is an image's when its
/// type conforms to one of them, as the panel decides (a .jpe is a JPEG's)
let chatImageTypes: [UTType] = [.png, .jpeg, .gif, .webP]
func chatIsImageURL(_ url: URL) -> Bool {
    let ext = url.pathExtension
    guard url.isFileURL, !ext.isEmpty, let t = UTType(filenameExtension: ext) else { return false }
    return chatImageTypes.contains { t.conforms(to: $0) }
}
/// J2b 2: the kind by the first bytes, as viz's attachments._MAGIC (png, jpeg, gif, webp); nil: none of the four
func chatSniffMedia(_ d: Data) -> String? {
    let magic: [(String, [[UInt8]])] = [
        ("image/png", [[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]]), ("image/jpeg", [[0xFF, 0xD8, 0xFF]]),
        ("image/gif", [Array("GIF87a".utf8), Array("GIF89a".utf8)]), ("image/webp", [Array("RIFF".utf8)]),
    ]
    let head = [UInt8](d.prefix(8))
    return magic.first { _, heads in heads.contains { head.starts(with: $0) } }?.0
}

/// viz's attachment_line size: "512 B", "200 KB", "1.3 MB"
func chatSizeText(_ n: Int) -> String {
    if n < 1024 { return "\(n) B" }
    if n < 1024 * 1024 { return String(format: "%.0f KB", Double(n) / 1024) }
    return String(format: "%.1f MB", Double(n) / 1_048_576)
}

/// The image of these bytes, with its thumbnail (rowH high at most); nil when they are not a picture NSImage reads.
/// J2b 2: the kind is the bytes' (none of the four: nil), whatever the name's extension or the pasteboard's type
func chatImageMake(name: String, data: Data, height: CGFloat = 40) -> ChatImage? {
    guard data.count <= ChatImage.fileMax, let media = chatSniffMedia(data), let img = NSImage(data: data), img.isValid,
          img.size.width > 0, img.size.height > 0 else { return nil }
    let k = min(1, height / img.size.height, 3 * height / img.size.width)
    let ts = NSSize(width: max(1, (img.size.width * k).rounded()), height: max(1, (img.size.height * k).rounded()))
    let scale: CGFloat = 2
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ts.width * scale), pixelsHigh: Int(ts.height * scale),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    rep.size = ts
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(origin: .zero, size: ts), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    let thumb = NSImage(size: ts)
    thumb.addRepresentation(rep)
    return ChatImage(name: chatClean(name).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " "),
                     media: media, data: data, size: data.count, sha: VStore.sha256Hex([UInt8](data)), thumb: thumb)
}

/// A picked or pasted file: the image, or why it is not added (image-large: over 20 MB, image-unreadable). J2b 6: a
/// regular file only (a link followed), as the other readers (Keys.swift): looked at by its path (anything else is not
/// opened), opened without waiting and looked at again through the same descriptor. The size is looked at first; the
/// read stops at fileMax + 1 bytes all the same (the file may grow in between). J2b 2, 3: the extension is not looked
/// at here (the panel and the paste chose the file); the kind is the bytes'
func chatImageRead(_ url: URL) -> (ChatImage?, String) {
    guard url.isFileURL else { return (nil, "image-unreadable") }
    let path = url.path
    var st = stat()
    guard stat(path, &st) == 0, (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else { return (nil, "image-unreadable") }
    if st.st_size > off_t(ChatImage.fileMax) { return (nil, "image-large") }
    let fd = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC)
    guard fd >= 0 else { return (nil, "image-unreadable") }
    defer { Darwin.close(fd) }
    guard fstat(fd, &st) == 0, (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else { return (nil, "image-unreadable") }
    if st.st_size > off_t(ChatImage.fileMax) { return (nil, "image-large") }
    guard let data = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: ChatImage.fileMax + 1) else {
        return (nil, "image-unreadable")
    }
    if data.count > ChatImage.fileMax { return (nil, "image-large") }
    guard let im = chatImageMake(name: url.lastPathComponent, data: data) else { return (nil, "image-unreadable") }
    return (im, "")
}

/// J2 2.1, 2: what a paste puts in. Image files (their type one of the four's: J2b 3); else, when there is no file URL
/// at all (a file copied in Finder brings its icon as tiff: then the text goes in), image data (tiff made png); else
/// the text
enum ChatPaste { case files([URL]), data(Data?), text }
let chatPasteTypes: [(NSPasteboard.PasteboardType, String)] = [
    (.png, "image/png"), (.tiff, "image/tiff"), (NSPasteboard.PasteboardType("public.jpeg"), "image/jpeg"),
    (NSPasteboard.PasteboardType("com.compuserve.gif"), "image/gif"), (NSPasteboard.PasteboardType("org.webmproject.webp"), "image/webp"),
]
func chatPasteKind(_ pb: NSPasteboard) -> ChatPaste {
    let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    let images = urls.filter { chatIsImageURL($0) }            // J2b 3: as the open panel decides
    if !images.isEmpty { return .files(images) }
    if !urls.isEmpty { return .text }
    for (t, media) in chatPasteTypes {
        guard let d = pb.data(forType: t) else { continue }
        if media == "image/tiff" {                  // made png (nil: not read as a picture)
            return .data(NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:]))
        }
        return .data(d)                             // its kind is read from its bytes (chatImageMake)
    }
    return .text
}

/// same-pending's sha (12 4.1): the text's, and with images the text's and each image's bytes' together
func chatSendSha(_ text: String, _ images: [ChatImage]) -> String {
    let t = VStore.sha256Hex([UInt8](text.utf8))
    return images.isEmpty ? t : VStore.sha256Hex([UInt8]((t + "\n" + images.map { $0.sha }.joined(separator: "\n")).utf8))
}

// MARK: - the conversation (12 4.1, 4.4; memory only)

final class ChatEntry {
    let id: String
    let target: String
    let targetName: String
    let body: String
    let canned: Bool
    let summary: String
    let sha: String                   // the text's sha256 (same-pending; with images, chatSendSha)
    let at: Date
    var images: [ChatImage] = []      // J2: sent with it; their bytes are let go once the send is decided
    var state = "posting"
    var code = ""
    var detail = ""                   // 4.3's words
    var backToInput = false
    var spoken = false                // I7: sent by speaking (its bubble's mark)
    var after = 0                     // missing: the seconds
    var reply = ""
    var replyCut = false              // 4,000 characters
    var replyTail = false             // the 4 MB cut (12 4.6)
    var replyEnd = ""                 // idle, next-prompt, ended, give-up, stopped
    var replyNone = false             // done with no text
    var waiting: Bool?                // the other side waits: true for a question, false for a permission
    /// 12 4.8: the reply's Markdown as built, for the text it was built from (built again only when the reply changes)
    var md: (text: String, out: NSAttributedString)?
    var mdBuilds = 0
    /// the reply made into the bubble's text: Markdown (4.8), or plain when Foundation cannot read it
    var replyShown: NSAttributedString {
        if let m = md, m.text == reply { return m.out }
        mdBuilds += 1
        let out = ChatMarkdown.render(reply)
            ?? NSAttributedString(string: reply, attributes: [.font: Fonts.ui, .foregroundColor: Pal.fg, ChatMarkdown.kindKey: "plain"])
        md = (reply, out)
        return out
    }
    init(id: String, target: String, targetName: String, body: String, canned: Bool, summary: String, sha: String) {
        self.id = id; self.target = target; self.targetName = targetName; self.body = body; self.canned = canned
        self.summary = summary; self.sha = sha; self.at = Date()
    }
    /// 4.4: the line under one's own bubble
    var stateText: String? {
        if let s = ChatText.stateLine(state, after: after) { return s }
        if ["unknown", "failed", "undelivered"].contains(state) {
            return backToInput ? detail + "。" + ChatText.backToInput : detail
        }
        return nil
    }
}

// MARK: - the watch on what was sent (12 4.5, 4.6)

enum ChatReplyLine { case text(String), next, skip }

/// 12 4.6 (pure): one transcript line after the arrival
func chatReplyLine(_ line: String) -> ChatReplyLine {
    guard let d = line.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return .skip }
    if j["isSidechain"] as? Bool == true { return .skip }        // a subagent's record, of any type (as readRequest)
    let type = j["type"] as? String
    func blocks(_ v: Any?) -> [[String: Any]] { v as? [[String: Any]] ?? [] }
    if type == "assistant" {
        let content = (j["message"] as? [String: Any])?["content"]
        let texts = (content as? String).map { [$0] } ?? blocks(content).filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
        let t = texts.filter { !$0.isEmpty }.joined(separator: "\n\n")
        return t.isEmpty ? .skip : .text(t)
    }
    if type == "attachment", let a = j["attachment"] as? [String: Any], a["type"] as? String == "queued_command" { return .next }
    guard type == "user" else { return .skip }
    if (j["origin"] as? [String: Any])?["kind"] as? String == "channel" { return .next }
    let content = (j["message"] as? [String: Any])?["content"]
    if let s = content as? String {
        if s.hasPrefix("<cross-session-message") { return .next }
        return j["isMeta"] as? Bool == true ? .skip : .next
    }
    let bs = blocks(content)
    if !bs.isEmpty && bs.allSatisfy({ $0["type"] as? String == "tool_result" }) { return .skip }
    let texts = bs.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
    if texts.contains(where: { $0.hasPrefix("<cross-session-message") }) { return .next }
    if !texts.isEmpty && j["isMeta"] as? Bool != true { return .next }
    return .skip
}

/// One send's watch (12 4.5): arrival, then the reply. Everything it holds is touched on its own serial queue only
/// (schedule, check, stop, finish); what it finds goes to `report` on the main thread, in the order it was found.
final class ChatWatch {
    enum Event { case arrived, missing(Int), replying(String, Bool, Bool), waiting(Bool?), finished(String, String, Bool, Bool, Bool) }
    let id: String, sessionId: String
    let sentAt: Date
    let path: String
    private let q = DispatchQueue(label: "codeview.chat.watch")
    private var offset: UInt64
    private var round = 1
    private var quietSince: Date?
    private var arrived = false
    private var sawBusy = false
    private var text = ""
    private var count = 0
    private var cut = false                   // 4,000 characters (12 4.6)
    private var tailCut = false               // vReadNew dropped the start (more than 4 MB at once)
    private var stopped = false
    private var missingSent = false
    private var pathChecked = false           // 12 4.5: the transcript's real path, once, before it is first read
    private var waiting: Bool?? = nil         // the last waiting note sent
    private let report: (Event) -> Void
    /// main thread only: the panel asked it to stop (a fifth watch); it stays in the list until .finished
    var stopAsked = false
    static let maxChars = 4_000

    /// 12 4.5: the watch a new one stops, by the watches' stopAsked in their order: the oldest of those not asked to
    /// stop, when 4 of them are left (nil: none). One asked to stop stays in the list until .finished.
    static func watchToStop(_ asked: [Bool]) -> Int? {
        let live = asked.indices.filter { !asked[$0] }
        return live.count >= 4 ? live.first : nil
    }

    init(id: String, sessionId: String, sentAt: Date, path: String, offset: UInt64, report: @escaping (Event) -> Void) {
        self.id = id; self.sessionId = sessionId; self.sentAt = sentAt; self.path = path; self.offset = offset; self.report = report
    }
    private var after: Int { Int(Date().timeIntervalSince(sentAt)) }
    private func post(_ e: Event) { let r = report; DispatchQueue.main.async { r(e) } }
    func schedule() {
        let el = Date().timeIntervalSince(sentAt)
        q.asyncAfter(deadline: .now() + (el < VAct.fastUntilSec ? VAct.pollFastSec : VAct.pollSlowSec)) { [weak self] in self?.check() }
    }
    /// a fifth watch stops the oldest (12 4.5); called on the main thread, done on the watch's queue
    func stop() { q.async { [weak self] in self?.finish("stopped") } }
    private func finish(_ end: String) {
        guard !stopped else { return }
        stopped = true
        actionNote(arrived ? "CHAT reply id=\(id) chars=\(count) cut=\(cut ? 1 : 0) tail=\(tailCut ? 1 : 0) end=\(end)"
                           : "CHAT arrival id=\(id) state=\(end == "stopped" ? "unconfirmed" : end) after=\(after)s")
        post(.finished(end, text, cut, tailCut, arrived))
    }
    private func add(_ s: String) {
        guard !cut else { return }
        let t = chatClean(s)
        guard !t.isEmpty else { return }
        let piece = text.isEmpty ? t : "\n\n" + t
        let n = piece.unicodeScalars.count
        if count + n > Self.maxChars {
            let keep = Self.maxChars - count
            text += String(String.UnicodeScalarView(piece.unicodeScalars.prefix(keep)))
            count = Self.maxChars; cut = true
        } else { text += piece; count += n }
    }
    /// One round (on the queue): the snapshot, then the reading (12 4.5: in this order)
    private func check() {
        guard !stopped else { return }
        if Date().timeIntervalSince(sentAt) >= VAct.giveUpSec { finish("give-up"); return }
        var idleSnap = false, ended = false
        if arrived || (round - 1) % 3 == 0 {
            let v = Viz(); v.fetch()
            if v.ok {
                if let s = v.sessions.first(where: { $0.id == sessionId }), s.status != "ended" {
                    switch s.status {
                    case "busy":
                        quietSince = nil
                        if arrived { sawBusy = true; note(nil) }
                    case "waiting":
                        if quietSince == nil { quietSince = Date() }
                        if arrived { sawBusy = true; note(s.waitingFor == "question") }      // 12 4.6: only after the arrival
                    default:
                        if quietSince == nil { quietSince = Date() }
                        idleSnap = s.status == "idle"
                        if arrived { note(nil) }
                    }
                } else { ended = true }               // gone or ended: this round still reads, then ends
            }
        }
        round += 1
        var newLines = 0
        if let a = try? FileManager.default.attributesOfItem(atPath: path), let size = (a[.size] as? NSNumber)?.uint64Value {
            if !pathChecked {                         // a transcript made after the send: its real path under transcriptsRoot
                pathChecked = true
                guard let r = realPath(path), let root = realPath(transcriptsRoot), r.hasPrefix(root + "/") else { finish("unconfirmed"); return }
            }
            if arrived, size > offset, size - offset > UInt64(VAct.tailMax) { tailCut = true }     // vReadNew drops the start
            if let got = vReadNew(path, from: offset) {
                offset = got.next
                newLines = got.lines.count
                for line in got.lines {
                    if !arrived {
                        if line.contains(id) && vArrived(line, id: id) {
                            arrived = true
                            actionNote("CHAT arrival id=\(id) state=arrived after=\(after)s")
                            post(.arrived)
                        }
                        continue
                    }
                    switch chatReplyLine(line) {
                    case .text(let t): add(t)
                    case .next: finish("next-prompt"); return
                    case .skip: break
                    }
                }
            }
        }
        if arrived && newLines > 0 && (!text.isEmpty || tailCut) { post(.replying(text, cut, tailCut)) }
        if ended { finish("ended"); return }
        if arrived && idleSnap && newLines == 0 && (!text.isEmpty || sawBusy || tailCut) { finish("idle"); return }
        if !arrived, !missingSent, let q = quietSince, Date().timeIntervalSince(sentAt) > VAct.notArrivedSec, Date().timeIntervalSince(q) > VAct.quietSec {
            missingSent = true
            actionNote("CHAT arrival id=\(id) state=missing after=\(after)s")
            post(.missing(after))
        }
        schedule()
    }
    private func note(_ q: Bool?) {
        if let w = waiting, w == q { return }
        waiting = .some(q)
        post(.waiting(q))
    }
}
