import AppKit
import UniformTypeIdentifiers

// The chat panel docked at the bottom of the window (design 12 section 1): a band, then three columns
// (the conversation, the input column, the canned lines). No key is read here (12 0.5): the panel is opened by
// toggleChat() and sends with its button.

/// The panel's top 10 pt: dragging it changes the panel's height (12 1.1). The point is taken in the root's
/// coordinates (the panel moves under the pointer).
final class ChatHandle: NSView {
    var rootY: ((NSEvent) -> CGFloat)?
    var onDrag: ((CGFloat) -> Void)?
    var onEnd: (() -> Void)?
    override var isFlipped: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeUpDown) }
    override func draw(_ dirty: NSRect) {
        Pal.chromeLine.setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.midX - 24, y: 3, width: 48, height: 4), xRadius: 2, yRadius: 2).fill()
    }
    /// the left button's presses and releases it got (12 14.6: a scenario reads them, where the scenario handed the
    /// clicks the window handed on; the right button's are not counted)
    private(set) var downs = 0, ups = 0
    override func mouseDown(with e: NSEvent) { downs += 1 }
    override func mouseDragged(with e: NSEvent) { if let y = rootY?(e) { onDrag?(y) } }
    override func mouseUp(with e: NSEvent) { ups += 1; onEnd?() }
}

/// A button of the panel: sends only when pressed and let go over the same button (12 1.3). Gray while it cannot send:
/// a press counts only when the button is not gray when pressed and when let go, and going gray drops it.
/// VoiceOver reads it as a button with its title, gray as not enabled; its press goes through the same check.
final class ChatButton: NSView {
    var title: String { didSet { needsDisplay = true; toolTip = title } }
    var enabled = true { didSet { if enabled != oldValue { needsDisplay = true; if !enabled { pressed = false } } } }
    let solid: Bool
    var onPress: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    private var pressed = false { didSet { needsDisplay = true } }
    private var area: NSTrackingArea?
    override var isFlipped: Bool { true }
    init(_ title: String, solid: Bool) {
        self.title = title; self.solid = solid
        super.init(frame: .zero)
        toolTip = title
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a); area = a
    }
    override func mouseEntered(with e: NSEvent) { onHover?(true) }
    override func mouseExited(with e: NSEvent) { onHover?(false) }
    override func mouseDown(with e: NSEvent) { pointerDown() }
    override func mouseUp(with e: NSEvent) { pointerUp(inside: bounds.contains(convert(e.locationInWindow, from: nil))) }
    /// the press and the release (the scenario's press step calls these two)
    func pointerDown() { pressed = enabled }
    func pointerUp(inside: Bool) {
        let go = pressed && enabled && inside         // gray when pressed or let go, or gray in between: nothing happens
        pressed = false
        if go { onPress?() }
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { title }
    override func isAccessibilityEnabled() -> Bool { enabled }
    override func accessibilityPerformPress() -> Bool {
        guard enabled else { return false }
        onPress?()
        return true
    }
    override func draw(_ dirty: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let p = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
        let off = !enabled
        if solid {
            (off ? Pal.chip : Pal.fg).setFill(); p.fill()
        } else {
            (pressed ? Pal.sel : Pal.bgCur).setFill(); p.fill()
            Pal.chromeLine.setStroke(); p.lineWidth = 0.5; p.stroke()
        }
        let ps = NSMutableParagraphStyle(); ps.lineBreakMode = .byTruncatingTail
        ps.alignment = solid ? .center : .left
        let color = off ? Pal.comment : (solid ? Pal.bg : Pal.fg)
        let a = NSAttributedString(string: title, attributes: [.font: solid ? Fonts.uiBold : Fonts.ui, .foregroundColor: color, .paragraphStyle: ps])
        let h = ceil(a.size().height)
        a.draw(with: NSRect(x: 10, y: (bounds.height - h) / 2, width: bounds.width - 20, height: h), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

/// The input field (12 1.3): plain text, nothing replaced or detected; the hint while it is empty
final class ChatInput: NSTextView {
    var hint = "" { didSet { needsDisplay = true } }
    var onChange: (() -> Void)?
    /// the input's own undo (12 5.3: ⌘Z ⇧⌘Z): text the panel puts in (cleared after a send, put back after a failure)
    /// is not an edit, so the steps before it are dropped (undoing them would edit text that is no longer there)
    let undo = UndoManager()
    override var undoManager: UndoManager? { undo }
    func setText(_ s: String) { string = s; undo.removeAllActions(); needsDisplay = true }
    /// J2 2.5: a paste (⌘V through chatEdit, or the menu's 貼り付け) reads the general pasteboard here and only here, when
    /// the person pastes; what it holds is looked at by chatPaste(from:), which takes the pasteboard as its argument
    var onPaste: ((NSPasteboard) -> Void)?
    override func paste(_ sender: Any?) {
        if let onPaste { onPaste(NSPasteboard.general) } else { super.paste(sender) }
    }
    override func didChangeText() { super.didChangeText(); needsDisplay = true; onChange?() }
    override func draw(_ dirty: NSRect) {
        super.draw(dirty)
        guard string.isEmpty, !hint.isEmpty else { return }
        let x = textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0)
        (hint as NSString).draw(at: NSPoint(x: x, y: textContainerInset.height), withAttributes: [.font: Fonts.ui, .foregroundColor: Pal.comment])
    }
}

/// J2 2.2: one image of the row over the input: its thumbnail, its name and size, and × to take it off
final class ChatImageTile: Plate {
    let picture = NSImageView()
    let nameField = NSTextField(labelWithString: "")
    let sizeField = NSTextField(labelWithString: "")
    let removeLabel = ClickLabel(labelWithString: "×")
    static let w: CGFloat = 132, h: CGFloat = 48
    init(_ im: ChatImage) {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.w, height: Self.h))
        color = Pal.bgCur
        wantsLayer = true; layer?.cornerRadius = 6
        picture.image = im.thumb
        picture.imageScaling = .scaleProportionallyDown
        picture.frame = NSRect(x: 4, y: 4, width: 40, height: 40)
        nameField.stringValue = im.shown; nameField.toolTip = im.shown
        nameField.font = Fonts.uiSmall; nameField.textColor = Pal.fg; nameField.lineBreakMode = .byTruncatingMiddle
        nameField.frame = NSRect(x: 50, y: 7, width: Self.w - 50 - 22, height: 16)
        sizeField.stringValue = chatSizeText(im.size)
        sizeField.font = Fonts.uiSmall; sizeField.textColor = Pal.comment
        sizeField.frame = NSRect(x: 50, y: 25, width: Self.w - 50 - 6, height: 16)
        removeLabel.font = Fonts.ui; removeLabel.textColor = Pal.comment; removeLabel.alignment = .center
        removeLabel.toolTip = ChatText.imageRemove; removeLabel.setAccessibilityLabel(ChatText.imageRemove)
        removeLabel.frame = NSRect(x: Self.w - 20, y: 4, width: 16, height: 18)
        for v in [picture, nameField, sizeField, removeLabel] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class ChatPanel: Plate, NSMenuDelegate, NSTextViewDelegate {
    weak var c: MainController?
    let handle = ChatHandle()
    let band = Plate()
    let titleField = NSTextField(labelWithString: "")
    let closeLabel = ClickLabel(labelWithString: "")
    // the conversation
    let convoHead = NSTextField(labelWithString: "")
    let convoScroll = NSScrollView()
    let convoDoc = Flipped()
    let emptyField = NSTextField(wrappingLabelWithString: "")
    // the input column
    let targetLabel = NSTextField(labelWithString: "")
    let targetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    // 12 3.3: the new session's band (under the target)
    let nsBand = Plate()
    let nsHead = NSTextField(wrappingLabelWithString: "")
    let nsHelp = NSTextField(wrappingLabelWithString: "")
    let nsBox = BoxPlate()                       // 3.3: the command box (10 + 13k); the scroll view is its 13k
    let nsScroll = NSScrollView()
    let nsText = NSTextView(usingTextLayoutManager: false)    // 3.3: TextKit 1, as its lines are counted and measured
    let nsCopy = ChatButton(ChatText.copy, solid: false)
    let nsClose = ChatButton(ChatText.close, solid: false)
    var nsState = ""                   // "", "asking", "shown", "refused", "failed"
    var nsSeq = 0                      // 12 3.3: one more for each ask and each close; an answer of an older one is dropped
    var nsProjectName = ""             // the project the command was asked for (the heading's name)
    var nsAnswers = 0                  // answers come back (used or dropped; the scenario waits on it)
    private var focusBox = false       // the command box was given the focus when the band alone came out
    /// 12 1.3, 3.3: the band alone (the sending part hidden; the input keeps its text)
    private(set) var bandOnly = false
    var nsCommand = ""
    var nsMessage = ""
    let chip = Plate()
    let chipField = NSTextField(labelWithString: "")
    let showLink = ClickLabel(labelWithString: "")
    let messageHead = NSTextField(labelWithString: "")
    let messageScroll = NSScrollView()
    let messageText = NSTextView()
    let inputScroll = NSScrollView()
    let input = ChatInput()
    let noticeField = NSTextField(wrappingLabelWithString: "")
    let reasonField = NSTextField(wrappingLabelWithString: "")
    let sendButton = ChatButton(ChatText.send, solid: true)
    // J2: the image button (in the send row) and the images' row over the input (its short form: one line)
    let imageButton = ChatButton(ChatText.imageButton, solid: false)
    let imageScroll = OverlayScroll()        // J2b 5: a scroller never takes a band of the 48 (as the other rows)
    let imageDoc = Flipped()
    let imageLine = NSTextField(labelWithString: "")
    var imageTiles: [ChatImageTile] = []
    // the canned lines
    let cannedHead = NSTextField(labelWithString: "")
    let cannedScroll = NSScrollView()
    let cannedDoc = Flipped()
    var cannedButtons: [ChatButton] = []
    let lines = [Plate(), Plate(), Plate()]

    // state (memory only)
    var shown = ChatContext()          // the last context made: the chip and the message box come from it (12 2.4)
    var nextId = UUID().uuidString.lowercased()     // 12 2.5
    var messageOpen = false
    var hoverCanned: Int?              // a canned button under the pointer: the box shows its text
    var reason: String?                // the bottom line after a refusal
    var holdRefresh = false            // a test hook (T-CX-8): the selection changes without the chip being made again
    var sends = 0                      // chatSend called (the send button, chat.send): the scenario's CHAT key line
    var pasteText = ""                 // 12 5.3: what chat.edit.paste puts in, in a scenario (its config's <name>.paste)
    var images: [ChatImage] = []       // J2: added to the input (memory only), sent with its text
    // 12 3, 4: the targets, the conversation and the watches (memory only)
    var targets = ChatTargets()
    var target: String?                 // the target shown in the list
    var remembered: [String: String] = [:]          // 12 3.2: Project.id -> sessionId
    /// I5b (7): a number's session shown while viz is not reached (its gray row "viz とつながっていない"); a send to it
    /// goes on to the post, which stops at viz-unreachable. Gone at the next list made from a read that reached viz
    var offlineTarget: String?
    var endedHere: [String: String] = [:]     // I5d (2): Project.id -> the remembered target chosen by a number while ended or
                                              // gone: its gray row in this project's group A (only while ended or gone)
    var rememberedRow: [String: ChatTargetRow] = [:]  // 12 3.1: Project.id -> the remembered target's row last seen (its heading)
    var targetsProject: String?         // the project the candidates were made for (a send to another is refused)
    var snapshot: Viz?                  // the latest snapshot the list was made from (never the shared one: 12 3.2)
    var history: [String: [ChatEntry]] = [:]        // sessionId -> its entries, oldest first
    var historyOrder: [ChatEntry] = []
    var watches: [(ChatEntry, ChatWatch)] = []
    var seenAtCopy: Set<String>?        // 12 3.3, 5: the sessions seen when the command was copied (until the panel closes)
    var bubbles: [(view: Plate, mine: Bool, id: String)] = []
    var convoRenders = 0                // the conversation drawn again from the start (the scenario's bubbles line)
    static let perTarget = 100, allEntries = 400

    static let colW: CGFloat = 300
    static let bandH: CGFloat = 36
    static let minH: CGFloat = 200                  // 12 1.1: the input (28) and one notice line always fit
    static let inputMin: CGFloat = 28
    static let imageButtonW: CGFloat = 56
    static let smallLine = ceil(NSLayoutManager().defaultLineHeight(for: Fonts.uiSmall))
    static let monoLine = ceil(NSLayoutManager().defaultLineHeight(for: Fonts.uiMono))        // the command box's line
    /// 12 3.3: the command box's lines are monoLine high, no more and no less (the box is 10 + monoLine x k)
    static let monoPara: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = monoLine; p.maximumLineHeight = monoLine
        return p
    }()
    static var monoAttrs: [NSAttributedString.Key: Any] { [.font: Fonts.uiMono, .foregroundColor: Pal.fg, .paragraphStyle: monoPara] }

    init() {
        super.init(frame: .zero)
        color = Pal.chrome
        band.color = Pal.chrome
        addSubview(band)
        titleField.font = Fonts.uiBold; titleField.textColor = Pal.fg; titleField.stringValue = ChatText.title
        closeLabel.font = Fonts.ui; closeLabel.textColor = Pal.comment; closeLabel.stringValue = KeyHints.chatClose     // 12 1.4
        closeLabel.onClick = { [weak self] in self?.c?.toggleChat() }
        band.addSubview(titleField); band.addSubview(closeLabel)
        for l in lines { l.color = Pal.chromeLine; addSubview(l) }

        convoHead.font = Fonts.uiBold; convoHead.textColor = Pal.comment; convoHead.lineBreakMode = .byTruncatingTail
        addSubview(convoHead)
        convoScroll.documentView = convoDoc
        convoScroll.hasVerticalScroller = true
        convoScroll.drawsBackground = false
        convoScroll.borderType = .noBorder
        convoDoc.color = Pal.chrome
        addSubview(convoScroll)
        emptyField.font = Fonts.ui; emptyField.textColor = Pal.comment; emptyField.stringValue = KeyHints.chatEmpty
        convoDoc.addSubview(emptyField)

        targetLabel.font = Fonts.uiSmall; targetLabel.textColor = Pal.comment; targetLabel.stringValue = ChatText.targetLabel
        addSubview(targetLabel)
        targetPopup.font = Fonts.ui
        targetPopup.refusesFirstResponder = true
        targetPopup.autoenablesItems = false
        targetPopup.target = self
        targetPopup.action = #selector(targetPicked)
        targetPopup.menu?.delegate = self
        addSubview(targetPopup)
        nsBand.color = Pal.bgCur
        nsBand.wantsLayer = true; nsBand.layer?.cornerRadius = 6
        nsBand.isHidden = true
        nsBand.layer?.masksToBounds = true
        nsHead.font = Fonts.uiSmallBold; nsHead.textColor = Pal.fg
        nsHead.cell?.truncatesLastVisibleLine = true
        nsHelp.font = Fonts.uiSmall; nsHelp.textColor = Pal.comment
        nsHelp.cell?.truncatesLastVisibleLine = true
        nsText.isEditable = false; nsText.isSelectable = true
        nsText.font = Fonts.uiMono; nsText.textColor = Pal.fg
        nsText.defaultParagraphStyle = Self.monoPara; nsText.typingAttributes = Self.monoAttrs
        nsText.drawsBackground = true; nsText.backgroundColor = Pal.bg
        nsText.textContainerInset = NSSize(width: 4, height: 0)       // 3.3: the 5 above and below are the box's
        nsText.textContainer?.lineFragmentPadding = 0
        nsText.isHorizontallyResizable = false; nsText.isVerticallyResizable = true
        nsText.autoresizingMask = [.width]
        nsText.textContainer?.widthTracksTextView = true
        nsScroll.documentView = nsText
        nsScroll.hasVerticalScroller = true
        nsScroll.drawsBackground = false
        nsScroll.borderType = .noBorder
        nsBox.color = Pal.bg
        nsBox.addSubview(nsScroll)
        nsBox.onDown = { [weak self] in                // a press on the box's 5 above or below its text: into the text
            guard let self, !self.nsBox.isHidden else { return }
            self.window?.makeFirstResponder(self.nsText)
        }
        nsCopy.onPress = { [weak self] in self?.nsCopyPressed() }
        nsClose.onPress = { [weak self] in self?.nsReset() }
        for v in [nsHead, nsHelp, nsBox, nsCopy, nsClose] as [NSView] { nsBand.addSubview(v) }
        addSubview(nsBand)
        chip.color = Pal.chip
        chip.wantsLayer = true; chip.layer?.cornerRadius = 4
        chipField.font = Fonts.uiMono; chipField.textColor = Pal.chipText; chipField.lineBreakMode = .byTruncatingMiddle
        chip.addSubview(chipField)
        addSubview(chip)
        showLink.font = Fonts.uiSmall; showLink.textColor = Pal.mMod
        showLink.onClick = { [weak self] in self?.toggleMessage() }
        addSubview(showLink)
        messageHead.font = Fonts.uiSmall; messageHead.textColor = Pal.comment; messageHead.stringValue = ChatText.messageHead
        addSubview(messageHead)
        messageText.isEditable = false; messageText.isSelectable = true
        messageText.drawsBackground = true; messageText.backgroundColor = Pal.bgCur
        messageText.textContainerInset = NSSize(width: 6, height: 6)
        messageText.textContainer?.lineFragmentPadding = 0
        messageText.isHorizontallyResizable = false; messageText.isVerticallyResizable = true
        messageText.autoresizingMask = [.width]
        messageText.textContainer?.widthTracksTextView = true
        messageScroll.documentView = messageText
        messageScroll.hasVerticalScroller = true
        messageScroll.drawsBackground = false
        messageScroll.borderType = .noBorder
        addSubview(messageScroll)

        input.isRichText = false
        input.importsGraphics = false
        input.allowsUndo = true
        input.isAutomaticQuoteSubstitutionEnabled = false
        input.isAutomaticDashSubstitutionEnabled = false
        input.isAutomaticTextReplacementEnabled = false
        input.isAutomaticSpellingCorrectionEnabled = false
        input.isContinuousSpellCheckingEnabled = false
        input.isGrammarCheckingEnabled = false
        input.isAutomaticLinkDetectionEnabled = false
        input.isAutomaticDataDetectionEnabled = false
        input.isAutomaticTextCompletionEnabled = false
        input.smartInsertDeleteEnabled = false
        input.font = Fonts.ui
        input.textColor = Pal.fg
        input.insertionPointColor = Pal.fg
        input.drawsBackground = true; input.backgroundColor = Pal.bg
        input.textContainerInset = NSSize(width: 4, height: 6)
        input.isHorizontallyResizable = false; input.isVerticallyResizable = true
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.hint = KeyHints.chatHint
        input.onChange = { [weak self] in self?.textChanged() }
        inputScroll.documentView = input
        inputScroll.hasVerticalScroller = true
        inputScroll.drawsBackground = false
        inputScroll.borderType = .noBorder
        inputScroll.wantsLayer = true
        inputScroll.layer?.cornerRadius = 4
        inputScroll.layer?.borderWidth = 0.5
        addSubview(inputScroll)
        noticeField.font = Fonts.uiSmall; noticeField.textColor = Pal.fg
        noticeField.maximumNumberOfLines = 3; noticeField.cell?.truncatesLastVisibleLine = true
        addSubview(noticeField)
        reasonField.font = Fonts.uiSmall; reasonField.textColor = Pal.comment
        reasonField.maximumNumberOfLines = 2; reasonField.cell?.truncatesLastVisibleLine = true
        addSubview(reasonField)
        sendButton.onPress = { [weak self] in self?.c?.chatSend() }
        addSubview(sendButton)
        imageButton.onPress = { [weak self] in self?.c?.chatAttachImage() }
        addSubview(imageButton)
        imageScroll.documentView = imageDoc
        imageScroll.hasHorizontalScroller = true; imageScroll.hasVerticalScroller = false; imageScroll.autohidesScrollers = true
        imageScroll.drawsBackground = false
        imageScroll.borderType = .noBorder
        imageDoc.color = Pal.chrome
        imageScroll.isHidden = true
        addSubview(imageScroll)
        imageLine.font = Fonts.uiSmall; imageLine.textColor = Pal.comment; imageLine.lineBreakMode = .byTruncatingTail
        imageLine.isHidden = true
        addSubview(imageLine)

        cannedHead.font = Fonts.uiBold; cannedHead.textColor = Pal.comment; cannedHead.lineBreakMode = .byTruncatingTail
        addSubview(cannedHead)
        cannedScroll.documentView = cannedDoc
        cannedScroll.hasVerticalScroller = true
        cannedScroll.drawsBackground = false
        cannedScroll.borderType = .noBorder
        cannedDoc.color = Pal.chrome
        addSubview(cannedScroll)
        addSubview(handle)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        super.updateLayer()
        inputScroll.layer?.borderColor = (typing ? Pal.mMod : Pal.chromeLine).cgColor
        inputScroll.layer?.borderWidth = typing ? 1.5 : 0.5
    }
    /// I5 (I-fps-design 1): the input has the focus: its frame in the focus colour (both appearances)
    private(set) var typing = false
    func setTyping(_ t: Bool) { typing = t; needsDisplay = true }

    /// 12 3.3: the setting of the scrollers changed (their column takes width or not): the command box is measured
    /// again. Watched while the panel is in a window
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let nc = NotificationCenter.default, name = NSScroller.preferredScrollerStyleDidChangeNotification
        nc.removeObserver(self, name: name, object: nil)
        if window != nil { nc.addObserver(self, selector: #selector(scrollerStyleChanged), name: name, object: nil) }
    }
    @objc func scrollerStyleChanged(_ n: Notification) { needsLayout = true }

    // MARK: layout (flipped; the panel's own coordinates)

    var columnTop: CGFloat { Self.bandH }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        handle.frame = NSRect(x: 0, y: 0, width: w, height: 10)
        band.frame = NSRect(x: 0, y: 0, width: w, height: Self.bandH)
        titleField.frame = NSRect(x: 12, y: 11, width: 200, height: 18)
        let cw = ceil(closeLabel.intrinsicContentSize.width)
        closeLabel.frame = NSRect(x: w - 12 - cw, y: 11, width: cw, height: 18)
        let top = columnTop, ch = max(0, h - top)
        let cannedX = max(0, w - Self.colW), inputX = max(0, w - 2 * Self.colW)
        lines[0].frame = NSRect(x: 0, y: top - 0.5, width: w, height: 0.5)
        lines[1].frame = NSRect(x: inputX, y: top, width: 0.5, height: ch)
        lines[2].frame = NSRect(x: cannedX, y: top, width: 0.5, height: ch)
        // the conversation
        convoHead.frame = NSRect(x: 12, y: top + 8, width: max(0, inputX - 24), height: 18)
        convoScroll.frame = NSRect(x: 0, y: top + 30, width: inputX, height: max(0, ch - 30))
        layoutConvo()
        // the canned lines: a scroll, as the conversation (no focus)
        let kx = cannedX + 10, kw = Self.colW - 20
        cannedHead.frame = NSRect(x: kx, y: top + 8, width: kw, height: 18)
        cannedScroll.frame = NSRect(x: cannedX + 0.5, y: top + 30, width: max(0, Self.colW - 0.5), height: max(0, ch - 30))
        var by: CGFloat = 2
        let bw = max(0, min(kw, cannedScroll.contentSize.width - 19.5))      // inside the document, a scroller or not
        for b in cannedButtons { b.frame = NSRect(x: 9.5, y: by, width: bw, height: 28); by += 32 }
        cannedDoc.frame = NSRect(x: 0, y: 0, width: cannedScroll.contentSize.width, height: max(cannedScroll.contentSize.height, by + 6))
        // the input column, from the bottom up (12 1.3): the send row, the notices, the input (28 at least), the box
        let x = inputX + 10, iw = Self.colW - 20
        func textH(_ f: NSTextField, _ w: CGFloat) -> CGFloat {
            f.stringValue.isEmpty ? 0 : ceil(f.attributedStringValue.boundingRect(with: NSSize(width: max(10, w), height: 10_000), options: [.usesLineFragmentOrigin]).height)
        }
        let line = Self.smallLine
        // 1. the send row: the button, and the refusal (2 lines at most; the row grows with it)
        let gateOpen = actionGate.send
        sendButton.isHidden = !gateOpen
        let rw = max(0, iw - (gateOpen ? 72 + 8 : 0) - Self.imageButtonW - 8)     // J2: the image button, left of 送る
        let rh = min(textH(reasonField, rw), 2 * line)
        let bottomH = max(34, rh + 6)
        let bottomTop = h - bottomH
        sendButton.frame = NSRect(x: x + iw - 72, y: bottomTop + 3, width: 72, height: 28)
        imageButton.frame = NSRect(x: x + rw + 8, y: bottomTop + 3, width: Self.imageButtonW, height: 28)
        reasonField.frame = NSRect(x: x, y: bottomTop + floor((bottomH - rh) / 2), width: rw, height: rh)
        reasonField.toolTip = reasonField.stringValue.isEmpty ? nil : reasonField.stringValue
        // the rows at the top: the target (its label on the left), the new session's band, the chip
        var y = top + 4
        let lw0 = ceil(targetLabel.intrinsicContentSize.width)
        targetLabel.frame = NSRect(x: x, y: y + 4, width: lw0, height: 16)
        targetPopup.frame = NSRect(x: x + lw0 + 6, y: y, width: max(0, iw - lw0 - 4), height: 24); y += 28
        // 3.3: the new session's band. With the sending part when both fit (the band's help, then its command box,
        // shrink first); else the band alone, from under the target row to the panel's bottom (8 above it), and the
        // sending part (chip, input, box, notices, send row) is hidden while the band is out; the input keeps its text
        let nt = textH(noticeField, iw)
        // J2b 4: the images' row takes one line and 4 at least (its short form); the band and the notices leave it
        let rowMin: CGFloat = images.isEmpty ? 0 : line + 4
        let wasBandOnly = bandOnly
        let boxHad = window?.firstResponder === nsText      // before the box is hidden (AppKit then gives it to the window)
        bandOnly = false
        if !nsBand.isHidden {
            let below = 6 + 26 + rowMin + Self.inputMin + 4 + (nt > 0 ? line + 4 : 0) + bottomH
            if let bh = layoutBand(width: iw, room: h - y - below, last: false) {
                nsBand.frame = NSRect(x: x, y: y, width: iw, height: bh); y += bh + 6
            } else {
                bandOnly = true
                let room = max(0, h - y - 8)
                nsBand.frame = NSRect(x: x, y: y, width: iw, height: min(room, layoutBand(width: iw, room: room, last: true) ?? room))
            }
        }
        for v in [chip, showLink, inputScroll, noticeField, reasonField, imageButton] as [NSView] { v.isHidden = bandOnly }
        imageScroll.isHidden = true; imageLine.isHidden = true          // shown below, when there are images
        if bandOnly != wasBandOnly {
            // 1.3: the canned buttons are gray while the band is alone (no send); set here, as showReason asks a layout
            let free = c?.chatSendBlock() == nil
            for b in cannedButtons { b.enabled = free }
        }
        // 3.3, the focus (one in the editor or the tree stays where it is):
        // - the band alone with its command: into the box when it comes (from the input, the message box, or nowhere);
        // - the band alone without it (asking, refused, failed): out of the hidden parts, to the window (nowhere);
        // - both forms: out of a box that is hidden, to the input; when the band alone ends, from nowhere to the input
        //   (a focus in a box still seen stays there)
        let boxSeen = nsState == "shown"
        if let win = window {
            let r = win.firstResponder
            let inBox = r === nsText || (boxHad && (r === win || r == nil))
            if bandOnly {
                if boxSeen {
                    if !focusBox, r === input || r === messageText || r === win || r == nil { win.makeFirstResponder(nsText) }
                } else if r === input || r === messageText || inBox {
                    win.makeFirstResponder(nil)
                }
            } else if inBox && !boxSeen {
                win.makeFirstResponder(input)
            } else if wasBandOnly, r === win || r == nil {
                win.makeFirstResponder(input)
            }
            focusBox = bandOnly && boxSeen
        }
        if bandOnly {
            sendButton.isHidden = true; messageHead.isHidden = true; messageScroll.isHidden = true
            return
        }
        let lw = ceil(showLink.intrinsicContentSize.width)
        chip.frame = NSRect(x: x, y: y, width: max(0, iw - lw - 8), height: 22)
        chipField.frame = NSRect(x: 6, y: 3, width: max(0, chip.frame.width - 12), height: 16)
        showLink.frame = NSRect(x: x + iw - lw, y: y + 3, width: lw, height: 16); y += 26
        // 2. the notices: the text's height (3 lines at most) and what leaves the input 28, but one line always
        let room = bottomTop - 4 - (y + rowMin + Self.inputMin + 4)
        let nh = nt == 0 ? 0 : max(line, min(nt, 3 * line, floor(room / line) * line))
        let noticeTop = nh > 0 ? bottomTop - 4 - nh : bottomTop
        noticeField.frame = NSRect(x: x, y: noticeTop, width: iw, height: nh)
        noticeField.toolTip = noticeField.stringValue.isEmpty ? nil : noticeField.stringValue
        let inputLimit = noticeTop - 4
        // J2 2.2: the images' row over the input: 48 high and 4 under it; one line when that leaves the input less than
        // its 28. It goes before the box (the box gives way first)
        var rowH: CGFloat = 0
        if !images.isEmpty { rowH = inputLimit - y - Self.inputMin >= ChatImageTile.h + 4 ? ChatImageTile.h + 4 : line + 4 }
        // 3. the message box: min(its need, 40 % of the column, what is left over the input's 28); under 28 it hides
        var boxShown = false
        if messageOpen {
            let a = messageText.textStorage.map { NSAttributedString(attributedString: $0) } ?? NSAttributedString()
            let need = ceil(a.boundingRect(with: NSSize(width: max(10, iw - 12 - 16), height: 1_000_000), options: [.usesLineFragmentOrigin]).height) + 12
            let bh = min(need, floor(ch * 0.4), inputLimit - y - Self.inputMin - 18 - 6 - rowH)
            if bh >= Self.inputMin {
                messageHead.frame = NSRect(x: x, y: y, width: iw, height: 16); y += 18
                messageScroll.frame = NSRect(x: x, y: y, width: iw, height: bh); y += bh + 6
                boxShown = true
            }
        }
        messageHead.isHidden = !boxShown; messageScroll.isHidden = !boxShown
        if rowH > line + 4 {
            imageScroll.isHidden = false
            imageScroll.frame = NSRect(x: x, y: y, width: iw, height: ChatImageTile.h)
            var tx: CGFloat = 0
            for t in imageTiles { t.frame.origin = NSPoint(x: tx, y: 0); tx += ChatImageTile.w + 6 }
            imageDoc.frame = NSRect(x: 0, y: 0, width: max(iw, tx - 6), height: ChatImageTile.h)
        } else if rowH > 0 {
            imageLine.isHidden = false
            imageLine.frame = NSRect(x: x, y: y, width: iw, height: line)
        }
        y += rowH
        // 4. the input fills the rest (its bottom stays 4 above the notices)
        inputScroll.frame = NSRect(x: x, y: y, width: iw, height: max(Self.inputMin, inputLimit - y))
    }

    /// 12 3.3: the band's inside for the room it has; its height, or nil when it does not fit. The help shrinks to one
    /// line first (… and the whole text in a tooltip), then the command box to one line (10 + monoLine, 23; it scrolls inside). Last
    /// (the band alone): the heading shrinks to one line too.
    func layoutBand(width w: CGFloat, room: CGFloat, last: Bool) -> CGFloat? {
        let iw = w - 16
        func h(_ f: NSTextField) -> CGFloat {
            f.stringValue.isEmpty ? 0 : ceil(f.attributedStringValue.boundingRect(with: NSSize(width: iw, height: 1000), options: [.usesLineFragmentOrigin]).height) + 2
        }
        let shown = nsState == "shown"
        nsHelp.isHidden = !shown; nsBox.isHidden = !shown; nsCopy.isHidden = !shown
        let one = Self.smallLine + 2
        var headH = h(nsHead), helpH: CGFloat = 0, cmdH: CGFloat = 0
        // the command box: 10 + k lines (k >= 1), so that no line is cut in the middle; 120 at most
        let ml = Self.monoLine, kMax = max(1, floor((120 - 10) / ml))
        func box(_ k: CGFloat) -> CGFloat { 10 + ml * min(kMax, max(1, k)) }
        if shown {
            helpH = h(nsHelp)
            // the lines the text is laid out in, counted as the box lays it out (a layout manager: a string's bounding
            // rect has lines of 14, the box's are 13), in the width the text has: the clip's for the frame it gets (a
            // legacy scroller takes its column), less the text's insets and line padding
            let clipW = NSScrollView.contentSize(forFrameSize: NSSize(width: iw, height: 100), horizontalScrollerClass: nil,
                                                 verticalScrollerClass: nsScroll.hasVerticalScroller ? NSScroller.self : nil,
                                                 borderType: nsScroll.borderType, controlSize: .regular, scrollerStyle: nsScroll.scrollerStyle).width
            let tw = clipW - 2 * nsText.textContainerInset.width - 2 * (nsText.textContainer?.lineFragmentPadding ?? 0)
            cmdH = box(CGFloat(Self.lineCount(nsCommand, width: max(10, tw))))
        }
        func total() -> CGFloat { 8 + headH + 4 + (shown ? helpH + 4 + cmdH + 6 : 0) + 26 + 8 }
        if shown && total() > room { helpH = min(helpH, one) }                                          // (a)
        if shown && total() > room { cmdH = box(floor((cmdH - (total() - room) - 10) / ml)) }           // (b)
        if last && total() > room { headH = min(headH, one) }
        guard last || total() <= room else { return nil }
        nsHead.toolTip = nsHead.stringValue.isEmpty ? nil : nsHead.stringValue
        nsHelp.toolTip = nsHelp.stringValue.isEmpty ? nil : nsHelp.stringValue
        var y: CGFloat = 8
        nsHead.frame = NSRect(x: 8, y: y, width: iw, height: headH); y += headH + 4
        if shown {
            nsHelp.frame = NSRect(x: 8, y: y, width: iw, height: helpH); y += helpH + 4
            // the scroll view is exactly k lines, 5 below the box's top: it ends where a line ends (no next line seen)
            nsBox.frame = NSRect(x: 8, y: y, width: iw, height: cmdH); y += cmdH + 6
            nsScroll.frame = NSRect(x: 0, y: 5, width: iw, height: cmdH - 10)
            nsCopy.frame = NSRect(x: 8, y: y, width: 110, height: 26)
        }
        nsClose.frame = NSRect(x: 8 + iw - 72, y: y, width: 72, height: 26)
        return y + 26 + 8
    }

    /// 12 3.3: the lines a command is laid out in, in the box's font, `width` wide (no line padding)
    static func lineCount(_ s: String, width: CGFloat) -> Int {
        let ts = NSTextStorage(string: s, attributes: monoAttrs)          // the box's font and lines
        let lm = NSLayoutManager(), tc = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        tc.lineFragmentPadding = 0
        lm.addTextContainer(tc); ts.addLayoutManager(lm)
        lm.ensureLayout(for: tc)
        var n = 0
        lm.enumerateLineFragments(forGlyphRange: lm.glyphRange(for: tc)) { _, _, _, _, _ in n += 1 }
        return n
    }

    /// 12 3.3: the lines the command box's text is laid out in (its line fragments; 0 when the box is hidden)
    var nsLines: Int {
        guard !nsBox.isHidden, let lm = nsText.layoutManager, let tc = nsText.textContainer else { return 0 }
        lm.ensureLayout(for: tc)
        var n = 0
        lm.enumerateLineFragments(forGlyphRange: lm.glyphRange(for: tc)) { _, _, _, _, _ in n += 1 }
        return n
    }

    /// 12 3.3: at the scroll position 0, where the first line not wholly in the command box's clip starts (nil: every
    /// line is in it), and the clip's bottom. No part of a next line is seen when it starts at the bottom or under it
    var nsNextLine: (next: CGFloat?, clip: CGFloat) {
        let clip = nsScroll.contentView.bounds.height       // bounds.maxY at the position 0
        guard !nsBox.isHidden, let lm = nsText.layoutManager, let tc = nsText.textContainer else { return (nil, clip) }
        lm.ensureLayout(for: tc)
        let top = nsText.frame.minY + nsText.textContainerOrigin.y
        var next: CGFloat?
        lm.enumerateLineFragments(forGlyphRange: lm.glyphRange(for: tc)) { r, _, _, _, stop in
            if top + r.maxY > clip + 0.5 { next = top + r.minY; stop.pointee = true }
        }
        return (next, clip)
    }

    /// 12 3.3: the ink in the command box's bottom margin (its 4 under the scroll view's clip): 0 when the clip does not
    /// spill into the margin (the text is cut by the clip, so a next line is measured by nsNextLine, not here). Read
    /// from the box drawn into a bitmap; the scroller's column is left out (it may be flashing). -1: not drawn
    var nsMarginInk: Int {
        guard !nsBox.isHidden, nsBox.bounds.height > 10 else { return 0 }
        let b = nsBox.bounds
        guard let rep = nsBox.bitmapImageRepForCachingDisplay(in: b) else { return -1 }
        nsBox.cacheDisplay(in: b, to: rep)
        let sx = CGFloat(rep.pixelsWide) / b.width, sy = CGFloat(rep.pixelsHigh) / b.height
        guard let bg = rep.colorAt(x: Int(2 * sx), y: rep.pixelsHigh - 1)?.usingColorSpace(.deviceRGB) else { return -1 }
        var ink = 0
        for y in (rep.pixelsHigh - Int(4 * sy))..<rep.pixelsHigh {
            for x in 0..<Int((b.width - 20) * sx) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if max(abs(c.redComponent - bg.redComponent), abs(c.greenComponent - bg.greenComponent), abs(c.blueComponent - bg.blueComponent)) > 0.1 { ink += 1 }
            }
        }
        return ink
    }

    /// 12 3.3, 3: what the band shows (the heading names the project the command was asked for)
    func showBand() {
        nsBand.isHidden = nsState.isEmpty
        nsText.toolTip = nil; nsBox.toolTip = nil
        if nsState != "shown" {                        // asked again, failed, closed: no command left in the hidden box
            nsText.string = ""
            nsText.setSelectedRange(NSRange(location: 0, length: 0))
        }
        switch nsState {
        case "asking": nsHead.stringValue = ChatText.nsAsking
        case "shown":
            nsHead.stringValue = ChatText.nsHead(chatClean(nsProjectName))
            nsHelp.stringValue = ChatText.nsHelp
            nsText.textStorage?.setAttributedString(NSAttributedString(string: nsCommand, attributes: Self.monoAttrs))
            nsText.toolTip = nsCommand                 // the whole command (the box may show a part of it), on its 5 above
            nsBox.toolTip = nsCommand                  // and below too
            nsCopy.title = ChatText.copy
        default: nsHead.stringValue = nsMessage
        }
        needsLayout = true
        if nsState == "shown" {
            layoutSubtreeIfNeeded()
            nsScroll.flashScrollers()                  // a command longer than the box: its scroller is seen once
        }
    }

    /// 12 3.3: the band goes (its 閉じる, another project, the panel closed); an answer still on its way is dropped.
    /// A focus in the command box, or nowhere, goes to the input (focus: false when the panel closes: setFocus does it).
    func nsReset(focus: Bool = true) {
        let win = window, r = win?.firstResponder
        let back = focus && !nsState.isEmpty && win != nil && (r === nsText || r === win || r == nil)    // a band was out
        nsSeq += 1
        nsState = ""; nsCommand = ""; nsMessage = ""
        showBand()
        if back {
            layoutSubtreeIfNeeded()
            win?.makeFirstResponder(input)
        }
    }

    /// 12 3.3, 4-5: the copy; the sessions seen now are kept to mark the ones that come after it
    func nsCopyPressed() {
        guard nsState == "shown" else { return }
        chatCopy("command", nsCommand)
        seenAtCopy = Set(targets.all.map { $0.session.id }).union((snapshot?.sessions ?? []).map { $0.id })
        nsCopy.title = ChatText.copied
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.nsCopy.title = ChatText.copy }
    }

    func layoutConvo() {
        let w = convoScroll.contentSize.width
        let t = (emptyField.stringValue as NSString).boundingRect(with: NSSize(width: max(10, w - 24), height: 1000), options: [.usesLineFragmentOrigin], attributes: [.font: Fonts.ui])
        emptyField.frame = NSRect(x: 12, y: 8, width: max(10, w - 24), height: ceil(t.height) + 4)
        var y: CGFloat = 8
        let bw = max(120, min(560, w - 60))
        for (b, mine, _) in bubbles {
            guard let f = b.subviews.first as? ChatBubbleText else { continue }
            let h = f.height(at: bw - 20) + 16
            b.frame = NSRect(x: mine ? w - 12 - bw : 12, y: y, width: bw, height: h)
            f.frame = NSRect(x: 10, y: 8, width: bw - 20, height: h - 16)
            y += h + 8
        }
        let bottom = bubbles.isEmpty ? emptyField.frame.maxY + 8 : y
        let atEnd = convoScroll.contentView.bounds.maxY >= convoDoc.frame.height - 4
        convoDoc.frame = NSRect(x: 0, y: 0, width: w, height: max(convoScroll.contentSize.height, bottom))
        if atEnd { convoDoc.scroll(NSPoint(x: 0, y: max(0, convoDoc.frame.height - convoScroll.contentSize.height))) }
    }

    /// 12 4.4, 4.6: the notes under a reply
    static func replyNotes(_ e: ChatEntry) -> [String] {
        var notes: [String] = []
        if e.state == "replying" { notes.append(ChatText.replying) }
        if e.replyCut { notes.append(ChatText.replyCut) }
        if e.replyTail { notes.append(ChatText.replyTail) }
        if e.replyEnd == "next-prompt" { notes.append(ChatText.replyNext) }
        if e.replyNone { notes.append(ChatText.replyNone) }
        if let q = e.waiting { notes.append(ChatText.waiting(q)) }
        return notes
    }

    static let timeFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()

    /// 12 1.3: one entry's two texts: one's own, and the reply (nil: no reply bubble yet). Plain strings only.
    static func entryTexts(_ e: ChatEntry) -> (NSAttributedString, NSAttributedString?) {
        func add(_ a: NSMutableAttributedString, _ s: String, _ font: NSFont, _ color: NSColor) {
            a.append(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color]))
        }
        let a = NSMutableAttributedString()
        add(a, timeFormat.string(from: e.at) + "  " + ChatText.mine(e.targetName) + "\n", Fonts.uiSmall, Pal.comment)
        if !(e.body.isEmpty && !e.images.isEmpty) { add(a, (e.canned ? ChatText.cannedPrefix : e.spoken ? ChatText.spokenPrefix : "") + e.body + "\n", Fonts.ui, Pal.fg) }
        if !e.images.isEmpty {                             // J2 2.4: the names and sizes the viewer holds, and the thumbnails
            add(a, ChatText.images(e.images) + "\n", Fonts.uiSmall, Pal.comment)
            for im in e.images {
                let t = NSTextAttachment()
                t.image = im.thumb
                t.bounds = NSRect(origin: .zero, size: im.thumb.size)
                a.append(NSAttributedString(attachment: t))
                add(a, " ", Fonts.ui, Pal.fg)
            }
            add(a, "\n", Fonts.ui, Pal.fg)
        }
        add(a, ChatText.attached(e.summary), Fonts.uiMono, Pal.comment)
        if let st = e.stateText { add(a, "\n" + st, Fonts.uiSmall, ["failed", "undelivered", "unknown", "missing"].contains(e.state) ? Pal.wait : Pal.comment) }
        let replied = !e.reply.isEmpty || e.replyNone || e.replyCut || e.replyTail || e.state == "replying" || e.waiting != nil
        guard replied else { return (a, nil) }
        let r = NSMutableAttributedString()
        add(r, ChatText.replyHead(e.targetName), Fonts.uiSmallBold, Pal.comment)
        if !e.reply.isEmpty { add(r, "\n", Fonts.ui, Pal.fg); r.append(e.replyShown) }      // 4.8: its Markdown
        for n in replyNotes(e) {
            // the reply's last paragraph (a cell, a code block) ends with its own style, not the note's
            if r.length > 0, !ChatMarkdown.endsParagraph(r.string) {   // J1f: LF or U+2029 (U+2028 ends a line, not a paragraph)
                var last = r.attributes(at: r.length - 1, effectiveRange: nil)
                last[.link] = nil; last[ChatMarkdown.urlKey] = nil; last[.backgroundColor] = nil; last[.toolTip] = nil; last[ChatMarkdown.kindKey] = "plain"
                r.append(NSAttributedString(string: "\n", attributes: last))
            }
            add(r, n, Fonts.uiSmall, Pal.comment)
        }
        return (a, r)
    }

    /// 12 1.3, 4.8: the conversation with the target shown (a reply's Markdown is made into its text; a link opens through
    /// 4.9's confirmation; the text may be selected)
    func renderConvo() {
        convoRenders += 1
        bubbles.forEach { $0.view.removeFromSuperview() }
        bubbles = []
        let name = targetRow.map { $0.name }
        convoHead.stringValue = name.map { ChatText.convo($0) } ?? ChatText.convo
        let list = target.flatMap { history[$0] } ?? []
        emptyField.isHidden = !list.isEmpty
        func bubble(_ a: NSAttributedString, mine: Bool, id: String) {
            let b = Plate()
            b.color = mine ? Pal.sel : Pal.bgCur
            b.wantsLayer = true; b.layer?.cornerRadius = 8
            let f = ChatBubbleText()
            f.delegate = self
            f.onLink = { [weak self, weak f] u, i in if let self, let f { self.bubbleLinkPressed(f, u, at: i) } }
            f.set(a)
            b.addSubview(f)
            convoDoc.addSubview(b)
            bubbles.append((b, mine, id))
        }
        for e in list {
            let (a, r) = Self.entryTexts(e)
            bubble(a, mine: true, id: e.id)
            if let r { bubble(r, mine: false, id: e.id) }
        }
        needsLayout = true
    }

    /// 12 4.4: one entry changed: only its bubbles are made again (the whole conversation when a reply bubble appears)
    func renderEntry(_ e: ChatEntry) {
        guard e.target == target else { return }
        let (a, r) = Self.entryTexts(e)
        let mine = bubbles.first { $0.id == e.id && $0.mine }, reply = bubbles.first { $0.id == e.id && !$0.mine }
        guard let mine, (r == nil) == (reply == nil) else { renderConvo(); return }
        (mine.view.subviews.first as? ChatBubbleText)?.set(a)
        if let r, let reply { (reply.view.subviews.first as? ChatBubbleText)?.set(r) }
        needsLayout = true
    }

    var targetRow: ChatTargetRow? { target.flatMap { t in targets.all.first { $0.session.id == t } } }

    /// 12 3.1: the list's items: this project, then the other projects under their names
    func renderTargets() {
        let m = targetPopup.menu!
        m.removeAllItems()
        func item(_ title: String, _ id: String?, enabled: Bool) {
            let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            it.representedObject = id
            it.isEnabled = enabled
            m.addItem(it)
        }
        if targetRow == nil { item(ChatText.targetNone, nil, enabled: true) }
        if !targets.a.isEmpty { item(ChatText.groupA, nil, enabled: false) }
        // I5 (I-fps-design 3.3): a numbered session's row begins with its number ("3 · ")
        for r in targets.a { item("  " + (c?.slotPrefix(r.session.id) ?? "") + r.line, r.session.id, enabled: r.enabled) }
        var last = ""
        for r in targets.b {
            if r.project != last { last = r.project; item(chatClean(r.project), nil, enabled: false) }
            item("  " + (c?.slotPrefix(r.session.id) ?? "") + r.line, r.session.id, enabled: r.enabled)
        }
        m.addItem(NSMenuItem.separator())
        let block = c?.chatNewSessionBlock()
        // the item's words are short (the band says the whole sentence)
        item(block.map { ChatText.newSession($0.code == "home" ? ChatText.nsHomeItem : $0.text) } ?? ChatText.newSession, Self.newSessionItem,
             enabled: block == nil)
        if let i = m.items.firstIndex(where: { ($0.representedObject as? String) == target && target != nil }) { targetPopup.selectItem(at: i) }
        else { targetPopup.selectItem(at: 0) }
    }

    static let newSessionItem = "new-session"
    @objc func targetPicked() {
        guard let id = targetPopup.selectedItem?.representedObject as? String else { return }
        if id == Self.newSessionItem { renderTargets(); c?.chatNewSession(); return }      // the target stays (12 3.3)
        c?.chatPickTarget(id)
    }

    /// 12 4.6: the conversation's memory: 100 per target, 400 in all (the oldest go)
    func remember(_ e: ChatEntry) {
        history[e.target, default: []].append(e)
        historyOrder.append(e)
        if history[e.target]!.count > Self.perTarget, let old = history[e.target]?.first {
            history[e.target]!.removeFirst(); historyOrder.removeAll { $0 === old }
        }
        if historyOrder.count > Self.allEntries {
            let old = historyOrder.removeFirst()
            history[old.target]?.removeAll { $0 === old }
        }
    }
    var posting: Bool { historyOrder.contains { $0.state == "posting" } }

    // MARK: contents

    /// what the panel shows from `shown` (12 1.3)
    func show() {
        chipField.stringValue = shown.summary
        chip.toolTip = shown.summary
        showLink.stringValue = messageOpen ? ChatText.hideMessage : ChatText.showMessage
        let n = NSMutableAttributedString()
        var all = shown.notices
        if let r = targetRow, r.enabled {
            if r.session.status == "busy" { all.insert(ChatText.busyNote, at: 0) }
            if r.session.status == "waiting" { all.insert(ChatText.waitNote(r.session.waitingFor == "question"), at: 0) }
        }
        for (i, s) in all.enumerated() {
            if i > 0 { n.append(NSAttributedString(string: "\n")) }
            if s.hasPrefix("⚠") {
                n.append(NSAttributedString(string: "⚠", attributes: [.font: Fonts.uiSmall, .foregroundColor: Pal.wait]))
                n.append(NSAttributedString(string: String(s.dropFirst()), attributes: [.font: Fonts.uiSmall, .foregroundColor: Pal.fg]))
            } else {
                n.append(NSAttributedString(string: "⚠ ", attributes: [.font: Fonts.uiSmall, .foregroundColor: Pal.wait]))
                n.append(NSAttributedString(string: s, attributes: [.font: Fonts.uiSmall, .foregroundColor: Pal.fg]))
            }
        }
        noticeField.attributedStringValue = n
        cannedHead.stringValue = ChatText.cannedHead(shown.subject)
        cannedHead.toolTip = cannedHead.stringValue
        let texts = ChatText.canned(shown.canned)
        if cannedButtons.map({ $0.title }) != texts {
            cannedButtons.forEach { $0.removeFromSuperview() }
            cannedButtons = texts.enumerated().map { i, t in
                let b = ChatButton(t, solid: false)
                b.onPress = { [weak self] in self?.c?.chatSendCanned(i) }
                b.onHover = { [weak self] on in self?.hoverCanned = on ? i : (self?.hoverCanned == i ? nil : self?.hoverCanned); self?.showMessage() }
                cannedDoc.addSubview(b)
                return b
            }
        }
        showMessage()
        showReason()
        needsLayout = true
    }

    /// the body the message box and the send use: the input's text, or the canned line under the pointer
    var boxBody: String {
        if let i = hoverCanned { let t = ChatText.canned(shown.canned); if t.indices.contains(i) { return ChatText.cannedBody(t[i]) } }
        return input.string
    }

    /// 12 1.3, 4: the first line viz adds (with the id of the next send), a blank line and the whole text
    func showMessage() {
        guard messageOpen else { return }
        let a = NSMutableAttributedString(string: ChatText.vizHead(nextId), attributes: [.font: Fonts.code, .foregroundColor: Pal.comment])
        let imgs = hoverCanned == nil ? images : []        // J2: a canned line goes without the images
        a.append(NSAttributedString(string: "\n\n" + chatMessage(boxBody, shown, images: !imgs.isEmpty), attributes: [.font: Fonts.code, .foregroundColor: Pal.fg]))
        if !imgs.isEmpty {                                 // J2 2.2: the images' names and sizes (viz adds a line for each)
            a.append(NSAttributedString(string: "\n\n" + ChatText.images(imgs), attributes: [.font: Fonts.code, .foregroundColor: Pal.comment]))
        }
        messageText.textStorage?.setAttributedString(a)
        needsLayout = true
    }
    var messageBoxText: String { messageText.string }

    /// J2 2.2: the images' row made again from `images` (the tiles, and the one line of the short form)
    func showImages() {
        imageTiles.forEach { $0.removeFromSuperview() }
        imageTiles = images.enumerated().map { i, im in
            let t = ChatImageTile(im)
            t.removeLabel.onClick = { [weak self] in self?.c?.chatRemoveImage(i) }
            imageDoc.addSubview(t)
            return t
        }
        imageLine.stringValue = images.isEmpty ? "" : ChatText.images(images)
        imageLine.toolTip = imageLine.stringValue.isEmpty ? nil : imageLine.stringValue
        showMessage()
        needsLayout = true
    }

    /// 12 3.2: opening the list fetches a snapshot behind it
    func menuWillOpen(_ menu: NSMenu) { c?.chatFetchTargets() }

    func toggleMessage() {
        messageOpen.toggle()
        show()
    }

    func textChanged() {
        if reason != nil { reason = nil; showReason() }
        showMessage()
    }

    /// the bottom line: the refusal after a send, or the gate's reason when it is shut (in place of the button)
    func showReason() {
        let g = actionGate
        let s = reason ?? (g.send ? "" : ChatText.refusal(g.reason))
        reasonField.stringValue = s
        reasonField.textColor = reason != nil ? Pal.wait : Pal.comment
        sendButton.enabled = g.send && !posting
        let free = c?.chatSendBlock() == nil
        for b in cannedButtons { b.enabled = free }
        needsLayout = true                             // 1.3: the send row follows the refusal's lines
    }
}

// MARK: - the controller's side

extension MainController {
    /// 12 1.1: the height shown: the remembered value, 200 at least and min(0.6R, 2000) at most (a value of 160-199
    /// remembered by an earlier build is read and shown as 200)
    func chatShownHeight(_ r: CGFloat) -> CGFloat { min(max(chatHeight, ChatPanel.minH), min(0.6 * r, 2000)) }

    /// 12 0.5, 4, 5.1: opens or closes the panel (chat.toggle, a click on the status bar's mark, the scenario's open).
    /// Opening puts the focus in chat.input, unless focusInput is false (12 12: chat.addPlace opens it and leaves the
    /// focus where it is; 12 14: chat.wheel too); closing gives the focus back with setFocus.
    func toggleChat(focusInput: Bool = true) {
        // (keys-c) the focus to go back to when it closes, taken before the panel hides: AppKit may hand the first
        // responder to some view as it hides, and the first responder's KVO would move the focus by that
        let back = focus == .chat ? chatBefore : focus
        chatOpen.toggle()
        chat.isHidden = !chatOpen
        if chatOpen {
            chat.nextId = UUID().uuidString.lowercased()       // 12 2.5: one new id when the panel opens
            chat.reason = nil
            layoutRoot()
            chatTargetsRebuild(viz)
            chat.renderConvo()                                // the replies gathered while it was closed (12 9.2)
            chatRefresh()
            if focusInput { setFocus(.chat) }                 // 12 5.1: into the input; the page's focus kept (12 12: chat.addPlace, 12 14: chat.wheel keep the focus where it is)
            chatFetchTargets()
        } else {
            chat.messageOpen = false; chat.hoverCanned = nil
            chat.seenAtCopy = nil
            chat.nsReset(focus: false)                         // 12 3.3: the band and an answer on its way go
            layoutRoot()
            setFocus(back)                                    // 12 5.1: back to the page's focus kept
        }
    }

    // MARK: the focus and the keys (12 5)

    /// 12 5.1: the focus follows the first responder into the chat panel (a press in its input or a box) and out of it
    /// to a page's view (a press there). An overlay's or the dialog's field, or the window itself, leaves it as it is
    func chatWatchFocus() {
        chatFocusWatch = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in self?.chatFocusMoved() }
    }
    func chatFocusMoved() {
        guard let v = window.firstResponder as? NSView else { return }
        if v.isDescendant(of: chat) {
            if focus != .chat { chatBefore = focus; focus = .chat }
            chatTypingCheck()
        } else if focus == .chat && overlay == nil && confirm == nil {
            // out of the panel (keys-b): the focus of the view now first, the kept one for any other
            focus = v === code.text || v === code.spec.canvas ? .code : v === rail.nav.outline ? .rail : v === nav.outline ? .nav : chatBefore
        }
        chatTypingCheck()                                  // I5 (1)
    }
    /// chat.focus (12 5.1): the panel opened if it is not, and the focus in its input
    func chatFocusInput() { if chatOpen { setFocus(.chat) } else { toggleChat() } }
    /// chat.leave (12 5.1): back to the page's focus kept; the panel stays open
    func chatLeave() { setFocus(focus == .chat ? chatBefore : focus) }
    /// the editing keys (12 5.1: the menu has 終了 ⌘Q only), on the first responder (the input; copy in a box too).
    /// NSTextView's own cut:, copy: and paste: (5.3); in a scenario, copy and cut give the line of chatCopy only (cut
    /// deletes the selection) and paste puts in the config's text: no pasteboard is read or written. The coalescing of
    /// typing is broken around them, as cut: and paste: do, so that ⌘Z takes back one of them
    func chatEdit(_ a: KeyAction) {
        guard let t = window.firstResponder as? NSTextView else { return }
        // a bubble's: as its copy writes it (J2g: no image's attachment character)
        let sel = t is ChatBubbleText ? chatBubbleCopyText(t) : (t.string as NSString).substring(with: t.selectedRange())
        switch a {
        case .chatEditCopy: if scenarioRunning { chatCopy("edit", sel) } else { t.copy(nil) }
        case .chatEditCut: if scenarioRunning { chatCopy("edit", sel); if t.isEditable { t.breakUndoCoalescing(); t.delete(nil); t.breakUndoCoalescing() } } else { t.cut(nil) }
        case .chatEditPaste:
            if scenarioRunning { t.breakUndoCoalescing(); t.insertText(chat.pasteText, replacementRange: t.selectedRange()); t.breakUndoCoalescing() } else { t.paste(nil) }
        case .chatEditSelectAll: t.selectAll(nil)
        case .chatEditUndo: t.undoManager?.undo()
        case .chatEditRedo: t.undoManager?.redo()
        default: break
        }
    }

    /// 12 2.1: the context is made again only while the panel is open (caret, page selection, tab)
    func chatRefresh() {
        chatWheelCheck()                               // 12 14.5: another place selected ends chat.wheel's cards
        guard chatOpen, !chat.holdRefresh else { return }
        chat.shown = chatContext()
        chat.show()
    }

    /// 12 1.1: the handle, in the root's coordinates (y down)
    func chatDrag(rootY y: CGFloat) {
        guard chatOpen else { return }
        let r = root.bounds.height
        chatHeight = min(max(r - 22 - y, ChatPanel.minH), min(0.6 * r, 2000))
        layoutRoot()
    }
    /// 12 1.1: prefs.json is written at mouseUp only
    func chatDragEnd() {
        let h = chatHeight
        prefs.update { $0.chatHeight = h }
    }

    /// 12 2.4, 4.1: the send button and the canned lines go through chatTrySend
    func chatSend() { chat.sends += 1; chatTrySend(body: chat.input.string, canned: nil) }
    func chatSendCanned(_ i: Int) {
        let t = ChatText.canned(chat.shown.canned)
        guard t.indices.contains(i) else { return }
        chatTrySend(body: ChatText.cannedBody(t[i]), canned: i)
    }

    // MARK: images (J2: request J 2)

    /// J2 2.1, 1: the image button and chat.attachImage: png, jpeg, gif and webp files, several at once; only the files
    /// picked are read. Only while the input is seen (the panel open, not the band alone). A scenario opens no panel: it
    /// says so, and gives the files with its own step (chatAddImageFiles, as the panel's answer)
    func chatAttachImage() {
        guard chatOpen, !chat.bandOnly else { appBeep(); return }
        if chat.posting { chatImageRefuse("posting", ChatText.imagesPosting); return }      // J2b 1
        if scenarioRunning { say("CHAT image panel"); return }
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false; p.canChooseFiles = true
        p.allowedContentTypes = chatImageTypes          // the paste's file URLs are looked at against the same four
        p.beginSheetModal(for: window) { [weak self] r in
            if r == .OK { self?.chatAddImageFiles(p.urls) }
        }
    }

    /// J2 2.2: not added (a beep and the bottom line, as a refusal of the send)
    func chatImageRefuse(_ code: String, _ text: String) {
        appBeep()
        chat.reason = text
        chat.showReason()
        if scenarioRunning { say("CHAT image refused code=\(code)") }
    }

    /// J2 2.2: files added at the end of the row, all or none: more than 10 in the row, one over 20 MB or one not read
    /// as a picture refuses them all
    func chatAddImageFiles(_ urls: [URL]) {
        guard chatOpen, !chat.bandOnly, !urls.isEmpty else { return }
        // J2b 1: not while a send posts: its images come back to the input when it fails, as its text does, only
        // into an input that has none
        if chat.posting { chatImageRefuse("posting", ChatText.imagesPosting); return }
        if chat.images.count + urls.count > ChatImage.perSend { chatImageRefuse("images-many", ChatText.imagesMany); return }
        var got: [ChatImage] = []
        for u in urls {
            let (im, code) = chatImageRead(u)
            guard let im else {
                chatImageRefuse(code, code == "image-large" ? ChatText.imageLarge : ChatText.imageUnreadable(chatClean(u.lastPathComponent)))
                return
            }
            got.append(im)
        }
        chatAddImages(got)
    }

    func chatAddImages(_ got: [ChatImage]) {
        chat.images += got
        if chat.reason != nil { chat.reason = nil; chat.showReason() }
        chat.showImages()
        if scenarioRunning { say(chatImagesLine()) }
    }

    /// J2 2.1, 2: a paste into the input. pb is the general pasteboard when the person pastes (ChatInput.paste, the one
    /// place it is read), a named one in a scenario. Image files (their type one of the four's), or one image's data,
    /// are added (tiff as png); anything else is pasted as text, as before
    func chatPaste(from pb: NSPasteboard) {
        guard chatOpen, !chat.bandOnly else { return }
        switch chatPasteKind(pb) {
        case .files(let urls): chatAddImageFiles(urls)
        case .data(let d):
            let unreadable = ChatText.imageUnreadable(ChatText.pastedImage)
            if chat.posting { chatImageRefuse("posting", ChatText.imagesPosting); return }      // J2b 1
            guard let d else { chatImageRefuse("image-unreadable", unreadable); return }
            if chat.images.count + 1 > ChatImage.perSend { chatImageRefuse("images-many", ChatText.imagesMany); return }
            if d.count > ChatImage.fileMax { chatImageRefuse("image-large", ChatText.imageLarge); return }
            guard let im = chatImageMake(name: "", data: d) else { chatImageRefuse("image-unreadable", unreadable); return }
            chatAddImages([im])
        case .text:
            let t = chat.input
            t.breakUndoCoalescing(); t.readSelection(from: pb); t.breakUndoCoalescing()
        }
    }

    /// J2 2.2: × on a tile
    func chatRemoveImage(_ i: Int) {
        guard chat.images.indices.contains(i) else { return }
        chat.images.remove(at: i)
        chat.showImages()
        if scenarioRunning { say(chatImagesLine()) }
    }

    /// The scenario's line of the row: CHAT images n=<k> json=[[name, media, size, the tile's two texts], …]
    func chatImagesLine() -> String {
        let rows = chat.images.enumerated().map { i, im -> String in
            let t = chat.imageTiles.indices.contains(i) ? chat.imageTiles[i] : nil
            return "[" + [jsonString(im.name), jsonString(im.media), String(im.size), jsonString(t?.nameField.stringValue ?? "-"),
                          jsonString(t?.sizeField.stringValue ?? "-")].joined(separator: ",") + "]"
        }
        return "CHAT images n=\(chat.images.count) json=[" + rows.joined(separator: ",") + "]"
    }

    /// The refusal (12 4.1, 1): a beep, the reason on the bottom line; the text stays
    func chatRefuse(_ code: String, chars: Int = 0, cap: Int = 0, bytes: Int = 0, target: String = "") {
        appBeep()
        chat.reason = ChatText.refusal(code, chars: chars, cap: cap, bytes: bytes, target: target)
        chat.showReason()
        if scenarioRunning { say("CHAT send refused code=\(code)") }
    }

    func chatTrySend(body: String, canned: Int?) {
        guard chatOpen else { return }
        let shown = chat.shown
        let imgs = canned == nil ? chat.images : []       // J2: a canned line goes without the images (they stay)
        if let r = chatTextRefusal(body: body, ctx: shown, id: chat.nextId, sessionId: nil, images: imgs.count) {
            chatRefuse(r.code, chars: r.chars, cap: r.cap, bytes: r.bytes); return
        }
        let now = chatContext()
        if !chatSameContext(shown: shown, now: now) {
            chat.shown = now; chat.show()
            chatRefuse("context-changed"); return
        }
        if let b = chatSendBlock() { chatRefuse(b.code, target: b.target); return }
        guard let p = current, let sid = chat.target, let s = (chat.snapshot ?? viz).sessions.first(where: { $0.id == sid }) else { return }
        let text = chatMessage(body, shown, images: !imgs.isEmpty)
        let sha = chatSendSha(text, imgs)
        if (chat.history[sid] ?? []).contains(where: { $0.sha == sha && ($0.state == "posting" || $0.state == "unknown") }) {
            chatRefuse("same-pending"); return
        }
        // 12 4.1, 2-4
        let id = chat.nextId
        let before = chat.remembered[p.id]            // a target picked while this is posting is kept (chatPosted)
        let row = chat.targetRow
        let e = ChatEntry(id: id, target: sid, targetName: chatClean(s.displayName), body: chatNormalize(body), canned: canned != nil,
                          summary: shown.summary, sha: sha)
        e.images = imgs
        chat.remember(e)
        chat.reason = nil
        if canned == nil { chat.input.setText("") }
        if !imgs.isEmpty { chat.images = []; chat.showImages() }
        let n = text.unicodeScalars.count
        if scenarioRunning {
            say("CHAT send id=\(id) target=\(sid) chars=\(n) sha=\(String(sha.prefix(8)))" + (imgs.isEmpty ? "" : " images=\(imgs.count)"))
            say("CHAT entry id=\(id) state=posting code=-")
        }
        chat.renderConvo(); chat.showReason(); chat.showMessage()
        let free = canned == nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let o = vPost(route: .chat, verb: "chat", id: id, sessionId: sid, text: text, chars: n, project: p, images: imgs)
            DispatchQueue.main.async { self?.chatPosted(e, o, free: free, project: p.id, before: before, row: row) }
        }
    }

    /// 12 4.1, 1 (the gate, the target, a send under way): the checks the send makes after the text's and the
    /// context's, and the canned buttons' gray (nil: a send may go)
    func chatSendBlock() -> (code: String, target: String)? {
        if !actionGate.send { return (actionGate.reason, "") }
        if chat.bandOnly { return ("band", "") }       // 1.3: the sending part is hidden under the band (its notices too)
        guard let p = current, let sid = chat.target, chat.targetsProject == p.id else { return ("no-target", "") }
        guard chat.targetRow != nil else { return ("no-target", "") }      // remembered, but not in the list (a factory's)
        let snap = chat.snapshot ?? viz
        guard let s = snap.sessions.first(where: { $0.id == sid }), s.takesPrompt || (sid == chat.offlineTarget && s.cannotCode == "daemon-offline") else {
            return ("cannot", snap.sessions.first(where: { $0.id == sid })?.cannotCode ?? "session-ended")
        }
        if chat.posting { return ("posting", "") }
        return nil
    }

    /// 12 4.1, 4: the result, the next id, the text back in the input, the watch
    func chatPosted(_ e: ChatEntry, _ o: VPostOutcome, free: Bool, project: String, before: String?, row: ChatTargetRow?) {
        e.state = o.state; e.code = o.code; e.detail = o.detail
        chat.nextId = UUID().uuidString.lowercased()
        if (o.state == "failed" || o.state == "undelivered") && free && chat.input.string.isEmpty {
            chat.input.setText(e.body); e.backToInput = !e.body.isEmpty
            // J2 2.3: the images go back with the text, but not after an old viz's refusal (it cannot take them)
            if !e.images.isEmpty && chat.images.isEmpty && o.code != "old-viz-attach" { chat.images = e.images; chat.showImages() }
        }
        if o.code == "old-viz-attach" { appBeep(); chat.reason = ChatText.imagesOldViz }    // J2 2.3, 4 (shown below)
        if !e.images.isEmpty {                           // J2 2.4: the bytes are let go; the bubble keeps the rest
            e.images = e.images.map { var x = $0; x.data = Data(); return x }
            if scenarioRunning { say(chatImagesLine()) }
        }
        if o.state == "sent" || o.state == "unknown" {
            if chat.remembered[project] == before {       // not over a target picked meanwhile
                chat.remembered[project] = e.target
                if let row { chat.rememberedRow[project] = row }
                chat.endedHere[project] = nil              // I5d (2): sent

            }
            if o.cli == VAct.daemonCli { e.state = "codex"; actionNote("CHAT arrival id=\(e.id) state=unconfirmed after=0s") }
            else if let path = o.path { chatWatch(e, path: path, offset: o.offset, sentAt: o.sentAt) }
            else { e.state = "unconfirmed"; actionNote("CHAT arrival id=\(e.id) state=unconfirmed after=0s") }
        }
        chatEntryChanged(e)
        chat.showReason(); chat.showMessage()
        talkPosted(e, o)                                 // I7: a spoken one not sent goes to the input; the one waiting goes
    }

    func chatEntryChanged(_ e: ChatEntry) {
        if scenarioRunning { say("CHAT entry id=\(e.id) state=\(e.state) code=\(e.code.isEmpty ? "-" : e.code)") }
        feedSendFailed(e)                                  // I10 (15.9 1): not delivered for the session's reason
        if chatOpen, e.target == chat.target { chat.renderEntry(e) }
    }

    /// 12 4.5: at most 4 watches; the fifth stops the oldest. A watch goes on while the panel is closed (12 9.2).
    func chatWatch(_ e: ChatEntry, path: String, offset: UInt64, sentAt: Date) {
        if let i = ChatWatch.watchToStop(chat.watches.map { $0.1.stopAsked }) { let w = chat.watches[i].1; w.stopAsked = true; w.stop() }
        let w = ChatWatch(id: e.id, sessionId: e.target, sentAt: sentAt, path: path, offset: offset) { [weak self, weak e] ev in
            guard let self, let e else { return }
            self.chatWatchEvent(e, ev)
        }
        chat.watches.append((e, w))
        w.schedule()
    }

    func chatWatchEvent(_ e: ChatEntry, _ ev: ChatWatch.Event) {
        guard chat.watches.contains(where: { $0.0 === e }) else { return }      // anything after .finished is dropped
        switch ev {
        case .arrived: e.state = "arrived"
        case .missing(let n): e.state = "missing"; e.after = n
        case .replying(let t, let cut, let tail): e.state = "replying"; e.reply = t; e.replyCut = cut; e.replyTail = tail
        case .waiting(let q):
            e.waiting = q
            if scenarioRunning { say("CHAT waiting id=\(e.id) note=\(q.map { $0 ? "question" : "permission" } ?? "-")") }
            if chatOpen, e.target == chat.target { chat.renderEntry(e) }
            return
        case .finished(let end, let t, let cut, let tail, let arrived):
            chat.watches.removeAll { $0.0 === e }
            e.reply = t; e.replyCut = cut; e.replyTail = tail; e.replyEnd = end; e.waiting = nil
            switch end {
            case "idle", "next-prompt": e.state = "done"; e.replyNone = t.isEmpty && !tail
            case "ended": e.state = "ended"
            case "give-up": e.state = "give-up"
            case "unconfirmed": e.state = "unconfirmed"
            default: e.state = "stopped"
            }
            if arrived && scenarioRunning {
                // links: the .link attributes of the reply bubble's text (12 4.6: none is made)
                var links = 0
                if let r = ChatPanel.entryTexts(e).1 {
                    r.enumerateAttribute(.link, in: NSRange(location: 0, length: r.length)) { v, _, _ in if v != nil { links += 1 } }
                }
                say("CHAT reply id=\(e.id) chars=\(t.unicodeScalars.count) cut=\(cut ? 1 : 0) tail=\(tail ? 1 : 0) end=\(end) links=\(links) json=\(jsonString(t))")
            }
        }
        chatEntryChanged(e)
    }

    /// 12 3.2: a snapshot behind the panel (when it opens and when the list opens)
    func chatFetchTargets(_ then: (() -> Void)? = nil) {
        guard !opts.noViz else { then?(); return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let v = Viz(); v.fetch()
            DispatchQueue.main.async { if v.ok { self?.chatTargetsRebuild(v) }; then?() }
        }
    }

    /// 12 3.1, 3.2: the candidates and the target from a snapshot (v is a Viz of its own, never written again). Made
    /// with the panel closed too (I12m: at each read of viz and each switch of the project), so what reads the target
    /// meanwhile (the numbers' ⌥, ⇧Q) has this project's, from the last read; drawn only while it is open (opening draws)
    func chatTargetsRebuild(_ v0: Viz) {
        guard let p = current else { return }
        let v = v0 === viz ? viz.copied() : v0
        chat.offlineTarget = nil                        // I5c (8): set again by slotTargetsOffline only
        // the conversation shows the target, its name and its entries: another session's busy or idle draws nothing
        func key() -> [String] {
            [chat.target ?? "-", chat.targetsProject ?? "-", chat.targetRow?.name ?? "-"] + (chat.target.flatMap { chat.history[$0] } ?? []).map { $0.id }
        }
        let old = key()
        chat.snapshot = v
        chat.targetsProject = p.id
        let checkouts = p.checkoutList
        let r = chat.remembered[p.id]
        if chat.endedHere[p.id] != r { chat.endedHere[p.id] = nil }   // I5d (2): the remembered target is another session
        // I5d (2): a gone row's name: the conversation's last, else slots.json's (viz's own name while it lists it)
        let rName = r.flatMap { sid in chat.history[sid]?.last?.targetName ?? slots.slots.values.first { $0.session == sid }?.name }
        chat.targets = chatTargets(viz: v, projectId: p.id, top: p.top, checkouts: checkouts, remembered: r,
                                   rememberedName: rName, rememberedRow: chat.rememberedRow[p.id],
                                   endedHere: chat.endedHere[p.id] != nil, seenAtCopy: chat.seenAtCopy)
        if let r, v.sessions.contains(where: { $0.id == r }), let row = chat.targets.all.first(where: { $0.session.id == r }) {
            chat.rememberedRow[p.id] = row             // where it is seen now (a session-ended row keeps the last)
        }
        chat.target = chatDefaultTarget(chat.targets, remembered: r)
        guard chatOpen else { return }                  // I12m: toggleChat draws the list and the conversation as it opens
        chat.renderTargets()
        if key() != old { chat.renderConvo() }          // the same target, project, name and entries: the conversation stays as it is
        chat.show()
    }

    /// 12 3.3, 1: why the new session's item is gray (in this order: the gate, the home folder, viz's project)
    func chatNewSessionBlock() -> (code: String, text: String)? {
        if !actionGate.send { return (actionGate.reason, ChatText.refusal(actionGate.reason)) }
        guard let p = current else { return ("unknown-project", ChatText.nsUnknown) }
        if let r = chatNewSessionRefusal(root: p.top, home: NSHomeDirectory()) { return (r == ChatText.nsHome ? "home" : "unsure", r) }
        if chatVizProject() == nil { return ("unknown-project", ChatText.nsUnknown) }
        return nil
    }

    /// 12 3.3, 1: the project's id in viz: its own id, or for a folder opened by its path, the one whose root is that
    /// folder (the folder opened, made real; not the checkout's top: viz may know the repository and a folder of it)
    /// and its root in viz (a viz id: the project's root; a path: that viz project's root)
    func chatVizProject() -> (id: String, root: String)? {
        guard let p = current else { return nil }
        if !p.id.hasPrefix("/") { return (p.id, p.root) }
        let root = realPath(p.root) ?? p.root
        return (chat.snapshot ?? viz).projects.first { realPath($0.root) == root }.map { ($0.id, $0.root) }
    }

    /// 12 3.3, 2: viz makes the command; nothing is started (CodeView shows it and copies it)
    func chatNewSession() {
        if let b = chatNewSessionBlock() {
            appBeep()
            if scenarioRunning { say("CHAT newsession state=refused code=\(b.code)") }
            return
        }
        guard let vp = chatVizProject(), let p = current else { return }
        // 12 3.3: the ask's number and project; an answer is used only for the latest ask, still asking, same project
        chat.nsSeq += 1
        let seq = chat.nsSeq, project = p.id, pid = vp.id, root = vp.root
        chat.nsProjectName = p.name
        chat.nsState = "asking"; chat.showBand()
        let name = chatSessionName(Date()), home = NSHomeDirectory()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = chatCallCommand(projectId: pid, name: name, home: home, projectRoot: root)
            DispatchQueue.main.async {
                guard let self else { return }
                self.chat.nsAnswers += 1
                guard self.chat.nsSeq == seq, self.chat.nsState == "asking", self.current?.id == project else {
                    if scenarioRunning { say("CHAT newsession dropped code=\(r.code)") }
                    return
                }
                self.chat.nsState = r.state
                self.chat.nsCommand = r.command ?? ""
                self.chat.nsMessage = r.text
                self.chat.showBand()
                if scenarioRunning {
                    say("CHAT newsession state=\(r.state) code=\(r.code)")
                    if !r.text.isEmpty { say("CHAT newsession text=\(jsonString(r.text))") }
                }
            }
        }
    }

    /// the person picks a target (12 3.2: remembered)
    func chatPickTarget(_ id: String) {
        if talkRefuses("target") { chat.renderTargets(); return }     // I7: a guard (the list's menu cancels first)
        guard let p = current else { return }
        if let f = following, f.id != id { followStop(.user) }       // 03 15.7 (I13) 3.1: another session picked
        if let w = followWant, w.sid != id { followWant = nil }      // I13w (1-2): a follow waiting for another one, dropped
        chat.remembered[p.id] = id
        chat.endedHere[p.id] = nil                     // I5d (2): picked from the list
        if let row = chat.targets.all.first(where: { $0.session.id == id }) { chat.rememberedRow[p.id] = row }
        chat.target = id
        chat.renderTargets(); chat.renderConvo(); chat.show()
        if let n = slots.number(of: id) { feedDrop(n) }   // I10 (15.9 6): chosen in the list, its rows go
        slotSeen()                                        // I5 (5): its reply is in front now
    }
}

/// 12 3.3: the command box's plate: a press on its 5 above or below the text puts the focus in the text
final class BoxPlate: Plate {
    var onDown: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onDown?() }
}
